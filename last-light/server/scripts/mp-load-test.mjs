// MP1 (MULTIPLAYER_MP1_NETWORKING_FOUNDATION.md): the room server tested over
// real WebSockets, and measured.
//
// Local (the default): against `wrangler dev --local` (workerd, the runtime
// Cloudflare runs, with Durable Objects), started with a test ticket secret.
// Tickets are signed here with that secret, as the Worker's /api/mp/ticket
// would sign them after checking an account.
//   node scripts/mp-load-test.mjs --url http://127.0.0.1:8787 --secret <the dev secret> [--short] [--out results.json]
//   node scripts/mp-load-test.mjs --url https://<worker host> --deployed [--secret <MP_TICKET_SECRET>] [--out results.json]
//   (deployed: players are registered through /api/players and tickets come from
//   /api/mp/ticket; --secret only adds the expired-ticket check)
// --short: the server was started with short timings (MP_TIMEOUT_MS=4000,
// MP_AUTH_TIMEOUT_MS=3000, MP_GRACE_MS=4000, MP_EMPTY_ROOM_MS=4000), so the
// timeout, grace and cleanup scenarios run quickly.
//
// Deployed: --url https://<your worker> --deployed: each test player is made
// with POST /api/players and gets its tickets from POST /api/mp/ticket (the
// real account path). Nothing here can tell a local run from a deployed one
// but the URL: say which it was when you report the numbers.
import { signTicket } from "../src/mp.js";
import { readFileSync, existsSync } from "node:fs";
import { execSync } from "node:child_process";
import { writeFileSync } from "node:fs";

const arg = (k, d) => {
  const i = process.argv.indexOf("--" + k);
  return i < 0 ? d : (process.argv[i + 1] && !process.argv[i + 1].startsWith("--") ? process.argv[i + 1] : true);
};
const BASE = String(arg("url", "http://127.0.0.1:8787")).replace(/\/$/, "");
const WS_BASE = BASE.replace(/^http/, "ws");
const SECRET = arg("secret", "");
const DEPLOYED = !!arg("deployed", false);
const SHORT = !!arg("short", false);
const OUT = arg("out", "");
const ONLY = arg("only", "");
const WORLDS = !!arg("worlds", false);   // MP8: the world scenarios (a server with a database: see below)
const DB = String(arg("db", "")).replace(/\/$/, "");   // MP8: scripts/dev-db.mjs (failures on purpose, looking at rows)

const results = { base: BASE, deployed: DEPLOYED, short_timings: SHORT, started: new Date().toISOString(), scenarios: [], measurements: {} };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let pass = 0;
let fail = 0;

function check(name, ok, detail = "") {
  if (ok) pass++;
  else fail++;
  results.scenarios.push({ name, ok, detail });
  console.log(`MP_TEST ${name} ${ok ? "PASS" : "FAIL"} ${detail}`);
}

// ---------- Players and tickets ----------

let playerSeq = 0;
async function newPlayer(name) {
  if (DEPLOYED) {
    const r = await fetch(`${BASE}/api/players`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ name }) });
    const p = await r.json();
    return { pid: p.id, name, token: p.token };
  }
  return { pid: `test-${process.pid}-${++playerSeq}`, name };
}

async function ticketFor(p, room = "*", opts = {}) {
  // Deliberately bad tickets are made here, not by the server: a wrong secret
  // needs nothing; an expired one needs the real secret (--secret), else null.
  if (DEPLOYED && (opts.secret || opts.now)) {
    const secret = opts.secret ?? SECRET;
    if (!secret) return null;
    return signTicket(secret, { pid: p.pid, name: p.name, room, ...opts });
  }
  if (DEPLOYED) {
    const r = await fetch(`${BASE}/api/mp/ticket`, { method: "POST", headers: { "Content-Type": "application/json", Authorization: `Bearer ${p.token}` }, body: JSON.stringify({ room }) });
    return (await r.json()).ticket;
  }
  return signTicket(opts.secret ?? SECRET, { pid: p.pid, name: p.name, room, ...opts });
}

// MP3: rooms are lobbies. The MP1/MP2 scenarios make "quick" ones (started at
// once, private): the client below sends the invitation automatically.
const invites = {};   // room -> invitation secret
async function createRoom(p, opts = { quick: true }) {
  const r = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ticket: await ticketFor(p), ...opts }) });
  const d = await r.json();
  if (r.status !== 201) throw new Error("create failed " + r.status + " " + JSON.stringify(d));
  if (d.invite) invites[d.room] = d.invite.split("-")[1];
  return d.room;
}

// ---------- A client ----------

class Client {
  constructor(name) {
    this.name = name;
    this.msgs = [];
    this.sent = 0;
    this.recv = 0;
    this.bytesOut = 0;
    this.bytesIn = 0;
    this.closed = null;
    this.waiters = [];
  }

  open(room) {
    return new Promise((resolve, reject) => {
      this.t0 = performance.now();
      this.ws = new WebSocket(`${WS_BASE}/api/mp/rooms/${room}/ws`);
      this.ws.onopen = () => {
        this.opened = performance.now();
        resolve(this);
      };
      this.ws.onerror = (e) => {
        if (!this.opened) reject(new Error("ws error"));
      };
      this.ws.onmessage = (ev) => {
        this.recv++;
        this.bytesIn += Buffer.byteLength(String(ev.data));
        let m;
        try {
          m = JSON.parse(ev.data);
        } catch {
          m = { t: "?", raw: ev.data };
        }
        m._at = performance.now();
        this.msgs.push(m);
        if (this.auto) this.auto(m);   // (MP6: a host that answers the room by itself)
        this.waiters = this.waiters.filter((w) => !w(m));
      };
      this.ws.onclose = (ev) => {
        this.closed = { code: ev.code, reason: ev.reason };
        this.waiters = this.waiters.filter((w) => !w({ t: "_closed", code: ev.code }));
      };
    });
  }

  send(obj) {
    const s = typeof obj === "string" ? obj : JSON.stringify(obj);
    this.sent++;
    this.bytesOut += Buffer.byteLength(s);
    this.ws.send(s);
  }

  wait(pred, ms = 5000) {
    const found = this.msgs.find(pred);
    if (found) return Promise.resolve(found);
    return new Promise((resolve) => {
      const timer = setTimeout(() => resolve(null), ms);
      this.waiters.push((m) => {
        if (m.t === "_closed" && !pred(m)) return false;
        if (pred(m) || m.t === "_closed") {
          clearTimeout(timer);
          resolve(pred(m) ? m : null);
          return true;
        }
        return false;
      });
    });
  }

  // The server's close: the close frame, or its "bye" message (sent first). A
  // client that never sent anything doesn't always get the frame itself
  // locally (workerd + Node's WebSocket): it takes "bye" as the close, as the
  // game's client does.
  async closedOrBye(ms = 6000) {
    const bye = await this.wait((m) => m.t === "bye" || m.t === "_closed", ms);
    if (this.closed) return this.closed;
    if (bye?.t === "bye") {
      this.close();
      return { code: bye.code, reason: bye.reason, via: "bye" };
    }
    return null;
  }

  waitClose(ms = 6000) {
    if (this.closed) return Promise.resolve(this.closed);
    return new Promise((resolve) => {
      const timer = setTimeout(() => resolve(null), ms);
      const check = () => {
        if (this.closed) {
          clearTimeout(timer);
          resolve(this.closed);
        } else setTimeout(check, 20);
      };
      check();
    });
  }

  async join(room, player, ticketOpts) {
    await this.open(room);
    this.send({ v: 1, t: "auth", ticket: await ticketFor(player, room, ticketOpts), ...(invites[room] ? { inv: invites[room] } : {}) });
    const w = await this.wait((m) => m.t === "welcome" || m.t === "error");
    this.connectMs = performance.now() - this.t0;
    return w;
  }

  close() {
    if (this.pinger) clearInterval(this.pinger);
    try {
      this.ws.close(1000);
    } catch {}
  }
}

async function joinMany(room, n, prefix) {
  const out = [];
  for (let i = 0; i < n; i++) {
    const c = new Client(`${prefix}${i}`);
    const p = await newPlayer(`${prefix}${i}`);
    c.player = p;
    const w = await c.join(room, p);
    out.push({ c, w });
  }
  return out;
}

const stats = (xs) => {
  const s = [...xs].sort((a, b) => a - b);
  const q = (f) => s[Math.min(s.length - 1, Math.floor(f * (s.length - 1)))];
  return { n: s.length, min: +s[0]?.toFixed(2), p50: +q(0.5)?.toFixed(2), p95: +q(0.95)?.toFixed(2), max: +s[s.length - 1]?.toFixed(2), mean: +(s.reduce((a, b) => a + b, 0) / (s.length || 1)).toFixed(2) };
};

// ---------- The server process (local only) ----------

function workerdStats() {
  if (DEPLOYED) return null;
  try {
    const pids = execSync("pgrep -f 'workerd serve'").toString().trim().split(/\s+/).filter(Boolean);
    let rss = 0;
    let cpu = 0;
    for (const pid of pids) {
      if (!existsSync(`/proc/${pid}/status`)) continue;
      const st = readFileSync(`/proc/${pid}/status`, "utf8");
      rss += Number(/VmRSS:\s+(\d+)/.exec(st)?.[1] ?? 0);
      const f = readFileSync(`/proc/${pid}/stat`, "utf8").split(") ")[1].split(" ");
      cpu += Number(f[11]) + Number(f[12]);   // utime + stime, clock ticks
    }
    return { rss_mb: +(rss / 1024).toFixed(1), cpu_ticks: cpu, processes: pids.length };
  } catch {
    return null;
  }
}

// ---------- Scenarios ----------

async function scenarioConnections(n) {
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const before = workerdStats();
  const joined = await joinMany(room, n, `P${n}-`);
  const welcomes = joined.filter((j) => j.w?.t === "welcome");
  // Everyone sees everyone: the last welcome lists all n.
  const last = welcomes[welcomes.length - 1]?.w;
  await sleep(300);
  // Every earlier client heard a presence join for each later one.
  const heard = joined.map(({ c }, i) => c.msgs.filter((m) => m.t === "presence" && m.event === "join").length === n - 1 - i);
  // Round trips: 40 pings each, 50 ms apart, all clients at once.
  const rtts = [];
  await Promise.all(joined.map(async ({ c }) => {
    for (let s = 0; s < 40; s++) {
      const ts = performance.now();
      c.send({ v: 1, t: "ping", seq: s, ts });
      const pong = await c.wait((m) => m.t === "pong" && m.seq === s);
      if (pong) rtts.push(pong._at - ts);
      await sleep(50);
    }
  }));
  const during = workerdStats();
  const status = joined[0].c;
  status.send({ v: 1, t: "status", id: 9 });
  const room_msg = await status.wait((m) => m.t === "room" && m.ref === 9);
  const ok = welcomes.length === n && last.members.length === n && heard.every(Boolean) && rtts.length === n * 40 && room_msg?.members.length === n;
  check(`connections_${n}`, ok, `welcomed ${welcomes.length}/${n}, members ${last?.members.length}, presence heard ${heard.filter(Boolean).length}/${n}, pongs ${rtts.length}/${n * 40}`);
  results.measurements[`connections_${n}`] = {
    connect_ms: stats(joined.map(({ c }) => c.connectMs)),
    rtt_ms: stats(rtts),
    server: { before, during },
  };
  for (const { c } of joined) c.close();
  await sleep(300);
  return room;
}

async function scenarioBandwidth(n = 8, seconds = 30) {
  // Idle play: each client sends the heartbeat (every 5 s), as the game does.
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const joined = await joinMany(room, n, "BW-");
  await sleep(500);
  for (const { c } of joined) {
    c.bytesOut = 0;
    c.bytesIn = 0;
    c.sent = 0;
    c.recv = 0;
  }
  const s0 = workerdStats();
  const t0 = performance.now();
  let seq = 0;
  const timer = setInterval(() => {
    for (const { c } of joined) c.send({ v: 1, t: "ping", seq: seq, ts: performance.now() });
    seq++;
  }, 5000);
  await sleep(seconds * 1000);
  clearInterval(timer);
  const secs = (performance.now() - t0) / 1000;
  const s1 = workerdStats();
  const per = joined.map(({ c }) => ({ up: c.bytesOut / secs, down: c.bytesIn / secs }));
  results.measurements.bandwidth_idle_8 = {
    seconds: +secs.toFixed(1),
    per_player_bytes_per_s: { up: +(per.reduce((a, b) => a + b.up, 0) / n).toFixed(1), down: +(per.reduce((a, b) => a + b.down, 0) / n).toFixed(1) },
    server: { before: s0, after: s1, cpu_ticks_used: s1 && s0 ? s1.cpu_ticks - s0.cpu_ticks : null },
  };
  // Throughput: every client at 15 messages a second (under the 20/s limit) for 10 s.
  for (const { c } of joined) {
    c.sent = 0;
    c.recv = 0;
    c.bytesOut = 0;
    c.bytesIn = 0;
  }
  const t1 = performance.now();
  const s2 = workerdStats();
  await Promise.all(joined.map(async ({ c }) => {
    for (let i = 0; i < 150; i++) {
      c.send({ v: 1, t: "ping", seq: 100000 + i, ts: performance.now() });
      await sleep(1000 / 15);
    }
  }));
  await sleep(500);
  const s3 = workerdStats();
  const dt = (performance.now() - t1) / 1000;
  const sent = joined.reduce((a, { c }) => a + c.sent, 0);
  const got = joined.reduce((a, { c }) => a + c.msgs.filter((m) => m.t === "pong" && m.seq >= 100000).length, 0);
  const limited = joined.reduce((a, { c }) => a + c.msgs.filter((m) => m.code === "rate_limited").length, 0);
  results.measurements.throughput_8x15 = {
    seconds: +dt.toFixed(1), sent, answered: got, rate_limited: limited, messages_per_s_in: +(sent / dt).toFixed(1), messages_per_s_out: +(got / dt).toFixed(1),
    per_player_bytes_per_s: { up: +(joined.reduce((a, { c }) => a + c.bytesOut, 0) / n / dt).toFixed(1), down: +(joined.reduce((a, { c }) => a + c.bytesIn, 0) / n / dt).toFixed(1) },
    server: { before: s2, after: s3, cpu_ticks_used: s3 && s2 ? s3.cpu_ticks - s2.cpu_ticks : null },
  };
  check("throughput_8_players_15_per_s", got === sent && limited === 0, `${got}/${sent} answered, ${limited} limited`);
  for (const { c } of joined) c.close();
  await sleep(300);
}

async function scenarioSecurity() {
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const p = await newPlayer("Eve");
  const tries = {
    forged_signature: await ticketFor(p, room, { secret: "not-the-server-secret-xxxxxxxx" }),
    expired: await ticketFor(p, room, { now: Date.now() - 120_000 }),
    wrong_room: await ticketFor(p, "ZZZZZZ"),
    garbage: "abc.def",
  };
  for (const [name, ticket] of Object.entries(tries)) {
    if (ticket === null) {
      console.log(`MP_TEST auth_${name}_refused SKIP needs --secret against a deployed server`);
      continue;
    }
    const c = new Client(name);
    await c.open(room);
    c.send({ v: 1, t: "auth", ticket, inv: invites[room] });
    const e = await c.wait((m) => m.t === "error");
    const cl = await c.waitClose();
    check(`auth_${name}_refused`, e && ["bad_ticket", "ticket_expired", "wrong_room"].includes(e.code) && cl?.code === 4401, `${e?.code}, close ${cl?.code}`);
  }
  // A ticket used twice (a replay).
  const t = await ticketFor(p, room);
  const a = new Client("a");
  await a.open(room);
  a.send({ v: 1, t: "auth", ticket: t, inv: invites[room] });
  await a.wait((m) => m.t === "welcome");
  const b = new Client("b");
  await b.open(room);
  b.send({ v: 1, t: "auth", ticket: t, inv: invites[room] });
  const e = await b.wait((m) => m.t === "error");
  check("auth_ticket_replay_refused", e?.code === "ticket_used" && (await b.waitClose())?.code === 4401, e?.code);
  a.close();
  // Anything before auth.
  const c = new Client("noauth");
  await c.open(room);
  c.send({ v: 1, t: "status" });
  const e2 = await c.wait((m) => m.t === "error");
  check("message_before_auth_refused", e2?.code === "not_authenticated" && (await c.waitClose())?.code === 4401, e2?.code);
  // An unsupported protocol version.
  const d = new Client("v99");
  await d.open(room);
  d.send({ v: 99, t: "auth", ticket: await ticketFor(p, room) });
  const e3 = await d.wait((m) => m.t === "error");
  check("unsupported_version_refused", e3?.code === "unsupported_version" && (await d.waitClose())?.code === 4400, e3?.code);
  // Invalid and unknown rooms.
  // (A WebSocket to a bad code: the Worker answers 400 before any upgrade, so it never opens.)
  let opened = true;
  try {
    await new Client("badcode").open("bad-1");
  } catch {
    opened = false;
  }
  const plain = await fetch(`${BASE}/api/mp/rooms/bad-1/ws`);
  check("invalid_room_code_refused", !opened && plain.status === 400, `opened ${opened}, http ${plain.status}`);
  const nr = new Client("nr");
  await nr.open("QQQQQQ");
  const e4 = await nr.wait((m) => m.t === "error");
  const nc = await nr.closedOrBye();
  check("unknown_room_refused", e4?.code === "no_such_room" && nc?.code === 4404, `${e4?.code}, close ${nc?.code} ${nc?.reason}`);
  // Creating a room needs a valid ticket.
  const cr = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ticket: "x.y" }) });
  check("create_room_needs_a_ticket", cr.status === 401, `${cr.status}`);
}

async function scenarioFullAndDuplicate() {
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const joined = await joinMany(room, 8, "F-");
  const ninth = new Client("ninth");
  const w = await ninth.join(room, await newPlayer("Ninth"));
  check("ninth_player_refused_room_full", w?.code === "room_full" && (await ninth.waitClose())?.code === 4403, `${w?.code}, close ${ninth.closed?.code}`);
  // The same player again (a second tab, a refresh): the old connection is replaced; the room still has 8.
  const again = new Client("again");
  const w2 = await again.join(room, joined[3].c.player);
  const oldClosed = await joined[3].c.waitClose();
  const othersSaw = await joined[0].c.wait((m) => m.t === "presence" && m.event === "back" && m.who.id === joined[3].c.player.pid);
  check("duplicate_join_replaces_old_session", w2?.t === "welcome" && w2.members.length === 8 && oldClosed?.code === 4409 && !!othersSaw, `welcome ${w2?.t}, members ${w2?.members?.length}, old closed ${oldClosed?.code}`);
  for (const { c } of joined) c.close();
  again.close();
  await sleep(300);
}

// Twelve players asking for the room's seats at the same instant: exactly 8 get
// one (the room seats players one at a time), the rest are refused room_full.
async function scenarioRace() {
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const players = [];
  for (let i = 0; i < 12; i++) players.push(await newPlayer(`R${i}`));
  const tickets = await Promise.all(players.map((p) => ticketFor(p, room)));
  const clients = players.map((p, i) => Object.assign(new Client(`r${i}`), { player: p }));
  await Promise.all(clients.map((c) => c.open(room)));
  clients.forEach((c, i) => c.send({ v: 1, t: "auth", ticket: tickets[i], inv: invites[room] }));   // all at once
  const answers = await Promise.all(clients.map((c) => c.wait((m) => m.t === "welcome" || m.t === "error", 10000)));
  const seated = answers.filter((m) => m?.t === "welcome").length;
  const full = answers.filter((m) => m?.code === "room_full").length;
  await sleep(500);
  const st = clients.find((c, i) => answers[i]?.t === "welcome");
  st?.send({ v: 1, t: "status" });
  const room_msg = await st?.wait((m) => m.t === "room");
  check("simultaneous_joins_never_exceed_8", seated === 8 && full === 4 && room_msg?.members?.length === 8,
    `seated ${seated}, refused room_full ${full}, room has ${room_msg?.members?.length}`);
  for (const c of clients) c.close();
  await sleep(300);
}

// Sockets that never authenticate can't pile up: a room accepts 24 open sockets.
async function scenarioSocketCap() {
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const socks = [];
  let refusedAt = -1;
  for (let i = 0; i < 30; i++) {
    const c = new Client(`s${i}`);
    try {
      await c.open(room);
      socks.push(c);
    } catch {
      refusedAt = i;
      break;
    }
  }
  check("open_socket_cap", refusedAt === 24, `socket ${refusedAt + 1} refused (${socks.length} open)`);
  for (const c of socks) c.close();
  await sleep(500);
}

async function scenarioReconnect() {
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const [a, b] = (await joinMany(room, 2, "R-")).map((j) => j.c);
  // A clean disconnect (the tab closed): others see "away", the seat is kept...
  a.close();
  const away = await b.wait((m) => m.t === "presence" && m.event === "away" && m.who.id === a.player.pid);
  // ... and they come back with a new ticket (a refresh): "back", same seat.
  const a2 = new Client("a2");
  const w = await a2.join(room, a.player);
  const back = await b.wait((m) => m.t === "presence" && m.event === "back" && m.who.id === a.player.pid);
  check("disconnect_and_reconnect_keep_the_seat", !!away && w?.t === "welcome" && w.members.length === 2 && !!back, `away ${!!away}, rejoined ${w?.t} with ${w?.members?.length}, back ${!!back}`);
  // A browser refresh: the old socket dropped without a close, a new one opens at once.
  const a3 = new Client("a3");
  const w3 = await a3.join(room, a.player);
  const replaced = await a2.waitClose();
  check("browser_refresh_takes_over_the_seat", w3?.t === "welcome" && w3.members.length === 2 && replaced?.code === 4409, `members ${w3?.members?.length}, old closed ${replaced?.code}`);
  // A network interruption: the socket killed abruptly (no close frame from the client).
  const tcp = a3.ws;
  const t0 = performance.now();
  try {
    tcp._socket?.destroy?.();
  } catch {}
  tcp.close(4000, "network");   // (Node's WebSocket can't drop TCP silently; an abnormal close stands in)
  const away2 = await b.wait((m) => m.t === "presence" && m.event === "away" && m._at > t0);
  const a4 = new Client("a4");
  const w4 = await a4.join(room, a.player);
  check("network_interruption_then_reconnect", !!away2 && w4?.t === "welcome", `away ${!!away2}, rejoined ${w4?.t}`);
  a4.close();
  b.close();
  await sleep(300);
}

