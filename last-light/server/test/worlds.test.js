// MP8: persistent worlds: the database side (src/worlds.js) and the Worker's
// world routes (src/app.js). The rooms that load and save them run in workerd:
// scripts/mp-load-test.mjs --only worlds (with scripts/dev-db.mjs as Turso).
import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createClient } from "@libsql/client";
import { handle } from "../src/app.js";
import {
  createWorld, listWorlds, leaseWorld, readWorld, saveWorld, renewLease, releaseLease, addMember, buildState, readState,
  sha256Hex, WORLD_SEED, ISLAND_ID, MAX_WORLDS_PER_PLAYER, LEASE_MS, WORLD_ID, FORMAT,
} from "../src/worlds.js";

const SECRET = "test-secret-0123456789abcdef";
const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
let db;

beforeEach(async () => {
  db = createClient({ url: ":memory:" });
  await db.executeMultiple(schema);
});

async function call(method, path, { body, token, env } = {}) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  const req = new Request(`https://api.test${path}`, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  const res = await handle(req, env ?? { MP_TICKET_SECRET: SECRET }, db, 1_000_000);
  return { status: res.status, data: await res.json() };
}

async function player(name) {
  return (await call("POST", "/api/players", { body: { name } })).data;
}

// A fake ROOMS binding: records what each room was made with.
function fakeRooms(answer = () => ({ status: 200, body: { invite: "X-Y", invite_exp: 5 } })) {
  const made = [];
  return {
    made,
    ROOMS: {
      idFromName: (code) => code,
      get: (code) => ({
        fetch: async (url, init) => {
          if (String(url).includes("/dir/limit")) return new Response(JSON.stringify({ ok: true }));   // (MP9: the room limit)
          const body = JSON.parse(init.body);
          made.push({ code, body });
          const a = answer(made.length, body);
          return new Response(JSON.stringify(a.body ?? {}), { status: a.status });
        },
      }),
    },
  };
}

test("a world: made with the island's seed, an id, its owner as a member; at most a few per player", async () => {
  await db.execute({ sql: "INSERT INTO players (id, name, token_hash, created_at) VALUES ('p1', 'Ann', 'h', 1)" });
  const { world } = await createWorld(db, { owner: "p1", name: "Ann's hold", now: 10 });
  assert.match(world.id, WORLD_ID);
  assert.equal(world.seed, WORLD_SEED);
  assert.equal(world.island, ISLAND_ID);
  const r = await readWorld(db, world.id);
  assert.equal(r.owner, "p1");
  assert.equal(r.version, 0);
  assert.equal(r.state, null);
  assert.deepEqual(r.members, ["p1"]);
  for (let i = 1; i < MAX_WORLDS_PER_PLAYER; i++) await createWorld(db, { owner: "p1", name: `w${i}`, now: 10 + i });
  assert.equal((await createWorld(db, { owner: "p1", name: "one too many", now: 99 })).error, "too_many_worlds");
});

test("leases: one room holds a world; others are told the live room; it lapses if not renewed", async () => {
  await db.execute({ sql: "INSERT INTO players (id, name, token_hash, created_at) VALUES ('p1', 'Ann', 'h', 1)" });
  const { world } = await createWorld(db, { owner: "p1", name: "w", now: 0 });
  assert.deepEqual(await leaseWorld(db, { id: world.id, owner: "p1", code: "AAAAAA", now: 100 }), { ok: true });
  assert.deepEqual(await leaseWorld(db, { id: world.id, owner: "p1", code: "BBBBBB", now: 200 }), { live: "AAAAAA" });
  assert.equal((await leaseWorld(db, { id: world.id, owner: "p2", code: "BBBBBB", now: 200 })).error, "not_owner");
  assert.equal((await leaseWorld(db, { id: "w_0000000000000000", owner: "p1", code: "BBBBBB", now: 200 })).error, "no_such_world");
  assert.equal(await renewLease(db, { id: world.id, code: "AAAAAA", now: 1000 }), true);
  assert.equal(await renewLease(db, { id: world.id, code: "BBBBBB", now: 1000 }), false);
  // Not renewed: after LEASE_MS another room may take it.
  assert.deepEqual(await leaseWorld(db, { id: world.id, owner: "p1", code: "BBBBBB", now: 1000 + LEASE_MS + 1 }), { ok: true });
  assert.equal(await renewLease(db, { id: world.id, code: "AAAAAA", now: 1000 + LEASE_MS + 2 }), false);
  // Released: free at once.
  await releaseLease(db, { id: world.id, code: "AAAAAA" });   // (not the holder: nothing)
  assert.deepEqual(await leaseWorld(db, { id: world.id, owner: "p1", code: "CCCCCC", now: 1000 + LEASE_MS + 3 }), { live: "BBBBBB" });
  await releaseLease(db, { id: world.id, code: "BBBBBB" });
  assert.deepEqual(await leaseWorld(db, { id: world.id, owner: "p1", code: "CCCCCC", now: 1000 + LEASE_MS + 4 }), { ok: true });
});

