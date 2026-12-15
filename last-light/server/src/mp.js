import { MASK_B64, MASK_SIZE, MASK_CELL_M } from "./island_mask.js";

// MP1 (MULTIPLAYER_MP1_NETWORKING_FOUNDATION.md): the multiplayer protocol's
// shared rules: room codes, join tickets, message validation and limits.
// Used by the Worker (src/index.js, src/app.js) and the room Durable Object
// (src/room.js); pure functions, no I/O, so the node tests run them directly.

export const PROTOCOL_MIN = 1;
export const PROTOCOL_MAX = 1;
export const MAX_PLAYERS = 8;
export const MAX_MESSAGE = 2048;          // bytes (UTF-8) of one message
export const MAX_WORLD_MESSAGE = 16384;   // MP2: one chunk of the host's world ("wd")
export const MAX_WORLD_CHUNKS = 48;       // ... and at most this many chunks (about 700 KB)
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
  kicked: 4411,       // MP3: the host removed you (final; not for this lobby again)
  in_game: 4412,      // MP3: the session has started and doesn't take newcomers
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

// ---------- MP3: lobbies and invitations ----------
// An invitation is the room's code and a secret only the room knows:
// "ABC234-K7QX9MPT2W". The secret is made here (never by a client), 10 letters
// and digits from the same alphabet (31^10, about 8 x 10^14 of them), lasts
// INVITE_TTL_MS, and the host can renew or revoke it at any time.
export const INVITE_LEN = 10;
export const INVITE_TTL_MS = 24 * 3600 * 1000;
export const INVITE = /^([ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6})-([ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10})$/;
export const INVITE_SECRET = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10}$/;
// Wrong invitations: a player gets FAIL_PID_MAX tries, and a lobby FAIL_ROOM_MAX
// from everyone, in FAIL_WINDOW_MS; after that, joins without a seat are refused
// until the window has passed (the host can renew the invitation meanwhile).
export const FAIL_WINDOW_MS = 10 * 60 * 1000;
export const FAIL_PID_MAX = 5;
export const FAIL_ROOM_MAX = 30;
export const LOBBY_NAME_MAX = 32;
export const DIRECTORY = "~directory";     // the GameRoom instance that lists public lobbies
export const ROOMS_PER_WINDOW = 12;          // MP9: rooms one account may make ...
export const ROOM_WINDOW_MS = 10 * 60_000;   // ... in this long (kept by the directory instance)
export const DIRECTORY_PAGE = 20;          // lobbies per page
export const DIRECTORY_STALE_MS = 6 * 60 * 1000;   // a listing not refreshed for this long is dropped

export function newInviteSecret(random = crypto.getRandomValues.bind(crypto)) {
  // (rejection sampling: no letter more likely than another)
  let s = "";
  while (s.length < INVITE_LEN) {
    for (const b of random(new Uint8Array(16))) {
      if (b < 248 && s.length < INVITE_LEN) s += CODE_ALPHABET[b % CODE_ALPHABET.length];
    }
  }
  return s;
}

export function parseInvite(text) {
  const m = INVITE.exec(String(text ?? "").trim().toUpperCase());
  return m ? { room: m[1], secret: m[2] } : null;
}

// A lobby's name: printable, trimmed, at most LOBBY_NAME_MAX characters.
export function cleanLobbyName(name, fallback) {
  const s = String(name ?? "").replace(/[\u0000-\u001f\u007f<>]/g, "").replace(/\s+/g, " ").trim().slice(0, LOBBY_NAME_MAX);
  return s || fallback;
}