async function scenarioMalformedAndRate() {
  const host = await newPlayer("Host");
  const room = await createRoom(host);
  const [c] = (await joinMany(room, 1, "M-")).map((j) => j.c);
  for (const raw of ["{nope", JSON.stringify({ v: 1, t: "fly" }), JSON.stringify({ v: 1, t: "ping", seq: "x" }), JSON.stringify({ v: 1, t: "ping", seq: 1, extra: 1 })]) {
    c.send(raw);
    await sleep(150);
  }
  const got = c.msgs.filter((m) => m.t === "error").map((m) => m.code);
  check("malformed_messages_refused", JSON.stringify(got) === JSON.stringify(["malformed", "unknown_type", "bad_field", "unknown_field"]), got.join(","));
  // Too large.
  c.send(JSON.stringify({ v: 1, t: "ping", seq: 1, pad: "x".repeat(4000) }));
  const big = await c.wait((m) => m.t === "error" && m.code === "too_large");
  check("oversized_message_refused", !!big, big?.code);
  // The fifth bad one closes the connection.
  const closed = await c.waitClose(3000);
  check("repeated_bad_messages_close_the_socket", closed?.code === 4400, `${closed?.code}`);
  // Excessive rate: 200 at once.
  const [d] = (await joinMany(room, 1, "Flood-")).map((j) => j.c);
  for (let i = 0; i < 200; i++) d.send({ v: 1, t: "ping", seq: i });
  const limited = await d.wait((m) => m.t === "error" && m.code === "rate_limited");
  const shut = await d.waitClose(4000);
  const answered = d.msgs.filter((m) => m.t === "pong").length;
  check("excessive_rate_limited_then_closed", !!limited && shut?.code === 4429 && answered <= 45, `pongs ${answered}, limited ${!!limited}, close ${shut?.code}`);
}

async function scenarioTimings() {
  // Needs the short timings (--short).
  const host = await newPlayer("Host");
  const room = await createRoom(host, { quick: true, public: true });
  // No auth at all: closed.
  const idle = new Client("idle");
  await idle.open(room);
  const ac = await idle.closedOrBye(9000);
  check("unauthenticated_socket_times_out", ac?.code === 4401, `${ac?.code}`);
  // Silent after joining: dropped (timeout), then the seat expires (leave).
  const [a, b] = (await joinMany(room, 2, "T-")).map((j) => j.c);
  const hb = setInterval(() => b.send({ v: 1, t: "ping", seq: 0 }), 1000);   // (b keeps its heartbeat)
  const tc = await a.waitClose(9000);
  const away = await b.wait((m) => m.t === "presence" && m.event === "away" && m.who.id === a.player.pid, 3000);
  const left = await b.wait((m) => m.t === "presence" && m.event === "leave" && m.who.id === a.player.pid, 9000);
  check("silent_player_times_out_then_seat_expires", tc?.code === 4408 && !!away && !!left && left.members.length === 1, `close ${tc?.code}, away ${!!away}, leave ${!!left}`);
  clearInterval(hb);
  // Leaving on purpose: at once.
  b.send({ v: 1, t: "leave" });
  const lc = await b.waitClose();
  check("leave_closes_cleanly", lc?.code === 1000, `${lc?.code}`);
  // Empty, then removed: joining afterwards finds no room.
  await sleep(10_000);
  const late = new Client("late");
  const w = await late.join(room, await newPlayer("Late"));
  check("empty_room_is_removed", w?.code === "no_such_room", w?.code ?? w?.t);
}

// ---------- MP2: movement ----------

// n players in a room, all walking circles at `hz` updates a second for
// `seconds`. Measures relay latency (sent -> received by each other player, one
// clock: the same process), messages and bytes per player and for the room.
async function scenarioMovement(n, hz = 12, seconds = 10) {
  const host = await newPlayer("MvHost");
  const room = await createRoom(host);
  const joined = await joinMany(room, n, `M${n}-`);
  const seats = joined.map(({ w }) => w.you.n);
  const sentAt = joined.map(() => new Map());
  const errs = {};
  const lat = [];
  let relayed = 0;
  const startBytes = joined.map(({ c }) => [c.bytesOut, c.bytesIn, c.sent, c.recv]);
  for (const [i, { c }] of joined.entries()) {
    c.onPm = (m) => {
      const from = seats.indexOf(m.n);
      const at = sentAt[from]?.get(m.q);
      if (at) lat.push(performance.now() - at);
      relayed++;
    };
  }
  for (const { c } of joined) {
    const orig = c.ws.onmessage;
    c.ws.onmessage = (ev) => {
      orig(ev);
      const m = c.msgs[c.msgs.length - 1];
      if (m?.t === "pm") c.onPm(m);
      else if (m?.t === "error") errs[`${m.code}:${m.msg}`] = (errs[`${m.code}:${m.msg}`] ?? 0) + 1;
      c.msgs.length = 0;   // (don't keep thousands)
    };
  }
  const before = workerdStats();
  const t0 = performance.now();
  let q = 0;
  const period = 1000 / hz;
  while (performance.now() - t0 < seconds * 1000) {
    q++;
    const tt = (performance.now() - t0) / 1000;
    for (const [i, { c }] of joined.entries()) {
      const a = tt * 0.8 + i;   // ~6 m/s round a 7.5 m circle
      sentAt[i].set(q, performance.now());
      c.send({ v: 1, t: "mv", p: [500 + i * 3 + Math.cos(a) * 7.5, 2.5, 500 + Math.sin(a) * 7.5], y: Math.atan2(Math.sin(a), Math.cos(a)), s: 2, f: 0, q });
    }
    await sleep(period);
  }
  await sleep(500);
  const after = workerdStats();
  const secs = (performance.now() - t0) / 1000;
  const expected = q * n * (n - 1);
  const per = joined.map(({ c }, i) => ({ up: (c.bytesOut - startBytes[i][0]) / secs, down: (c.bytesIn - startBytes[i][1]) / secs,
    out: (c.sent - startBytes[i][2]) / secs, in: (c.recv - startBytes[i][3]) / secs }));
  const avg = (k) => +(per.reduce((s, x) => s + x[k], 0) / per.length).toFixed(1);
  results.measurements[`movement_${n}`] = {
    players: n, hz, seconds: +secs.toFixed(1), sent: q * n, relayed, expected_relayed: expected,
    relay_latency_ms: stats(lat),
    per_player: { up_bytes_s: avg("up"), down_bytes_s: avg("down"), msgs_out_s: avg("out"), msgs_in_s: avg("in") },
    room: { bytes_s_in: +(avg("up") * n).toFixed(0), bytes_s_out: +(avg("down") * n).toFixed(0), msgs_s_in: +(avg("out") * n).toFixed(1), msgs_s_out: +(avg("in") * n).toFixed(1) },
    server: before && after ? { before, after, cpu_ticks_used: after.cpu_ticks - before.cpu_ticks } : null,
  };
  const s = stats(lat);
  check(`movement_${n}_players`, relayed === expected && relayed > 0,
    `errors ${JSON.stringify(errs)}; relayed ${relayed}/${expected}; latency p50 ${s.p50} ms, p95 ${s.p95} ms, max ${s.max} ms`);
  for (const { c } of joined) c.close();
  await sleep(300);
}

// Joining a room where others have moved: the welcome says where they are; a
// player who stopped sends nothing more, but a newcomer still sees them.
async function scenarioSnapshot() {
  const host = await newPlayer("SnapHost");
  const room = await createRoom(host);
  const [a, b] = await joinMany(room, 2, "Snap-");
  a.c.send({ v: 1, t: "mv", p: [300, 4, 310], y: 1.5, s: 0, f: 0, q: 1 });
  b.c.send({ v: 1, t: "mv", p: [302, 4, 312], y: -1, s: 1, f: 0, q: 1 });
  await sleep(300);
  const late = new Client("late");
  const w = await late.join(room, await newPlayer("Late"));
  const st = w?.states ?? [];
  const sa = st.find((x) => x.n === a.w.you.n);
  const sb = st.find((x) => x.n === b.w.you.n);
  const seatsUnique = new Set(w?.members?.map((m) => m.n)).size === 3;
  check("snapshot_for_newcomer", st.length === 2 && sa?.p?.[0] === 300 && sb?.s === 1 && seatsUnique,
    `states ${JSON.stringify(st.map((x) => [x.n, x.p, x.s]))}, seats ${w?.members?.map((m) => m.n)}`);
  // The newcomer's own first state reaches the others, with its seat.
  late.send({ v: 1, t: "mv", p: [305, 4, 305], y: 0, s: 0, f: 8, q: 1 });
  const got = await a.c.wait((m) => m.t === "pm" && m.n === w.you.n);
  check("newcomer_state_reaches_others", !!got && got.p[0] === 305, JSON.stringify(got));
  // Leaving: the others hear it with the seat number, to remove the character.
  late.send({ v: 1, t: "leave" });
  const left = await a.c.wait((m) => m.t === "presence" && m.event === "leave" && m.who?.n === w.you.n);
  check("leave_names_the_seat", !!left, JSON.stringify(left?.who));
  a.c.close();
  b.c.close();
  await sleep(300);
}

// Bad movement over the wire: refused, not relayed, and nobody can speak for another.
async function scenarioMoveValidation() {
  const host = await newPlayer("VHost");
  const room = await createRoom(host);
  const [a, b] = await joinMany(room, 2, "V-");
  const relayedToB = () => b.c.msgs.filter((m) => m.t === "pm").length;
  a.c.send({ v: 1, t: "mv", p: [500, 2, 500], y: 0, s: 0, f: 0, q: 1 });
  await b.c.wait((m) => m.t === "pm");
  const base = relayedToB();
  const cases = [
    ["impersonation_field_refused", { v: 1, t: "mv", p: [500, 2, 500], y: 0, s: 0, f: 0, q: 2, n: b.w.you.n }, "unknown_field"],
    ["out_of_bounds_refused", { v: 1, t: "mv", p: [5000, 2, 500], y: 0, s: 0, f: 0, q: 3 }, "bad_move"],
    ["too_fast_refused", { v: 1, t: "mv", p: [300, 2, 310], y: 0, s: 0, f: 0, q: 4 }, "bad_move"],
    ["open_sea_on_foot_refused", { v: 1, t: "mv", p: [500, 0, 20], y: 0, s: 0, f: 8, q: 5 }, "bad_move"],
    ["bad_state_refused", { v: 1, t: "mv", p: [500, 2, 500], y: 0, s: 7, f: 0, q: 6 }, "bad_move"],
    ["stale_sequence_refused", { v: 1, t: "mv", p: [500, 2, 500], y: 0, s: 0, f: 0, q: 1 }, "bad_move"],
    ["nan_position_refused", '{"v":1,"t":"mv","p":[null,2,500],"y":0,"s":0,"f":0,"q":7}', "bad_field"],
  ];
  for (const [name, msg, code] of cases) {
    await sleep(1100);   // (one bad_move error a second is reported)
    a.c.msgs.length = 0;
    a.c.send(msg);
    const e = await a.c.wait((m) => m.t === "error", 2000);
    check(name, e?.code === code, `${e?.code} ${e?.msg ?? ""}`);
  }
  await sleep(300);
  check("refused_moves_not_relayed", relayedToB() === base, `relayed after the first: ${relayedToB() - base}`);
  // A legitimate jump with the teleport flag is relayed; and the sender's seat is the server's.
  a.c.send({ v: 1, t: "mv", p: [300, 2, 310], y: 0, s: 0, f: 8, q: 10 });
  const tp = await b.c.wait((m) => m.t === "pm" && m.q === 10);
  check("teleport_relayed_with_server_seat", tp?.n === a.w.you.n && tp.p[0] === 300, JSON.stringify(tp));
  // Out on the open sea in a boat (the boat flag): fine.
  await sleep(2100);
  a.c.send({ v: 1, t: "mv", p: [500, 0.5, 20], y: 0, s: 0, f: 8 | 4 | 2048, q: 11 });
  const sea = await b.c.wait((m) => m.t === "pm" && m.q === 11);
  check("open_sea_in_a_boat_relayed", !!sea && (sea.f & 2048) !== 0, JSON.stringify(sea?.p));
  // Not authenticated: a move is refused like anything else.
  const x = new Client("x");
  await x.open(room);
  x.send({ v: 1, t: "mv", p: [1, 1, 1], y: 0, s: 0, f: 0, q: 1 });
  const e2 = await x.wait((m) => m.t === "error");
  check("move_before_auth_refused", e2?.code === "not_authenticated", e2?.code);
  a.c.close();
  b.c.close();
  await sleep(300);
}

// Sending far too often: the room's rate limit closes the socket (4429).
async function scenarioMoveFlood() {
  const host = await newPlayer("FHost");
  const room = await createRoom(host);
  const [a, b] = await joinMany(room, 2, "F-");
  for (let q = 1; q <= 120; q++) a.c.send({ v: 1, t: "mv", p: [500, 2, 500], y: 0, s: 0, f: 0, q });
  const closed = await a.c.waitClose();
  await sleep(300);
  const relayed = b.c.msgs.filter((m) => m.t === "pm").length;
  const limited = [4429, 1006].includes(closed?.code ?? 0) || a.c.msgs.some((m) => m.t === "bye" && m.reason === "rate_limited");
  check("move_flood_limited_then_closed", relayed < 45 && limited,
    `relayed ${relayed} of 120, close ${closed?.code}`);
  b.c.close();
  await sleep(300);
}

// Looks, the host's world and build requests (the shared world), over the wire.
// ---------- MP4: the shared world ----------

import { baseProps, CHANGE_TYPES as MP4_TYPES } from "../src/world.js";
import { PROP_KINDS, PLACES, WORLD_SIZE } from "../src/world_table.js";

// Cells of one kind in a 40 x 40 area holding at least `n` of them (the first such area).
function findProps(kind, n) {
  const b = baseProps();
  const code = PROP_KINDS.indexOf(kind);
  for (let z0 = 200; z0 < WORLD_SIZE - 40; z0 += 40) {
    for (let x0 = 200; x0 < WORLD_SIZE - 40; x0 += 40) {
      const out = [];
      for (let z = z0; z < z0 + 40; z++) for (let x = x0; x < x0 + 40; x++) if (b[z * WORLD_SIZE + x] === code) out.push([x, z]);
      if (out.length >= n) return out.slice(0, n);
    }
  }
  return [];
}

// Puts a client at a cell's middle (a jump: the room takes one every 2 s per player).
async function standAt(c, x, z) {
  c.mvq = (c.mvq ?? 0) + 1;
  const wait = Math.max(0, (c.tpAt ?? 0) + 2100 - Date.now());
  if (wait) await sleep(wait);
  c.tpAt = Date.now();
  c.send({ v: 1, t: "mv", p: [x + 0.5, 3, z + 0.5], y: 0, s: 0, f: 8, q: c.mvq });
  await sleep(150);
}

let reqNo = 1_000_000;
function strikeOf(c, x, z, r = ++reqNo) {
  c.send({ v: 1, t: "ga", c: [x, z], r });
  return c.wait((m) => m.t === "gr" && m.r === r && !m.again, 5000);
}

// A shared-world room: the host's game sends its world when asked.
async function sharedRoom(n, prefix) {
  const hostP = await newPlayer(`${prefix}Host`);
  const room = await createRoom(hostP, { quick: true, public: true });
  const host = new Client(`${prefix}host`);
  const hw = await host.join(room, hostP);
  const wq = await host.wait((m) => m.t === "wq");
  const guests = await joinMany(room, n - 1, `${prefix}G`);
  return { room, host, hw, wq, guests };
}

async function scenarioSharedGather(n) {
  const { host, wq, guests } = await sharedRoom(n, `S${n}`);
  if (n === 2) check("room_asks_host_for_world", !!wq, wq ? "wq" : "none");
  const all = [host, ...guests.map((g) => g.c)];
  const trees = findProps("tree", n * 2 + 2);
  const shared = trees[0];
  // Before the host's world arrives: refused, nothing changes.
  if (n === 2) {
    await standAt(guests[0].c, shared[0], shared[1]);
    const early = await strikeOf(guests[0].c, shared[0], shared[1]);
    check("strike_waits_for_world", early?.ok === 0 && early.w === "world_loading", JSON.stringify(early));
    const pn = guests[0].c.msgs.some((m) => m.t === "pn");
    check("guest_told_world_pending", pn, `pn ${pn}`);
  }
  // The host's world: one tree of its own already felled (a stump) and a place searched.
  const felled = trees[trees.length - 1];
  const t0 = performance.now();
  const baseline = JSON.stringify({ p: [[felled[0], felled[1], MP4_TYPES.indexOf("stump"), 0, 8]], lo: [], d: 3, se: 1 });
  host.send({ v: 1, t: "pw", s: 1, i: 0, of: 1, d: baseline });
  const pa = await host.wait((m) => m.t === "pa");
  const ps = await Promise.all(guests.map((g) => g.c.wait((m) => m.t === "ps")));
  const psMs = performance.now() - t0;
  const snap = ps[0] ? JSON.parse(ps[0].d) : {};
  check(`world_reaches_everyone_${n}`, pa?.n === 1 && ps.every((m) => m) && snap.p?.[0]?.[0] === felled[0] && snap.d === 3,
    `host acked ${pa?.n}; ${ps.filter(Boolean).length}/${n - 1} guests in ${psMs.toFixed(0)} ms; ${ps[0]?.d.length} bytes`);
  results.measurements[`shared_world_${n}`] = { snapshot_bytes: ps[0]?.d.length ?? 0, all_had_it_ms: Math.round(psMs) };
  // Everyone at the same tree (3 strikes in it), striking at once: three get wood, the rest find nothing.
  await Promise.all(all.map((c) => standAt(c, shared[0], shared[1])));
  const answers = await Promise.all(all.map((c) => strikeOf(c, shared[0], shared[1])));
  const ok = answers.filter((a) => a?.ok === 1);
  const gone = answers.filter((a) => a?.ok === 0 && a.w === "nothing_there");
  await sleep(300);
  const seen = all.map((c) => c.msgs.filter((m) => m.t === "pc" && m.c.some((r) => r[0] === shared[0] && r[1] === shared[1])).length);
  check(`same_tree_at_once_${n}`, ok.length === Math.min(n, 3) && gone.length === n - ok.length && ok.every((a) => a.i === "wood" && a.a === 1) && seen.every((s) => s === ok.length),
    `${n} at once: ${ok.length} got wood, ${gone.length} nothing left; changes seen by each: ${seen.join(",")}`);
  // Each at their own tree, three strikes each: all felled, nothing refused.
  const own = trees.slice(1, 1 + n);
  await Promise.all(all.map((c, i) => standAt(c, own[i][0], own[i][1])));
  const lat = [];
  const b0 = all.map((c) => [c.bytesOut, c.bytesIn, c.sent ?? 0]);
  const w0 = workerdStats();
  const tA = performance.now();
  const each = await Promise.all(all.map(async (c, i) => {
    const got = [];
    for (let k = 0; k < 3; k++) {
      const s = performance.now();
      const a = await strikeOf(c, own[i][0], own[i][1]);
      lat.push(performance.now() - s);
      got.push(a);
      await sleep(260);
    }
    return got;
  }));
  const allOk = each.every((g) => g.every((a) => a?.ok === 1 && a.i === "wood"));
  await sleep(300);
  const secs = (performance.now() - tA) / 1000;
  const w1 = workerdStats();
  const up = all.map((c, i) => (c.bytesOut - b0[i][0]) / secs);
  const down = all.map((c, i) => (c.bytesIn - b0[i][1]) / secs);
  const pings = secs * all.length / 5;   // (heartbeats in the window: about 25 B up, 60 B down each, every 5 s)
  results.measurements[`gather_bandwidth_${n}`] = {
    seconds: +secs.toFixed(1), strikes_per_player: 3, strikes_per_s_room: +((3 * n) / secs).toFixed(1),
    per_player_bytes_per_s: { up: +(up.reduce((a, b) => a + b, 0) / n).toFixed(0), down: +(down.reduce((a, b) => a + b, 0) / n).toFixed(0) },
    room_bytes_per_s: { in: +up.reduce((a, b) => a + b, 0).toFixed(0), out: +down.reduce((a, b) => a + b, 0).toFixed(0) },
    heartbeats_in_window: Math.round(pings),
    server: w0 && w1 ? { cpu_ms: (w1.cpu_ticks - w0.cpu_ticks) * 10, rss_mb: w1.rss_mb } : null,
  };
  const stumps = all.map((c) => own.filter(([x, z]) => c.msgs.some((m) => m.t === "pc" && m.c.some((r) => r[0] === x && r[1] === z && r[2] === MP4_TYPES.indexOf("stump")))).length);
  lat.sort((a, b) => a - b);
  check(`different_trees_${n}`, allOk && stumps.every((s) => s === n),
    `${n} x 3 strikes ok ${allOk}; each saw ${stumps.join(",")} of ${n} felled; answer p50 ${lat[Math.floor(lat.length / 2)].toFixed(1)} ms, max ${lat[lat.length - 1].toFixed(1)} ms`);
  results.measurements[`strike_${n}`] = { answer_ms: stats(lat) };
  for (const c of all) c.close();
}