test("saves: only over the version held, by the room holding the lease; a retried save is known; stale ones change nothing", async () => {
  await db.execute({ sql: "INSERT INTO players (id, name, token_hash, created_at) VALUES ('p1', 'Ann', 'h', 1)" });
  const { world } = await createWorld(db, { owner: "p1", name: "w", now: 0 });
  await leaseWorld(db, { id: world.id, owner: "p1", code: "AAAAAA", now: 100 });
  const s1 = '{"f":1,"a":1}';
  const h1 = await sha256Hex(s1);
  assert.deepEqual(await saveWorld(db, { id: world.id, code: "AAAAAA", version: 0, state: s1, hash: h1, now: 200 }), { ok: true, version: 1 });
  // The same save again (its answer was lost): recognised, not applied twice.
  assert.deepEqual(await saveWorld(db, { id: world.id, code: "AAAAAA", version: 0, state: s1, hash: h1, now: 201 }), { ok: true, version: 1, again: true });
  assert.equal((await readWorld(db, world.id)).version, 1);
  // A stale save (over version 0, different state): refused, the newer state kept.
  const stale = await saveWorld(db, { id: world.id, code: "AAAAAA", version: 0, state: '{"f":1,"old":1}', hash: "x", now: 202 });
  assert.equal(stale.ok, false);
  assert.equal(stale.why, "conflict");
  assert.equal((await readWorld(db, world.id)).state, s1);
  // Another room (no lease): refused.
  const other = await saveWorld(db, { id: world.id, code: "BBBBBB", version: 1, state: '{"f":1,"b":1}', hash: "y", now: 203 });
  assert.deepEqual([other.ok, other.why], [false, "lease_lost"]);
  // The holder carries on from its version.
  const s2 = '{"f":1,"a":2}';
  assert.deepEqual(await saveWorld(db, { id: world.id, code: "AAAAAA", version: 1, state: s2, hash: await sha256Hex(s2), now: 300 }), { ok: true, version: 2 });
  const r = await readWorld(db, world.id);
  assert.equal(r.state, s2);
  assert.equal(r.saved_at, 300);
});

test("state: built from the room's state and read back as it was; nonsense left out", () => {
  const changes = new Map([[5000, [0, 2, 0]], [12345, [1, 0, 7]]]);
  const blds = new Map([[3, { id: 3, k: "house", x: 600, z: 610, f: 1, lv: 2, hp: 50, to: 0, left: 0, at: 0, own: "p1", built: 9 }]]);
  const st = buildState({ changes, wm: { day: 4, se: 2, clock: 100, clockAt: 1000, lo: { a: "p1" }, dc: { b: { n: 1, name: "Ann" } } }, blds, next: 4, items: "chests" }, 3000);
  assert.equal(st.f, FORMAT);
  assert.equal(st.clock, 102);
  const back = readState(JSON.stringify(st));
  assert.equal(back.ok, true);
  assert.equal(back.state.day, 4);
  assert.equal(back.state.se, 2);
  assert.equal(back.state.props.size, 2);
  assert.equal(back.state.blds.length, 1);
  assert.equal(back.state.blds[0].k, "house");
  assert.equal(back.state.next, 4);
  assert.equal(back.state.items, "chests");
  assert.deepEqual(back.state.lo, { a: "p1" });
  // Nonsense: unknown kinds, out of the world, duplicate ids, bad levels, too much hp.
  const bad = { ...st, b: [[1, "dragon", 600, 600, 0, 1, 10, 0, 0, "", 1], [2, "house", -5, 600, 0, 1, 10, 0, 0, "", 1],
    [3, "house", 600, 600, 0, 9, 1e9, 0, 0, "", 1], [3, "house", 600, 600, 0, 1, 10, 0, 0, "", 1]], props: [[-1, 0, 0, 0], [5000, 99, 0, 0]] };
  const r = readState(JSON.stringify(bad));
  assert.equal(r.ok, true);
  assert.equal(r.state.blds.length, 1);
  assert.equal(r.state.blds[0].lv, 1);
  assert.ok(r.state.blds[0].hp < 1e9);
  assert.equal(r.state.props.size, 0);
  assert.equal(readState("{").ok, false);
  assert.equal(readState('{"f":99}').why, "state_format");
  assert.deepEqual(readState(null), { ok: true, state: null });
});

