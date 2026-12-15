// MP8 (MULTIPLAYER_MP8_PERSISTENT_WORLDS.md): a room that holds a persistent
// world (worlds.js). Mixed into GameRoom's prototype, so `this` is the room.
//
// - Made for a world (the Worker's /init with `world`): its saved state is put
//   into the room's own storage as the shared world (MP4's changes and time,
//   MP6's buildings, the chests' contents) and the room never asks a game for
//   its world or settlement (wq, bwq): every player, the host too, visits the
//   world, and nobody's own save is touched.
// - While it runs: changes mark it dirty; every SAVE_EVERY_MS the room saves it
//   (from its own state) over the version it holds, renewing its lease. Failed
//   saves are tried again with growing gaps; the state stays in the room's
//   storage meanwhile (which outlives the object's restarts).
// - Everyone gone: the room saves once more and lets the world go (its lease);
//   only then does it remove itself. If that save fails, it stays and tries again.
// Storage: "pwm" {id, name, owner, seed, version, rev, saved_rev, saved_at, fails, next_try, state: "ok"|"conflict"|"lease_lost", members}.
import { createClient } from "@libsql/client/web";
import { PROTOCOL_MAX, MAX_WORLD_CHUNKS as MAX_WORLD_CHUNKS_W } from "./mp.js";
import { buildState, readState, saveWorld, renewLease, releaseLease, addMember, removeMember, sha256Hex,
  SAVE_EVERY_MS, LEASE_RENEW_MS, RETRY_MS, MAX_MEMBERS } from "./worlds.js";
import { DAY_LENGTH_S } from "./world.js";
import { MAX_BUILDINGS } from "./building.js";

const SAVE_RETRY_ALARM_MS = 2_500;   // (room.js SWEEP_MS)