async function scenarioSharedRules() {
  const { room, host, guests } = await sharedRoom(3, "SR");
  const [a, b] = guests.map((g) => g.c);
  const trees = findProps("tree", 6);
  const bushes = findProps("bush", 2);
  host.send({ v: 1, t: "pw", s: 1, i: 0, of: 1, d: JSON.stringify({ p: [], lo: [], d: 10, se: 1 }) });
  await host.wait((m) => m.t === "pa");
  await a.wait((m) => m.t === "ps");
  const [tx, tz] = trees[0];
  await standAt(a, tx, tz);
  // A request sent again (as after a reconnect) gets the same answer and changes nothing.
  const r = ++reqNo;
  const first = await strikeOf(a, tx, tz, r);
  await sleep(300);
  const pcBefore = b.msgs.filter((m) => m.t === "pc").length;
  a.send({ v: 1, t: "ga", c: [tx, tz], r });
  const again = await a.wait((m) => m.t === "gr" && m.r === r && m.again === 1);
  await sleep(300);
  check("duplicate_request_same_answer", first?.ok === 1 && again?.ok === 1 && again.a === first.a && b.msgs.filter((m) => m.t === "pc").length === pcBefore,
    `first ${first?.ok}, again ${again?.ok} (again flag), changes seen after: ${b.msgs.filter((m) => m.t === "pc").length - pcBefore}`);
  a.send({ v: 1, t: "ga", c: [tx, tz], r: r - 5 });
  const old = await a.wait((m) => m.t === "gr" && m.r === r - 5);
  check("older_request_refused", old?.w === "old_request", old?.w);
  // Too quick, too far, nothing there, off the island, a made-up amount.
  await sleep(250);
  const q1 = strikeOf(a, tx, tz);
  const q2 = strikeOf(a, tx, tz);
  const [, quick] = await Promise.all([q1, q2]);
  check("strikes_too_quick_refused", quick?.w === "too_fast", quick?.w);
  const far = trees.find(([x, z]) => Math.hypot(x - tx, z - tz) > 8) ?? [tx + 30, tz];
  await sleep(250);
  const tooFar = await strikeOf(a, far[0], far[1]);
  check("strike_too_far_refused", tooFar?.w === "too_far", `${tooFar?.w} (${Math.hypot(far[0] - tx, far[1] - tz).toFixed(1)} m)`);
  const b0 = baseProps();
  let empty = null;
  for (let dz = -2; dz <= 2 && !empty; dz++) for (let dx = -2; dx <= 2 && !empty; dx++) if (!b0[(tz + dz) * WORLD_SIZE + tx + dx]) empty = [tx + dx, tz + dz];
  await sleep(250);
  const nothing = await strikeOf(a, empty[0], empty[1]);
  check("strike_on_nothing_refused", nothing?.w === "nothing_there", nothing?.w);
  await sleep(250);
  const offIsland = await strikeOf(a, -3, 5);
  check("strike_off_the_island_refused", offIsland?.w === "bad_cell", offIsland?.w);
  a.send({ v: 1, t: "ga", c: [tx, tz], r: ++reqNo, a: 500 });
  const made = await a.wait((m) => m.t === "error" && m.code === "unknown_field");
  check("made_up_amount_refused", !!made, made?.code);
  // Seasons: no berries in winter; the host's day makes stumps grow back.
  const [bx, bz] = bushes[0];
  await standAt(a, bx, bz);
  host.send({ v: 1, t: "dy", d: 10, se: 3 });
  await sleep(200);
  const winter = await strikeOf(a, bx, bz);
  host.send({ v: 1, t: "dy", d: 10, se: 2 });
  await sleep(250);
  const autumn = await strikeOf(a, bx, bz);
  check("bushes_follow_the_season", winter?.w === "winter" && autumn?.ok === 1 && autumn.i === "berries" && autumn.a === 5, `winter ${winter?.w}; autumn ${autumn?.i} x${autumn?.a}`);
  // Fell a tree, then the day it grows back: everyone told.
  const [fx, fz] = trees[1];
  await standAt(a, fx, fz);
  for (let k = 0, ok = 0; ok < 3 && k < 8; k++) {
    const s = await strikeOf(a, fx, fz);
    if (s?.ok) ok++;
    else results.notes = [...(results.notes ?? []), `fell: ${s?.w}`];
    await sleep(300);
  }
  b.send({ v: 1, t: "dy", d: 20, se: 0 });
  const nh = await b.wait((m) => m.t === "error" && m.code === "not_host");
  host.send({ v: 1, t: "dy", d: 15, se: 0 });
  const back = await b.wait((m) => m.t === "pc" && m.c.some((r) => r[0] === fx && r[1] === fz && r[2] === -1));
  check("felled_tree_grows_back_on_host_day", !!back && !!nh, `back ${!!back} on day 15 (felled day 10 + 5); guest's day refused ${!!nh}`);
  // Ground the host cleared (a building) can't be gathered; a guest can't clear.
  const [cx, cz] = trees[2];
  host.send({ v: 1, t: "pk", c: [[cx, cz]] });
  await a.wait((m) => m.t === "pc" && m.c.some((r) => r[0] === cx && r[1] === cz));
  await standAt(a, cx, cz);
  const cleared = await strikeOf(a, cx, cz);
  a.send({ v: 1, t: "pk", c: [[trees[3][0], trees[3][1]]] });
  const nh2 = await a.wait((m) => m.t === "error" && m.code === "not_host" && m !== nh);
  check("cleared_ground_not_gatherable", cleared?.w === "nothing_there" && !!nh2, `${cleared?.w}; guest clearing: ${nh2?.code}`);
  // Places: found (news for the others, once); searched once in the room; checked.
  const cave = PLACES.find(([, k]) => k === "cave" || k === "ruins" || k === "shipwreck");
  const shrine = PLACES.find(([, k]) => k === "shrine");
  await standAt(a, cave[2], cave[3]);
  await standAt(b, cave[2], cave[3]);
  a.send({ v: 1, t: "dc", p: cave[0] });
  const dx = await b.wait((m) => m.t === "dx" && m.p === cave[0]);
  a.send({ v: 1, t: "dc", p: cave[0] });
  b.send({ v: 1, t: "dc", p: cave[0] });
  await sleep(400);
  const dxCount = host.msgs.filter((m) => m.t === "dx" && m.p === cave[0]).length;
  check("find_told_once", dx?.name === "SRG0" && dxCount === 1, `${dx?.name} found ${cave[0]}; host told ${dxCount} time(s)`);
  const lr = ++reqNo;
  a.send({ v: 1, t: "lt", p: cave[0], r: lr });
  b.send({ v: 1, t: "lt", p: cave[0], r: ++reqNo });
  const la = await a.wait((m) => m.t === "lr" && m.r === lr);
  const lb = await b.wait((m) => m.t === "lr");
  const lx = await host.wait((m) => m.t === "lx" && m.p === cave[0]);
  check("place_searched_once", la?.ok === 1 && Object.keys(la.it).length > 0 && lb?.ok === 0 && lb.w === "already_taken" && !!lx,
    `first: ${JSON.stringify(la?.it)}; second: ${lb?.w}; others told ${!!lx}`);
  a.send({ v: 1, t: "lt", p: shrine[0], r: ++reqNo });
  const sh = await a.wait((m) => m.t === "lr" && m.p === shrine[0]);
  a.send({ v: 1, t: "lt", p: "nowhere-1", r: ++reqNo });
  const nw = await a.wait((m) => m.t === "lr" && m.p === "nowhere-1");
  const farPlace = PLACES.find(([id, , x, z]) => id !== cave[0] && Math.hypot(x - cave[2], z - cave[3]) > 30 && LOOT_KINDS.includes(PLACES.find((p) => p[0] === id)[1]));
  a.send({ v: 1, t: "lt", p: farPlace[0], r: ++reqNo });
  const fp = await a.wait((m) => m.t === "lr" && m.p === farPlace[0]);
  check("place_search_checked", sh?.w === "nothing_to_take" && nw?.w === "no_such_place" && fp?.w === "too_far", `shrine ${sh?.w}; unknown ${nw?.w}; far ${fp?.w}`);
  // Reconnecting: the room's world as it is now (felled, picked, searched, found), not replayed.
  b.close();
  const back2 = new Client("SRback");
  const t0 = performance.now();
  const bw = await back2.join(room, guests[1].c.player);
  const snap = await back2.wait((m) => m.t === "ps");
  const ms = performance.now() - t0;
  const s = snap ? JSON.parse(snap.d) : {};
  check("reconnect_gets_current_world", bw?.t === "welcome" && s.lo?.includes(cave[0]) && s.dc?.some((d) => d[0] === cave[0]) && s.p?.some((p) => p[0] === trees[0][0] && p[1] === trees[0][1]) && !back2.msgs.some((m) => m.t === "gr" || m.t === "lr"),
    `${s.p?.length} changes, ${s.lo?.length} searched, ${s.dc?.length} found, in ${ms.toFixed(0)} ms (${snap?.d.length} bytes); no old answers replayed`);
  results.measurements.reconnect_recovery = { ms: Math.round(ms), snapshot_bytes: snap?.d.length ?? 0, changes: s.p?.length ?? 0 };
  // A new host: the world carries on (nothing forgotten, nothing asked for);
  // the new host's game takes charge of it (its day, cleared ground).
  host.send({ v: 1, t: "leave" });
  const lobby = await a.wait((m) => m.t === "lobby" && m.host?.n === guests[0].w.you.n, 8000);
  await sleep(500);
  const asked = a.msgs.some((m) => m.t === "wq") || back2.msgs.some((m) => m.t === "pn" && m._at > (lobby?._at ?? 0));
  await standAt(back2, trees[4][0], trees[4][1]);
  const carryOn = await strikeOf(back2, trees[4][0], trees[4][1]);
  a.send({ v: 1, t: "dy", d: 40, se: 0, c: 100 });
  const tm = await back2.wait((m) => m.t === "tm" && m.d === 40, 4000);
  check("world_carries_on_with_new_host", !!lobby && !asked && carryOn?.ok === 1 && !!tm,
    `new host seat ${lobby?.host?.n}; world asked for again ${asked}; strike after: ${carryOn?.ok ? "ok" : carryOn?.w}; new host's clock reaches others ${!!tm}`);
  for (const c of [a, back2, host]) c.close();
}
// An old, busy settlement: 5000 felled trees and cleared cells, sent in chunks;
// everyone gets the whole of it, and a newcomer too.
async function scenarioSharedBigWorld() {
  const { room, host, guests } = await sharedRoom(4, "SB");
  const trees = findProps("tree", 1);
  const rows = [];
  const b = baseProps();
  for (let i = 0; i < b.length && rows.length < 5000; i++) if (b[i] === PROP_KINDS.indexOf("tree")) rows.push([i % WORLD_SIZE, Math.floor(i / WORLD_SIZE), MP4_TYPES.indexOf("stump"), 0, 30]);
  const text = JSON.stringify({ p: rows, lo: [], d: 25, se: 0 });
  const of = Math.ceil(text.length / 12000);
  const t0 = performance.now();
  for (let i = 0; i < of; i++) host.send({ v: 1, t: "pw", s: 7, i, of, d: text.slice(i * 12000, (i + 1) * 12000) });
  const pa = await host.wait((m) => m.t === "pa", 15000);
  const got = await Promise.all(guests.map(async (g) => {
    const last = await g.c.wait((m) => m.t === "ps" && m.i === m.of - 1, 15000);
    const parts = g.c.msgs.filter((m) => m.t === "ps" && m.s === last?.s).sort((x, y) => x.i - y.i);
    return parts.length ? JSON.parse(parts.map((m) => m.d).join("")) : null;
  }));
  const ms = performance.now() - t0;
  const late = new Client("SBlate");
  const t1 = performance.now();
  await late.join(room, await newPlayer("SBlate"));
  const ll = await late.wait((m) => m.t === "ps" && m.i === m.of - 1, 15000);
  const lateMs = performance.now() - t1;
  const lateParts = late.msgs.filter((m) => m.t === "ps" && m.s === ll?.s);
  const lateBytes = lateParts.reduce((n, m) => n + m.d.length, 0);
  check("big_world_reaches_everyone", pa?.n === 5000 && got.every((s) => s?.p.length === 5000) && lateParts.length === ll?.of,
    `5000 changes, ${text.length} bytes in ${of} chunks: room has ${pa?.n}; ${got.filter((s) => s?.p.length === 5000).length}/3 guests in ${ms.toFixed(0)} ms; newcomer ${lateBytes} bytes in ${lateParts.length} chunks, ${lateMs.toFixed(0)} ms`);
  results.measurements.big_world = { changes: 5000, host_upload_bytes: text.length, chunks: of, everyone_ms: Math.round(ms), newcomer_bytes: lateBytes, newcomer_ms: Math.round(lateMs) };
  for (const c of [host, late, ...guests.map((g) => g.c)]) c.close();
  void trees;
}
// MP4 fixes: yields worked out by the room from the kit in the ticket (the
// cloud save's tools and skills), a fresh kit, the host's clock, guests' chests.
async function scenarioSharedKit() {
  const hostP = await newPlayer("KHost");
  const room = await createRoom(hostP, { quick: true, public: true });
  const host = new Client("Khost");
  await host.join(room, hostP);
  await host.wait((m) => m.t === "wq");
  const aP = await newPlayer("KAxe");
  const a = new Client("Kaxe");
  const aw = await a.join(room, aP, { kit: { a: 1, w: 2, f: 2 } });
  const bP = await newPlayer("KBare");
  const b = new Client("Kbare");
  const bw = await b.join(room, bP);
  host.send({ v: 1, t: "pw", s: 1, i: 0, of: 1, d: JSON.stringify({ p: [], lo: [], d: 4, se: 1 }) });
  await host.wait((m) => m.t === "pa");
  const trees = findProps("tree", 3);
  const bush = findProps("bush", 1)[0];
  await standAt(a, trees[0][0], trees[0][1]);
  await standAt(b, trees[1][0], trees[1][1]);
  const ra = ++reqNo;
  a.send({ v: 1, t: "ga", c: trees[0], r: ra, h: 1 });
  const ya = await a.wait((m) => m.t === "gr" && m.r === ra);
  const rb = ++reqNo;
  b.send({ v: 1, t: "ga", c: trees[1], r: rb, h: 1 });
  const yb = await b.wait((m) => m.t === "gr" && m.r === rb);
  check("yield_from_saved_kit", ya?.a === 24 && ya.b === 1 && !ya.nt && yb?.a === 1 && yb.nt === 1,
    `axe + Woodcutter 2 in the save: ${ya?.a} wood (20 + 20%); axe in hand but not in the save: ${yb?.a} (told: ${yb?.nt === 1})`);
  // A fresh ticket after saving the axe: counted from then on. Someone else's ticket: refused.
  b.send({ v: 1, t: "kt", ticket: await ticketFor(bP, room, { kit: { a: 1 } }) });
  const kk = await b.wait((m) => m.t === "kk");
  await sleep(250);
  const rb2 = ++reqNo;
  b.send({ v: 1, t: "ga", c: trees[1], r: rb2, h: 1 });
  const yb2 = await b.wait((m) => m.t === "gr" && m.r === rb2);
  b.send({ v: 1, t: "kt", ticket: await ticketFor(aP, room, { kit: { a: 1, w: 3 } }) });
  const notYou = await b.wait((m) => m.t === "error" && m.code === "not_you");
  check("kit_refreshed_from_new_ticket", kk?.kit?.a === 1 && yb2?.a === 20 && !!notYou, `kit now ${JSON.stringify(kk?.kit)}; strike ${yb2?.a} wood; another player's ticket: ${notYou?.code}`);
  await standAt(a, bush[0], bush[1]);
  const rbe = ++reqNo;
  a.send({ v: 1, t: "ga", c: bush, r: rbe, h: 0 });
  const yberries = await a.wait((m) => m.t === "gr" && m.r === rbe);
  check("forager_from_saved_kit", yberries?.i === "berries" && yberries.a === 5, `${yberries?.a} berries (3 in summer + Forager 2)`);
  // The host's clock reaches everyone, and a newcomer gets it (moved on) when joining.
  host.send({ v: 1, t: "dy", d: 4, se: 1, c: 300 });
  const tmA = await a.wait((m) => m.t === "tm" && m.c === 300);
  await sleep(1500);
  const late = new Client("Klate");
  await late.join(room, await newPlayer("KLate"));
  const tmL = await late.wait((m) => m.t === "tm");
  check("host_clock_shared", tmA?.d === 4 && tmA.se === 1 && !host.msgs.some((m) => m.t === "tm") && tmL?.c >= 301 && tmL.c < 304,
    `guests told day ${tmA?.d}, clock ${tmA?.c}; a newcomer 1.5 s later: ${tmL?.c} s`);
  // A guest's chest: the host's game gets it with the guest's seat; the answer goes to that guest.
  a.send({ v: 1, t: "cq", o: "put", c: [500, 500], k: "wood", a: 24, r: 7 });
  const cq = await host.wait((m) => m.t === "cq");
  host.send({ v: 1, t: "ca", to: cq?.n ?? 0, r: 7, ok: 1, a: 24 });
  const ca = await a.wait((m) => m.t === "ca" && m.r === 7);
  await sleep(200);
  b.send({ v: 1, t: "cq", o: "steal", c: [500, 500], k: "wood", a: 1, r: 8 });
  const bad = await b.wait((m) => m.t === "error" && m.code === "bad_request");
  b.send({ v: 1, t: "ca", to: aw.you.n, r: 7, ok: 1, a: 999 });
  const nh = await b.wait((m) => m.t === "error" && m.code === "not_host");
  host.send({ v: 1, t: "cq", o: "take", c: [500, 500], k: "wood", a: 1, r: 9 });
  const self = await host.wait((m) => m.t === "ca" && m.r === 9);
  check("guest_chest_through_host", cq?.n === aw.you.n && cq.k === "wood" && cq.a === 24 && ca?.ok === 1 && ca.a === 24 && !b.msgs.some((m) => m.t === "ca" && m.r === 7) && !!bad && !!nh && self?.w === "you_are_host",
    `host got seat ${cq?.n} put 24 wood; answer to that guest only ${ca?.a}; bad move ${bad?.code}; a guest answering ${nh?.code}; host asking ${self?.w}`);
  host.close();
  await sleep(500);
  a.send({ v: 1, t: "cq", o: "take", c: [500, 500], k: "wood", a: 5, r: 10 });
  const away = await a.wait((m) => m.t === "ca" && m.r === 10);
  check("guest_chest_host_away", away?.ok === 0 && away.w === "host_away", away?.w);
  for (const c of [a, b, late]) c.close();
  void bw;
}

// ---------- MP5: cooperative combat ----------

let atR = 5_000_000;
const [bx, bz] = (() => { try { return findProps("tree", 1)[0]; } catch { return [500, 500]; } })();   // (land, from the island table)
const X = (d) => bx * 10 + d;   // positions in tenths of a metre near where the players stand (bx, bz)
const Z = (d) => bz * 10 + d;
function strike(c, w, targets, r = ++atR) {
  c.send({ v: 1, t: "at", r, w, g: targets });
  return c.wait((m) => m.t === "ar" && m.r === r && !m.again, 5000);
}

// A started room: a host (running the enemies) and n-1 players, each with a kit.
async function combatRoom(n, prefix, kit = { sp: 2, sw: 1, a: 1, qh: 0 }) {
  const hostP = await newPlayer(`${prefix}Host`);
  const room = await createRoom(hostP, { quick: true, public: true });
  const host = new Client(`${prefix}host`);
  const hw = await host.join(room, hostP, { kit });
  const players = [host];
  const seats = [hw.you.n];
  for (let i = 1; i < n; i++) {
    const p = await newPlayer(`${prefix}P${i}`);
    const c = new Client(`${prefix}p${i}`);
    c.player = p;
    const w = await c.join(room, p, { kit });
    players.push(c);
    seats.push(w.you.n);
  }
  return { room, host, players, seats };
}

async function scenarioCombat(n) {
  const { host, players, seats } = await combatRoom(n, `C${n}`);
  // Everyone stands at (300, 300) m; the host's game has a timber wolf (10 health) beside them.
  for (const c of players) await standAt(c, bx, bz);
  const id = 1000 + n;
  host.send({ v: 1, t: "es", e: [[id, 1, X(5), Z(8)]] });
  const seen = await Promise.all(players.slice(1).map((c) => c.wait((m) => m.t === "es" && m.e.some((r) => r[0] === id))));
  check(`enemy_reaches_everyone_${n}`, seen.every((m) => m && m.e.find((r) => r[0] === id)[4] === 10), `${seen.filter(Boolean).length}/${n - 1} players got it, health 10`);
  // Where it is, ten times a second for a second: everyone sees it move.
  const t0 = performance.now();
  for (let k = 0; k < 10; k++) {
    host.send({ v: 1, t: "ev", e: [[id, X(5) + k, Z(8), 157, 1]] });
    await sleep(100);
  }
  const moved = players.slice(1).map((c) => c.msgs.filter((m) => m.t === "ev" && m.e.some((r) => r[0] === id)).length);
  check(`enemy_moves_for_everyone_${n}`, moved.every((k) => k === 10), `updates seen ${moved.join(",")} of 10 (${(performance.now() - t0).toFixed(0)} ms)`);
  // Everyone strikes it at once with a steel sword (10): one blow kills it; it dies once; its loot once.
  const lat = [];
  const answers = await Promise.all(players.map(async (c) => {
    const s = performance.now();
    const a = await strike(c, 3, [id]);
    lat.push(performance.now() - s);
    return a;
  }));
  await sleep(400);
  const killed = answers.filter((a) => a?.h?.some((h) => h[0] === id && h[3] === 1));
  const missed = answers.filter((a) => a?.x?.includes(id));
  const deaths = players.map((c) => c.msgs.filter((m) => m.t === "ed" && m.e === id).length);
  const loots = answers.filter((a) => a?.l);
  check(`same_enemy_at_once_${n}`, killed.length === 1 && missed.length === n - 1 && deaths.every((d) => d === 1) && loots.length === 1 && loots[0].l.hide === 2,
    `${n} at once: ${killed.length} killing blow, ${missed.length} too late; death told ${deaths.join(",")}; loot ${JSON.stringify(loots[0]?.l)} once`);
  // A dire wolf (26): everyone with an iron spear (5): the blows add up; the right one kills.
  const id2 = 2000 + n;
  host.send({ v: 1, t: "es", e: [[id2, 2, X(4), Z(4)]] });
  await sleep(300);
  const rounds = [];
  for (let k = 0; k < 6 && !rounds.some((r) => r.some((a) => a?.h?.some((h) => h[3] === 1))); k++) {
    rounds.push(await Promise.all(players.map((c) => strike(c, 2, [id2]))));
    await sleep(350);
  }
  const blows = rounds.flat().filter((a) => a?.h?.length).length;
  const last = rounds.flat().find((a) => a?.h?.some((h) => h[3] === 1));
  check(`blows_add_up_${n}`, blows === Math.ceil(26 / 5) && !!last, `${blows} spear blows of 5 brought down 26 health`);
  results.measurements[`combat_${n}`] = { strike_answer_ms: stats(lat) };
  for (const c of players) c.close();
  void seats;
}

