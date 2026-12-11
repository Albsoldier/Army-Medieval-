// MP1 (MULTIPLAYER_MP1_NETWORKING_FOUNDATION.md): the multiplayer protocol's
// shared rules: room codes, join tickets, message validation and limits.
// Used by the Worker (src/index.js, src/app.js) and the room Durable Object
// (src/room.js); pure functions, no I/O, so the node tests run them directly.

export const PROTOCOL_MIN = 1;
export const PROTOCOL_MAX = 1;
export const MAX_PLAYERS = 8;
export const MAX_MESSAGE = 2048;          // bytes (UTF-8) of one message
export const TICKET_TTL_MS = 60_000;      // a join ticket lasts a minute
export const HEARTBEAT_MS = 5_000;        // the client pings this often
export const TIMEOUT_MS = 20_000;         // silent this long: dropped
export const AUTH_TIMEOUT_MS = 10_000;    // must authenticate within this
export const GRACE_MS = 60_000;           // a dropped player's seat is kept this long (a refresh on a slow machine fits)
export const EMPTY_ROOM_MS = 120_000;     // an empty room is removed after this
export const RATE_PER_S = 20;             // messages a second, sustained
export const RATE_BURST = 40;             // ... and in a burst
export const MAX_BAD = 5;                 // malformed or limited messages before the socket is closed

// Close codes (4000-4999 are the application's).
export const CLOSE = {
  normal: 1000,
  bad_message: 4400,
  unauthenticated: 4401,
  room_full: 4403,
  no_such_room: 4404,
  timeout: 4408,
  replaced: 4409,
  rate_limited: 4429,
  room_closed: 4410,
};

// Room codes: six letters and digits, without the easily confused ones (0 O 1 I L).
const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
export const ROOM_CODE = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$/;

export function newRoomCode(random = crypto.getRandomValues.bind(crypto)) {
  const bytes = random(new Uint8Array(6));
  let s = "";
  for (const b of bytes) s += CODE_ALPHABET[b % CODE_ALPHABET.length];
  return s;
}

// ---------- Join tickets ----------
// A ticket says who you are, for which room (or "*": any), until when, and
// carries a one-time nonce. It's issued by the Worker after checking your
// account token against Turso (POST /api/mp/ticket) and signed with a secret
// only the server has (MP_TICKET_SECRET); the room checks the signature, the
// expiry, the room and that the nonce hasn't been used. The client never says
// who it is: the ticket does.

const enc = new TextEncoder();

