// MP1: the multiplayer protocol's rules (src/mp.js), the ticket endpoint
// (src/app.js) and the Worker's room routes (src/mp_routes.js). The rooms
// themselves (src/room.js) run in workerd: scripts/mp-load-test.mjs.
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createClient } from "@libsql/client";
import { handle } from "../src/app.js";
import { handleMultiplayer } from "../src/mp_routes.js";
import {
  signTicket, verifyTicket, parseMessage, takeToken, negotiate, newRoomCode, ROOM_CODE,
  MAX_MESSAGE, RATE_BURST, RATE_PER_S, PROTOCOL_MAX, validateMove, F,
} from "../src/mp.js";

const SECRET = "test-secret-0123456789abcdef";
const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
let db;

beforeEach(async () => {
  db = createClient({ url: ":memory:" });
  await db.executeMultiple(schema);
});

async function call(method, path, { body, token, env = { MP_TICKET_SECRET: SECRET } } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  const req = new Request(`https://api.test${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  const res = await handle(req, env, db);
  return { status: res.status, data: await res.json() };
}

test("room codes: six letters and digits, none easily confused", () => {
  for (let i = 0; i < 200; i++) assert.match(newRoomCode(), ROOM_CODE);
  for (const bad of ["ABCDE", "ABCDEFG", "ABCDE0", "abcdef", "ABCDEI", "ABC DE"]) assert.ok(!ROOM_CODE.test(bad), bad);
});

test("tickets: signed, expire, are for one room, and can't be forged or altered", async () => {
  const now = 1_000_000;
  const t = await signTicket(SECRET, { pid: "p1", name: "Ann", room: "ABCDEF", now });
  const p = await verifyTicket(SECRET, t, { room: "ABCDEF", now: now + 1000 });
  assert.equal(p.pid, "p1");
  assert.equal(p.name, "Ann");
  await assert.rejects(verifyTicket(SECRET, t, { room: "ABCDEF", now: now + 61_000 }), /ticket_expired/);
  await assert.rejects(verifyTicket(SECRET, t, { room: "ZZZZZZ", now }), /wrong_room/);
  await assert.rejects(verifyTicket("another-secret-0123456789", t, { now }), /bad_ticket/);
  const [body, sig] = t.split(".");
  const forged = Buffer.from(JSON.stringify({ v: 1, pid: "admin", name: "X", room: "*", exp: now + 60000, n: "x" })).toString("base64url");
  await assert.rejects(verifyTicket(SECRET, `${forged}.${sig}`, { now }), /bad_ticket/);
  await assert.rejects(verifyTicket(SECRET, `${body}.${sig.slice(0, -2)}AA`, { now }), /bad_ticket/);
  for (const junk of [null, 5, "", "a.b.c", "x".repeat(700), "no-dot"]) await assert.rejects(verifyTicket(SECRET, junk, { now }), /bad_ticket/);
  const any = await signTicket(SECRET, { pid: "p2", name: "Bo", now });
  assert.equal((await verifyTicket(SECRET, any, { room: "QWERTY", now })).pid, "p2");   // a "*" ticket: any room
  await assert.rejects(signTicket("short", { pid: "p", name: "n" }), /secret/);
});

test("messages: validated by type, field, size and version", () => {
  assert.deepEqual(parseMessage(JSON.stringify({ v: 1, t: "ping", seq: 3, ts: 12.5 })).msg.seq, 3);
  assert.ok(parseMessage(JSON.stringify({ v: 1, t: "auth", ticket: "a.b" })).msg);
  assert.ok(parseMessage(JSON.stringify({ v: 1, t: "status", id: 7 })).msg);
  const bad = {
    malformed: "{not json",
    binary_not_supported: null,
    too_large: JSON.stringify({ v: 1, t: "ping", seq: 1, ts: 1, pad: "x".repeat(MAX_MESSAGE) }),
    missing_version: JSON.stringify({ t: "ping", seq: 1 }),
    unsupported_version: JSON.stringify({ v: 99, t: "ping", seq: 1 }),
    unknown_type: JSON.stringify({ v: 1, t: "teleport" }),
    unknown_field: JSON.stringify({ v: 1, t: "ping", seq: 1, admin: true }),
    bad_field: JSON.stringify({ v: 1, t: "ping", seq: "one" }),
  };
  for (const [want, raw] of Object.entries(bad)) assert.equal(parseMessage(raw).error, want, want);
  assert.equal(parseMessage(JSON.stringify([1, 2])).error, "malformed");
  assert.equal(parseMessage(JSON.stringify({ v: 1, t: "auth" })).error, "bad_field");   // (no ticket)
  assert.equal(parseMessage(JSON.stringify({ v: 1, t: "ping", seq: 1, id: -1 })).error, "bad_field");
});

test("MP2 movement: message shape checked; no player id can be sent", () => {
  const ok = { v: 1, t: "mv", p: [512, 3.2, 480], y: 1.2, s: 2, f: 0, q: 1 };
  assert.ok(parseMessage(JSON.stringify(ok)).msg);
  for (const bad of [
    { ...ok, p: [1, 2] }, { ...ok, p: [1, 2, "3"] }, { ...ok, p: "1,2,3" }, { ...ok, y: "x" }, { ...ok, s: 1.5 },
    { ...ok, q: undefined },
  ]) assert.equal(parseMessage(JSON.stringify(bad)).error, "bad_field", JSON.stringify(bad));
  // Speaking for someone else: there is no field for it.
  for (const extra of [{ n: 3 }, { id2: "x" }, { pid: "someone" }, { who: "x" }]) {
    assert.equal(parseMessage(JSON.stringify({ ...ok, ...extra })).error, "unknown_field");
  }
  assert.equal(parseMessage('{"v":1,"t":"mv","p":[1e999,0,0],"y":0,"s":0,"f":0,"q":1}').error, "bad_field");   // Infinity
});

test("MP2 movement: bounds, rotation, state, order, rate and speed", () => {
  const m = (p, extra = {}) => ({ p, y: 0, s: 1, f: 0, q: 1, ...extra });
  const first = validateMove(null, m([500, 2, 500]), 1000);
  assert.ok(first.ok);
  assert.equal(validateMove(null, m([-100, 0, 0]), 0).why, "out_of_bounds");
  assert.equal(validateMove(null, m([0, 999, 0]), 0).why, "out_of_bounds");
  assert.equal(validateMove(null, m([5, 0, 5], { y: 9 }), 0).why, "bad_rotation");
  assert.equal(validateMove(null, m([5, 0, 5], { s: 3 }), 0).why, "bad_state");
  assert.equal(validateMove(null, m([5, 0, 5], { f: -1 }), 0).why, "bad_flags");
  const prev = first.state;
  // In order only, and not too often.
  assert.equal(validateMove(prev, m([500, 2, 500], { q: 1 }), 1100).why, "stale");
  assert.equal(validateMove(prev, m([500, 2, 500], { q: 2 }), 1010).why, "too_often");
  // 100 ms later: 2 m is a sprint on horseback; 6 m is too far; a jump needs the teleport flag.
  assert.ok(validateMove(prev, m([502, 2, 500], { q: 2 }), 1100).ok);
  assert.equal(validateMove(prev, m([506, 2, 500], { q: 2 }), 1100).why, "too_fast");
  const jumped = validateMove(prev, m([100, 2, 100], { q: 2, f: F.teleport }), 1100);
  assert.ok(jumped.ok);
  assert.equal(validateMove(jumped.state, m([900, 2, 900], { q: 3, f: F.teleport }), 1500).why, "teleport_too_often");
  assert.ok(validateMove(jumped.state, m([900, 2, 900], { q: 3, f: F.teleport }), 3200).ok);
  // Kept rounded (cm), rotation normalised.
  const r = validateMove(null, m([1.23456, 0, 2], { y: 6.5 }), 0).state;
  assert.equal(r.x, 1.23);
  assert.ok(Math.abs(r.r - Math.atan2(Math.sin(6.5), Math.cos(6.5))) < 0.001);
});

test("rate limit: a burst, then the sustained rate", () => {
  const b = {};
  let ok = 0;
  for (let i = 0; i < 100; i++) if (takeToken(b, 0)) ok++;
  assert.equal(ok, RATE_BURST);
  assert.equal(takeToken(b, 0), false);
  let later = 0;
  for (let i = 0; i < 100; i++) if (takeToken(b, 1000)) later++;
  assert.equal(later, RATE_PER_S);   // a second later: a second's worth
});

test("version negotiation", () => {
  assert.equal(negotiate(1, 1), 1);
  assert.equal(negotiate(1, 5), PROTOCOL_MAX);
  assert.equal(negotiate(2, 3), 0);
});

test("ticket endpoint: only for a real account token; names you as the server knows you", async () => {
  const { data: p } = await call("POST", "/api/players", { body: { name: "Wenna" } });
  const r = await call("POST", "/api/mp/ticket", { token: p.token, body: { room: "ABCDEF" } });
  assert.equal(r.status, 200);
  const t = await verifyTicket(SECRET, r.data.ticket, { room: "ABCDEF" });
  assert.equal(t.pid, p.id);
  assert.equal(t.name, "Wenna");
  assert.equal(r.data.expires_in, 60);
  assert.equal((await call("POST", "/api/mp/ticket", { body: {} })).status, 401);
  assert.equal((await call("POST", "/api/mp/ticket", { token: "f".repeat(64), body: {} })).status, 401);
  assert.equal((await call("POST", "/api/mp/ticket", { token: p.token, body: { room: "bad!" } })).data.error, "bad_room_code");
  // Without the secret, multiplayer is off.
  assert.equal((await call("POST", "/api/mp/ticket", { token: p.token, body: {}, env: {} })).status, 503);
  // A name or id the client sends is ignored.
  const r2 = await call("POST", "/api/mp/ticket", { token: p.token, body: { pid: "someone-else", name: "Admin" } });
  assert.equal((await verifyTicket(SECRET, r2.data.ticket)).pid, p.id);
});

test("room routes: off without the secret; codes checked; dev tickets only locally and when enabled", async () => {
  const req = (method, url, body, headers = {}) => new Request(url, { method, headers: { "Content-Type": "application/json", ...headers }, body: body ? JSON.stringify(body) : undefined });
  assert.equal(await handleMultiplayer(req("GET", "https://api.test/api/health"), {}), null);
  assert.equal(await handleMultiplayer(req("POST", "https://api.test/api/mp/ticket", {}), {}), null);   // (app.js's)
  assert.equal((await handleMultiplayer(req("POST", "https://api.test/api/mp/rooms", {}), {})).status, 503);
  const env = { MP_TICKET_SECRET: SECRET, ROOMS: { idFromName: () => "id", get: () => ({ fetch: async () => new Response("{}", { status: 200 }) }) } };
  assert.equal((await handleMultiplayer(req("POST", "https://api.test/api/mp/rooms", { ticket: "nope.nope" }), env)).status, 401);
  const ok = await handleMultiplayer(req("POST", "https://api.test/api/mp/rooms", { ticket: await signTicket(SECRET, { pid: "p", name: "n" }) }), env);
  assert.equal(ok.status, 201);
  assert.match((await ok.json()).room, ROOM_CODE);
  assert.equal((await handleMultiplayer(req("GET", "https://api.test/api/mp/rooms/bad/ws", null, { Upgrade: "websocket" }), env)).status, 400);
  assert.equal((await handleMultiplayer(req("GET", "https://api.test/api/mp/rooms/ABCDEF/ws"), env)).status, 426);
  // Dev tickets: never on a real host, never unless enabled.
  assert.equal((await handleMultiplayer(req("POST", "https://api.example.com/api/mp/dev-ticket", {}), { ...env, MP_DEV_TICKETS: "1" })).status, 404);
  assert.equal((await handleMultiplayer(req("POST", "http://127.0.0.1:8787/api/mp/dev-ticket", {}), env)).status, 404);
  assert.equal((await handleMultiplayer(req("POST", "http://127.0.0.1:8787/api/mp/dev-ticket", { name: "T" }), { ...env, MP_DEV_TICKETS: "1" })).status, 201);
});