async function scenarioCombatRules() {
  const { room, host, players, seats } = await combatRoom(3, "CR", { sp: -1, sw: 1, a: 0, qh: 0 });
  const [, a, b] = players;
  for (const c of players) await standAt(c, bx, bz);
  host.send({ v: 1, t: "es", e: [[5001, 4, X(5), Z(5)], [5002, 0, X(350), Z(350)], [5003, 3, X(6), Z(2)]] });   // a raider chief (45), a far grey wolf, a raider
  await a.wait((m) => m.t === "es");
  // Weapons from the saved kit: a sword (10) yes; a spear and an axe not in the save: refused.
  const sword = await strike(a, 3, [5001]);
  await sleep(300);
  const spear = await strike(a, 2, [5001]);
  await sleep(300);
  const axe = await strike(a, 1, [5001]);
  check("weapon_from_saved_kit", sword?.h?.[0]?.[1] === 10 && sword.h[0][2] === 35 && spear?.w === "no_weapon" && axe?.w === "no_weapon",
    `sword: -${sword?.h?.[0]?.[1]} (chief at ${sword?.h?.[0]?.[2]}); spear not saved: ${spear?.w}; axe not saved: ${axe?.w}`);
  // Too soon after the last; out of reach; a target that isn't there.
  await sleep(300);
  const r1 = await strike(a, 3, [5001]);
  const soon = await strike(a, 3, [5001]);
  await sleep(300);
  const far = await strike(a, 3, [5002]);
  await sleep(300);
  const ghost = await strike(a, 3, [99999]);
  check("strikes_checked", r1?.h?.length === 1 && soon?.w === "too_soon" && far?.x?.includes(5002) && !far.h.length && ghost?.x?.includes(99999),
    `too soon: ${soon?.w}; 35 m away: missed; no such enemy: missed`);
  // The same request again: the same answer, no second blow; an older one refused; no damage from a player.
  await sleep(300);
  const r = ++atR;
  const first = await strike(a, 3, [5001], r);
  a.send({ v: 1, t: "at", r, w: 3, g: [5001] });
  const again = await a.wait((m) => m.t === "ar" && m.r === r && m.again === 1);
  await sleep(300);
  const hpAfter = (await strike(b, 3, [5001]))?.h?.[0]?.[2];
  a.send({ v: 1, t: "at", r: r - 100000, w: 3, g: [5001] });
  const old = await a.wait((m) => m.t === "ar" && m.r === r - 100000);
  a.send({ v: 1, t: "at", r: ++atR, w: 3, g: [5001], d: 999 });
  const forged = await a.wait((m) => m.t === "error" && m.code === "unknown_field");
  check("duplicate_and_forged_strikes", first?.h?.[0]?.[2] === 15 && again?.h?.[0]?.[2] === 15 && hpAfter === 5 && old?.w === "old_request" && !!forged,
    `first left ${first?.h?.[0]?.[2]}, the copy changed nothing (next blow left ${hpAfter}); older: ${old?.w}; damage from a player: ${forged?.code}`);
  // The chief falls to the next blow: then no more blows; one death told.
  await sleep(300);
  const kill = await strike(a, 3, [5001]);
  await sleep(300);
  const onDead = await strike(a, 3, [5001]);
  check("no_blows_on_the_dead", kill?.h?.[0]?.[3] === 1 && onDead?.x?.includes(5001) && players.every((c) => c.msgs.filter((m) => m.t === "ed" && m.e === 5001).length === 1),
    `blow on the dead: missed; death told once to each`);
  // Bites: the host's raider bites player b (14): b's game told; too soon, too far, a guest biting: refused.
  host.send({ v: 1, t: "bt", e: 5003, n: seats[2] });
  const hb = await b.wait((m) => m.t === "hb");
  host.send({ v: 1, t: "bt", e: 5003, n: seats[2] });
  const soonBite = await host.wait((m) => m.t === "error" && m.code === "bite_too_soon");
  host.send({ v: 1, t: "bt", e: 5002, n: seats[2] });
  const farBite = await host.wait((m) => m.t === "error" && m.code === "bite_too_far");
  a.send({ v: 1, t: "bt", e: 5003, n: seats[2] });
  const guestBite = await a.wait((m) => m.t === "error" && m.code === "not_host");
  check("bites_checked", hb?.d === 14 && hb.e === 5003 && !a.msgs.some((m) => m.t === "hb") && !!soonBite && !!farBite && !!guestBite,
    `bite reached that player only (${hb?.d}); too soon, too far and a guest's bite refused`);
  // The host's archer (3) and trap: the arrow's origin goes to everyone; a blow too big, a copy, a guest's: refused.
  host.send({ v: 1, t: "ad", e: 5003, d: 3, s: 1, r: 1, f: [X(40), Z(10)] });
  const eh = await a.wait((m) => m.t === "eh" && m.s === 1);
  host.send({ v: 1, t: "ad", e: 5003, d: 3, s: 1, r: 1, f: [X(40), Z(10)] });
  host.send({ v: 1, t: "ad", e: 5003, d: 50, s: 2, r: 2 });
  const big = await host.wait((m) => m.t === "error" && m.code === "bad_blow");
  a.send({ v: 1, t: "ad", e: 5003, d: 3, s: 0, r: 9 });
  await sleep(400);
  const archerHits = b.msgs.filter((m) => m.t === "eh" && m.s === 1).length;
  check("soldiers_blows_checked", eh?.h?.[0]?.[2] === 11 && eh.a?.[0] === X(40) && archerHits === 1 && !!big,
    `arrow from ${JSON.stringify(eh?.a)} for 3 (raider at ${eh?.h?.[0]?.[2]}); the copy not applied (${archerHits}); 50 refused`);
  // Gone without falling (daylight): everyone told.
  host.send({ v: 1, t: "ex", e: [5002] });
  const ex = await b.wait((m) => m.t === "ex");
  // Health, block and fall: passed on.
  a.send({ v: 1, t: "cs", h: 64, b: 1, d: 0 });
  const cp = await b.wait((m) => m.t === "cp" && m.n === seats[1]);
  check("combat_states_passed_on", ex?.e?.[0] === 5002 && cp?.h === 64 && cp.b === 1, `gone: ${ex?.e}; health 64 and blocking shown to the others`);
  // Reconnecting mid-fight: the enemies as they are now (the raider at 11).
  b.close();
  const back = new Client("CRback");
  await back.join(room, players[2].player, { kit: { sw: 1 } });
  const snap = await back.wait((m) => m.t === "es" && m.all === 1);
  const row = snap?.e?.find((r) => r[0] === 5003);
  check("reconnect_mid_fight", row?.[4] === 11 && !snap.e.some((r) => r[0] === 5001 || r[0] === 5002), `back with ${snap?.e?.length} enemy (raider at ${row?.[4]}), the dead and gone not among them`);
  for (const c of [host, a, back]) c.close();
}

// MP5+: everyone's soldiers, and the party's news.
async function scenarioArmies() {
  const { room, host, players, seats } = await combatRoom(3, "CA");
  const [, a, b] = players;
  for (const c of players) await standAt(c, bx, bz);
  host.send({ v: 1, t: "es", e: [[8001, 3, X(5), Z(5)]] });   // a raider (14)
  await a.wait((m) => m.t === "es");
  // Player a's army: a legionary beside the raider, an archer 7 m off, a legionary 30 m away.
  a.send({ v: 1, t: "so", f: 1, s: [[1, 0, X(10), Z(5), 0, 1, 100], [2, 1, X(75), Z(5), 0, 0, 100], [3, 0, X(300), Z(300), 0, 0, 100]] });
  const seenHost = await host.wait((m) => m.t === "sp" && m.n === seats[1]);
  const late = new Client("CAlate");
  await late.join(room, await newPlayer("CALate"));
  const seenLate = await late.wait((m) => m.t === "sp" && m.n === seats[1] && m.f === 1);
  check("soldiers_seen_by_everyone", seenHost?.s?.length === 3 && seenLate?.s?.length === 3 && !a.msgs.some((m) => m.t === "sp" && m.n === seats[1]),
    `the host sees ${seenHost?.s?.length} of a's soldiers; a newcomer ${seenLate?.s?.length}; a not sent its own`);
  // A guest's soldiers strike the host's raider: checked against each soldier.
  a.send({ v: 1, t: "ad", e: 8001, d: 4, s: 0, r: 1, o: 1 });
  const hit = await b.wait((m) => m.t === "eh" && m.o === 1);
  a.send({ v: 1, t: "ad", e: 8001, d: 4, s: 0, r: 2, o: 1 });
  const soon = await a.wait((m) => m.t === "error" && m.code === "too_soon");
  a.send({ v: 1, t: "ad", e: 8001, d: 4, s: 0, r: 3, o: 3 });
  const far = await a.wait((m) => m.t === "error" && m.code === "out_of_reach");
  a.send({ v: 1, t: "ad", e: 8001, d: 6, s: 1, r: 4, o: 2 });
  const big = await a.wait((m) => m.t === "error" && m.code === "bad_blow");
  a.send({ v: 1, t: "ad", e: 8001, d: 4, s: 0, r: 5, o: 77 });
  const ghost = await a.wait((m) => m.t === "error" && m.code === "no_such_soldier");
  a.send({ v: 1, t: "ad", e: 8001, d: 5, s: 2, r: 6 });
  const trap = await a.wait((m) => m.t === "error" && m.code === "bad_blow" && m !== big);
  check("guest_soldiers_blows_checked", hit?.h?.[0]?.[2] === 10 && hit.n === seats[1] && !!soon && !!far && !!big && !!ghost && !!trap,
    `legionary's blow: raider at ${hit?.h?.[0]?.[2]}; too soon, 30 m away, more than an archer can do, an unknown soldier, a guest's trap: refused`);
  // The archer finishes it (4 + 4 + ... ): the death is the army's, its owner's.
  let died = null;
  for (let k = 0; k < 4 && !died; k++) {
    await sleep(1000);
    a.send({ v: 1, t: "ad", e: 8001, d: 4, s: 1, r: 10 + k, o: 2, f: [X(75), Z(5)] });
    died = await a.wait((m) => m.t === "ed" && m.e === 8001, 1500);
  }
  await sleep(400);
  check("army_kill_is_its_owners", died?.n === seats[1] && died.a === 1 && died.o === 2 && players.every((c) => c.msgs.filter((m) => m.t === "ed" && m.e === 8001).length === 1),
    `fell to a's archer: told once to all, as a's army's (seat ${died?.n}, soldier ${died?.o})`);
  // The host's wolf bites a's legionary: a's game told, with which soldier; too far: refused.
  host.send({ v: 1, t: "es", e: [[8002, 0, X(11), Z(5)]] });
  await a.wait((m) => m.t === "es" && m.e.some((r) => r[0] === 8002));
  host.send({ v: 1, t: "bt", e: 8002, n: seats[1], so: 1 });
  const hb = await a.wait((m) => m.t === "hb" && m.so === 1);
  host.send({ v: 1, t: "bt", e: 8002, n: seats[1], so: 3 });
  const tooFar = await host.wait((m) => m.t === "error" && m.code === "bite_too_far");
  check("host_enemies_bite_guest_soldiers", hb?.d === 12 && !!tooFar, `bite on a's legionary (${hb?.d}); on the one 30 m away: refused`);
  // The host's news reaches the party; a guest can't send news.
  host.send({ v: 1, t: "nw", k: "wave", d: "north", a: 2, b: 4 });
  const nw = await b.wait((m) => m.t === "nw" && m.k === "wave");
  a.send({ v: 1, t: "nw", k: "purge", a: 9 });
  const nh = await a.wait((m) => m.t === "error" && m.code === "not_host");
  host.send({ v: 1, t: "nw", k: "lies" });
  const bad = await host.wait((m) => m.t === "error" && m.code === "bad_news");
  // A guest asks the host's game to start the purge.
  b.send({ v: 1, t: "cq", o: "purge", c: [500, 500], k: "gold", a: 1, r: 3 });
  const pq = await host.wait((m) => m.t === "cq" && m.o === "purge");
  check("party_news_and_purge_requests", nw?.d === "north" && nw.a === 2 && !!nh && !!bad && pq?.n === seats[2],
    `wave news to all; a guest's news refused; unknown news refused; a guest's purge request reached the host`);
  // A player leaves: their soldiers go for everyone.
  a.send({ v: 1, t: "leave" });
  const gone = await host.wait((m) => m.t === "sp" && m.n === seats[1] && m.f === 1 && m.s.length === 0);
  check("soldiers_leave_with_their_player", !!gone, `cleared for the others: ${!!gone}`);
  for (const c of [host, b, late]) c.close();
}

// Many enemies moving: what the room passes on, per player.
async function scenarioCombatLoad() {
  const { host, players } = await combatRoom(8, "CL");
  const ids = Array.from({ length: 24 }, (_, i) => 7000 + i);
  host.send({ v: 1, t: "es", e: ids.slice(0, 20).map((id, i) => [id, i % 5, X(0) + i * 10, Z(0)]) });
  host.send({ v: 1, t: "es", e: ids.slice(20).map((id, i) => [id, 0, X(300) + i * 10, Z(0)]) });
  await sleep(300);
  const b0 = players.map((c) => c.bytesIn);
  const t0 = performance.now();
  for (let k = 0; k < 30; k++) {
    host.send({ v: 1, t: "ev", e: ids.map((id, i) => [id, X(0) + i * 10 + k, Z(0) + k, 157, 1]) });
    await sleep(100);
  }
  await sleep(300);
  const secs = (performance.now() - t0) / 1000;
  const down = players.slice(1).map((c, i) => (c.bytesIn - b0[i + 1]) / secs);
  const got = players.slice(1).map((c) => c.msgs.filter((m) => m.t === "ev").length);
  results.measurements.combat_load_24_enemies = { seconds: +secs.toFixed(1), updates_per_s: 10, per_player_down_bytes_per_s: Math.round(down.reduce((a, b) => a + b, 0) / down.length) };
  check("enemy_stream_24_to_8", got.every((g) => g === 30), `24 enemies at 10 updates a second for 3 s: each of 7 players got ${got[0]}/30; ${results.measurements.combat_load_24_enemies.per_player_down_bytes_per_s} B/s each`);
  for (const c of players) c.close();
}

const LOOT_KINDS = ["lighthouse", "shipwreck", "ruins", "cave", "camp", "hoard"];


async function scenarioSharedWorld() {
  const hostP = await newPlayer("WHost");
  const room = await createRoom(hostP);
  const host = new Client("host");
  const hw = await host.join(room, hostP);
  const [g1] = await joinMany(room, 1, "WG-");
  // Looks: sent once, passed on, and in a newcomer's welcome.
  host.send({ v: 1, t: "lk", a: [1, 3, 1, 0], g: [2, -1, 1, 0], h: 5 });
  const pl = await g1.c.wait((m) => m.t === "pl");
  check("look_relayed", pl?.n === hw.you.n && pl.a[1] === 3 && pl.g[0] === 2 && pl.h === 5, JSON.stringify(pl));
  g1.c.send({ v: 1, t: "lk", a: [9, 0, 0, 0], g: [0, 0, 0, 0], h: 0 });
  const bad = await g1.c.wait((m) => m.t === "error" && m.code === "bad_look");
  check("bad_look_refused", !!bad, bad?.code);
  // The host's world, in two chunks; relayed; a guest can't send one.
  const world = JSON.stringify({ structures: Array.from({ length: 400 }, (_, i) => [500 + (i % 20), 480 + Math.floor(i / 20), "wall", 100, {}]) });
  const half = Math.ceil(world.length / 2);
  host.send({ v: 1, t: "wd", s: 1, i: 0, of: 2, d: world.slice(0, half) });
  host.send({ v: 1, t: "wd", s: 1, i: 1, of: 2, d: world.slice(half) });
  await g1.c.wait((m) => m.t === "wd" && m.i === 1);
  const got = g1.c.msgs.filter((m) => m.t === "wd" && m.s === 1).sort((a, b) => a.i - b.i).map((m) => m.d).join("");
  check("host_world_relayed", got === world, `${world.length} bytes in 2 chunks; same: ${got === world}`);
  g1.c.send({ v: 1, t: "wd", s: 9, i: 0, of: 1, d: "{}" });
  const nh = await g1.c.wait((m) => m.t === "error" && m.code === "not_host");
  check("guest_cannot_send_world", !!nh, nh?.code);
  // A newcomer gets the host's world straight after the welcome.
  const late = new Client("late");
  const lw = await late.join(room, await newPlayer("WLate"));
  await late.wait((m) => m.t === "wd" && m.i === 1);
  const lateGot = late.msgs.filter((m) => m.t === "wd").sort((a, b) => a.i - b.i).map((m) => m.d).join("");
  check("newcomer_gets_host_world", lateGot === world && lw.host?.n === hw.you.n && (lw.looks ?? []).some((x) => x.n === hw.you.n),
    `world same ${lateGot === world}; host seat ${lw.host?.n}; looks ${JSON.stringify(lw.looks)}`);
  // A guest asks to build: the host gets it with the guest's seat; the answer reaches only that guest.
  g1.c.send({ v: 1, t: "bq", o: "b", k: "cottage", c: [510, 490], f: 1, r: 42 });
  const req = await host.wait((m) => m.t === "bq");
  check("build_request_reaches_host", req?.n === g1.w.you.n && req.k === "cottage" && req.c[0] === 510, JSON.stringify(req));
  host.send({ v: 1, t: "ba", to: g1.w.you.n, r: 42, ok: 1 });
  const ans = await g1.c.wait((m) => m.t === "ba");
  await sleep(300);
  check("build_answer_to_that_guest_only", ans?.r === 42 && ans.ok === 1 && !late.msgs.some((m) => m.t === "ba"), JSON.stringify(ans));
  g1.c.send({ v: 1, t: "ba", to: hw.you.n, r: 1, ok: 1 });
  const nh2 = await g1.c.wait((m) => m.t === "error" && m.code === "not_host" && m !== nh);
  check("guest_cannot_answer", !!nh2, nh2?.code);
  // The host away: a request is answered by the room.
  host.close();
  await sleep(500);
  g1.c.send({ v: 1, t: "bq", o: "d", k: "", c: [510, 490], f: 0, r: 43 });
  const away = await g1.c.wait((m) => m.t === "ba" && m.r === 43);
  check("host_away_answered", away?.ok === 0 && away.w === "host_away", JSON.stringify(away));
  g1.c.close();
  late.close();
  await sleep(300);
}

// ---------- MP3: lobbies and invitations ----------

const lastLobby = (c) => [...c.msgs].reverse().find((m) => m.t === "lobby");
async function lobbyWhere(c, pred, ms = 5000) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    const l = lastLobby(c);
    if (l && pred(l)) return l;
    await sleep(40);
  }
  return lastLobby(c) && pred(lastLobby(c)) ? lastLobby(c) : null;
}
async function joinWith(room, player, inv) {
  const c = new Client(player.name);
  await c.open(room);
  c.player = player;
  c.send({ v: 1, t: "auth", ticket: await ticketFor(player, room), ...(inv !== undefined ? { inv } : {}) });
  const w = await c.wait((m) => m.t === "welcome" || m.t === "error");
  return { c, w };
}
async function listLobbies(after = "") {
  const r = await fetch(`${BASE}/api/mp/lobbies${after ? `?after=${after}` : ""}`);
  return { status: r.status, ...(await r.json()) };
}