function b64url(bytes) {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

function unb64url(s) {
  const bin = atob(s.replaceAll("-", "+").replaceAll("_", "/") + "===".slice((s.length + 3) % 4));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

async function hmacKey(secret) {
  return crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign", "verify"]);
}

export async function signTicket(secret, { pid, name, room = "*", now = Date.now(), ttl = TICKET_TTL_MS, nonce }) {
  if (!secret || secret.length < 16) throw new Error("ticket secret missing or too short");
  const payload = { v: 1, pid, name, room, exp: now + ttl, n: nonce ?? b64url(crypto.getRandomValues(new Uint8Array(12))) };
  const body = b64url(enc.encode(JSON.stringify(payload)));
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", await hmacKey(secret), enc.encode(body)));
  return `${body}.${b64url(sig)}`;
}

// Returns the ticket's payload, or throws an Error whose message is the reason.
export async function verifyTicket(secret, ticket, { room, now = Date.now() } = {}) {
  if (typeof ticket !== "string" || ticket.length > 600 || !/^[\w-]+\.[\w-]+$/.test(ticket)) throw new Error("bad_ticket");
  if (!secret) throw new Error("multiplayer_off");
  const [body, sig] = ticket.split(".");
  let ok = false;
  try {
    ok = await crypto.subtle.verify("HMAC", await hmacKey(secret), unb64url(sig), enc.encode(body));
  } catch {
    ok = false;
  }
  if (!ok) throw new Error("bad_ticket");
  let p;
  try {
    p = JSON.parse(new TextDecoder().decode(unb64url(body)));
  } catch {
    throw new Error("bad_ticket");
  }
  if (!p || p.v !== 1 || typeof p.pid !== "string" || typeof p.name !== "string" || typeof p.n !== "string" || !Number.isFinite(p.exp)) throw new Error("bad_ticket");
  if (p.exp < now) throw new Error("ticket_expired");
  if (room && p.room !== "*" && p.room !== room) throw new Error("wrong_room");
  return p;
}

// ---------- Messages ----------
// Every message is a JSON object {"v": protocol version, "t": type, ...}.
// Client to server:
//   auth    {ticket, min?, max?}    first; nothing else is accepted before it
//   ping    {seq, ts}               the heartbeat; answered with pong
//   status  {}                      the room's state; answered with room
//   leave   {}                      leave the room (the socket is closed)
//   mv      {p:[x,y,z], y, s, f, q} MP2: your own movement (see validateMove)
// Server to client:
//   welcome {v, room, you, members, max, hb, timeout, grace}   authenticated and in the room
//   pong    {seq, ts, st}           st: the server's clock
//   room    {room, members, max, created, uptime}
//   presence {event: join|away|back|leave|replaced, who, members}
//   ack     {ref}                   an accepted message that asked for one (its "id")
//   error   {code, ref?, msg?}
//   bye     {code, reason}          sent before the server closes the socket
//   pm      {n, p, y, s, f, q, st}  MP2: another player's movement (n: their seat
//                                   number in this room; the server sets it, never
//                                   the sender); welcome.states has everyone's last

export const CLIENT_TYPES = {
  auth: { ticket: "string", min: "int?", max: "int?" },
  ping: { seq: "int", ts: "num?" },
  status: {},
  leave: {},
  mv: { p: "vec3", y: "num", s: "int", f: "int", q: "int" },
};

// Validates a raw incoming message (a string). Returns {msg} or {error}.
export function parseMessage(raw) {
  if (typeof raw !== "string") return { error: "binary_not_supported" };
  if (enc.encode(raw).length > MAX_MESSAGE) return { error: "too_large" };
  let msg;
  try {
    msg = JSON.parse(raw);
  } catch {
    return { error: "malformed" };
  }
  if (!msg || typeof msg !== "object" || Array.isArray(msg)) return { error: "malformed" };
  if (!Number.isInteger(msg.v)) return { error: "missing_version" };
  if (msg.v < PROTOCOL_MIN || msg.v > PROTOCOL_MAX) return { error: "unsupported_version" };
  const spec = CLIENT_TYPES[msg.t];
  if (!spec) return { error: "unknown_type" };
  if (msg.id !== undefined && !(Number.isInteger(msg.id) && msg.id >= 0 && msg.id < 2 ** 31)) return { error: "bad_field" };
  const allowed = new Set(["v", "t", "id", ...Object.keys(spec)]);
  for (const k of Object.keys(msg)) if (!allowed.has(k)) return { error: "unknown_field" };
  for (const [k, kind] of Object.entries(spec)) {
    const optional = kind.endsWith("?");
    const base = kind.replace("?", "");
    const val = msg[k];
    if (val === undefined) {
      if (!optional) return { error: "bad_field" };
      continue;
    }
    const good = base === "string" ? typeof val === "string" && val.length <= 600
      : base === "int" ? Number.isInteger(val) && Math.abs(val) < 2 ** 53
      : base === "num" ? typeof val === "number" && Number.isFinite(val)
      : base === "vec3" ? Array.isArray(val) && val.length === 3 && val.every((x) => typeof x === "number" && Number.isFinite(x))
      : false;
    if (!good) return { error: "bad_field" };
  }
  return { msg };
}

// ---------- MP2: movement ----------
// The island is 1024 m a side (world.gd: SIZE tiles of 1 m); x and z are metres
// from its corner, y the height. A little margin for the sea at the edge.
export const WORLD_MIN = -64;
export const WORLD_MAX = 1088;
export const Y_MIN = -30;
export const Y_MAX = 300;
// The fastest anyone moves (player.gd): on horseback at a sprint, 95 px/s x 1.9
// x 1.5 = 16.9 m/s. Allowed: 25 m/s, plus 1.5 m for timing.
export const MAX_SPEED = 25;
export const MOVE_SLACK = 1.5;
export const MOVE_MIN_MS = 40;        // at most 25 updates a second are relayed
export const TELEPORT_MIN_MS = 2000;  // a jump (respawn, boarding, a load) at most every 2 s
// s: 0 idle, 1 walk, 2 run. f: bit flags (below); e (bits 8-10 of f): what is held.
export const MOVE_STATES = 3;
export const F = { sprint: 1, riding: 2, boat: 4, teleport: 8, dead: 16, torch: 32, armour: 64, indoors: 128 };
export const F_MAX = 1 << 11;         // 8 flag bits + 3 bits of held item

// Checks one movement message against the sender's last accepted one
// (prev: {x, y, z, at, q, tp} or null). Returns {ok: true, state} with the
// state to keep and relay, or {ok: false, why}.
export function validateMove(prev, msg, now) {
  const [x, y, z] = msg.p;
  if (x < WORLD_MIN || x > WORLD_MAX || z < WORLD_MIN || z > WORLD_MAX || y < Y_MIN || y > Y_MAX) return { ok: false, why: "out_of_bounds" };
  if (Math.abs(msg.y) > 7) return { ok: false, why: "bad_rotation" };
  if (msg.s < 0 || msg.s >= MOVE_STATES) return { ok: false, why: "bad_state" };
  if (msg.f < 0 || msg.f >= F_MAX) return { ok: false, why: "bad_flags" };
  if (msg.q < 0 || msg.q >= 2 ** 31) return { ok: false, why: "bad_seq" };
  const teleport = (msg.f & F.teleport) !== 0;
  if (prev) {
    if (msg.q <= prev.q) return { ok: false, why: "stale" };
    if (now - prev.at < MOVE_MIN_MS) return { ok: false, why: "too_often" };
    if (teleport) {
      if (prev.tp && now - prev.tp < TELEPORT_MIN_MS) return { ok: false, why: "teleport_too_often" };
    } else {
      const dist = Math.hypot(x - prev.x, z - prev.z);
      const dt = Math.max(now - prev.at, 50) / 1000;
      if (dist > MAX_SPEED * dt + MOVE_SLACK) return { ok: false, why: "too_fast" };
    }
  }
  const r = (v) => Math.round(v * 100) / 100;   // centimetres are plenty
  const yaw = Math.atan2(Math.sin(msg.y), Math.cos(msg.y));
  return {
    ok: true,
    state: { x: r(x), y: r(y), z: r(z), r: Math.round(yaw * 1000) / 1000, s: msg.s, f: msg.f, q: msg.q, at: now,
      tp: teleport ? now : (prev?.tp ?? 0) },
  };
}

// A token bucket: RATE_PER_S a second, up to RATE_BURST at once. Returns true
// if a message may be taken now (and takes it).
export function takeToken(bucket, now) {
  const t = bucket.t ?? now;
  bucket.tokens = Math.min(RATE_BURST, (bucket.tokens ?? RATE_BURST) + ((now - t) / 1000) * RATE_PER_S);
  bucket.t = now;
  if (bucket.tokens < 1) return false;
  bucket.tokens -= 1;
  return true;
}

// The protocol version both sides speak: the highest both support, or 0.
export function negotiate(clientMin = PROTOCOL_MIN, clientMax = PROTOCOL_MAX) {
  const v = Math.min(clientMax, PROTOCOL_MAX);
  return v >= Math.max(clientMin, PROTOCOL_MIN) ? v : 0;
}
