// MP8 (MULTIPLAYER_MP8_PERSISTENT_WORLDS.md): persistent multiplayer worlds.
//
// A world is a row in Turso (`worlds`): its id, name, owner, seed, island,
// version, when it was created and last saved, and its state: what the room
// keeps of the shared world (MP4's changed trees, rocks and places, MP6's
// buildings, the day, season and clock, and what the host's game says is in
// the chests and fields). A world is opened by its owner, which makes a room
// for it (or joins the live one); the room loads the world's state, keeps it in
// its own storage while the session runs, and saves it back:
//   - built by the room from its own state, never sent by a game;
//   - every SAVE_EVERY_MS while something changed, and when the last player
//     leaves (the room isn't removed until that save is in);
//   - in one statement, only over the version the room loaded or last saved
//     (UPDATE ... WHERE version = ?): a stale or second writer changes nothing;
//   - with the state's hash, so a retried save that did go through is known as done.
// A room holds a world on a lease (`room`, `lease_until`) that it renews as it
// saves; nobody else can open it meanwhile. Players' own packs and progress stay
// in their own cloud saves (`saves`), as before.
//
// Pure helpers and the SQL; the room (room_world.js) and the Worker (app.js) use them.
import { cleanChange, inWorld, cellIndex } from "./world.js";
import { WORLD_SIZE } from "./world_table.js";
import { kindInfo, BUILD_RULES, fullHp } from "./building.js";

export const WORLD_SEED = 20261119;          // main.gd WORLD_SEED: the island every world is made on
export const ISLAND_ID = 1;                  // main.gd ISLAND_ID
export const FORMAT = 1;                     // the state's format (a later one migrates on load)
export const MAX_WORLDS_PER_PLAYER = 10;
export const MAX_MEMBERS = 64;
export const LEASE_MS = 5 * 60_000;          // a room's hold on its world, renewed while it runs
export const SAVE_EVERY_MS = 20_000;         // while something changed
export const LEASE_RENEW_MS = 2 * 60_000;    // renewed this often even when nothing changed
export const RETRY_MS = [5_000, 10_000, 20_000, 40_000, 60_000];   // after a failed save
export const MAX_STATE = 8_000_000;          // characters of a world's state (about 80,000 changed cells and 1,500 buildings fit)
export const WORLD_ID = /^w_[0-9a-f]{16}$/;

export const WORLD_TABLES = `
CREATE TABLE IF NOT EXISTS worlds (
  id           TEXT PRIMARY KEY,
  owner_id     TEXT NOT NULL REFERENCES players(id),
  name         TEXT NOT NULL,
  seed         INTEGER NOT NULL,
  island       INTEGER NOT NULL,
  format       INTEGER NOT NULL DEFAULT 1,
  created_at   INTEGER NOT NULL,
  version      INTEGER NOT NULL DEFAULT 0,
  saved_at     INTEGER NOT NULL DEFAULT 0,
  state        TEXT,
  state_hash   TEXT,
  state_size   INTEGER NOT NULL DEFAULT 0,
  room         TEXT,
  lease_until  INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS worlds_owner ON worlds (owner_id, created_at);
CREATE TABLE IF NOT EXISTS world_members (
  world_id   TEXT NOT NULL REFERENCES worlds(id),
  player_id  TEXT NOT NULL REFERENCES players(id),
  role       TEXT NOT NULL CHECK (role IN ('owner', 'player')),
  added_at   INTEGER NOT NULL,
  PRIMARY KEY (world_id, player_id)
);
CREATE INDEX IF NOT EXISTS world_members_player ON world_members (player_id);
`;