async function scenarioLobbyPrivate() {
  const hostP = await newPlayer("LHost");
  const r = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ticket: await ticketFor(hostP), name: "Ember Hall", public: false, min: 2 }) });
  const made = await r.json();
  const secret = made.invite?.split("-")[1];
  check("private_lobby_created", r.status === 201 && /^[A-Z2-9]{6}-[A-Z2-9]{10}$/.test(made.invite ?? "") && made.invite.startsWith(made.room),
    `room ${made.room}, invite ${made.invite ? made.invite.slice(0, 8) + "…" : "-"}`);
  const room = made.room;
  // The host comes in without an invitation; sees the lobby (name, invite, host).
  const h = await joinWith(room, hostP);
  const l0 = await lobbyWhere(h.c, (l) => l.members.length === 1);
  check("host_in_lobby", h.w?.t === "welcome" && l0?.phase === "lobby" && l0.name === "Ember Hall" && l0.host.n === h.w.you.n && l0.invite === made.invite && l0.min === 2,
    JSON.stringify({ phase: l0?.phase, name: l0?.name, min: l0?.min }));
  // Joining: with the invitation yes; without, or a wrong one, no.
  const g1 = await joinWith(room, await newPlayer("LGuest1"), secret);
  check("join_with_invite", g1.w?.t === "welcome", g1.w?.t);
  const g2 = await joinWith(room, await newPlayer("LGuest2"));
  check("join_without_invite_refused", g2.w?.code === "bad_invite", g2.w?.code);
  const g3 = await joinWith(room, await newPlayer("LGuest3"), "AAAAAAAAAA");
  check("wrong_invite_refused", g3.w?.code === "bad_invite", g3.w?.code);
  // Not in the public listing.
  const list = await listLobbies();
  check("private_not_listed", list.status === 200 && !list.lobbies.some((x) => x.code === room), `${list.lobbies.length} listed`);
  // Ready, and starting: the host only, everyone here ready, enough players.
  const l1 = await lobbyWhere(h.c, (l) => l.members.length === 2);
  check("lobby_shows_players", l1?.members.some((m) => m.name === "LGuest1" && !m.ready && !m.away) && l1.members.some((m) => m.host && m.name === "LHost"),
    JSON.stringify(l1?.members.map((m) => [m.name, m.host, m.ready, m.away])));
  g1.c.send({ v: 1, t: "go" });
  const e1 = await g1.c.wait((m) => m.t === "error" && m.code === "not_host");
  check("guest_cannot_start", !!e1, e1?.code);
  h.c.send({ v: 1, t: "go" });
  const e2 = await h.c.wait((m) => m.t === "error" && m.code === "not_ready");
  check("start_waits_for_ready", !!e2, e2?.msg);
  g1.c.send({ v: 1, t: "rd", r: 1 });
  const l2 = await lobbyWhere(h.c, (l) => l.members.find((m) => m.name === "LGuest1")?.ready);
  g1.c.send({ v: 1, t: "rd", r: 0 });
  const l3 = await lobbyWhere(h.c, (l) => !l.members.find((m) => m.name === "LGuest1")?.ready);
  g1.c.send({ v: 1, t: "rd", r: 1 });
  await lobbyWhere(h.c, (l) => l.members.find((m) => m.name === "LGuest1")?.ready);
  check("ready_and_not_ready", !!l2 && !!l3, `ready seen ${!!l2}, not ready seen ${!!l3}`);
  h.c.send({ v: 1, t: "set", min: 3 });
  await lobbyWhere(h.c, (l) => l.min === 3);
  h.c.send({ v: 1, t: "go" });
  const e3 = await h.c.wait((m) => m.t === "error" && m.code === "not_enough_players");
  check("start_needs_minimum", !!e3, e3?.msg);
  g1.c.send({ v: 1, t: "set", min: 1 });
  const e4 = await g1.c.wait((m) => m.t === "error" && m.code === "not_host" && m !== e1);
  check("guest_cannot_change_settings", !!e4, e4?.code);
  h.c.send({ v: 1, t: "set", min: 2, name: "Ember Hall II" });
  await lobbyWhere(h.c, (l) => l.min === 2 && l.name === "Ember Hall II");
  // Movement before the start: refused.
  g1.c.send({ v: 1, t: "mv", p: [512, 3, 512], y: 0, s: 0, f: 0, q: 1 });
  const e5 = await g1.c.wait((m) => m.t === "error" && m.code === "not_started");
  check("no_movement_before_start", !!e5, e5?.code);
  h.c.send({ v: 1, t: "go" });
  const playing = await lobbyWhere(g1.c, (l) => l.phase === "playing");
  check("host_starts_session", !!playing, playing?.phase);
  g1.c.send({ v: 1, t: "mv", p: [512, 3, 512], y: 0, s: 0, f: 0, q: 2 });
  const pm = await h.c.wait((m) => m.t === "pm");
  check("movement_after_start", pm?.n === g1.w.you.n, JSON.stringify(pm?.p));
  // Invitations renewed and revoked.
  h.c.send({ v: 1, t: "inv", o: "new" });
  const l4 = await lobbyWhere(h.c, (l) => l.invite && l.invite !== made.invite);
  const fresh = l4?.invite.split("-")[1];
  const old = await joinWith(room, await newPlayer("LOld"), secret);
  const now = await joinWith(room, await newPlayer("LNew"), fresh);
  check("renewed_invite_replaces_old", old.w?.code === "bad_invite" && now.w?.t === "welcome", `old ${old.w?.code}, new ${now.w?.t}`);
  h.c.send({ v: 1, t: "inv", o: "revoke" });
  await lobbyWhere(h.c, (l) => l.invite === null);
  const rev = await joinWith(room, await newPlayer("LRev"), fresh);
  check("revoked_invite_refused", rev.w?.code === "invite_revoked", rev.w?.code);
  // A member back after a dropped connection: no invitation needed.
  g1.c.ws.close(4000, "drop");
  await sleep(400);
  const back = await joinWith(room, g1.c.player);
  check("member_reconnects_without_invite", back.w?.t === "welcome" && back.w.you.n === g1.w.you.n, `${back.w?.t}, same seat ${back.w?.you?.n === g1.w.you.n}`);
  // Kick: gone, and can't come back.
  h.c.send({ v: 1, t: "kick", n: back.w.you.n });
  const kicked = await back.c.wait((m) => m.t === "error" && m.code === "kicked");
  const l5 = await lobbyWhere(h.c, (l) => !l.members.some((m) => m.name === "LGuest1"));
  h.c.send({ v: 1, t: "inv", o: "new" });
  const l6 = await lobbyWhere(h.c, (l) => !!l.invite);
  const again = await joinWith(room, g1.c.player, l6?.invite.split("-")[1]);
  check("kick_removes_and_bars", !!kicked && !!l5 && again.w?.code === "kicked", `kicked ${!!kicked}, gone ${!!l5}, back again: ${again.w?.code}`);
  // Hand over: the new host can start things; the old one can't.
  h.c.send({ v: 1, t: "host", n: now.w.you.n });
  const l7 = await lobbyWhere(h.c, (l) => l.host.n === now.w.you.n);
  h.c.send({ v: 1, t: "inv", o: "new" });
  const e6 = await h.c.wait((m) => m.t === "error" && m.code === "not_host" && m.ref === undefined, 3000);
  check("host_handover", !!l7 && !!e6, `new host seat ${l7?.host.n}; old host refused ${!!e6}`);
  // The host leaves for good: the lobby passes to the one who's been in longest.
  now.c.send({ v: 1, t: "leave" });
  const l8 = await lobbyWhere(h.c, (l) => l.host.n === h.w.you.n);
  check("host_leaving_passes_lobby_on", !!l8, `host now seat ${lastLobby(h.c)?.host.n}`);
  // Close: everyone told; the lobby is gone.
  h.c.send({ v: 1, t: "close" });
  const closed = await h.c.wait((m) => m.t === "error" && m.code === "room_closed");
  await sleep(300);
  const after = await joinWith(room, hostP);
  check("close_lobby", !!closed && after.w?.code === "no_such_room", `closed ${!!closed}; joining after: ${after.w?.code}`);
  for (const x of [h, g2, g3, old, rev, again]) x.c.close();
  await sleep(300);
}

async function scenarioLobbyPublic(n = 8) {
  const hostP = await newPlayer("PHost");
  const r = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ticket: await ticketFor(hostP), name: `Open Shore ${n}`, public: true, join_in_game: false }) });
  const made = await r.json();
  const room = made.room;
  const h = await joinWith(room, hostP);
  const list = await listLobbies();
  const entry = list.lobbies.find((x) => x.code === room);
  check(`public_lobby_listed_${n}`, entry?.name === `Open Shore ${n}` && entry.host === "PHost" && entry.players === 1 && entry.seats === 7 && entry.status === "open",
    JSON.stringify(entry));
  // n players: the others join without an invitation (public); everyone sees n.
  const guests = [];
  for (let i = 1; i < n; i++) guests.push(await joinWith(room, await newPlayer(`P${n}-${i}`)));
  const ok = guests.every((g) => g.w?.t === "welcome");
  const full = await lobbyWhere(h.c, (l) => l.members.length === n);
  check(`public_lobby_${n}_players`, ok && !!full, `${guests.filter((g) => g.w?.t === "welcome").length + 1}/${n} in`);
  if (n === 8) {
    const ninth = await joinWith(room, await newPlayer("PNinth"));
    check("lobby_ninth_refused", ninth.w?.code === "room_full", ninth.w?.code);
    const l = await listLobbies();
    check("listing_shows_full", l.lobbies.find((x) => x.code === room)?.status === "full", JSON.stringify(l.lobbies.find((x) => x.code === room)));
    ninth.c.close();
  }
  // All ready; started; the listing says so; latecomers refused (join_in_game off).
  for (const g of guests) g.c.send({ v: 1, t: "rd", r: 1 });
  await lobbyWhere(h.c, (l) => l.members.filter((m) => !m.host).every((m) => m.ready));
  const t0 = performance.now();
  h.c.send({ v: 1, t: "go" });
  const all = await Promise.all(guests.map((g) => lobbyWhere(g.c, (l) => l.phase === "playing")));
  const launchMs = performance.now() - t0;
  const l2 = await listLobbies();
  check(`public_lobby_${n}_launch`, all.every(Boolean) && l2.lobbies.find((x) => x.code === room)?.status === "in_game",
    `${all.filter(Boolean).length}/${n - 1} told in ${launchMs.toFixed(0)} ms; listing ${l2.lobbies.find((x) => x.code === room)?.status}`);
  results.measurements[`lobby_launch_${n}`] = { players: n, all_told_ms: +launchMs.toFixed(1) };
  if (n < 8) {
    const late = await joinWith(room, await newPlayer("PLate"));
    check(`late_join_refused_in_game_${n}`, late.w?.code === "in_game", late.w?.code);
    late.c.close();
  }
  h.c.send({ v: 1, t: "close" });
  await h.c.wait((m) => m.t === "error" && m.code === "room_closed");
  await sleep(500);
  const l3 = await listLobbies();
  check(`closed_lobby_unlisted_${n}`, !l3.lobbies.some((x) => x.code === room), `${l3.lobbies.length} listed`);
  for (const g of guests) g.c.close();
  await sleep(300);
}

// Guessing invitations: a player gets 5 tries in 10 minutes.
async function scenarioInviteGuessing() {
  const hostP = await newPlayer("GHost");
  const r = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ticket: await ticketFor(hostP), public: false }) });
  const made = await r.json();
  const eve = await newPlayer("Guesser");
  const codes = [];
  for (let i = 0; i < 7; i++) {
    const g = await joinWith(made.room, eve, "ZZZZZZZZZ" + "23456789AB"[i]);
    codes.push(g.w?.code);
    g.c.close();
  }
  // Even the right invitation is now refused for that player (for this window).
  const right = await joinWith(made.room, eve, made.invite.split("-")[1]);
  check("invite_guessing_limited", codes.slice(0, 5).every((c) => c === "bad_invite") && codes[5] === "too_many_attempts" && right.w?.code === "too_many_attempts",
    `${codes.join(",")}; then the right one: ${right.w?.code}`);
  // Someone else with the right invitation still gets in.
  const fair = await joinWith(made.room, await newPlayer("Fair"), made.invite.split("-")[1]);
  check("other_players_unaffected", fair.w?.t === "welcome", fair.w?.t);
  right.c.close();
  fair.c.close();
  await sleep(300);
}

// Expired invitations need short timings (the server started with MP_INVITE_TTL_MS).
async function scenarioInviteExpiry() {
  const hostP = await newPlayer("XHost");
  const r = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ticket: await ticketFor(hostP), public: false }) });
  const made = await r.json();
  const h = await joinWith(made.room, hostP);   // (so the room lives)
  await sleep(4500);
  const late = await joinWith(made.room, await newPlayer("XLate"), made.invite.split("-")[1]);
  check("expired_invite_refused", late.w?.code === "invite_expired", late.w?.code);
  h.c.close();
  late.c.close();
}

// ---------- MP6: the shared settlement ----------
import { islandAt } from "../src/mp.js";
import { footprint, BUILDINGS, BUILD_RULES } from "../src/building.js";

const PACK = { wood: 400, stone: 200, iron: 20, berries: 20 };
const packOf = (i = PACK, m = 0) => ({ pack: { i, m, s: 1 } });

// n clear land cells in a row (no prop on them, land all round), from (x0, z0) on.
function clearCells(n, x0 = 300, z0 = 300, step = 3) {
  const b = baseProps();
  const out = [];
  for (let z = z0; z < WORLD_SIZE - 20 && out.length < n; z += step) {
    for (let x = x0; x < WORLD_SIZE - 20 && out.length < n; x += step) {
      let ok = true;
      for (let dz = -1; dz <= 1 && ok; dz++) for (let dx = -1; dx <= 1 && ok; dx++) {
        if (b[(z + dz) * WORLD_SIZE + x + dx] !== 0 || islandAt(x + dx + 0.5, z + dz + 0.5) !== 2) ok = false;
      }
      if (ok) out.push([x, z]);
    }
  }
  return out;
}

// n clear tiles within 6 m of a clear tile near (x0, z0) (all within building reach of it).
function clearNear(n, x0, z0) {
  const b = baseProps();
  const free = (x, z) => b[z * WORLD_SIZE + x] === 0 && islandAt(x + 0.5, z + 0.5) === 2;
  for (const [cx, cz] of clearCells(40, x0, z0, 5)) {
    const out = [];
    for (let dz = -6; dz <= 6; dz += 2) for (let dx = -6; dx <= 6; dx += 2) if (free(cx + dx, cz + dz)) out.push([cx + dx, cz + dz]);
    if (out.length >= n + 1) return { at: [cx, cz], cells: out.filter(([x, z]) => x !== cx || z !== cz).slice(0, n) };
  }
  return null;
}

// A clear area for a building of `kind` (its whole footprint, facing f), near (x0, z0).
function clearArea(kind, x0, z0, f = 0, skip = []) {
  const b = baseProps();
  for (let r = 0; r < 120; r += 2) {
    for (let dz = -r; dz <= r; dz += 2) for (let dx = -r; dx <= r; dx += 2) {
      const x = x0 + dx;
      const z = z0 + dz;
      const cells = footprint(kind, x, z, f);
      if (cells.every(([cx, cz]) => cx > 2 && cz > 2 && b[cz * WORLD_SIZE + cx] === 0 && islandAt(cx + 0.5, cz + 0.5) === 2
        && !skip.some(([sx, sz]) => Math.abs(sx - cx) < 2 && Math.abs(sz - cz) < 2))) return [x, z];
    }
  }
  return null;
}

let bbR = 1;
async function act(c, o, extra = {}, r = ++bbR) {
  const gap = (c.actAt ?? 0) + (o === "h" ? 320 : 170) - Date.now();   // (the room's pace for one player)
  if (gap > 0) await sleep(gap);
  c.actAt = Date.now();
  c.send({ v: 1, t: "bb", o, r, ...extra });
  return c.wait((m) => m.t === "br" && m.r === r && !m.again, 6000);
}

// A host that does what the host's game does: sends its settlement when asked,
// and says yes to whatever the room asks it to confirm (or what `verdict` says).
function autoHost(host, baseline, verdict = () => ({ ok: 1 })) {
  host.verdict = verdict;
  host.auto = (m) => {
    if (m.t === "bwq") host.send({ v: 1, t: "bw", s: 1, i: 0, of: 1, d: JSON.stringify({ b: baseline }) });
    if (m.t === "bc") host.send({ v: 1, t: "bv", id: m.q, ...host.verdict(m) });
  };
}

const bsOf = (c) => {
  const last = [...c.msgs].reverse().find((m) => m.t === "bs");
  if (!last) return null;
  const parts = c.msgs.filter((m) => m.t === "bs" && m.s === last.s).sort((a, b) => a.i - b.i);
  if (parts.length < last.of) return null;
  return JSON.parse(parts.map((m) => m.d).join(""));
};
const waitBs = async (c, ms = 5000) => {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    const s = bsOf(c);
    if (s) return s;
    await sleep(50);
  }
  return null;
};

async function buildRoom(n, prefix, opts = {}) {
  const hostP = await newPlayer(`${prefix}Host`);
  const room = await createRoom(hostP, { quick: true, public: true });
  const host = new Client(`${prefix}host`);
  host.player = hostP;
  const [hx, hz] = opts.home ?? clearCells(1, 320, 320)[0];
  const houseAt = clearArea("house", hx, hz, 0) ?? [hx, hz];
  const wallAt = clearCells(1, houseAt[0] + 12, houseAt[1])[0];
  const baseline = opts.baseline ?? [[houseAt[0], houseAt[1], "house", 0, 2, 200, 0, 0, hostP.pid], [wallAt[0], wallAt[1], "wood_wall", 0, 1, 100, 0, 0]];
  autoHost(host, baseline, opts.verdict);
  await host.join(room, hostP, packOf(opts.hostPack ?? PACK));
  const guests = [];
  for (let i = 0; i < n - 1; i++) {
    const c = new Client(`${prefix}G${i}`);
    const p = await newPlayer(`${prefix}G${i}`);
    c.player = p;
    await c.join(room, p, packOf(opts.packs?.[i] ?? PACK, 1));
    guests.push(c);
  }
  return { room, host, guests, all: [host, ...guests], baseline, houseAt, wallAt };
}

async function scenarioBuild(n) {
  const t0 = performance.now();
  const { host, guests, all, baseline } = await buildRoom(n, `B${n}`);
  const snaps = await Promise.all(all.map((c) => waitBs(c)));
  const ids = snaps.map((s) => (s?.b ?? []).map((r) => r[0]).join(","));
  check(`settlement_reaches_everyone_${n}`, snaps.every((s) => s && s.b.length === baseline.length) && ids.every((x) => x === ids[0]) && snaps[0].b[0][5] === 2 && snaps[0].b[0][9] === host.player.pid,
    `${snaps.filter(Boolean).length}/${n} have it (${baseline.length} buildings, ids ${ids[0]}, house level ${snaps[0]?.b?.[0]?.[5]}) in ${(performance.now() - t0).toFixed(0)} ms`);
  // Everyone builds a wall at once, each on their own tile: all done, all seen by everyone.
  const spots = clearCells(n, 420, 420, 4);
  await Promise.all(all.map((c, i) => standAt(c, spots[i][0], spots[i][1])));
  const b0 = all.map((c) => [c.bytesOut, c.bytesIn]);
  const lat = [];
  const tA = performance.now();
  const answers = await Promise.all(all.map(async (c, i) => {
    const s = performance.now();
    const a = await act(c, "b", { k: "wood_wall", c: spots[i], f: 0 });
    lat.push(performance.now() - s);
    return a;
  }));
  await sleep(400);
  const secs = (performance.now() - tA) / 1000;
  const newIds = answers.filter((a) => a?.ok).map((a) => a.id);
  const seen = all.map((c) => newIds.filter((id) => c.msgs.some((m) => m.t === "bd" && m.o === "a" && m.b[0] === id)).length);
  lat.sort((a, b) => a - b);
  check(`everyone_builds_at_once_${n}`, answers.every((a) => a?.ok === 1 && a.pay?.wood === 4) && new Set(newIds).size === n && seen.every((s) => s === n),
    `${answers.filter((a) => a?.ok).length}/${n} built (ids ${newIds.join(",")}); each saw ${seen.join(",")}; answer p50 ${lat[Math.floor(lat.length / 2)].toFixed(1)} ms, max ${lat[lat.length - 1].toFixed(1)} ms`);
  // Upgrades by everyone at once, then help: all see the work and the new levels.
  const ups = await Promise.all(all.map((c, i) => act(c, "u", { id: newIds[i] })));
  let finished = 0;
  for (let k = 0; k < 12 && finished < n; k++) {
    await Promise.all(all.map((c, i) => act(c, "h", { id: newIds[i] })));
    await sleep(320);
    finished = newIds.filter((id) => all.every((c) => c.msgs.some((m) => m.t === "bd" && m.o === "l" && m.id === id && m.lv === 2))).length;
  }
  check(`upgrades_and_help_${n}`, ups.every((u) => u?.ok === 1) && finished === n, `${ups.filter((u) => u?.ok).length}/${n} upgrades started; ${finished}/${n} finished at level 2, seen by all`);
  const up = all.map((c, i) => (c.bytesOut - b0[i][0]) / secs);
  const down = all.map((c, i) => (c.bytesIn - b0[i][1]) / secs);
  results.measurements[`build_${n}`] = {
    answer_ms: stats(lat), snapshot_bytes: JSON.stringify(snaps[0] ?? {}).length,
    per_player_bytes_per_s: { up: Math.round(up.reduce((a, b) => a + b, 0) / n), down: Math.round(down.reduce((a, b) => a + b, 0) / n) },
    seconds: +secs.toFixed(1), note: "a build, an upgrade and up to 12 helps each, in the window",
  };
  for (const c of all) c.close();
}