export const WorldRoom = {
  worldDb() {
    if (!this.db) this.db = createClient({ url: this.env.TURSO_DATABASE_URL, authToken: this.env.TURSO_AUTH_TOKEN });
    return this.db;
  },

  async worldMetaP() {
    if (this.pwm !== undefined) return this.pwm;
    this.pwm = (await this.state.storage.get("pwm")) ?? null;
    return this.pwm;
  },

  async putPwm() {
    await this.state.storage.put("pwm", this.pwm);
  },

  // A new room for a world: its saved state becomes the room's shared world.
  async importWorld(world, now) {
    const read = readState(world.state);
    if (!read.ok) return read;
    const s = read.state ?? { day: null, se: null, clock: null, props: new Map(), lo: {}, dc: {}, next: 1, blds: [], items: null };
    const src = "w:" + world.id;
    const put = {};
    // MP4: the changed cells (by area, as the room keeps them) and the time.
    const areas = {};
    for (const [i, c] of s.props) (areas[this.areaKey(i)] ??= {})[i] = c;
    Object.assign(put, areas);
    // (a new world starts on day 1, in spring, early in the morning: main.gd's new game)
    const wm = { from: src, lo: s.lo, dc: s.dc, seq: 0, day: s.day ?? 1, se: s.se ?? 0, clock: s.clock ?? DAY_LENGTH_S * 0.05, clockAt: now };
    put.wm = wm;
    // MP6: the buildings.
    for (const b of s.blds) put[`b:${b.id}`] = [b.k, b.x, b.z, b.f, b.lv, b.hp, b.to, b.left, now, b.own, 0];   // (building.js rows; work resumes from now)
    put.blm = { src, next: s.next, v: 0, at: now };
    // The chests and fields (as the host's game last said, MP6 "wd").
    if (s.items) {
      put["wd:0"] = { s: 1, of: 1, d: s.items };
      put.wd_meta = { s: 1, of: 1 };
    }
    this.pwm = { id: world.id, name: world.name, owner: world.owner, seed: world.seed, version: world.version, rev: 0, saved_rev: 0,
      saved_at: 0, fails: 0, next_try: 0, state: "ok", members: (world.members ?? []).slice(0, MAX_MEMBERS),
      loaded: { props: s.props.size, buildings: s.blds.length, version: world.version } };
    put.pwm = this.pwm;
    const entries = Object.entries(put);
    for (let i = 0; i < entries.length; i += 100) await this.state.storage.put(Object.fromEntries(entries.slice(i, i + 100)));
    return { ok: true, props: s.props.size, buildings: s.blds.length };
  },

  // Something in the world changed (cheap: a counter; the save comes later).
  async worldDirty() {
    const p = await this.worldMetaP();
    if (!p) return;
    p.rev += 1;
    if (p.rev % 20 === 1) await this.putPwm();   // (the count is kept now and then; a restart saves anyway: see worldTick)
  },

  // The world as the room has it now, for saving.
  async worldStateNow(now) {
    const ch = await this.loadChanges();
    const wm = await this.worldMeta();
    await this.loadBuildings();
    let items = null;
    const wdm = await this.state.storage.get("wd_meta");
    if (wdm) {
      const keys = [];
      for (let i = 0; i < wdm.of; i++) keys.push(`wd:${i}`);
      const chunks = await this.state.storage.get(keys);
      let text = "";
      let whole = true;
      for (let i = 0; i < wdm.of; i++) {
        const c = chunks.get(`wd:${i}`);
        if (!c || c.s !== wdm.s) whole = false;
        else text += c.d;
      }
      if (whole) items = text;
    }
    return buildState({ changes: ch, wm, blds: this.blds, next: this.blMeta?.next ?? 1, items }, now);
  },

  // One save, if one is due (or `force`). Returns true if the world is saved as it is now.
  async worldSave(now, force = false) {
    const p = await this.worldMetaP();
    if (!p || p.state !== "ok") return !p;
    if (this.worldSaving) return false;
    const dirty = p.rev !== p.saved_rev || this.worldUnsavedAtStart;
    if (!dirty && !force) {
      if (now - (p.lease_at ?? 0) > LEASE_RENEW_MS) {
        p.lease_at = now;
        try {
          if (!(await renewLease(this.worldDb(), { id: p.id, code: (await this.state.storage.get("meta")).code, now }))) {
            p.state = "lease_lost";
            await this.putPwm();
          }
        } catch {
          /* (tried again later) */
        }
      }
      return true;
    }
    if (!dirty) return true;
    if (!force && now - p.saved_at < this.worldEvery()) return false;
    if (now < p.next_try) return false;
    this.worldSaving = true;
    const rev = p.rev;
    try {
      const meta = await this.state.storage.get("meta");
      // (the snapshot is taken alone, so no change lands half in it; the write isn't)
      const text = await this.state.blockConcurrencyWhile(async () => JSON.stringify(await this.worldStateNow(now)));
      const hash = await sha256Hex(text);
      this.worldAttempt = { v: p.version, h: hash };
      let res = await saveWorld(this.worldDb(), { id: p.id, code: meta.code, version: p.version, state: text, hash, now });
      // A save whose answer was lost (p.try) that did go through: the stored version
      // is the next one, with that save's hash. It's ours: carry on from it.
      if (!res.ok && res.why === "conflict" && p.try && res.stored === p.try.v + 1 && res.stored_hash === p.try.h && p.try.v === p.version) {
        p.version = res.stored;
        this.worldStats = this.worldStats ?? { saves: 0, again: 0, failed: 0, bytes: 0, last_ms: 0 };
        this.worldStats.again += 1;
        this.worldAttempt = { v: p.version, h: hash };
        res = await saveWorld(this.worldDb(), { id: p.id, code: meta.code, version: p.version, state: text, hash, now });
      }
      delete p.try;
      this.worldStats = this.worldStats ?? { saves: 0, again: 0, failed: 0, bytes: 0, last_ms: 0 };
      if (res.ok) {
        p.version = res.version;
        p.saved_rev = rev;
        p.saved_at = now;
        p.lease_at = now;
        p.fails = 0;
        p.next_try = 0;
        this.worldUnsavedAtStart = false;
        this.worldStats.saves += 1;
        if (res.again) this.worldStats.again += 1;
        this.worldStats.bytes = text.length;
        this.worldStats.last_ms = Date.now() - now;
        await this.putPwm();
        this.tellWorld({ t: "wsv", v: p.version, at: now });
        return p.rev === rev;
      }
      // Someone else's save is newer, or another room holds the world now: this room
      // stops saving (it never overwrites), and says so.
      p.state = res.why === "lease_lost" ? "lease_lost" : "conflict";
      await this.putPwm();
      this.tellWorld({ t: "wsv", v: p.version, err: p.state });
      return false;
    } catch (e) {
      // The database didn't answer: try again later (the state is safe in the room
      // meanwhile). The save may have gone through all the same: noted (its version
      // and hash), so the next try knows it for ours (above).
      if (this.worldAttempt) p.try = this.worldAttempt;
      p.fails += 1;
      p.next_try = now + this.worldRetry(p.fails);
      this.worldStats = this.worldStats ?? { saves: 0, again: 0, failed: 0, bytes: 0, last_ms: 0 };
      this.worldStats.failed += 1;
      await this.putPwm();
      if (p.fails === 1 || p.fails % 5 === 0) this.tellWorld({ t: "wsv", v: p.version, err: "retrying", fails: p.fails });
      return false;
    } finally {
      this.worldSaving = false;
      this.worldAttempt = null;
    }
  },

  // How often a changed world is saved, and the waits after failed saves (tests shorten them).
  worldEvery() {
    return Number(this.env?.MP_WORLD_SAVE_MS) || SAVE_EVERY_MS;
  },

  worldRetry(fails) {
    const scale = (Number(this.env?.MP_WORLD_RETRY_MS) || RETRY_MS[0]) / RETRY_MS[0];
    return RETRY_MS[Math.min(fails - 1, RETRY_MS.length - 1)] * scale;
  },

  tellWorld(m) {
    this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, ...m }));
  },

  // Called after each sweep (outside its lock, so a slow database never holds up play).
  async worldTick(now) {
    const p = await this.worldMetaP();
    if (!p) return;
    if (this.worldFirstTick === undefined) {
      // (the object was restarted: what changed since the last save may not be counted; save once to be sure)
      this.worldFirstTick = false;
      if (p.saved_at === 0 || p.rev !== p.saved_rev) this.worldUnsavedAtStart = true;
    }
    await this.worldSave(now);
  },

  // Everyone has gone: save, then let the world go. Returns true when the room may be removed.
  async worldLetGo(now) {
    const p = await this.worldMetaP();
    if (!p) return true;
    if (p.state === "ok") {
      p.next_try = Math.min(p.next_try, now);
      const saved = await this.worldSave(now, true);
      if (!saved) return false;
    }
    try {
      const meta = await this.state.storage.get("meta");
      if (p.state !== "lease_lost") await releaseLease(this.worldDb(), { id: p.id, code: meta.code });
    } catch {
      return false;   // (the lease runs out by itself anyway)
    }
    return true;
  },

  // After each sweep, outside its lock: new members written, the world saved
  // when due, or (everyone gone) saved and let go, and then the room removed.
  async worldAfterSweep(now) {
    const p = await this.worldMetaP();
    if (!p) return;
    for (const pid of [...(this.worldNewMembers ?? [])]) {
      try {
        await addMember(this.worldDb(), { id: p.id, pid, now });
        this.worldNewMembers.delete(pid);
      } catch {
        break;   // (the database is away: next sweep)
      }
    }
    for (const pid of [...(this.worldGoneMembers ?? [])]) {
      try {
        await removeMember(this.worldDb(), { id: p.id, pid });
        this.worldGoneMembers.delete(pid);
      } catch {
        break;
      }
    }
    if (!this.worldGoing) return this.worldTick(now);
    this.worldGoing = false;
    // Still empty? Then shut (nobody new comes in), save, let go, and remove the room.
    const shut = await this.state.blockConcurrencyWhile(async () => {
      const meta = await this.state.storage.get("meta");
      const members = (await this.state.storage.get("members")) || {};
      const open = this.state.getWebSockets().filter((w) => w.deserializeAttachment()?.stage === "in").length;
      if (!meta || Object.keys(members).length || open) return false;
      if (meta.phase !== "closed") {
        meta.phase = "closed";
        await this.state.storage.put("meta", meta);
        await this.unpublish(meta);
      }
      return true;
    });
    if (!shut) return;
    if (!(await this.worldLetGo(now))) {
      await this.state.storage.setAlarm(Date.now() + SAVE_RETRY_ALARM_MS);   // (tried again; the sweep sees it's still empty)
      return;
    }
    await this.state.blockConcurrencyWhile(async () => {
      await this.state.storage.deleteAll();   // the world is saved and free; the room's code is free again
      this.pwm = undefined;
      this.changes = null;
      this.blds = null;
      this.ledgers = null;
      this.trades = null;
      this.worldFirstTick = undefined;
    });
  },

  // MP9: the host's game's chests and fields (a "wd" snapshot, chunks s/of) before a
  // world keeps them: JSON {items: {"x,y": {item: count}}, growth: {"x,y": 0..1}}, each
  // "x,y" a tile (a building's; one just taken down may still be named: loading fills
  // only buildings that exist), item names as the game's, counts 0..100000, at most
  // as many entries as buildings may stand.
  // A world room's "wd" chunks: kept aside (wdn:<i>) until the last one is in; the whole
  // snapshot is then checked, and only if it's good does it replace the kept one (wd:<i>,
  // wd_meta) and go to the other players. A bad one changes nothing.
  async onWorldItems(ws, att, msg) {
    await this.state.storage.put(`wdn:${msg.i}`, { s: msg.s, of: msg.of, d: msg.d });
    if (msg.i !== msg.of - 1) return;
    const keys = [];
    for (let i = 0; i < msg.of; i++) keys.push(`wdn:${i}`);
    const parts = await this.state.storage.get(keys);
    const chunks = [];
    for (let i = 0; i < msg.of; i++) {
      const c = parts.get(`wdn:${i}`);
      if (!c || c.s !== msg.s) {
        chunks.length = 0;
        break;
      }
      chunks.push(c);
    }
    const stagedOld = [];
    for (let i = 0; i < MAX_WORLD_CHUNKS_W; i++) stagedOld.push(`wdn:${i}`);
    await this.state.storage.delete(stagedOld);
    if (!chunks.length || !this.worldItemsOk(chunks.map((c) => c.d).join(""))) return this.send(ws, { t: "error", code: "bad_world" });
    const put = { wd_meta: { s: msg.s, of: msg.of } };
    chunks.forEach((c, i) => (put[`wd:${i}`] = c));
    await this.state.storage.put(put);
    const stale = [];
    for (let i = msg.of; i < MAX_WORLD_CHUNKS_W; i++) stale.push(`wd:${i}`);
    await this.state.storage.delete(stale);
    await this.worldDirty();
    chunks.forEach((c, i) => this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "wd", n: att.n, s: msg.s, i, of: msg.of, d: c.d }), ws));
  },

  worldItemsOk(text) {
    let snap;
    try {
      snap = JSON.parse(text);
    } catch {
      return false;
    }
    if (!snap || typeof snap !== "object" || Array.isArray(snap)) return false;
    if (Object.keys(snap).some((k) => k !== "items" && k !== "growth")) return false;
    const isObj = (o) => o && typeof o === "object" && !Array.isArray(o);
    const cellOk = (c) => /^\d{1,4},\d{1,4}$/.test(c);
    if (Object.keys(isObj(snap.items) ? snap.items : {}).length > MAX_BUILDINGS || Object.keys(isObj(snap.growth) ? snap.growth : {}).length > MAX_BUILDINGS) return false;
    for (const [cell, inside] of Object.entries(isObj(snap.items) ? snap.items : {})) {
      if (!cellOk(cell) || !isObj(inside) || Object.keys(inside).length > 64) return false;
      for (const [item, n] of Object.entries(inside)) {
        if (!/^[a-z_]{1,24}$/.test(item) || !Number.isInteger(n) || n < 0 || n > 100000) return false;
      }
    }
    for (const [cell, g] of Object.entries(isObj(snap.growth) ? snap.growth : {})) {
      if (!cellOk(cell) || typeof g !== "number" || !(g >= 0 && g <= 1)) return false;
    }
    if ((snap.items !== undefined && !isObj(snap.items)) || (snap.growth !== undefined && !isObj(snap.growth))) return false;
    return true;
  },

  // MP9: a player removed by the host is no longer one of the world's members (they
  // need an invitation to come back); written to the database after the sweep.
  async worldForget(pid) {
    const p = await this.worldMetaP();
    if (!p || pid === p.owner) return;
    p.members = p.members.filter((x) => x !== pid);
    await this.putPwm();
    this.worldNewMembers?.delete(pid);
    (this.worldGoneMembers ??= new Set()).add(pid);
  },

  // A player seated in a world's room: they're one of its members (listed among
  // their worlds; written to the database after the sweep), and are told which world it is.
  async worldOnSeat(ws, pid, meta) {
    const p = await this.worldMetaP();
    if (!p) return;
    if (!p.members.includes(pid) && p.members.length < MAX_MEMBERS) {
      p.members.push(pid);
      await this.putPwm();
      (this.worldNewMembers ??= new Set()).add(pid);
    }
    if (meta.phase !== "playing") return;
    await this.loadBuildings();
    const ch = await this.loadChanges();
    const wd = (await this.state.storage.get("wd_meta")) ? 1 : 0;
    this.send(ws, { t: "wi", id: p.id, name: p.name, seed: p.seed, wv: p.version, np: ch.size, nb: this.blds.size, wd, saved_at: p.saved_at, st: p.state });
  },

  // A game says what it loaded of the world. The same as the room's: noted. Not:
  // the room sends its world again (once per seat; a second mismatch is only counted).
  async onWorldAck(ws, att, msg) {
    const p = await this.worldMetaP();
    if (!p) return this.send(ws, { t: "error", code: "not_a_world" });
    await this.loadBuildings();
    const ch = await this.loadChanges();
    this.worldAcks ??= { ok: 0, resent: 0, mismatch: 0 };
    if (msg.np === ch.size && msg.nb === this.blds.size) {
      this.worldAcks.ok += 1;
      att.wk = 1;
      ws.serializeAttachment(att);
      return this.send(ws, { t: "wko", wv: p.version });
    }
    if (att.wk === -1) {
      this.worldAcks.mismatch += 1;
      return this.send(ws, { t: "wko", wv: p.version, bad: 1, np: ch.size, nb: this.blds.size });
    }
    att.wk = -1;
    ws.serializeAttachment(att);
    this.worldAcks.resent += 1;
    const meta = await this.state.storage.get("meta");
    await this.sendSharedWorld(ws, await this.worldMeta());
    this.sendBuildings(ws, meta);
    this.send(ws, { t: "wi", id: p.id, name: p.name, seed: p.seed, wv: p.version, np: ch.size, nb: this.blds.size, saved_at: p.saved_at, st: p.state, again: 1 });
  },

  // What joining players are told of the world (for the lobby and the game).
  async worldInfo() {
    const p = await this.worldMetaP();
    return p ? { id: p.id, name: p.name, owner: p.owner, seed: p.seed, version: p.version, saved_at: p.saved_at, state: p.state } : null;
  },
};