export function newWorldId() {
  return "w_" + [...crypto.getRandomValues(new Uint8Array(8))].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export function cleanWorldName(name, fallback) {
  const s = typeof name === "string" ? name.replace(/[^\p{L}\p{N} '\-]/gu, "").trim().slice(0, 40) : "";
  return s || fallback;
}

export async function sha256Hex(text) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// ---------- The state ----------

// What a world keeps, from the room's own record of it. `parts`:
//   changes  Map cell index -> [type, hp, regrow day]   (MP4)
//   wm       {day, se, clock, clockAt, lo, dc}          (MP4)
//   blds     Map id -> building {id, k, x, z, f, lv, hp, to, left, at, own, built}, next  (MP6)
//   items    the host's game's last word on what's in the chests and fields (MP6 "wd"), text or null
export function buildState(parts, now) {
  const props = [];
  for (const [i, c] of parts.changes ?? []) props.push([i, c[0], c[1], c[2]]);
  props.sort((a, b) => a[0] - b[0]);
  const b = [...(parts.blds?.values() ?? [])].sort((x, y) => x.id - y.id)
    .map((x) => [x.id, x.k, x.x, x.z, x.f, x.lv, Math.round(x.hp * 10) / 10, x.to, Math.round(workLeftAt(x, now) * 10) / 10, x.own ?? "", x.built ? 1 : 0]);
  const wm = parts.wm ?? {};
  let clock;
  if (Number.isFinite(wm.clock)) clock = Math.round((wm.clock + Math.max(0, now - (wm.clockAt ?? now)) / 1000) * 10) / 10;
  return {
    f: FORMAT,
    day: Number.isInteger(wm.day) ? wm.day : null,
    se: Number.isInteger(wm.se) ? wm.se : null,
    clock: clock ?? null,
    props,
    lo: wm.lo ?? {},
    dc: wm.dc ?? {},
    next: parts.next ?? 1,
    b,
    items: typeof parts.items === "string" ? parts.items : null,
  };
}

function workLeftAt(x, now) {
  if (!x.to) return 0;
  return Math.max(0, x.left - (now - x.at) / 1000);
}

// A stored state, checked (the room loads only what it could have made itself).
// Returns {ok, state} or {ok: false, why}.
export function readState(text) {
  if (text === null || text === undefined || text === "") return { ok: true, state: null };
  if (typeof text !== "string" || text.length > MAX_STATE) return { ok: false, why: "state_too_large" };
  let s;
  try {
    s = JSON.parse(text);
  } catch {
    return { ok: false, why: "state_unreadable" };
  }
  if (!s || typeof s !== "object" || s.f !== FORMAT) return { ok: false, why: "state_format" };
  const props = new Map();
  for (const row of Array.isArray(s.props) ? s.props : []) {
    if (!Array.isArray(row) || row.length !== 4 || !Number.isInteger(row[0]) || row[0] < 0 || row[0] >= WORLD_SIZE * WORLD_SIZE) continue;
    const c = cleanChange([row[0] % WORLD_SIZE, Math.floor(row[0] / WORLD_SIZE), row[1], row[2], row[3]]);
    if (c) props.set(row[0], c.slice(2));
  }
  const blds = [];
  const seen = new Set();
  for (const r of Array.isArray(s.b) ? s.b : []) {
    if (!Array.isArray(r) || r.length < 11) continue;
    const [id, k, x, z, f, lv, hp, to, left, own, built] = r;
    const info = kindInfo(k);
    if (!Number.isInteger(id) || id < 1 || seen.has(id) || !info || !inWorld(x, z)) continue;
    const level = Number.isInteger(lv) && lv >= 1 && lv <= BUILD_RULES.max_level ? lv : 1;
    seen.add(id);
    blds.push({ id, k, x, z, f: info.turns && Number.isInteger(f) ? f & 3 : 0, lv: level, hp: Math.min(fullHp(k, level), Math.max(1, Number(hp) || 1)),
      to: Number.isInteger(to) && to === level + 1 ? to : 0, left: Math.max(0, Number(left) || 0), own: typeof own === "string" ? own.slice(0, 64) : "",
      built: 0 });
  }
  const clean = (o, max) => (o && typeof o === "object" && !Array.isArray(o) ? Object.fromEntries(Object.entries(o).slice(0, max)) : {});
  return {
    ok: true,
    state: {
      day: Number.isInteger(s.day) && s.day >= 0 && s.day < 1e6 ? s.day : null,
      se: [0, 1, 2, 3].includes(s.se) ? s.se : null,
      clock: Number.isFinite(s.clock) && s.clock >= 0 ? s.clock : null,
      props,
      lo: clean(s.lo, 500),
      dc: clean(s.dc, 500),
      next: Number.isInteger(s.next) && s.next >= 1 ? Math.max(s.next, ...blds.map((b) => b.id + 1), 1) : Math.max(1, ...blds.map((b) => b.id + 1)),
      blds,
      items: typeof s.items === "string" && s.items.length <= 2_000_000 ? s.items : null,
    },
  };
}

// ---------- The database ----------

export async function createWorld(db, { owner, name, now }) {
  const n = await db.execute({ sql: "SELECT COUNT(*) AS n FROM worlds WHERE owner_id = ?", args: [owner] });
  if (Number(n.rows[0].n) >= MAX_WORLDS_PER_PLAYER) return { error: "too_many_worlds" };
  const id = newWorldId();
  await db.batch([
    { sql: "INSERT INTO worlds (id, owner_id, name, seed, island, format, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
      args: [id, owner, name, WORLD_SEED, ISLAND_ID, FORMAT, now] },
    { sql: "INSERT INTO world_members (world_id, player_id, role, added_at) VALUES (?, ?, 'owner', ?)", args: [id, owner, now] },
  ], "write");
  return { world: { id, name, owner, seed: WORLD_SEED, island: ISLAND_ID, created_at: now, version: 0, saved_at: 0 } };
}

// The worlds a player owns or has played in (their members), newest first.
export async function listWorlds(db, pid, now) {
  const rs = await db.execute({
    sql: `SELECT w.id, w.name, w.owner_id, p.name AS owner_name, w.seed, w.created_at, w.version, w.saved_at, w.state_size,
                 w.room, w.lease_until, m.role
          FROM world_members m JOIN worlds w ON w.id = m.world_id JOIN players p ON p.id = w.owner_id
          WHERE m.player_id = ? ORDER BY w.saved_at DESC, w.created_at DESC LIMIT 50`,
    args: [pid],
  });
  return rs.rows.map((r) => ({
    id: r.id, name: r.name, owner: r.owner_id, owner_name: r.owner_name, mine: r.owner_id === pid, seed: Number(r.seed),
    created_at: Number(r.created_at), version: Number(r.version), saved_at: Number(r.saved_at), size: Number(r.state_size),
    room: r.room && Number(r.lease_until) > now ? r.room : null,
  }));
}

// The owner opens a world: the room `code` takes it, unless a live room has it (then that room's code).
export async function leaseWorld(db, { id, owner, code, now }) {
  const rs = await db.execute({ sql: "SELECT owner_id, room, lease_until FROM worlds WHERE id = ?", args: [id] });
  const row = rs.rows[0];
  if (!row) return { error: "no_such_world" };
  if (row.owner_id !== owner) return { error: "not_owner" };
  if (row.room && Number(row.lease_until) > now) return { live: row.room };
  const up = await db.execute({
    sql: "UPDATE worlds SET room = ?, lease_until = ? WHERE id = ? AND owner_id = ? AND (room IS NULL OR lease_until <= ?)",
    args: [code, now + LEASE_MS, id, owner, now],
  });
  if (up.rowsAffected !== 1) {
    const again = await db.execute({ sql: "SELECT room FROM worlds WHERE id = ?", args: [id] });
    return { live: again.rows[0]?.room ?? null };
  }
  return { ok: true };
}

export async function readWorld(db, id) {
  const rs = await db.execute({
    sql: "SELECT id, owner_id, name, seed, island, format, created_at, version, saved_at, state, state_hash FROM worlds WHERE id = ?",
    args: [id],
  });
  const r = rs.rows[0];
  if (!r) return null;
  const members = await db.execute({ sql: "SELECT player_id FROM world_members WHERE world_id = ? LIMIT ?", args: [id, MAX_MEMBERS] });
  return { id: r.id, owner: r.owner_id, name: r.name, seed: Number(r.seed), island: Number(r.island), format: Number(r.format),
    created_at: Number(r.created_at), version: Number(r.version), saved_at: Number(r.saved_at), state: r.state ?? null,
    hash: r.state_hash ?? null, members: members.rows.map((m) => m.player_id) };
}

export async function releaseLease(db, { id, code }) {
  await db.execute({ sql: "UPDATE worlds SET room = NULL, lease_until = 0 WHERE id = ? AND room = ?", args: [id, code] });
}

// One save, over `version` (the one this room loaded or last saved), as this room
// holding the lease. Returns {ok, version} or {ok: false, why: "conflict"|"lease_lost"}.
// A save retried after it went through (the answer was lost) is recognised by its hash.
export async function saveWorld(db, { id, code, version, state, hash, now }) {
  const up = await db.execute({
    sql: `UPDATE worlds SET state = ?, state_hash = ?, state_size = ?, version = version + 1, saved_at = ?, lease_until = ?
          WHERE id = ? AND version = ? AND room = ?`,
    args: [state, hash, state.length, now, now + LEASE_MS, id, version, code],
  });
  if (up.rowsAffected === 1) return { ok: true, version: version + 1 };
  const rs = await db.execute({ sql: "SELECT version, state_hash, room FROM worlds WHERE id = ?", args: [id] });
  const row = rs.rows[0];
  if (!row) return { ok: false, why: "no_such_world" };
  if (Number(row.version) === version + 1 && row.state_hash === hash && row.room === code) return { ok: true, version: version + 1, again: true };
  if (row.room !== code) return { ok: false, why: "lease_lost" };
  return { ok: false, why: "conflict", stored: Number(row.version), stored_hash: row.state_hash ?? null };
}

export async function renewLease(db, { id, code, now }) {
  const up = await db.execute({ sql: "UPDATE worlds SET lease_until = ? WHERE id = ? AND room = ?", args: [now + LEASE_MS, id, code] });
  return up.rowsAffected === 1;
}

// MP9: a player the host removed (never the owner).
export async function removeMember(db, { id, pid }) {
  await db.execute({ sql: "DELETE FROM world_members WHERE world_id = ? AND player_id = ? AND role = 'player'", args: [id, pid] });
}

export async function addMember(db, { id, pid, now }) {
  await db.execute({ sql: "INSERT OR IGNORE INTO world_members (world_id, player_id, role, added_at) VALUES (?, ?, 'player', ?)", args: [id, pid, now] });
}