async function scenarioBuildRules() {
  const { room, host, guests, baseline } = await buildRoom(3, "BR", { packs: [PACK, { wood: 8, stone: 1 }] });
  const [a, poor] = guests;
  await Promise.all([host, a, poor].map((c) => waitBs(c)));
  const near = clearNear(14, 460, 460);
  const spots = near.cells;
  await Promise.all([host, a, poor].map((c) => standAt(c, near.at[0], near.at[1])));
  // Two players, the same tile, at once: one gets it.
  const both = await Promise.all([act(host, "b", { k: "wood_wall", c: spots[1] }), act(a, "b", { k: "wood_wall", c: spots[1] })]);
  check("same_tile_at_once", both.filter((x) => x?.ok === 1).length === 1 && both.some((x) => x?.ok === 0 && x.w === "taken"), JSON.stringify(both.map((x) => [x?.ok, x?.w])));
  // Not enough in the pack (the room's count, not the player's word): refused.
  const tooDear = await act(poor, "b", { k: "stone_wall", c: spots[2] });   // 3 stone, 1 wood: has 1 stone
  check("not_enough_refused", tooDear?.ok === 0 && tooDear.w === "not_enough", JSON.stringify(tooDear));
  await sleep(200);
  // Spending twice: 8 wood, three walls of 4 asked for at once: two built.
  // (sent 160 ms apart, before any answer: the cost is held from the request on)
  const asks = [];
  for (const i of [3, 4, 5]) {
    asks.push(act(poor, "b", { k: "wood_wall", c: spots[i] }));
    await sleep(160);
  }
  const three = await Promise.all(asks);
  const built = three.filter((x) => x?.ok === 1).length;
  check("no_double_spending", built === 2 && three[2]?.w === "not_enough", `8 wood, three walls of 4: ${three.map((x) => x?.ok ? "built" : x?.w).join(", ")}`);
  // The same request again: the same answer, charged once; an older one: refused.
  const r = ++bbR;
  const first = await act(a, "b", { k: "torch_post", c: spots[7] }, r);
  a.send({ v: 1, t: "bb", o: "b", r, k: "torch_post", c: spots[7] });
  const again = await a.wait((m) => m.t === "br" && m.r === r && m.again, 3000);
  await sleep(200);
  a.send({ v: 1, t: "bb", o: "b", r: 0, k: "torch_post", c: spots[8] });
  const old = await a.wait((m) => m.t === "br" && m.r === 0, 3000);
  const torches = host.msgs.filter((m) => m.t === "bd" && m.o === "a" && m.b[1] === "torch_post").length;
  check("repeat_and_replay", first?.ok === 1 && again?.id === first.id && old?.w === "old_request" && torches === 1, `first ${first?.ok}, again id ${again?.id}, old ${old?.w}, built ${torches}`);
  // Taking down: not someone else's (unless you're the host); your own, with the refund.
  const aWall = both.find((x) => x?.ok === 1);
  const builder = both[0]?.ok === 1 ? host : a;
  const other = builder === host ? a : host;
  const mine = await act(a, "b", { k: "wood_wall", c: spots[9] });
  await sleep(200);
  const notYours = await act(poor, "d", { id: mine.id });
  const hostTakes = await act(host, "d", { id: mine.id });
  const gone = (await Promise.all([host, a, poor].map((c) => c.wait((m) => m.t === "bd" && m.o === "x" && m.id === mine.id, 3000)))).every(Boolean);
  check("take_down_permissions", notYours?.w === "not_yours" && hostTakes?.ok === 1 && hostTakes.back?.wood === 4 && gone,
    `stranger: ${notYours?.w}; host: ${hostTakes?.ok} back ${JSON.stringify(hostTakes?.back)}; seen gone by all ${gone}`);
  void other; void aWall;
  // The host says no (its game: the slope, say): refused, the cost back.
  host.verdict = () => ({ ok: 0, w: "Too steep." });
  const steep = await act(a, "b", { k: "wood_wall", c: spots[10] });
  host.verdict = () => ({ ok: 1 });
  check("host_game_says_no", steep?.ok === 0 && steep.w === "Too steep.", JSON.stringify(steep));
  // Damage: from the host's game only, only down; patched up by anyone; destroyed at 0.
  const wallId = (await waitBs(a)).b.find((row) => row[1] === "wood_wall")[0];
  await standAt(a, baseline[1][0], baseline[1][1]);
  host.send({ v: 1, t: "bdm", h: [[wallId, 40]] });
  a.send({ v: 1, t: "bdm", h: [[wallId, 1]] });
  const dmg = await poor.wait((m) => m.t === "bd" && m.o === "h" && m.h[0][0] === wallId, 3000);
  const notHost = await a.wait((m) => m.t === "error" && m.code === "not_host", 3000);
  host.send({ v: 1, t: "bdm", h: [[wallId, 90]] });   // (up: ignored)
  await sleep(150);
  const fix = await act(a, "p", { id: wallId });
  const fixSeen = await poor.wait((m) => m.t === "bd" && m.o === "h" && m.h[0][0] === wallId && m.h[0][1] === 90, 3000);   // (40 + 40% of 100 + 10% for Mender 1)
  host.send({ v: 1, t: "bdm", h: [[wallId, 0]] });
  const destroyed = await poor.wait((m) => m.t === "bd" && m.o === "x" && m.id === wallId && m.ds === 1, 3000);
  const notThere = await act(a, "p", { id: wallId });
  check("damage_repair_destroy", dmg?.h[0][1] === 40 && !!notHost && fix?.ok === 1 && fix.pay?.wood === 1 && fix.hp === 90 && fixSeen && destroyed && notThere?.w === "gone",
    `damage seen ${dmg?.h[0][1]}; a guest's report ${notHost ? "refused" : "taken"}; patched to ${fix?.hp} for ${JSON.stringify(fix?.pay)}; destroyed seen ${!!destroyed}; then ${notThere?.w}`);
  // The host's "builders" setting: host only. Guests can't build or improve; they can still help.
  host.send({ v: 1, t: "set", bm: 1 });
  await host.wait((m) => m.t === "lobby" && m.bm === 1, 3000);
  const hostOnly = await act(a, "b", { k: "wood_wall", c: spots[11] });
  await standAt(a, near.at[0], near.at[1]);
  const helpOk = await act(a, "p", { id: first.id });   // (the torch post: not damaged, but not refused as host-only)
  check("host_only_setting", hostOnly?.w === "host_only" && helpOk?.w === "not_damaged", `build: ${hostOnly?.w}; patching up still allowed (${helpOk?.ok ? "done" : helpOk?.w})`);
  host.send({ v: 1, t: "set", bm: 0 });
  await sleep(200);
  // Disconnected during construction: the work carries on; back in, the settlement as it is.
  const spot = clearCells(1, 560, 560)[0];
  await standAt(a, spot[0], spot[1]);
  await standAt(poor, spot[0], spot[1]);
  const w = await act(a, "b", { k: "wood_wall", c: spot });
  const u = await act(a, "u", { id: w.id });
  a.close();
  await sleep(300);
  for (let k = 0; k < 11; k++) {
    await act(poor, "h", { id: w.id });
    await sleep(330);
  }
  const back = new Client("BRback");
  await back.join(room, a.player, packOf(PACK, 1));
  const snap = await waitBs(back);
  const row = snap?.b.find((x) => x[0] === w.id);
  const hostSnap = (await waitBs(host));
  check("away_during_construction", u?.ok === 1 && row?.[5] === 2 && row?.[7] === 0, `upgrade ${u?.ok}; on return: level ${row?.[5]}, work to ${row?.[7]}; the settlement has ${snap?.b.length} buildings (${hostSnap?.b.length} at the host's join)`);
  // Kicked: their requests stop.
  host.send({ v: 1, t: "kick", n: poor.msgs.find((m) => m.t === "welcome")?.you?.n });
  await poor.closedOrBye();
  check("kicked_cant_build", !!poor.closed || poor.msgs.some((m) => m.t === "bye"), "closed after the kick");
  // The host away: building waits for its game (refused); upgrades and patching up go on.
  host.close();
  await sleep(400);
  await standAt(back, near.at[0], near.at[1]);
  const hostAway = await act(back, "b", { k: "wood_wall", c: spots[12] });
  await standAt(back, spot[0], spot[1]);
  const upAway = await act(back, "u", { id: w.id });
  check("host_away_building_refused", hostAway?.w === "host_away" && upAway?.ok === 1, `build: ${hostAway?.w}; upgrade to level 3 meanwhile: ${upAway?.ok ? "started" : upAway?.w}`);
  back.close();
}

// Persistence across a room restart (the Durable Object's storage): part 1 builds
// and writes what it expects; the server is restarted; part 2 joins again and checks.
const PERSIST = "/tmp/claude-0/-home-user/ee76dee7-bf47-5776-9b2c-053c2f94adc9/scratchpad/mp6/persist.json";
async function scenarioPersist1() {
  const { room, host, guests, all } = await buildRoom(2, "BP");
  await Promise.all(all.map((c) => waitBs(c)));
  const spot = clearCells(1, 600, 600)[0];
  await standAt(guests[0], spot[0], spot[1]);
  const w = await act(guests[0], "b", { k: "wood_wall", c: spot });
  await act(guests[0], "u", { id: w.id });
  const snap = await waitBs(host);
  await sleep(300);
  writeFileSync(PERSIST, JSON.stringify({ room, host: host.player, guest: guests[0].player, wall: w.id, count: snap.b.length + 1, invite: invites[room] }));
  check("persist_part1", w?.ok === 1, `room ${room}: ${snap.b.length + 1} buildings, wall ${w.id} under work`);
  for (const c of all) c.close();
}

async function scenarioPersist2() {
  const p = JSON.parse(readFileSync(PERSIST, "utf8"));
  invites[p.room] = p.invite;
  const g = new Client("BPg");
  const welcome = await g.join(p.room, p.guest, packOf(PACK, 1));
  const snap = await waitBs(g);
  const wall = snap?.b.find((r) => r[0] === p.wall);
  check("persist_after_restart", welcome?.t === "welcome" && snap?.b.length === p.count && wall?.[7] === 2,
    `${welcome?.t}; ${snap?.b.length}/${p.count} buildings back; the wall's work to level ${wall?.[7]} (${wall?.[8]} s left)`);
  g.close();
}

// ---------- MP8: persistent worlds ----------
// Against a local server whose Turso is scripts/dev-db.mjs (--db its URL), with
// short timings so rooms empty and save quickly:
//   wrangler dev ... --var TURSO_DATABASE_URL:http://127.0.0.1:8799 --var MP_EMPTY_ROOM_MS:3000
//     --var MP_GRACE_MS:3000 --var MP_WORLD_SAVE_MS:2000 --var MP_WORLD_RETRY_MS:1000
//   node scripts/mp-load-test.mjs --url ... --secret ... --worlds --db http://127.0.0.1:8799
// Players are real accounts (POST /api/players, in that test database): worlds
// belong to accounts. Their tickets are signed here, as everywhere in this file.

async function acct(name) {
  const r = await fetch(`${BASE}/api/players`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ name }) });
  const p = await r.json();
  return { pid: p.id, name, token: p.token };
}