test("routes: make, list, open (owner only), a live world's room, members' list", async () => {
  const ann = await player("Ann");
  const bo = await player("Bo");
  const env = { MP_TICKET_SECRET: SECRET, ...fakeRooms() };
  assert.equal((await call("POST", "/api/mp/worlds", { body: { name: "x" } })).status, 401);
  const made = await call("POST", "/api/mp/worlds", { token: ann.token, body: { name: "  Ann's   <hold>  " } });
  assert.equal(made.status, 201);
  const id = made.data.world.id;
  const list = await call("GET", "/api/mp/worlds", { token: ann.token });
  assert.equal(list.data.worlds.length, 1);
  assert.equal(list.data.worlds[0].mine, true);
  assert.equal((await call("GET", "/api/mp/worlds", { token: bo.token })).data.worlds.length, 0);
  // Opening: the owner only; a room made with the world's saved state.
  assert.equal((await call("POST", `/api/mp/worlds/${id}/open`, { token: bo.token, env })).status, 403);
  assert.equal((await call("POST", `/api/mp/worlds/nope/open`, { token: ann.token, env })).status, 400);
  assert.equal((await call("POST", `/api/mp/worlds/w_0000000000000000/open`, { token: ann.token, env })).status, 404);
  assert.equal((await call("POST", `/api/mp/worlds/${id}/open`, { token: ann.token, env: {} })).status, 503);
  const open = await call("POST", `/api/mp/worlds/${id}/open`, { token: ann.token, env });
  assert.equal(open.status, 200);
  assert.equal(open.data.live, false);
  assert.equal(env.made.length, 1);
  assert.equal(env.made[0].body.world.id, id);
  assert.equal(env.made[0].body.world.seed, WORLD_SEED);
  assert.equal(env.made[0].body.creator, ann.id);
  // Opened again while that room holds it: its code, no new room.
  const again = await call("POST", `/api/mp/worlds/${id}/open`, { token: ann.token, env });
  assert.deepEqual([again.data.live, again.data.room], [true, open.data.room]);
  assert.equal(env.made.length, 1);
  // Bo played there: it's among his worlds, with its live room.
  await addMember(db, { id, pid: bo.id, now: 5 });
  const bl = (await call("GET", "/api/mp/worlds", { token: bo.token })).data.worlds;
  assert.deepEqual([bl.length, bl[0].mine, bl[0].room], [1, false, open.data.room]);
});

test("routes: a room code taken is tried again; a room that can't load the world frees it", async () => {
  const ann = await player("Ann");
  const { data } = await call("POST", "/api/mp/worlds", { token: ann.token, body: {} });
  const id = data.world.id;
  const taken = { MP_TICKET_SECRET: SECRET, ...fakeRooms((n) => (n === 1 ? { status: 409, body: { error: "taken" } } : { status: 200, body: {} })) };
  const r = await call("POST", `/api/mp/worlds/${id}/open`, { token: ann.token, env: taken });
  assert.equal(r.status, 200);
  assert.equal(taken.made.length, 2);
  assert.equal(r.data.room, taken.made[1].code);
  await releaseLease(db, { id, code: r.data.room });
  const broken = { MP_TICKET_SECRET: SECRET, ...fakeRooms(() => ({ status: 422, body: { error: "state_unreadable" } })) };
  const b = await call("POST", `/api/mp/worlds/${id}/open`, { token: ann.token, env: broken });
  assert.equal(b.status, 422);
  assert.equal((await readWorld(db, id)).version, 0);
  const row = (await db.execute({ sql: "SELECT room FROM worlds WHERE id = ?", args: [id] })).rows[0];
  assert.equal(row.room, null);   // (not left holding it)
});

test("schema: adding the world tables keeps every existing row", async () => {
  const ann = await player("Ann");
  await db.executeMultiple(schema);   // (run again, as an older database would)
  const rs = await db.execute({ sql: "SELECT COUNT(*) AS n FROM players WHERE id = ?", args: [ann.id] });
  assert.equal(Number(rs.rows[0].n), 1);
});

void listWorlds;