// The settings a host may change: name, public (pv 1) or private (0), the fewest
// players to start (min 1-8), whether people may join once it has started (jig 0/1).
export function validateSettings(msg) {
  if (msg.name !== undefined && (typeof msg.name !== "string" || msg.name.length > 64)) return "bad_settings";
  if (msg.pv !== undefined && ![0, 1].includes(msg.pv)) return "bad_settings";
  if (msg.min !== undefined && (msg.min < 1 || msg.min > MAX_PLAYERS)) return "bad_settings";
  if (msg.jig !== undefined && ![0, 1].includes(msg.jig)) return "bad_settings";
  if (msg.bm !== undefined && ![0, 1].includes(msg.bm)) return "bad_settings";
  return "";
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

export async function signTicket(secret, { pid, name, room = "*", now = Date.now(), ttl = TICKET_TTL_MS, nonce, kit, pack }) {
  if (!secret || secret.length < 16) throw new Error("ticket secret missing or too short");
  const payload = { v: 1, pid, name, room, exp: now + ttl, n: nonce ?? b64url(crypto.getRandomValues(new Uint8Array(12))) };
  const k = cleanKit(kit);
  if (k) payload.k = k;   // MP4: the tools and gathering skills in the player's cloud save
  const b = cleanPackSeed(pack);
  if (b) payload.b = b;   // MP6: their pack (and Mender) as that save has it, and when it was saved
  const body = b64url(enc.encode(JSON.stringify(payload)));
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", await hmacKey(secret), enc.encode(body)));
  return `${body}.${b64url(sig)}`;
}

// Returns the ticket's payload, or throws an Error whose message is the reason.
export async function verifyTicket(secret, ticket, { room, now = Date.now() } = {}) {
  if (typeof ticket !== "string" || ticket.length > MAX_TICKET || !/^[\w-]+\.[\w-]+$/.test(ticket)) throw new Error("bad_ticket");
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
  p.k = cleanKit(p.k);
  p.b = cleanPackSeed(p.b);
  return p;
}

// MP6: a ticket's longest (it carries the player's saved pack too).
export const MAX_TICKET = 1800;
const MAX_PACK_ITEMS = 32;

// MP6: what the room starts a player's ledger from (building.js): the pack in
// their cloud save (item -> count), their Mender rank, and when that save was
// made (s, ms), so a ticket from an older save doesn't undo what the room has
// charged since.
export function cleanPackSeed(b) {
  if (!b || typeof b !== "object" || Array.isArray(b)) return null;
  const i = {};
  let n = 0;
  for (const [k, v] of Object.entries(b.i && typeof b.i === "object" && !Array.isArray(b.i) ? b.i : {})) {
    if (n >= MAX_PACK_ITEMS || !/^[a-z_]{1,24}$/.test(k) || !Number.isInteger(v) || v <= 0 || v > 1e6) continue;
    i[k] = v;
    n++;
  }
  const m = Number.isInteger(b.m) && b.m >= 0 && b.m <= 2 ? b.m : 0;
  const s = Number.isFinite(b.s) && b.s >= 0 ? Math.floor(b.s) : 0;
  // MP7: when the Worker stored that save (its own clock), and the trades the
  // save says it has applied (their ids), so the room can square its count with it.
  const u = Number.isFinite(b.u) && b.u >= 0 ? Math.floor(b.u) : 0;
  const a = Array.isArray(b.a) ? b.a.filter((x) => typeof x === "string" && TRADE_ID.test(x)).slice(-16) : [];
  return { i, m, s, u, a };
}

export const TRADE_ID = /^[A-Z0-9]{6}\.\d{1,9}$/;   // MP7: a room's code and its trade number

export function packFromSave(save, savedAt = 0, updatedAt = 0) {
  const inv = save?.player?.inventory && typeof save.player.inventory === "object" ? save.player.inventory : {};
  // The biggest stacks first, if there are more kinds than a ticket carries.
  const top = Object.entries(inv).filter(([, v]) => Number.isInteger(v) && v > 0).sort((a, b) => b[1] - a[1]).slice(0, MAX_PACK_ITEMS);
  const ranks = save?.progression?.ranks && typeof save.progression.ranks === "object" ? save.progression.ranks : {};
  return cleanPackSeed({ i: Object.fromEntries(top), m: ranks.mender, s: Math.round(Number(savedAt) * 1000) || 0,
    u: Number(updatedAt) || 0, a: Array.isArray(save?.mp_trades) ? save.mp_trades : [] });
}

// ---------- MP4: a player's gathering kit ----------
// What the room needs to work out a strike's full yield, as the game does: the
// tools owned (axe a, pickaxe p: 0/1) and the gathering skills' ranks
// (woodcutter w 0-3, quarryman q 0-3, forager f 0-2). Read from the player's
// cloud save by the Worker when it issues a ticket, and signed into it.
export function cleanKit(k) {
  if (!k || typeof k !== "object") return null;
  const r = (v, max) => (Number.isInteger(v) && v >= 0 && v <= max ? v : 0);
  const tier = (v, max) => (Number.isInteger(v) && v >= 0 && v <= max ? v : -1);
  // MP5: the spear's and sword's tiers (-1: none) and Quick Hands, for combat.
  return { a: r(k.a, 1), p: r(k.p, 1), w: r(k.w, 3), q: r(k.q, 3), f: r(k.f, 2), sp: tier(k.sp, 15), sw: tier(k.sw, 15), qh: r(k.qh, 3) };
}

export function kitFromSave(save) {
  const tools = Array.isArray(save?.player?.tools) ? save.player.tools : [];
  const ranks = save?.progression?.ranks && typeof save.progression.ranks === "object" ? save.progression.ranks : {};
  const gear = save?.player?.gear && typeof save.player.gear === "object" ? save.player.gear : {};
  const spear = tools.includes("spear") || tools.includes("iron_spear") ? gear.spear : -1;
  return cleanKit({ a: tools.includes("axe") ? 1 : 0, p: tools.includes("pickaxe") ? 1 : 0, w: ranks.woodcutter, q: ranks.quarryman, f: ranks.forager,
    sp: spear, sw: gear.sword, qh: ranks.quick_hands });
}

// ---------- Messages ----------
// Every message is a JSON object {"v": protocol version, "t": type, ...}.
// Client to server:
//   auth    {ticket, min?, max?}    first; nothing else is accepted before it
//   ping    {seq, ts}               the heartbeat; answered with pong
//   status  {}                      the room's state; answered with room
//   leave   {}                      leave the room (the socket is closed)
//   mv      {p:[x,y,z], y, s, f, q} MP2: your own movement (see validateMove)
//   lk      {a, g, h, c?}           MP2: how you look (validateLook); sent on joining and on change;
//                                   c (PE1 step 2): armour style, headgear, hair, beard, clothing,
//                                   accent, heraldry, hair colour, each an index (LOOK_CHOICES)
//   wd      {s, i, of, d}           MP2, host only: chunk i of `of` of the host's world, snapshot s
//   bq      {o, k, c, f, r}         MP2, guests: ask the host to build (o "b") or take down (o "d")
//   ba      {to, r, ok, w?}         MP2, host only: the answer to guest seat `to`'s request r
//   rd      {r}                     MP3: ready (1) or not (0)
//   go, kick {n}, host {n}, close, set {...}, inv {o}   MP3, the host only (checked by the room)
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
//   pl      {n, a, g, h}            MP2: another player's look; welcome.looks has everyone's
//   wd      {n, s, i, of, d}        MP2: the host's world (relayed; the latest kept for newcomers)
//   bq      {n, o, k, c, f, r}      MP2, to the host: a guest's request (n set by the server)
//   ba      {r, ok, w?}             MP2, to that guest: the host's answer
//   lobby   {room, phase, name, pv, min, jig, max, host, invite, invite_exp, members}
//                                   MP3: the lobby, to everyone in it, whenever it changes

export const CLIENT_TYPES = {
  auth: { ticket: "ticket", min: "int?", max: "int?", inv: "string?" },
  ping: { seq: "int", ts: "num?" },
  status: {},
  leave: {},
  mv: { p: "vec3", y: "num", s: "int", f: "int", q: "int" },
  lk: { a: "ints", g: "ints", h: "int", c: "ints?" },   // c: PE1 step 2's look (validateLook)
  wd: { s: "int", i: "int", of: "int", d: "text" },
  bq: { o: "string", k: "string", c: "ints", f: "int", r: "int" },
  ba: { to: "int", r: "int", ok: "int", w: "string?" },
  // MP3: the lobby. Anyone: rd (ready 1 / not 0). The host only: go (start),
  // kick {n}, host {n} (hand over), close, set {name?, pv?, min?, jig?}, inv {o: "new"|"revoke"}.
  rd: { r: "int" },
  go: {},
  kick: { n: "int" },
  host: { n: "int" },
  close: {},
  set: { name: "string?", pv: "int?", min: "int?", jig: "int?", bm: "int?" },   // bm (MP6): who may build: 0 everyone, 1 the host only
  inv: { o: "string" },
  // MP4: the shared world. Anyone playing: ga (a strike on the prop at cell c,
  // request r), lt (search place p, request r), dc (found place p). The host
  // only: pw (its world's starting changes, in chunks, when the room asks: wq),
  // pk (ground its game cleared since, for buildings and roads), dy (its day and season).
  ga: { c: "ints", r: "int", h: "int?" },   // h: in hand (0 nothing, 1 axe, 2 pickaxe)
  lt: { p: "string", r: "int" },
  dc: { p: "string" },
  pw: { s: "int", i: "int", of: "int", d: "text" },
  pk: { c: "cells" },
  dy: { d: "int", se: "int", c: "num?" },   // c: the host's clock (seconds into the day)
  kt: { ticket: "ticket" },                // a fresh ticket: the kit as the player's latest cloud save has it
  // A guest's chest: put in (o "put") or take out ("take") a of item k at chest c,
  // done by the host's game (cq), which answers (ca) with how many moved.
  cq: { o: "string", c: "ints", k: "string", a: "int", r: "int" },
  ca: { to: "int", r: "int", ok: "int", a: "int?", w: "string?" },
  // MP5: combat. The host only: es (enemies appear: [id, kind, x*10, z*10]),
  // ev (where they are: [id, x*10, z*10, facing*100, state]), ex (gone, not
  // killed: ids), bt (enemy e bites the player in seat n), ad (soldiers and
  // defences: d damage to enemy e, s source, r numbered, f where from).
  // Anyone playing: at (a strike: request r, weapon w, targets g), cs (your own
  // health 0-100, blocking, down).
  es: { e: "rows" },
  ev: { e: "rows" },
  ex: { e: "ids" },
  bt: { e: "int", n: "int", so: "int?" },   // so: one of that player's soldiers (its id)
  ad: { e: "int", d: "int", s: "int", r: "int", f: "ints?", o: "int?" },   // o: the striking soldier's id
  // MP5+: every player's soldiers, for everyone to see ([id, kind, x*10, z*10,
  // facing*100, state, health %]; f: the whole army, else only changes), and the
  // host's news for the party (k: camp cleared, purge started, a wave, purge over).
  so: { s: "rows", f: "int?" },
  nw: { k: "string", d: "string?", a: "int?", b: "int?" },
  at: { r: "int", w: "int", g: "ids" },
  cs: { h: "int", b: "int", d: "int" },
  // MP6: the shared settlement (building.js). Anyone playing: bb (a building
  // action, request r: o "b" build kind k at cell c facing f, "d" take down
  // building id, "u" upgrade it, "h" help with its work, "p" patch it up). The
  // host only: bv (its game's answer to the room's bc: may building id go up /
  // come down; it: what was inside), bw (its settlement, when the room asks: bwq;
  // in chunks, rows [x, z, kind index, facing, level, hp, to, left]), bdm (health
  // its buildings lost or got back in its game: [id, hp]).
  bb: { o: "string", r: "int", k: "string?", c: "ints?", f: "int?", id: "int?" },
  bv: { id: "int", ok: "int", w: "string?", it: "items?" },
  bw: { s: "int", i: "int", of: "int", d: "text" },
  bdm: { h: "rows" },
  // MP7: trades and gifts (trade.js). tr: o "ask" (seat n), "accept", "decline",
  // "cancel", "offer" (items it), "confirm" (the offers' version ov), each with the
  // trade's id (but ask) and a request number r. gv: give items it to seat n.
  // tv: your game's answer to the room's check (tc q): you hold your offer. tk:
  // your game has applied trade x to your pack.
  tr: { o: "string", r: "int", n: "int?", id: "int?", it: "items?", ov: "int?" },
  gv: { n: "int", it: "items", r: "int" },
  tv: { q: "int", ok: "int", w: "string?" },
  tk: { x: "string" },
  // MP8: your game has loaded world version wv: np changed cells, nb buildings (the room checks).
  wk: { wv: "int", np: "int", nb: "int" },
};

// Validates a raw incoming message (a string). Returns {msg} or {error}.
export function parseMessage(raw) {
  if (typeof raw !== "string") return { error: "binary_not_supported" };
  const size = enc.encode(raw).length;
  if (size > MAX_WORLD_MESSAGE) return { error: "too_large" };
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
  if (msg.t !== "wd" && msg.t !== "pw" && msg.t !== "bw" && size > MAX_MESSAGE) return { error: "too_large" };   // (only world chunks may be larger)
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
      : base === "ticket" ? typeof val === "string" && val.length <= MAX_TICKET
      : base === "items" ? val && typeof val === "object" && !Array.isArray(val) && Object.keys(val).length <= 40
        && Object.entries(val).every(([k, x]) => /^[a-z_]{1,24}$/.test(k) && Number.isInteger(x) && x >= 0 && x <= 1e6)
      : base === "int" ? Number.isInteger(val) && Math.abs(val) < 2 ** 53
      : base === "num" ? typeof val === "number" && Number.isFinite(val)
      : base === "ints" ? Array.isArray(val) && val.length <= 8 && val.every((x) => Number.isInteger(x) && Math.abs(x) <= 1e6)
      : base === "text" ? typeof val === "string" && val.length <= MAX_WORLD_MESSAGE
      : base === "rows" ? Array.isArray(val) && val.length <= 64 && val.every((row) => Array.isArray(row) && row.length >= 1 && row.length <= 8 && row.every((x) => Number.isInteger(x) && Math.abs(x) < 2 ** 31))
      : base === "ids" ? Array.isArray(val) && val.length <= 64 && val.every((x) => Number.isInteger(x) && x >= 0 && x < 2 ** 31)
      : base === "cells" ? Array.isArray(val) && val.length <= 200 && val.every((c) => Array.isArray(c) && c.length === 2 && c.every((x) => Number.isInteger(x) && x >= 0 && x < 1e5))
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
export const F = { sprint: 1, riding: 2, boat: 4, teleport: 8, dead: 16, torch: 32, armour: 64, indoors: 128, galley: 2048 };
export const F_MAX = 1 << 12;         // 8 flag bits + 3 bits of held item + the galley bit

// The island's outline (island_mask.js, from the game's own world generation):
// 4 m squares, 0 open sea, 1 shallows, 2 land.
let mask = null;
function maskBytes() {
  if (!mask) mask = Uint8Array.from(atob(MASK_B64), (ch) => ch.charCodeAt(0));
  return mask;
}
export function islandAt(x, z) {
  const cx = Math.floor(x / MASK_CELL_M);
  const cz = Math.floor(z / MASK_CELL_M);
  if (cx < 0 || cz < 0 || cx >= MASK_SIZE || cz >= MASK_SIZE) return 0;
  const i = cz * MASK_SIZE + cx;
  return (maskBytes()[i >> 2] >> ((i & 3) * 2)) & 3;
}
// Out on the open sea: that square and the eight round it are all deep water
// (so the shore, a ford or frozen shallows are never refused).
export function inOpenSea(x, z) {
  for (let dz = -1; dz <= 1; dz++) {
    for (let dx = -1; dx <= 1; dx++) {
      if (islandAt(x + dx * MASK_CELL_M, z + dz * MASK_CELL_M) !== 0) return false;
    }
  }
  return true;
}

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
  // On foot (or horseback) out on the open sea: only in a boat.
  if ((msg.f & F.boat) === 0 && inOpenSea(x, z)) return { ok: false, why: "in_the_sea" };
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

// MP2: how a player looks. a: [hood 0/1, skin 0-7, outfit 0-7, backpack 0/1];
// g: [spear, sword, armour, shield] tiers, -1 (none) to 9; h: the horse's coat 0-15.
// PE1 step 2: how many choices each part of c has (game/scripts/character_appearance.gd:
// ARMOURS, HEADGEAR, HAIR, beard, CLOTHING, ACCENTS, HERALDRY, HAIR_COLOURS). Only
// these small indices travel: never a colour, a name or a file.
export const LOOK_CHOICES = [6, 4, 3, 2, 8, 6, 8, 5];

export function validateLook(msg) {
  const a = msg.a;
  const g = msg.g;
  if (a.length !== 4 || g.length !== 4) return "bad_look";
  if (![0, 1].includes(a[0]) || a[1] < 0 || a[1] > 7 || a[2] < 0 || a[2] > 7 || ![0, 1].includes(a[3])) return "bad_look";
  if (g.some((x) => x < -1 || x > 9)) return "bad_look";
  if (msg.h < 0 || msg.h > 15) return "bad_look";
  if (msg.c !== undefined) {
    if (msg.c.length !== LOOK_CHOICES.length) return "bad_look";
    if (msg.c.some((x, i) => x < 0 || x >= LOOK_CHOICES[i])) return "bad_look";
  }
  return "";
}

// MP2: a guest's request to the host to build (o "b": kind k on tile c, facing f)
// or take down (o "d": whatever stands on tile c). The host's game decides.
export function validateChest(msg) {
  if (!["put", "take", "purge"].includes(msg.o) || !/^[a-z_]{1,24}$/.test(msg.k)) return "bad_request";   // (MP5+: purge: start the host's)
  if (msg.c.length !== 2 || msg.c.some((v) => v < 0 || v > 1023)) return "bad_request";
  if (msg.a < 1 || msg.a > 100000 || msg.r < 0 || msg.r >= 2 ** 31) return "bad_request";
  return "";
}

// MP6: a building action's shape (the room checks the rest against its settlement).
export function validateBuildAction(msg) {
  if (!["b", "d", "u", "h", "p"].includes(msg.o) || msg.r < 0 || msg.r >= 2 ** 31) return "bad_request";
  if (msg.o === "b") {
    if (typeof msg.k !== "string" || !/^[a-z_]{1,24}$/.test(msg.k)) return "bad_request";
    if (!Array.isArray(msg.c) || msg.c.length !== 2 || msg.c.some((v) => v < 0 || v > 1023)) return "bad_request";
    if (msg.f !== undefined && (msg.f < 0 || msg.f > 3)) return "bad_request";
  } else if (!Number.isInteger(msg.id) || msg.id < 1 || msg.id >= 2 ** 31) return "bad_request";
  return "";
}

export function validateBuild(msg) {
  if (!["b", "d"].includes(msg.o)) return "bad_request";
  if (!/^[a-z_]{1,24}$/.test(msg.k) && msg.o === "b") return "bad_request";
  if (msg.c.length !== 2 || msg.c.some((v) => v < 0 || v > 1023)) return "bad_request";
  if (msg.f < 0 || msg.f > 3 || msg.r < 0 || msg.r >= 2 ** 31) return "bad_request";
  return "";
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