async function api(method, path, who, body) {
  const r = await fetch(`${BASE}${path}`, { method, headers: { "Content-Type": "application/json", ...(who ? { Authorization: `Bearer ${who.token}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body) });
  let data = {};
  try {
    data = await r.json();
  } catch {}
  return { status: r.status, data };
}

async function newWorld(owner, name = "Test world") {
  return (await api("POST", "/api/mp/worlds", owner, { name })).data.world;
}

async function openWorld(owner, id, body = { quick: true }) {
  const r = await api("POST", `/api/mp/worlds/${id}/open`, owner, body);
  if (r.data.invite) invites[r.data.room] = r.data.invite.split("-")[1];
  return r;
}

async function dbSql(sql, args = []) {
  const r = await fetch(`${DB}/_sql`, { method: "POST", body: JSON.stringify({ sql, args }) });
  return r.json();
}
const dbFail = (f) => fetch(`${DB}/_fail`, { method: "POST", body: JSON.stringify(f) });
const dbStats = async () => (await fetch(`${DB}/_stats`)).json();
const worldRow = async (id) => (await dbSql("SELECT id, version, saved_at, room, lease_until, state, state_hash, state_size FROM worlds WHERE id = ?", [id])).rows?.[0];

// Until the world's row says `pred` (polled), or null.
async function rowWhen(id, pred, ms = 20000) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    const r = await worldRow(id);
    if (r && pred(r)) return r;
    await sleep(250);
  }
  return null;
}

// The latest whole shared-world snapshot (ps) a client has.
const psOf = (c) => {
  const last = [...c.msgs].reverse().find((m) => m.t === "ps");
  if (!last) return null;
  const parts = c.msgs.filter((m) => m.t === "ps" && m.s === last.s).sort((a, b) => a.i - b.i);
  if (parts.length < last.of) return null;
  return JSON.parse(parts.map((m) => m.d).join(""));
};
async function waitPs(c, ms = 5000) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    const s = psOf(c);
    if (s) return s;
    await sleep(50);
  }
  return null;
}

// Joins a world's room as a game would: answers the room's building checks,
// waits for the world (wi, ps, bs) and says what it loaded (wk).
async function worldJoin(room, player, name, opts = {}) {
  const c = new Client(name);
  c.player = player;
  autoHost(c, []);
  const w = await c.join(room, player, packOf(opts.pack ?? PACK, opts.m ?? 0));
  if (w?.t !== "welcome") return { c, w };
  const wi = await c.wait((m) => m.t === "wi", 5000);
  const ps = await waitPs(c);
  const bs = await waitBs(c);
  if (opts.ack !== false && wi) {
    c.send({ v: 1, t: "wk", wv: wi.wv, np: ps?.p?.length ?? -1, nb: bs?.b?.length ?? -1 });
    c.wko = await c.wait((m) => m.t === "wko", 5000);
  }
  return { c, w, wi, ps, bs, wko: c.wko };
}

// Fells n trees (one strike each: a tree in three) and builds a wall: the world changes.
async function changeWorld(c, trees, wallNear) {
  const got = [];
  for (const [x, z] of trees) {
    await standAt(c, x, z);
    got.push(await strikeOf(c, x, z));
  }
  let wall = null;
  if (wallNear) {
    const spot = clearCells(1, wallNear[0], wallNear[1])[0];
    await standAt(c, spot[0], spot[1]);
    wall = await act(c, "b", { k: "wood_wall", c: spot });
  }
  return { got, wall };
}

const hasProp = (state, x, z) => (state?.props ?? []).some((r) => r[0] === z * WORLD_SIZE + x);

async function scenarioWorldBasic() {
  const owner = await acct("WOwner");
  const other = await acct("WOther");
  const t0 = performance.now();
  const w = await newWorld(owner, "Ann's hold");
  const mine = (await api("GET", "/api/mp/worlds", owner)).data.worlds ?? [];
  const theirs = (await api("GET", "/api/mp/worlds", other)).data.worlds ?? [];
  check("world_created", /^w_[0-9a-f]{16}$/.test(w?.id ?? "") && w.seed === 20261119 && mine.length === 1 && mine[0].id === w.id && theirs.length === 0,
    `${w?.id} seed ${w?.seed}; listed for its owner (${mine.length}), not for others (${theirs.length})`);
  const o = await openWorld(owner, w.id);
  const openMs = performance.now() - t0;
  const row = await worldRow(w.id);
  check("world_opened_holds_lease", o.status === 200 && o.data.live === false && row?.room === o.data.room && Number(row.lease_until) > Date.now(),
    `${o.status} room ${o.data.room}; the row's lease is that room's for ${Math.round((Number(row?.lease_until) - Date.now()) / 1000)} s`);
  const j = await worldJoin(o.data.room, owner, "WOh");
  const asked = j.c.msgs.some((m) => m.t === "wq" || m.t === "bwq");
  check("new_world_is_pristine_and_shared", j.wi?.seed === 20261119 && j.wi.wv === 0 && j.ps?.p?.length === 0 && j.bs?.b?.length === 0 && !asked && j.wko && !j.wko.bad,
    `wi ${JSON.stringify({ seed: j.wi?.seed, wv: j.wi?.wv, np: j.wi?.np, nb: j.wi?.nb })}; host asked for its own world: ${asked}; ack ${JSON.stringify(j.wko)}`);
  // A game never sends its own world or settlement over a world's.
  j.c.send({ v: 1, t: "pw", s: 1, i: 0, of: 1, d: JSON.stringify({ p: [[100, 100, 0, 0, 0]], lo: [] }) });
  j.c.send({ v: 1, t: "bw", s: 1, i: 0, of: 1, d: JSON.stringify({ b: [[300, 300, "house", 0, 1, 100, 0, 0]] }) });
  const refused = await j.c.wait((m) => m.t === "error" && m.code === "world_room", 3000);
  await sleep(400);
  const refused2 = j.c.msgs.filter((m) => m.t === "error" && m.code === "world_room").length;
  check("client_world_snapshot_refused", !!refused && refused2 === 2, `${refused2} of 2 refused (world_room)`);
  // Opened again while it's live: the same room.
  const again = await openWorld(owner, w.id);
  check("open_live_world_same_room", again.data.live === true && again.data.room === o.data.room, JSON.stringify(again.data));
  results.measurements.world_open_ms = Math.round(openMs);
  j.c.send({ v: 1, t: "leave" });
  j.c.close();
  const freed = await rowWhen(w.id, (r) => r.room === null, 30000);
  check("empty_world_room_lets_go", !!freed, freed ? `released; version ${freed.version}` : "still held");
}

// A world changed, everyone leaves, it's opened again later: as it was.
async function scenarioWorldCycle() {
  const owner = await acct("WCOwner");
  const guestP = await acct("WCGuest");
  const w = await newWorld(owner, "Cycle");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WCh");
  const g = await worldJoin(o.data.room, guestP, "WCg", { m: 1 });
  const trees = findProps("tree", 3);
  const place = clearCells(1, 520, 520)[0];
  const ch = await changeWorld(g.c, trees, place);
  check("world_changes_made", ch.got.every((a) => a?.ok === 1) && ch.wall?.ok === 1, `${ch.got.filter((a) => a?.ok).length}/3 strikes, wall ${JSON.stringify(ch.wall)}`);
  // Saved while they play (not every change: within MP_WORLD_SAVE_MS).
  const t0 = Date.now();
  const has = (r) => {
    const s = r?.state ? JSON.parse(r.state) : null;
    return !!s && trees.every(([x, z]) => hasProp(s, x, z)) && s.b?.length === 1;
  };
  const row = await rowWhen(w.id, has, 15000);
  const st = row?.state ? JSON.parse(row.state) : null;
  const told = h.c.msgs.filter((m) => m.t === "wsv" && !m.err).length;
  check("world_saved_while_playing", !!row && told >= 1,
    `in the row within ${Date.now() - t0} ms of the last change (saves every MP_WORLD_SAVE_MS while changed): version ${row?.version}, ${st?.props?.length} changed cells, ${st?.b?.length} buildings, ${row?.state_size} bytes; players told of ${told} saves (wsv)`);
  results.measurements.world_state_bytes_small = Number(row?.state_size ?? 0);
  // One more change, and everyone leaves at once: the room saves before it goes.
  const late = findProps("rock", 1)[0];
  await standAt(g.c, late[0], late[1]);
  const lr = await strikeOf(g.c, late[0], late[1]);
  for (const c of [h.c, g.c]) {
    c.send({ v: 1, t: "leave" });
    c.close();
  }
  const freed = await rowWhen(w.id, (r) => r.room === null, 30000);
  const fst = freed?.state ? JSON.parse(freed.state) : null;
  check("all_leave_world_saved_then_freed", lr?.ok === 1 && !!freed && hasProp(fst, late[0], late[1]) && Number(freed.version) > Number(row.version),
    `the last change (a rock) ${lr?.ok ? "made" : "refused"}; freed ${!!freed} at version ${freed?.version}; the rock in it: ${hasProp(fst, late[0], late[1])}`);
  // Later: opened again (a new room), the guest comes back without an invitation (a member now).
  const listed = (await api("GET", "/api/mp/worlds", guestP)).data.worlds ?? [];
  const o2 = await openWorld(owner, w.id);
  delete invites[o2.data.room];
  const h2 = await worldJoin(o2.data.room, owner, "WCh2");
  const g2 = await worldJoin(o2.data.room, guestP, "WCg2");
  const felled = trees.every(([x, z]) => g2.ps?.p?.some((r) => r[0] === x && r[1] === z)) && g2.ps?.p?.some((r) => r[0] === late[0] && r[1] === late[1]);
  const wallBack = g2.bs?.b?.length === 1 && g2.bs.b[0][1] === "wood_wall";
  check("world_restored_on_reopen", o2.data.room !== o.data.room && g2.w?.t === "welcome" && felled && wallBack && g2.wi?.wv === Number(freed?.version) && g2.wko && !g2.wko.bad && h2.wko && !h2.wko.bad,
    `new room ${o2.data.room}; the guest (listed: ${listed.length}) in without an invitation: ${g2.w?.t}; felled trees and rock back: ${felled}; wall back: ${wallBack}; version ${g2.wi?.wv}; both games' loads confirmed: ${!!g2.wko && !g2.wko.bad && !!h2.wko && !h2.wko.bad}`);
  // The felled trees can't be gathered twice across sessions (the room has them as stumps).
  await standAt(g2.c, trees[0][0], trees[0][1]);
  for (const c of [h2.c, g2.c]) {
    c.send({ v: 1, t: "leave" });
    c.close();
  }
  await rowWhen(w.id, (r) => r.room === null, 30000);
}

// n players in one world; it's left, opened again, they all come back and load the same.
async function scenarioWorldPlayers(n) {
  const owner = await acct(`WP${n}Owner`);
  const w = await newWorld(owner, `Party of ${n}`);
  const o = await openWorld(owner, w.id);
  const host = await worldJoin(o.data.room, owner, `WP${n}h`);
  const guests = [];
  for (let i = 0; i < n - 1; i++) guests.push(await worldJoin(o.data.room, await acct(`WP${n}g${i}`), `WP${n}g${i}`, { m: 1 }));
  const all = [host, ...guests];
  // Each player fells a tree of their own, all at once.
  const trees = findProps("tree", n);
  await Promise.all(all.map((j, i) => standAt(j.c, trees[i][0], trees[i][1])));
  const got = await Promise.all(all.map((j, i) => strikeOf(j.c, trees[i][0], trees[i][1])));
  await sleep(500);
  for (const j of all) {
    j.c.send({ v: 1, t: "leave" });
    j.c.close();
  }
  const freed = await rowWhen(w.id, (r) => r.room === null, 30000);
  const o2 = await openWorld(owner, w.id);
  delete invites[o2.data.room];
  const t0 = performance.now();
  const back = [await worldJoin(o2.data.room, owner, `WP${n}h2`)];
  for (const j of guests) back.push(await worldJoin(o2.data.room, j.c.player, `${j.c.name}b`));
  const ms = performance.now() - t0;
  const same = back.every((b) => b.ps && trees.every(([x, z]) => b.ps.p.some((r) => r[0] === x && r[1] === z)));
  const acks = back.filter((b) => b.wko && !b.wko.bad).length;
  check(`world_players_${n}`, got.every((a) => a?.ok === 1) && !!freed && back.every((b) => b.w?.t === "welcome") && same && acks === n,
    `${n} strikes at once: ${got.filter((a) => a?.ok).length} ok; saved and freed: ${!!freed}; reopened: ${back.filter((b) => b.w?.t === "welcome").length}/${n} back in ${ms.toFixed(0)} ms, all with the ${n} felled trees: ${same}; loads confirmed (wk): ${acks}/${n}`);
  results.measurements[`world_rejoin_${n}`] = { all_back_ms: Math.round(ms), snapshot_bytes: JSON.stringify(back[0].ps ?? {}).length };
  for (const b of back) {
    b.c.send({ v: 1, t: "leave" });
    b.c.close();
  }
  await rowWhen(w.id, (r) => r.room === null, 30000);
}

// Someone else's newer save (a stale room): this room's save changes nothing, and it says so.
async function scenarioWorldStale() {
  const owner = await acct("WSOwner");
  const w = await newWorld(owner, "Stale");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WSh");
  await changeWorld(h.c, findProps("tree", 1));
  await h.c.wait((m) => m.t === "wsv" && !m.err, 15000);
  const before = await worldRow(w.id);
  // Another writer moves the world on (as a second room or a restore would).
  await dbSql("UPDATE worlds SET version = version + 5, state = ?, state_hash = 'other' WHERE id = ?", ['{"f":1,"props":[],"b":[]}', w.id]);
  await changeWorld(h.c, [findProps("tree", 2)[1]]);
  const told = await h.c.wait((m) => m.t === "wsv" && m.err === "conflict", 15000);
  const after = await worldRow(w.id);
  check("stale_save_rejected", !!told && after.state_hash === "other" && Number(after.version) === Number(before.version) + 5,
    `the room was told: ${JSON.stringify(told)}; the newer row kept (version ${after.version}, its state untouched: ${after.state_hash === "other"})`);
  h.c.send({ v: 1, t: "leave" });
  h.c.close();
  const freed = await rowWhen(w.id, (r) => r.room === null, 30000);
  check("stale_room_still_lets_go", !!freed && freed.state_hash === "other", `freed ${!!freed}; still the newer state: ${freed?.state_hash === "other"}`);
}

// A save that went through but whose answer was lost: tried again, known as done, applied once.
async function scenarioWorldDrop() {
  const owner = await acct("WDOwner");
  const w = await newWorld(owner, "Dropped");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WDh");
  await h.c.wait((m) => m.t === "wsv" && !m.err, 15000);   // (a new world's first save, if it comes)
  await sleep(500);
  const v0 = Number((await worldRow(w.id)).version);
  const mark = h.c.msgs.length;
  await dbFail({ mode: "drop", n: 1 });
  const s0 = await dbStats();
  await changeWorld(h.c, findProps("tree", 1));
  const after = (pred) => h.c.wait((m) => h.c.msgs.indexOf(m) >= mark && pred(m), 20000);
  const retry = await after((m) => m.t === "wsv" && m.err === "retrying");
  const ok = await after((m) => m.t === "wsv" && !m.err);
  const row = await worldRow(w.id);
  const s1 = await dbStats();
  // The lost save is stored (v0+1). The retry is a new snapshot (the clock moved on): if it's
  // the same text it's known by its hash (v0+1); if not, the room sees the stored version is
  // its own lost save and saves the new state over it (v0+2). Never a conflict, never stopped.
  const conflict = h.c.msgs.some((m, i) => i >= mark && m.t === "wsv" && ["conflict", "lease_lost"].includes(m.err));
  const tree = findProps("tree", 1)[0];
  check("interrupted_save_applied_once", !!retry && !!ok && !conflict && [v0 + 1, v0 + 2].includes(ok.v) && Number(row.version) === ok.v
    && hasProp(JSON.parse(row.state ?? "{}"), tree[0], tree[1]) && s1.dropped - s0.dropped === 1,
    `answer lost once (${s1.dropped - s0.dropped}); the room retried, recognised its lost save and carried on (no conflict: ${!conflict}); told version ${ok?.v}; the row: version ${v0} -> ${row?.version}, with the change`);
  // Another change: saved over it normally.
  await changeWorld(h.c, [findProps("tree", 2)[1]]);
  const ok2 = await h.c.wait((m) => m.t === "wsv" && !m.err && m.v > (ok?.v ?? 0), 15000);
  check("saves_carry_on_after_lost_answer", !!ok2, `next save version ${ok2?.v}`);
  h.c.send({ v: 1, t: "leave" });
  h.c.close();
  await rowWhen(w.id, (r) => r.room === null, 30000);
}

// The database failing: saves are tried again with growing gaps; nothing is lost;
// the room doesn't go until its world is saved; opening fails cleanly.
async function scenarioWorldDbErrors() {
  const owner = await acct("WEOwner");
  const w = await newWorld(owner, "Flaky");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WEh");
  await dbFail({ mode: "error", n: 3 });
  const trees = findProps("tree", 2);
  await changeWorld(h.c, [trees[0]]);
  const t0 = Date.now();
  const ok = await h.c.wait((m) => m.t === "wsv" && !m.err, 30000);
  const retries = h.c.msgs.filter((m) => m.t === "wsv" && m.err === "retrying").length;
  const row = await worldRow(w.id);
  check("db_errors_retried_then_saved", !!ok && retries >= 1 && hasProp(JSON.parse(row.state ?? "{}"), trees[0][0], trees[0][1]),
    `told of the trouble ${retries}x; saved after ${Date.now() - t0} ms (3 failures, backoff from MP_WORLD_RETRY_MS)`);
  // The database down as everyone leaves: the room stays (its world unsaved) until it's back.
  await changeWorld(h.c, [trees[1]]);
  await dbFail({ mode: "error", n: 1000 });
  h.c.send({ v: 1, t: "leave" });
  h.c.close();
  await sleep(9000);
  const held = await worldRow(w.id);
  await dbFail({ mode: "off" });
  const freed = await rowWhen(w.id, (r) => r.room === null, 40000);
  check("room_waits_for_db_before_going", held?.room === o.data.room && !!freed && hasProp(JSON.parse(freed.state ?? "{}"), trees[1][0], trees[1][1]),
    `with the database down 9 s after everyone left: still held by its room (${held?.room === o.data.room}); once it was back: saved with the last change and freed (${!!freed})`);
  // Opening while the database is down: a clean error, no room left holding it.
  await dbFail({ mode: "error", n: 1 });
  const bad = await openWorld(owner, w.id);
  await dbFail({ mode: "off" });
  const row2 = await worldRow(w.id);
  check("open_with_db_down_fails_cleanly", bad.status >= 500 && row2.room === null, `${bad.status} ${JSON.stringify(bad.data)}; lease ${row2.room}`);
}

async function scenarioWorldAccess() {
  const owner = await acct("WAOwner");
  const stranger = await acct("WAStranger");
  const w = await newWorld(owner, "Private");
  const w2 = await newWorld(stranger, "Theirs");
  const notOwner = await openWorld(stranger, w.id);
  const noAuth = await api("POST", `/api/mp/worlds/${w.id}/open`, null, {});
  check("open_world_owner_only", notOwner.status === 403 && noAuth.status === 401, `stranger ${notOwner.status} ${notOwner.data.error}; nobody ${noAuth.status}`);
  const o = await openWorld(owner, w.id, {});   // (a lobby, private)
  const inv = invites[o.data.room];
  delete invites[o.data.room];
  const h = await worldJoin(o.data.room, owner, "WAh");
  const s = new Client("WAs");
  const sw = await s.join(o.data.room, stranger);
  check("world_room_needs_invite_for_strangers", h.w?.t === "welcome" && sw?.t === "error" && sw.code === "bad_invite", `owner ${h.w?.t}; stranger ${sw?.t} ${sw?.code}`);
  s.close();
  invites[o.data.room] = inv;
  // A ticket for another room (another world's) is refused there.
  const o2 = await openWorld(stranger, w2.id);
  const x = new Client("WAx");
  await x.open(o.data.room);
  x.send({ v: 1, t: "auth", ticket: await ticketFor(stranger, o2.data.room) });
  const xw = await x.wait((m) => m.t === "welcome" || m.t === "error");
  check("no_cross_world_ticket", xw?.t === "error", `${xw?.t} ${xw?.code}`);
  x.close();
  for (const c of [h.c]) {
    c.send({ v: 1, t: "leave" });
    c.close();
  }
  await rowWhen(w.id, (r) => r.room === null, 30000);
  await rowWhen(w2.id, (r) => r.room === null, 30000);
}

// A world opened as a lobby (not started at once): its world reaches everyone when the host starts.
async function scenarioWorldLobby() {
  const owner = await acct("WLOwner");
  const g = await acct("WLGuest");
  const w = await newWorld(owner, "Lobby first");
  const o1 = await openWorld(owner, w.id);
  const h1 = await worldJoin(o1.data.room, owner, "WLh1");
  await changeWorld(h1.c, findProps("tree", 1));
  h1.c.send({ v: 1, t: "leave" });
  h1.c.close();
  await rowWhen(w.id, (r) => r.room === null, 30000);
  const o = await openWorld(owner, w.id, {});
  const h = new Client("WLh");
  autoHost(h, []);
  const hw = await h.join(o.data.room, owner, packOf(PACK, 0));
  const gc = new Client("WLg");
  autoHost(gc, []);
  const gw = await gc.join(o.data.room, g, packOf(PACK, 1));
  const lob = await lobbyWhere(gc, (l) => l.world?.id === w.id, 5000);
  const early = [h, gc].some((c) => c.msgs.some((m) => m.t === "wi" || m.t === "ps"));
  gc.send({ v: 1, t: "rd", r: 1 });
  await lobbyWhere(h, (l) => l.members?.some((m) => m.ready), 5000);
  h.send({ v: 1, t: "go", id: 1 });
  const got = await Promise.all([h, gc].map(async (c) => ({ wi: await c.wait((m) => m.t === "wi", 5000), ps: await waitPs(c), bs: await waitBs(c), tm: await c.wait((m) => m.t === "tm", 5000) })));
  const tree = findProps("tree", 1)[0];
  check("world_lobby_start_sends_world", hw?.t === "welcome" && gw?.t === "welcome" && !!lob && !early
    && got.every((x) => x.wi && x.ps?.p?.some((r) => r[0] === tree[0] && r[1] === tree[1]) && x.bs && x.tm),
    `lobby names the world: ${!!lob}; nothing sent before the start: ${!early}; after it, host and guest each have the world (wi, ps with the felled tree, bs, the world's time): ${got.map((x) => !!(x.wi && x.ps && x.bs && x.tm)).join(",")}`);
  for (const c of [h, gc]) {
    c.send({ v: 1, t: "leave" });
    c.close();
  }
  await rowWhen(w.id, (r) => r.room === null, 30000);
}

// The host leaves; another player becomes host; the world goes on saving (no one's game holds it).
async function scenarioWorldHost() {
  const owner = await acct("WHOwner");
  const g = await acct("WHGuest");
  const w = await newWorld(owner, "Hand-over");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WHh");
  const gj = await worldJoin(o.data.room, g, "WHg", { m: 1 });
  h.c.send({ v: 1, t: "leave" });
  h.c.close();
  const lob = await lobbyWhere(gj.c, (l) => l.host?.id === g.pid, 8000);
  const asked = gj.c.msgs.some((m) => m.t === "wq" || m.t === "bwq");
  await changeWorld(gj.c, findProps("tree", 1));
  const saved = await gj.c.wait((m) => m.t === "wsv" && !m.err, 15000);
  check("host_leaves_world_carries_on", !!lob && !asked && !!saved, `new host ${lob?.host?.name}; the new host's game asked for its own world: ${asked}; saved after: v${saved?.v}`);
  gj.c.send({ v: 1, t: "leave" });
  gj.c.close();
  await rowWhen(w.id, (r) => r.room === null, 30000);
}

// The host closes the lobby: the world is saved, then the room goes.
async function scenarioWorldClose() {
  const owner = await acct("WXOwner");
  const w = await newWorld(owner, "Closed");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WXh");
  const tree = findProps("tree", 1)[0];
  await changeWorld(h.c, [tree]);
  h.c.send({ v: 1, t: "close", id: 1 });
  const freed = await rowWhen(w.id, (r) => r.room === null, 20000);
  const late = new Client("WXl");
  const lw = await late.join(o.data.room, owner);
  check("close_saves_world_first", !!freed && hasProp(JSON.parse(freed.state ?? "{}"), tree[0], tree[1]) && lw?.t === "error",
    `freed with the change: ${!!freed}; joining the closed room afterwards: ${lw?.t} ${lw?.code}`);
  late.close();
}

// A room restart (the server stopped between part 1 and part 2): the change made
// just before is in the room's own storage, saved when it wakes; nobody's lost.
const WPERSIST = "/tmp/claude-0/-home-user/ee76dee7-bf47-5776-9b2c-053c2f94adc9/scratchpad/mp8/wpersist.json";
async function scenarioWorldRestart1() {
  const owner = await acct("WROwner");
  const w = await newWorld(owner, "Restarted");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WRh");
  const trees = findProps("tree", 1);
  await dbFail({ mode: "error", n: 1000 });   // (so the change can't be saved before the restart)
  const ch = await changeWorld(h.c, trees);
  await sleep(500);
  const row = await worldRow(w.id);
  writeFileSync(WPERSIST, JSON.stringify({ id: w.id, owner, room: o.data.room, tree: trees[0], version: Number(row.version) }));
  check("restart_part1", ch.got[0]?.ok === 1 && !hasProp(JSON.parse(row.state ?? "{}"), trees[0][0], trees[0][1]), `changed, not yet saved (version ${row.version})`);
  h.c.close();
}

async function scenarioWorldRestart2() {
  const p = JSON.parse(readFileSync(WPERSIST, "utf8"));
  await dbFail({ mode: "off" });
  // The restarted room wakes by its own alarm: its players are gone (their grace
  // ran out), so it saves what it had (the change never saved before) and lets go.
  const freed = await rowWhen(p.id, (r) => r.room === null, 60000);
  const saved = hasProp(JSON.parse(freed?.state ?? "{}"), p.tree[0], p.tree[1]);
  // Opened again: the change is there.
  const o = await openWorld(p.owner, p.id);
  const back = await worldJoin(o.data.room, p.owner, "WRh2");
  const felled = back.ps?.p?.some((r) => r[0] === p.tree[0] && r[1] === p.tree[1]);
  check("restart_change_kept_and_saved", !!freed && saved && back.w?.t === "welcome" && felled,
    `after the restart the room saved its unsaved change and let go: ${!!freed && saved} (version ${p.version} -> ${freed?.version}); reopened, the change is there: ${felled}`);
  back.c.send({ v: 1, t: "leave" });
  back.c.close();
  await rowWhen(p.id, (r) => r.room === null, 30000);
}

// ---------- MP9: security fixes ----------

// A host's game answering a chest move: never more than the guest asked; an answer to nothing dropped.
async function scenarioChestAnswers() {
  const hostP = await newPlayer("CHHost");
  const room = await createRoom(hostP, { quick: true });
  const host = new Client("CHh");
  await host.join(room, hostP);
  const a = new Client("CHa");
  const aw = await a.join(room, await newPlayer("CHa"));
  a.send({ v: 1, t: "cq", o: "take", c: [500, 500], k: "wood", a: 5, r: 21 });
  const cq = await host.wait((m) => m.t === "cq" && m.r === 21);
  host.send({ v: 1, t: "ca", to: cq?.n ?? 0, r: 21, ok: 1, a: 99999 });
  const ca = await a.wait((m) => m.t === "ca" && m.r === 21);
  host.send({ v: 1, t: "ca", to: aw.you.n, r: 22, ok: 1, a: 500 });   // (nothing asked)
  const stray = await a.wait((m) => m.t === "ca" && m.r === 22, 1500);
  check("chest_answer_capped_and_unasked_dropped", ca?.ok === 1 && ca.a === 5 && !stray,
    `asked 5, the host's game said 99999: the guest got ${ca?.a}; an answer to nothing reached the guest: ${!!stray}`);
  for (const c of [host, a]) c.close();
}

// One account making rooms as fast as it can: refused after ROOMS_PER_WINDOW.
async function scenarioRoomLimit() {
  const p = await newPlayer("RLimit");
  const codes = [];
  let refused = null;
  for (let i = 0; i < 14; i++) {
    const r = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ticket: await ticketFor(p), quick: true }) });
    const d = await r.json();
    if (r.status === 201) codes.push(d.room);
    else if (!refused) refused = { status: r.status, ...d, at: i + 1 };
  }
  const other = await fetch(`${BASE}/api/mp/rooms`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ticket: await ticketFor(await newPlayer("RLother")), quick: true }) });
  check("room_creation_limited_per_account", codes.length === 12 && refused?.status === 429 && refused.error === "too_many_rooms" && other.status === 201,
    `${codes.length} rooms made, then ${refused?.status} ${refused?.error} (retry in ${refused?.retry_after} s) at the ${refused?.at}th; another account: ${other.status}`);
}

// MP9 in worlds: the owner can't be removed; a removed member needs an invitation again;
// a host's chests snapshot is checked before the world keeps it.
async function scenarioWorldKickAndItems() {
  const owner = await acct("WKOwner");
  const g = await acct("WKGuest");
  const w = await newWorld(owner, "Kicks");
  const o = await openWorld(owner, w.id);
  const h = await worldJoin(o.data.room, owner, "WKh");
  const gj = await worldJoin(o.data.room, g, "WKg", { m: 1 });
  // A hand-over, then the new host tries to remove the owner.
  h.c.send({ v: 1, t: "host", n: gj.w.you.n, id: 1 });
  await lobbyWhere(gj.c, (l) => l.host?.id === g.pid, 5000);
  gj.c.send({ v: 1, t: "kick", n: h.w.you.n, id: 2 });
  const no = await gj.c.wait((m) => m.t === "error" && m.ref === 2, 4000);
  h.c.send({ v: 1, t: "host", n: 0, id: 3 });   // (nothing: only the host can)
  gj.c.send({ v: 1, t: "host", n: h.w.you.n, id: 4 });
  await lobbyWhere(h.c, (l) => l.host?.id === owner.pid, 5000);
  // The chests: junk refused; a snapshot of the room's own building kept.
  const spot = clearCells(1, 560, 560)[0];
  await standAt(h.c, spot[0], spot[1]);
  const built = await act(h.c, "b", { k: "chest", c: spot });
  // A good snapshot (in two chunks), then a malformed one: the bad one is refused, never
  // reaches the guest, and leaves the good one as kept (and saved).
  const fine = JSON.stringify({ items: { [`${spot[0]},${spot[1]}`]: { wood: 7 } }, growth: {} });
  const half = Math.ceil(fine.length / 2);
  h.c.send({ v: 1, t: "wd", s: 2, i: 0, of: 2, d: fine.slice(0, half) });
  h.c.send({ v: 1, t: "wd", s: 2, i: 1, of: 2, d: fine.slice(half) });
  const goodSeen = await gj.c.wait((m) => m.t === "wd" && m.s === 2 && m.i === 1, 4000);
  const junk = JSON.stringify({ items: { [`${spot[0]},${spot[1]}`]: { wood: -5, "<b>": 1 } }, extra: 1 });
  h.c.send({ v: 1, t: "wd", s: 3, i: 0, of: 1, d: junk });
  const bad = await h.c.wait((m) => m.t === "error" && m.code === "bad_world", 4000);
  await sleep(500);
  const badSeen = gj.c.msgs.some((m) => m.t === "wd" && m.s === 3);
  const refusedAgain = h.c.msgs.filter((m) => m.t === "error" && m.code === "bad_world").length;
  check("world_owner_not_removable_items_checked", no?.code === "bad_target" && built?.ok === 1 && !!goodSeen && !!bad && !badSeen && refusedAgain === 1,
    `the new host removing the owner: ${no?.code}; a chest built ${built?.ok}; a good snapshot (2 chunks) reached the guest: ${!!goodSeen}; then a malformed one (a negative count, a bad name, an extra part): ${bad?.code}, passed on: ${badSeen}`);
  // The owner (host again) removes the guest: no longer a member.
  h.c.send({ v: 1, t: "kick", n: gj.w.you.n, id: 5 });
  await gj.c.closedOrBye(4000);
  h.c.send({ v: 1, t: "leave" });
  h.c.close();
  const freed = await rowWhen(w.id, (r) => r.room === null, 30000);
  const items = JSON.parse(freed?.state ?? "{}").items ?? "";
  const members = (await dbSql("SELECT player_id FROM world_members WHERE world_id = ?", [w.id])).rows?.map((r) => r.player_id) ?? [];
  const o2 = await openWorld(owner, w.id);
  delete invites[o2.data.room];
  const back = new Client("WKg2");
  const bw = await back.join(o2.data.room, g);
  check("removed_member_needs_invitation", !members.includes(g.pid) && members.includes(owner.pid) && bw?.t === "error" && bw.code === "bad_invite" && items.includes('"wood":7'),
    `members after: ${members.length} (the guest: ${members.includes(g.pid)}); the guest coming back without an invitation: ${bw?.code}; the good snapshot's 7 wood saved despite the bad one after it: ${items.includes('"wood":7')}`);
  back.close();
  const h2 = new Client("WKh2");
  await h2.join(o2.data.room, owner);
  h2.send({ v: 1, t: "leave" });
  h2.close();
  await rowWhen(w.id, (r) => r.room === null, 30000);
}

// ---------- MP7: trades and gifts ----------

let trR = 1;
async function trAct(c, o, extra = {}, r = ++trR) {
  const gap = (c.trAt ?? 0) + 170 - Date.now();
  if (gap > 0) await sleep(gap);
  c.trAt = Date.now();
  c.send({ v: 1, t: "tr", o, r, ...extra });
  return c.wait((m) => m.t === "ta" && m.r === r && !m.again, 6000);
}
async function gift(c, n, it, r = ++trR) {
  const gap = (c.trAt ?? 0) + 170 - Date.now();
  if (gap > 0) await sleep(gap);
  c.trAt = Date.now();
  c.send({ v: 1, t: "gv", n, it, r });
  return c.wait((m) => m.t === "ta" && m.r === r && !m.again, 6000);
}
const seatOf = (c) => c.msgs.find((m) => m.t === "welcome")?.you?.n;
const lastLg = (c) => [...c.msgs].reverse().find((m) => m.t === "lg" || m.t === "tx" || m.t === "kk")?.[[...c.msgs].reverse().find((m) => m.t === "lg" || m.t === "tx" || m.t === "kk")?.t === "lg" ? "i" : "lg"];
// A test game: answers the room's checks itself ("do you hold it?": yes, unless told to hold back),
// and, as host, sends an empty settlement and says yes to building (MP6).
function tradeGame(c, { ack = true } = {}) {
  c.tcHold = false;
  c.ackTx = ack;
  c.auto = (m) => {
    if (m.t === "tc" && !c.tcHold) c.send({ v: 1, t: "tv", q: m.q, ok: c.tcSay ?? 1 });
    if (m.t === "tc" && c.tcHold) c.heldTc = m;
    if (m.t === "tx" && c.ackTx) c.send({ v: 1, t: "tk", x: m.id });
    if (m.t === "bwq") c.send({ v: 1, t: "bw", s: 1, i: 0, of: 1, d: JSON.stringify({ b: [] }) });
    if (m.t === "bc") c.send({ v: 1, t: "bv", id: m.q, ok: 1 });
  };
}
async function tradeRoom(n, prefix, packs = []) {
  const hostP = await newPlayer(`${prefix}Host`);
  const room = await createRoom(hostP, { quick: true, public: true });
  const all = [];
  for (let i = 0; i < n; i++) {
    const c = new Client(`${prefix}${i}`);
    const p = i === 0 ? hostP : await newPlayer(`${prefix}${i}`);
    c.player = p;
    tradeGame(c);
    await c.join(room, p, packOf(packs[i] ?? PACK, 0));
    if (SHORT) c.pinger = setInterval(() => { try { c.send({ v: 1, t: "ping", seq: 1, ts: 0 }); } catch {} }, 1000);   // (short timings: heartbeats)
    all.push(c);
  }
  return { room, all };
}
// A whole trade between a and b: ask, accept, offers, confirm both; resolves with both tx (or nulls).
async function fullTrade(a, b, oa, ob) {
  const ask = await trAct(a, "ask", { n: seatOf(b) });
  const id = ask?.id;
  await b.wait((m) => m.t === "tw" && m.id === id && m.st === "asked", 4000);
  await trAct(b, "accept", { id });
  if (Object.keys(oa).length) await trAct(a, "offer", { id, it: oa });
  if (Object.keys(ob).length) await trAct(b, "offer", { id, it: ob });
  const v = (await a.wait((m) => m.t === "tw" && m.id === id && m.ov === (Object.keys(oa).length ? 1 : 0) + (Object.keys(ob).length ? 1 : 0), 4000))?.ov;
  const t0 = performance.now();
  await Promise.all([trAct(a, "confirm", { id, ov: v }), trAct(b, "confirm", { id, ov: v })]);
  const [xa, xb] = await Promise.all([a.wait((m) => m.t === "tx" && m.id?.endsWith(`.${id}`), 6000), b.wait((m) => m.t === "tx" && m.id?.endsWith(`.${id}`), 6000)]);
  return { id, xa, xb, ms: performance.now() - t0 };
}

async function scenarioTrade(n) {
  const { all } = await tradeRoom(n, `T${n}`);
  await Promise.all(all.map((c) => c.wait((m) => m.t === "lg", 4000)));
  const startLg = all.map((c) => c.msgs.find((m) => m.t === "lg")?.i);
  check(`ledgers_on_join_${n}`, startLg.every((l) => l?.wood === 400 && l?.iron === 20), `each told its own count on joining: ${JSON.stringify(startLg[0])}`);
  // Pairs trade at once: 10 wood for 2 iron.
  const pairs = [];
  for (let i = 0; i + 1 < n; i += 2) pairs.push([all[i], all[i + 1]]);
  const b0 = all.map((c) => [c.bytesOut, c.bytesIn]);
  const res = await Promise.all(pairs.map(([a, b]) => fullTrade(a, b, { wood: 10 }, { iron: 2 })));
  await sleep(300);
  const okAll = res.every((r) => r.xa?.d?.wood === -10 && r.xa?.d?.iron === 2 && r.xb?.d?.wood === 10 && r.xb?.d?.iron === -2
    && r.xa.lg.wood === 390 && r.xa.lg.iron === 22 && r.xb.lg.wood === 410 && r.xb.lg.iron === 18 && r.xa.id === r.xb.id);
  const ms = res.map((r) => r.ms).sort((x, y) => x - y);
  // Private: nobody hears of a trade they're not in.
  const leaks = all.map((c) => c.msgs.filter((m) => m.t === "tw" && m.a !== seatOf(c) && m.b !== seatOf(c)).length);
  check(`pairs_trade_at_once_${n}`, okAll && leaks.every((l) => l === 0),
    `${pairs.length} trades: both sides changed by exactly what was agreed ${okAll}; told to others ${leaks.join(",")}; confirm-to-done p50 ${ms[Math.floor(ms.length / 2)].toFixed(1)} ms, max ${ms[ms.length - 1].toFixed(1)} ms`);
  // A gift, one way.
  const g = await gift(all[1], seatOf(all[0]), { berries: 5 });
  const [ga, gb] = await Promise.all([all[1].wait((m) => m.t === "tx" && m.k === "gift", 5000), all[0].wait((m) => m.t === "tx" && m.k === "gift", 5000)]);
  check(`gift_${n}`, g?.ok === 1 && ga?.d?.berries === -5 && gb?.d?.berries === 5, `giver ${JSON.stringify(ga?.d)}, receiver ${JSON.stringify(gb?.d)}`);
  const secs = 1;
  results.measurements[`trade_${n}`] = {
    confirm_to_done_ms: stats(res.map((r) => r.ms)),
    bytes_per_trade: Math.round(all.reduce((s, c, i) => s + (c.bytesOut - b0[i][0]) + (c.bytesIn - b0[i][1]), 0) / Math.max(1, pairs.length)),
    note: "all messages of a whole trade (ask, accept, two offers, two confirms, checks, deltas, acks), both players, incl. the gift",
  };
  void secs;
  for (const c of all) c.close();
}

async function scenarioTradeRules() {
  const near = clearNear(4, 640, 640);
  const { room, all } = await tradeRoom(3, "TR", [{ wood: 8, stone: 2 }, { iron: 3, wood: 999999 }, { berries: 4 }]);
  const [A, B, C] = all;
  await Promise.all(all.map((c) => c.wait((m) => m.t === "lg", 4000)));
  // Outside the room, and yourself.
  const out = await trAct(A, "ask", { n: 99 });
  const self = await trAct(A, "ask", { n: seatOf(A) });
  check("no_trade_outside_room", out?.w === "no_such_player" && self?.w === "not_yourself", `seat 99: ${out?.w}; yourself: ${self?.w}`);
  // Declined; cancelled.
  let ask = await trAct(A, "ask", { n: seatOf(B) });
  await B.wait((m) => m.t === "tw" && m.id === ask.id, 3000);
  await trAct(B, "decline", { id: ask.id });
  const dec = await A.wait((m) => m.t === "tw" && m.id === ask.id && m.st === "closed", 3000);
  ask = await trAct(A, "ask", { n: seatOf(B) });
  await trAct(B, "accept", { id: ask.id });
  await trAct(A, "cancel", { id: ask.id });
  const can = await B.wait((m) => m.t === "tw" && m.id === ask.id && m.st === "closed", 3000);
  check("declined_and_cancelled", dec?.w === "declined" && can?.w === "cancelled", `declined: ${dec?.w}; cancelled: ${can?.w}`);
  // One trade at a time: a player in a trade can't start or be pulled into another.
  ask = await trAct(A, "ask", { n: seatOf(B) });
  await trAct(B, "accept", { id: ask.id });
  const busy1 = await trAct(C, "ask", { n: seatOf(A) });
  const busy2 = await trAct(A, "ask", { n: seatOf(C) });
  const busyGift = await gift(A, seatOf(C), { wood: 1 });
  check("one_trade_at_a_time", busy1?.w === "they_are_busy" && busy2?.w === "busy" && busyGift?.w === "busy", `${busy1?.w}, ${busy2?.w}, gift ${busyGift?.w}`);
  // Offers: unknown items, more than the room counts; a changed offer unconfirms both.
  const bad = await trAct(A, "offer", { id: ask.id, it: { diamonds: 1 } });
  const much = await trAct(A, "offer", { id: ask.id, it: { wood: 9 } });
  await trAct(A, "offer", { id: ask.id, it: { wood: 4 } });
  await trAct(B, "offer", { id: ask.id, it: { iron: 1 } });
  const v2 = (await A.wait((m) => m.t === "tw" && m.id === ask.id && m.ov === 2, 3000))?.ov;
  await trAct(A, "confirm", { id: ask.id, ov: v2 });
  await trAct(B, "offer", { id: ask.id, it: { iron: 2 } });
  const reset = await A.wait((m) => m.t === "tw" && m.id === ask.id && m.ov === 3, 3000);
  const stale = await trAct(A, "confirm", { id: ask.id, ov: v2 });
  check("offers_checked", bad?.w === "unknown_item" && much?.w === "not_enough" && reset?.ca === 0 && stale?.w === "offer_changed",
    `unknown item: ${bad?.w}; more than counted: ${much?.w}; a changed offer: A's confirmation ${reset?.ca}; confirming the old one: ${stale?.w}`);
  // The same request again: the same answer, done once; an older one: refused.
  const r = ++trR;
  const first = await trAct(A, "confirm", { id: ask.id, ov: 3 }, r);
  A.send({ v: 1, t: "tr", o: "confirm", r, id: ask.id, ov: 3 });
  const again = await A.wait((m) => m.t === "ta" && m.r === r && m.again, 3000);
  await sleep(200);
  A.send({ v: 1, t: "tr", o: "confirm", r: 1, id: ask.id, ov: 3 });
  const old = await A.wait((m) => m.t === "ta" && m.r === 1, 3000);
  check("repeat_and_replay", first?.ok === 1 && again?.ok === 1 && old?.w === "old_request", `first ${first?.ok}; again ${again?.again}; old ${old?.w}`);
  // A's game says it no longer holds its offer: back to open, nothing moves.
  A.tcSay = 0;
  await trAct(B, "confirm", { id: ask.id, ov: 3 });
  const notHeld = await B.wait((m) => m.t === "tw" && m.id === ask.id && m.w === "not_in_pack", 4000);
  A.tcSay = 1;
  check("game_check_refused", notHeld?.st === "open" && !A.msgs.some((m) => m.t === "tx"), `back to ${notHeld?.st}; nothing moved ${!A.msgs.some((m) => m.t === "tx")}`);
  // Spent meanwhile (MP6: A builds a wall with the wood it offered, while the games are being asked): refused.
  await standAt(A, near.at[0], near.at[1]);
  await A.wait((m) => m.t === "bs", 4000);
  await trAct(A, "offer", { id: ask.id, it: { wood: 8 } });
  const v4 = (await B.wait((m) => m.t === "tw" && m.id === ask.id && m.ov === 4, 3000))?.ov;
  A.tcHold = true;
  await Promise.all([trAct(A, "confirm", { id: ask.id, ov: v4 }), trAct(B, "confirm", { id: ask.id, ov: v4 })]);
  await A.wait((m) => m.t === "tc", 3000);
  const wall = await act(A, "b", { k: "wood_wall", c: near.cells[0] });
  A.tcHold = false;
  A.send({ v: 1, t: "tv", q: A.heldTc.q, ok: 1 });
  const spent = await B.wait((m) => m.t === "tw" && m.id === ask.id && m.w === "not_enough", 4000);
  check("spent_meanwhile_refused", wall?.ok === 1 && spent?.st === "open" && !B.msgs.some((m) => m.t === "tx"), `the wall ${wall?.ok ? "built" : wall?.w}; the trade: ${spent?.w}, back to ${spent?.st}`);
  await trAct(A, "cancel", { id: ask.id });
  await sleep(200);
  // No room: B holds 999,999 wood (the most a pack may count is 1,000,000).
  const noRoom = await gift(A, seatOf(B), { wood: 2 });
  await sleep(300);
  const nr = B.msgs.find((m) => m.t === "tw" && m.k === "gift" && m.w === "no_room") ?? noRoom;
  check("no_room", noRoom?.w === "no_room" || nr?.w === "no_room", `gift of 2 wood: ${noRoom?.w ?? nr?.w}`);
  // B leaves mid-trade: A is told.
  ask = await trAct(A, "ask", { n: seatOf(B) });
  await trAct(B, "accept", { id: ask.id });
  B.close();
  const away = await A.wait((m) => m.t === "tw" && m.id === ask.id && m.st === "closed", 5000);
  check("partner_gone_mid_trade", away?.w === "away", `A told: ${away?.w}`);
  // A trade done while C's game never says it applied it: back in, it's sent again (same id); acknowledged, never again.
  C.ackTx = false;
  const tr = await fullTrade(A, C, { wood: 2 }, { berries: 1 });
  C.close();
  const C2 = new Client("TRc2");
  tradeGame(C2, { ack: true });
  await C2.join(room, C.player, packOf({ berries: 4 }, 0));
  const again2 = await C2.wait((m) => m.t === "tx" && m.id === tr.xb?.id && m.again, 4000);
  await sleep(400);
  C2.close();
  // Back with a save that lists it as applied: not sent again.
  const C3 = new Client("TRc3");
  tradeGame(C3, { ack: true });
  await C3.join(room, C.player, { pack: { i: { berries: 3, wood: 2 }, m: 0, s: 1, a: [tr.xb?.id] } });
  await C3.wait((m) => m.t === "lg", 3000);
  await sleep(500);
  const third = C3.msgs.filter((m) => m.t === "tx").length;
  check("reconnect_after_trade", tr.xb?.d?.wood === 2 && again2?.d?.wood === 2 && third === 0, `first ${JSON.stringify(tr.xb?.d)}; back in: sent again ${!!again2} (same id ${again2?.id === tr.xb?.id}); acknowledged and in the save: sent ${third} times`);
  // Back with a save that lost it (a browser closed before its save was kept): sent again, though acknowledged.
  C3.close();
  const C4 = new Client("TRc4");
  tradeGame(C4, { ack: true });
  await C4.join(room, C.player, { pack: { i: { berries: 4 }, m: 0, s: 1, a: [] } });
  const lost = await C4.wait((m) => m.t === "tx" && m.id === tr.xb?.id, 3000);
  check("lost_save_gets_trade_again", lost?.d?.wood === 2, `the trade sent again to a save without it: ${!!lost}`);
  C4.close();
  const C5 = new Client("TRc5");
  tradeGame(C5, { ack: true });
  await C5.join(room, C.player, { pack: { i: { berries: 3, wood: 2 }, m: 0, s: 1, a: [tr.xb?.id] } });
  await C5.wait((m) => m.t === "lg", 3000);
  // A newer save that doesn't have the trade yet: counted on top; one that has it: not twice.
  C5.send({ v: 1, t: "kt", ticket: await ticketFor(C.player, room, { pack: { i: { berries: 4 }, m: 0, s: Date.now(), a: [] } }) });
  const k1 = await C5.wait((m) => m.t === "kk", 3000);
  await sleep(200);
  C5.send({ v: 1, t: "kt", ticket: await ticketFor(C.player, room, { pack: { i: { berries: 3, wood: 2 }, m: 0, s: Date.now() + 10, a: [tr.xb.id] } }) });
  const k2 = await C5.wait((m) => m.t === "kk" && m !== k1, 3000);
  check("ledger_squared_with_newer_save", k1?.lg?.wood === 2 && k1?.lg?.berries === 3 && k2?.lg?.wood === 2 && k2?.lg?.berries === 3,
    `save without the trade: ${JSON.stringify(k1?.lg)}; save with it: ${JSON.stringify(k2?.lg)}`);
  for (const c of [A, C5]) c.close();
}

// Short timings (MP_TRADE_ASK_MS=3000, MP_TRADE_OPEN_MS=4000, MP_TRADE_CHECK_MS=3000): trades left alone end.
async function scenarioTradeExpiry() {
  const { all } = await tradeRoom(2, "TX", [{ wood: 5 }, { iron: 2 }]);
  const [A, B] = all;
  let ask = await trAct(A, "ask", { n: seatOf(B) });
  const e1 = await A.wait((m) => m.t === "tw" && m.id === ask.id && m.st === "closed", 12000);
  ask = await trAct(A, "ask", { n: seatOf(B) });
  await trAct(B, "accept", { id: ask.id });
  const e2 = await A.wait((m) => m.t === "tw" && m.id === ask.id && m.st === "closed", 12000);
  ask = await trAct(A, "ask", { n: seatOf(B) });
  await trAct(B, "accept", { id: ask.id });
  await trAct(A, "offer", { id: ask.id, it: { wood: 5 } });
  A.tcHold = true;
  await Promise.all([trAct(A, "confirm", { id: ask.id, ov: 1 }), trAct(B, "confirm", { id: ask.id, ov: 1 })]);
  const e3 = await B.wait((m) => m.t === "tw" && m.id === ask.id && m.st === "closed", 12000);
  A.send({ v: 1, t: "tv", q: ask.id, ok: 1 });   // (too late)
  await sleep(500);
  check("trades_expire", e1?.w === "expired" && e2?.w === "expired" && e3?.w === "no_answer" && !B.msgs.some((m) => m.t === "tx"),
    `unanswered request: ${e1?.w}; left open: ${e2?.w}; a check that never came: ${e3?.w}; nothing moved ${!B.msgs.some((m) => m.t === "tx")}`);
  for (const c of all) c.close();
}

// Restart: a trade done, B's game never says it applied it; the server restarts; B comes back to it.
const TPERSIST = "/tmp/claude-0/-home-user/ee76dee7-bf47-5776-9b2c-053c2f94adc9/scratchpad/mp7/persist.json";
async function scenarioTradePersist1() {
  const { room, all } = await tradeRoom(2, "TP", [{ wood: 20 }, { iron: 4 }]);
  const [A, B] = all;
  B.ackTx = false;
  const tr = await fullTrade(A, B, { wood: 6 }, { iron: 1 });
  writeFileSync(TPERSIST, JSON.stringify({ room, b: B.player, id: tr.xb?.id, invite: invites[room] }));
  check("trade_persist_part1", tr.xb?.d?.wood === 6, `trade ${tr.xb?.id} done; B's game didn't acknowledge it`);
  for (const c of all) c.close();
}
async function scenarioTradePersist2() {
  const p = JSON.parse(readFileSync(TPERSIST, "utf8"));
  invites[p.room] = p.invite;
  const B = new Client("TPb");
  tradeGame(B);
  const w = await B.join(p.room, p.b, packOf({ iron: 4 }, 0));
  const lg = await B.wait((m) => m.t === "lg", 4000);
  const tx = await B.wait((m) => m.t === "tx" && m.id === p.id, 4000);
  check("trade_after_restart", w?.t === "welcome" && lg?.i?.wood === 6 && lg?.i?.iron === 3 && tx?.d?.wood === 6,
    `${w?.t}; the room's count ${JSON.stringify(lg?.i)}; the trade sent again ${!!tx}`);
  B.close();
}

// ---------- Run ----------

const run = async () => {
  const only = (k) => !ONLY || String(ONLY).split(",").includes(k);
  if (WORLDS) {
    if (only("wbasic")) await scenarioWorldBasic();
    if (only("wcycle")) await scenarioWorldCycle();
    if (only("wplayers")) for (const n of [2, 4, 8]) await scenarioWorldPlayers(n);
    if (only("wstale")) await scenarioWorldStale();
    if (only("wdrop")) await scenarioWorldDrop();
    if (only("wdberr")) await scenarioWorldDbErrors();
    if (only("waccess")) await scenarioWorldAccess();
    if (only("whost")) await scenarioWorldHost();
    if (only("wlobby")) await scenarioWorldLobby();
    if (only("wkick")) await scenarioWorldKickAndItems();   // MP9
    if (only("wclose")) await scenarioWorldClose();
    if (ONLY && only("wrestart1")) await scenarioWorldRestart1();
    if (ONLY && only("wrestart2")) await scenarioWorldRestart2();
  } else if (SHORT) {
    if (only("timings")) await scenarioTimings();
    if (only("expiry")) await scenarioInviteExpiry();
    if (only("texpiry")) await scenarioTradeExpiry();
  } else {
    if (only("conn")) for (const n of [1, 2, 4, 8]) await scenarioConnections(n);
    if (only("security")) await scenarioSecurity();
    if (only("full")) await scenarioFullAndDuplicate();
    if (only("race")) await scenarioRace();
    if (only("cap")) await scenarioSocketCap();
    if (only("reconnect")) await scenarioReconnect();
    if (only("malformed")) await scenarioMalformedAndRate();
    if (only("bandwidth")) await scenarioBandwidth(8, 30);
    if (only("snapshot")) await scenarioSnapshot();
    if (only("movevalid")) await scenarioMoveValidation();
    if (only("flood")) await scenarioMoveFlood();
    if (only("shared")) await scenarioSharedWorld();
    if (only("lobby")) await scenarioLobbyPrivate();
    if (only("public")) for (const n of [2, 4, 8]) await scenarioLobbyPublic(n);
    if (only("guess")) await scenarioInviteGuessing();
    if (only("movement")) for (const n of [2, 4, 8]) await scenarioMovement(n);
    if (only("gather")) for (const n of [2, 4, 8]) await scenarioSharedGather(n);
    if (only("rules")) await scenarioSharedRules();
    if (only("bigworld")) await scenarioSharedBigWorld();
    if (only("kit")) await scenarioSharedKit();
    if (only("combat")) for (const n of [2, 4, 8]) await scenarioCombat(n);
    if (only("crules")) await scenarioCombatRules();
    if (only("cload")) await scenarioCombatLoad();
    if (only("armies")) await scenarioArmies();
    if (only("build")) for (const n of [2, 4, 8]) await scenarioBuild(n);
    if (only("brules")) await scenarioBuildRules();
    if (ONLY && only("persist1")) await scenarioPersist1();   // (only by name: the server is restarted between them)
    if (ONLY && only("persist2")) await scenarioPersist2();
    if (only("trade")) for (const n of [2, 4, 8]) await scenarioTrade(n);
    if (only("trules")) await scenarioTradeRules();
    if (ONLY && only("tpersist1")) await scenarioTradePersist1();
    if (ONLY && only("tpersist2")) await scenarioTradePersist2();
    if (only("chestcap")) await scenarioChestAnswers();   // MP9
    if (only("roomlimit")) await scenarioRoomLimit();     // MP9
  }
  results.passed = pass;
  results.failed = fail;
  console.log(`MP_TEST_DONE ${pass}/${pass + fail}`);
  if (OUT) writeFileSync(OUT, JSON.stringify(results, null, 1));
  process.exit(fail ? 1 : 0);
};
run().catch((e) => {
  console.error(e);
  process.exit(2);
});
