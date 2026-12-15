// MP6 (MULTIPLAYER_MP6_SHARED_BUILDING_AND_SETTLEMENTS.md): the shared
// settlement, kept and decided by the room (GameRoom, room.js; the rules are in
// building.js). Mixed into GameRoom's prototype, so `this` is the room.
//
// Storage (the Durable Object's own, as the rest of the room):
//   blm          {src, next, v, at}   whose save the settlement came from, the next id, its version
//   b:<id>       [kind, x, z, facing, level, hp, to, left, at, owner pid, built ms]
//   lg:<pid>     {s, i, m}            a player's ledger (building.js): from their save at time s
//   bq:<pid>     {r, ans}             their last building request and its answer (sent again if repeated)
// Nothing goes to Turso from here: the settlement's durable copy is the host's
// save (its game applies every decision to its own world and saves it, locally
// and to the cloud, as always); when a room starts it takes the settlement from
// the host's game (bwq/bw).
import { PROTOCOL_MAX, validateBuildAction, islandAt, MAX_WORLD_CHUNKS } from "./mp.js";
import { inWorld, cellIndex, propAt, distToCell } from "./world.js";
import { applyDelta, REPLAY_WINDOW_MS } from "./trade.js";
import {
  BUILDINGS, BUILD_RULES, BUILD_BUFFER_M, NEAR_BUILDING_M, HELP_NEAR_M, HELP_MIN_MS, ACTION_MIN_MS, MAX_BUILDINGS, BUILD_OVER,
  kindInfo, footprint, fullHp, upgradeCost, refund, repairOf, workLeft, canAfford, charge, credit,
} from "./building.js";

const CHUNK_TEXT = 12000;
const HOST_ANSWER_MS = 20_000;   // a build or take-down the host's game hasn't confirmed by then: refused
const ROW = { k: 0, x: 1, z: 2, f: 3, lv: 4, hp: 5, to: 6, left: 7, at: 8, own: 9, built: 10 };

function hostOf(meta) {
  return meta?.host ?? meta?.creator ?? null;
}

function toB(id, r) {
  return { id, k: r[0], x: r[1], z: r[2], f: r[3], lv: r[4], hp: r[5], to: r[6], left: r[7], at: r[8], own: r[9], built: r[10] };
}

function toRow(b) {
  return [b.k, b.x, b.z, b.f, b.lv, b.hp, b.to, b.left, b.at, b.own, b.built];
}

// What everyone is told about a building (as of now): [id, kind, x, z, facing, level, hp, to, seconds left, owner].
function wire(b, now) {
  return [b.id, b.k, b.x, b.z, b.f, b.lv, Math.round(b.hp), b.to, Math.round(workLeft(b, now) * 10) / 10, b.own ?? ""];
}

export const BuildingRoom = {
  // ---------- The registry ----------

  async loadBuildings() {
    if (this.blds) return this.blds;
    this.blds = new Map();
    this.occ = new Map();
    this.blMeta = (await this.state.storage.get("blm")) ?? { src: null, next: 1, v: 0, at: 0 };
    const all = await this.state.storage.list({ prefix: "b:" });
    for (const [key, row] of all) this.index(toB(Number(key.slice(2)), row));
    this.pendingB ??= new Map();
    this.ledgers ??= new Map();
    this.buildStats ??= { actions: 0, done: 0, refused: 0, repeats: 0, hostAsks: 0, deltas: 0, snapshots: 0, damage: 0, writes: 0 };
    return this.blds;
  },

  index(b) {
    this.blds.set(b.id, b);
    for (const [x, z] of footprint(b.k, b.x, b.z, b.f)) this.occ.set(cellIndex(x, z), b.id);
  },

  unindex(b) {
    this.blds.delete(b.id);
    for (const [x, z] of footprint(b.k, b.x, b.z, b.f)) if (this.occ.get(cellIndex(x, z)) === b.id) this.occ.delete(cellIndex(x, z));
  },

  // Writes the buildings that changed (and the registry's version) in one go.
  async saveBuildings(changed = [], gone = []) {
    this.blMeta.v += 1;
    this.blMeta.at = Date.now();
    const put = { blm: this.blMeta };
    for (const b of changed) put[`b:${b.id}`] = toRow(b);
    await this.state.storage.put(put);
    if (gone.length) await this.state.storage.delete(gone.map((id) => `b:${id}`));
    this.buildStats.writes += 1;
    await this.worldDirty?.();   // MP8: the world is saved with it
  },

  // ---------- Joining ----------

  // Everyone who joins a game under way: the settlement as the room has it. If
  // it has none yet, the host's game is asked for its own (bwq).
  async buildingOnSeat(ws, meta) {
    await this.loadBuildings();
    const att = ws.deserializeAttachment();
    if (this.blMeta.src === null) {
      if (att?.pid === hostOf(meta)) this.send(ws, { t: "bwq" });
      return;
    }
    this.sendBuildings(ws, meta);
  },

  socketOfPid(pid) {
    for (const other of this.state.getWebSockets()) {
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.pid === pid) return other;
    }
    return null;
  },

  sendBuildings(ws, meta) {
    const now = Date.now();
    const rows = [...this.blds.values()].map((b) => wire(b, now));
    const text = JSON.stringify({ v: this.blMeta.v, src: this.blMeta.src, bm: meta?.bm ?? 0, b: rows });
    const of = Math.max(1, Math.ceil(text.length / CHUNK_TEXT));
    this.sentBs = (this.sentBs ?? 0) + 1;
    for (let i = 0; i < of; i++) this.send(ws, { t: "bs", s: this.sentBs, i, of, d: text.slice(i * CHUNK_TEXT, (i + 1) * CHUNK_TEXT) });
    this.buildStats.snapshots += 1;
  },

  // The host's game's settlement, in chunks (bw): the room's from now on.
  // Rows: [x, z, kind, facing, level, hp, to, left, owner pid?].
  async onHostBuildings(ws, att, msg) {
    if ((await this.state.storage.get("meta"))?.world) return this.send(ws, { t: "error", code: "world_room" });   // (MP8)
    const meta = await this.state.storage.get("meta");
    if (att.pid !== hostOf(meta)) return this.send(ws, { t: "error", code: "not_host" });
    await this.loadBuildings();
    if (this.blMeta.src !== null) return;   // (already has one: the room's carries on)
    if (msg.of < 1 || msg.of > MAX_WORLD_CHUNKS || msg.i < 0 || msg.i >= msg.of) return this.send(ws, { t: "error", code: "bad_world" });
    this.bwParts ??= new Map();
    if (!this.bwParts.has(msg.s)) this.bwParts.set(msg.s, new Map());
    const parts = this.bwParts.get(msg.s);
    parts.set(msg.i, msg.d);
    if (parts.size < msg.of) return;
    this.bwParts.clear();
    let data;
    try {
      data = JSON.parse([...Array(msg.of).keys()].map((i) => parts.get(i)).join(""));
    } catch {
      return this.send(ws, { t: "error", code: "bad_world" });
    }
    const now = Date.now();
    for (const r of Array.isArray(data?.b) ? data.b.slice(0, MAX_BUILDINGS) : []) {
      if (!Array.isArray(r) || r.length < 8) continue;
      const [x, z, k, f0, lv0, hp0, to0, left0, own0] = r;
      const info = kindInfo(k);
      if (!info || !inWorld(x, z)) continue;
      const f = info.turns && Number.isInteger(f0) ? f0 & 3 : 0;
      const cells = footprint(k, x, z, f);
      if (cells.some(([cx, cz]) => !inWorld(cx, cz) || this.occ.has(cellIndex(cx, cz)))) continue;   // (overlaps: the first stays)
      const lv = Number.isInteger(lv0) && lv0 >= 1 && lv0 <= BUILD_RULES.max_level ? lv0 : 1;
      const to = Number.isInteger(to0) && to0 === lv + 1 && upgradeCost(k, to0) ? to0 : 0;
      const b = {
        id: this.blMeta.next++, k, x, z, f, lv, hp: Math.min(Math.max(Number(hp0) || 0, 1), fullHp(k, lv)),
        to, left: to ? Math.min(Math.max(Number(left0) || 0, 0), BUILD_RULES.build_time[String(to)]) : 0, at: now,
        own: typeof own0 === "string" && own0.length <= 64 && own0 ? own0 : att.pid, built: 0,
      };
      this.index(b);
    }
    this.blMeta.src = att.pid;
    await this.state.storage.put({ blm: this.blMeta });
    const put = {};
    let n = 0;
    for (const b of this.blds.values()) {
      put[`b:${b.id}`] = toRow(b);
      if (++n % 100 === 0) {
        await this.state.storage.put(put);
        for (const k of Object.keys(put)) delete put[k];
      }
    }
    if (Object.keys(put).length) await this.state.storage.put(put);
    await this.saveBuildings();
    for (const other of this.state.getWebSockets()) {
      if (other.deserializeAttachment()?.stage === "in") this.sendBuildings(other, meta);
    }
  },

  // ---------- A player's ledger (building.js) ----------

  // From a ticket's pack (on joining, or a fresh one after a save): a newer save
  // starts it afresh; one no newer than what it has keeps what the room counted since.
  async ledgerFromTicket(pid, seed) {
    await this.loadBuildings();
    const key = `lg:${pid}`;
    let lg = this.ledgers.get(pid) ?? (await this.state.storage.get(key)) ?? null;
    // A save is "newer" by when the Worker stored it (u, its clock), else by its own time (s).
    const k = seed ? seed.u || seed.s : 0;
    if (seed && (!lg || k > (lg.k ?? lg.s ?? 0))) {
      const journal = lg?.j ?? [];
      lg = { s: seed.s, k, i: { ...seed.i }, m: seed.m, j: journal };
      // MP7: trades and gifts the room made for this player that the save doesn't
      // say it has applied (made shortly before or after it): counted again on top.
      for (const e of journal) {
        if (!(seed.a ?? []).includes(e.id) && e.at > k - REPLAY_WINDOW_MS) applyDelta(lg.i, e.d);
      }
    }
    if (!lg) lg = { s: 0, k: 0, i: {}, m: 0, j: [] };
    this.ledgers.set(pid, lg);
    await this.state.storage.put(key, lg);
    return lg;
  },

  async ledgerOf(pid) {
    await this.loadBuildings();
    let lg = this.ledgers.get(pid);
    if (!lg) {
      lg = (await this.state.storage.get(`lg:${pid}`)) ?? { s: 0, i: {}, m: 0 };
      this.ledgers.set(pid, lg);
    }
    return lg;
  },

  // What the room gave a player (a strike's yield, a find, loot, a chest): counted.
  async ledgerCredit(pid, items) {
    if (!pid || !items || !Object.keys(items).length) return;
    const lg = await this.ledgerOf(pid);
    credit(lg.i, items);
    await this.state.storage.put(`lg:${pid}`, lg);
  },

  async ledgerCharge(pid, items) {
    const lg = await this.ledgerOf(pid);
    charge(lg.i, items);
    for (const [k, v] of Object.entries(lg.i)) if (v < 0) lg.i[k] = 0;
    await this.state.storage.put(`lg:${pid}`, lg);
  },

  // ---------- Building actions ----------

  async onBuildAction(ws, att, msg, now) {
    const why = validateBuildAction(msg);
    if (why) return this.send(ws, { t: "br", r: msg.r, ok: 0, w: why });
    const meta = await this.state.storage.get("meta");
    await this.loadBuildings();
    this.buildStats.actions += 1;
    const answer = async (ans, keep = true) => {
      const a = { t: "br", r: msg.r, ...ans };
      if (!a.ok) this.buildStats.refused += 1;
      if (keep) {
        this.lastB.set(att.pid, { r: msg.r, ans: a });
        await this.state.storage.put(`bq:${att.pid}`, { r: msg.r, ans: a });
      }
      this.send(this.socketOfPid(att.pid) ?? ws, a);   // (their connection now: they may have reconnected meanwhile)
    };
    const no = (w) => answer({ ok: 0, w });
    // Once per request: the same number again gets the same answer (a resend
    // after a reconnect), an older one is refused, one still waiting is ignored.
    this.lastB ??= new Map();
    const last = this.lastB.get(att.pid) ?? (await this.state.storage.get(`bq:${att.pid}`));
    if (last && msg.r === last.r) {
      this.buildStats.repeats += 1;
      return this.send(ws, { ...last.ans, again: 1 });
    }
    if (last && msg.r < last.r) return this.send(ws, { t: "br", r: msg.r, ok: 0, w: "old_request" });
    for (const p of this.pendingB.values()) if (p.pid === att.pid && p.r === msg.r) return;
    if (meta?.phase !== "playing") return no("not_started");
    if (this.blMeta.src === null) return no("world_loading");
    const isHost = att.pid === hostOf(meta);
    // Who may: with the host's "builders" setting at "host only" (bm 1), only the
    // host builds, takes down and improves; anyone may help and patch up. Taking
    // down is always its owner's or the host's.
    if (meta.bm === 1 && !isHost && ["b", "d", "u"].includes(msg.o)) return no("host_only");
    this.lastAct ??= new Map();
    const gap = msg.o === "h" ? HELP_MIN_MS : ACTION_MIN_MS;
    if (now - (this.lastAct.get(att.pid) ?? 0) < gap) return no("too_fast");
    this.lastAct.set(att.pid, now);
    if (!att.mv) return no("no_position");
    if (msg.o === "b") return this.tryBuild(ws, att, msg, meta, answer, no, now);
    const b = this.blds.get(msg.id);
    if (!b) return no("gone");
    const near = msg.o === "h" ? HELP_NEAR_M : NEAR_BUILDING_M;
    if (distToCell(att.mv.x, att.mv.z, b.x, b.z) > near) return no("too_far");
    for (const p of this.pendingB.values()) if (p.id === b.id) return no("busy");
    const lg = await this.ledgerOf(att.pid);
    switch (msg.o) {
      case "d": {
        if (!isHost && b.own !== att.pid) return no("not_yours");
        return this.askHost(ws, att, msg, meta, answer, no, { o: "d", id: b.id, c: [b.x, b.z], k: b.k }, now);
      }
      case "u": {
        if (b.to) return no("under_way");
        if (b.lv >= BUILD_RULES.max_level) return no("max_level");
        const cost = upgradeCost(b.k, b.lv + 1);
        if (!cost) return no("cannot_upgrade");
        if (!canAfford(lg.i, cost)) return no("not_enough");
        await this.ledgerCharge(att.pid, cost);
        b.to = b.lv + 1;
        b.left = BUILD_RULES.build_time[String(b.to)];
        b.at = now;
        await this.saveBuildings([b]);
        await answer({ ok: 1, id: b.id, pay: cost });
        return this.tellBuilding({ o: "w", id: b.id, to: b.to, left: b.left, n: att.n });
      }
      case "h": {
        if (!b.to) return no("no_work");
        b.left = Math.max(0, workLeft(b, now) - BUILD_RULES.help);
        b.at = now;
        if (b.left <= 0) return this.finishWork(b, now, answer);
        await this.saveBuildings([b]);
        await answer({ ok: 1, id: b.id }, false);
        return this.tellBuilding({ o: "w", id: b.id, to: b.to, left: Math.round(b.left * 10) / 10, n: att.n });
      }
      case "p": {
        const full = fullHp(b.k, b.lv);
        if (b.hp >= full - 0.5) return no("not_damaged");
        const rep = repairOf(b, lg.m ?? 0);
        if (!canAfford(lg.i, rep.pay)) return no("not_enough");
        await this.ledgerCharge(att.pid, rep.pay);
        b.hp = rep.hp;
        await this.saveBuildings([b]);
        await answer({ ok: 1, id: b.id, pay: rep.pay, hp: Math.round(b.hp) });
        return this.tellBuilding({ o: "h", h: [[b.id, Math.round(b.hp)]], n: att.n });
      }
    }
  },

  async tryBuild(ws, att, msg, meta, answer, no, now) {
    const info = kindInfo(msg.k);
    if (!info) return no("unknown_kind");
    const [x, z] = msg.c;
    const f = info.turns ? (msg.f ?? 0) & 3 : 0;
    if (distToCell(att.mv.x, att.mv.z, x, z) > BUILD_RULES.build_range + BUILD_BUFFER_M) return no("too_far");
    if (this.blds.size >= MAX_BUILDINGS) return no("too_many");
    const cap = BUILD_RULES.max_kind[msg.k];
    if (cap !== undefined) {
      let n = 0;
      for (const b of this.blds.values()) if (b.k === msg.k) n++;
      for (const p of this.pendingB.values()) if (p.o === "b" && p.k === msg.k) n++;
      if (n >= cap) return no("limit_reached");
    }
    const cells = footprint(msg.k, x, z, f);
    const ch = await this.loadChanges();
    for (const [cx, cz] of cells) {
      if (!inWorld(cx, cz) || islandAt(cx + 0.5, cz + 0.5) === 0) return no("not_land");
      const i = cellIndex(cx, cz);
      if (this.occ.has(i)) return no("taken");
      for (const p of this.pendingB.values()) if (p.cells?.has(i)) return no("taken");
      const prop = propAt(ch, cx, cz);
      if (!BUILD_OVER.includes(prop?.type ?? null)) return no("in_the_way");
    }
    const lg = await this.ledgerOf(att.pid);
    if (!canAfford(lg.i, info.cost)) return no("not_enough");
    return this.askHost(ws, att, msg, meta, answer, no, { o: "b", k: msg.k, c: [x, z], f, cells: new Set(cells.map(([cx, cz]) => cellIndex(cx, cz))), cost: info.cost }, now);
  },

  // Building and taking down need the host's game too: it checks what only its
  // world knows (the slope, a room's door, the water's edge, a purge at the
  // vault) and, taking down, says what was inside. The cost is held meanwhile
  // (so it can't be spent twice) and the tiles kept for this request.
  async askHost(ws, att, msg, meta, answer, no, req, now) {
    const host = this.hostSocket(meta);
    if (!host) return no("host_away");
    if (req.cost) await this.ledgerCharge(att.pid, req.cost);
    this.qid = (this.qid ?? 0) + 1;
    this.pendingB.set(this.qid, { ...req, pid: att.pid, n: att.n, r: msg.r, at: now, answer });
    this.buildStats.hostAsks += 1;
    const { cells, cost, ...ask } = req;
    void cells;
    void cost;
    this.send(host, { t: "bc", q: this.qid, n: att.n, ...ask });
  },

  async onHostVerdict(ws, att, msg, now) {
    const meta = await this.state.storage.get("meta");
    if (att.pid !== hostOf(meta)) return this.send(ws, { t: "error", code: "not_host" });
    await this.loadBuildings();
    const p = this.pendingB.get(msg.id);
    if (!p) return;
    this.pendingB.delete(msg.id);
    if (!msg.ok) {
      if (p.cost) await this.ledgerCredit(p.pid, p.cost);
      return p.answer({ ok: 0, w: (msg.w ?? "host_said_no").slice(0, 120) });
    }
    if (p.o === "b") {
      // (the tiles were kept for it, but check again: nothing may have come since)
      for (const i of p.cells) {
        if (this.occ.has(i)) {
          await this.ledgerCredit(p.pid, p.cost);
          return p.answer({ ok: 0, w: "taken" });
        }
      }
      const b = { id: this.blMeta.next++, k: p.k, x: p.c[0], z: p.c[1], f: p.f, lv: 1, hp: fullHp(p.k, 1), to: 0, left: 0, at: now, own: p.pid, built: now };
      this.index(b);
      await this.saveBuildings([b]);
      this.buildStats.done += 1;
      await p.answer({ ok: 1, id: b.id, pay: p.cost });
      return this.tellBuilding({ o: "a", b: wire(b, now), n: p.n });
    }
    const b = this.blds.get(p.id);
    if (!b) return p.answer({ ok: 0, w: "gone" });
    const back = refund(b, now);
    credit(back, msg.it ?? {});
    this.unindex(b);
    await this.saveBuildings([], [b.id]);
    await this.ledgerCredit(p.pid, back);
    this.buildStats.done += 1;
    await p.answer({ ok: 1, id: b.id, back });
    return this.tellBuilding({ o: "x", id: b.id, n: p.n });
  },

  // An upgrade's work done: its new level (health scaled as the game does).
  async finishWork(b, now, answer = null) {
    const was = b.lv;
    b.lv = b.to;
    b.to = 0;
    b.left = 0;
    b.at = now;
    b.hp = Math.min(b.hp * fullHp(b.k, b.lv) / Math.max(fullHp(b.k, was), 1), fullHp(b.k, b.lv));
    await this.saveBuildings([b]);
    if (answer) await answer({ ok: 1, id: b.id }, false);
    return this.tellBuilding({ o: "l", id: b.id, lv: b.lv, hp: Math.round(b.hp) });
  },

  // A change, to everyone (with the registry's version, so a game can tell it's in step).
  tellBuilding(d) {
    this.buildStats.deltas += 1;
    this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "bd", bv: this.blMeta.v, ...d }));
  },

  // The host's game reports health its buildings lost (raids, wolves, fire): [id, hp].
  // Only ever down (patching up is the room's: "p"); at 0 a building is destroyed.
  async onHostDamage(ws, att, msg, now) {
    const meta = await this.state.storage.get("meta");
    if (att.pid !== hostOf(meta)) return this.send(ws, { t: "error", code: "not_host" });
    await this.loadBuildings();
    const changed = [];
    const gone = [];
    const told = [];
    for (const [id, hp] of msg.h) {
      const b = this.blds.get(id);
      if (!b || !Number.isInteger(hp) || hp >= b.hp) continue;
      if (hp <= 0) {
        this.unindex(b);
        gone.push(b.id);
      } else {
        b.hp = hp;
        changed.push(b);
        told.push([b.id, hp]);
      }
    }
    if (!changed.length && !gone.length) return;
    this.buildStats.damage += changed.length + gone.length;
    await this.saveBuildings(changed, gone);
    if (told.length) this.tellBuilding({ o: "h", h: told });
    for (const id of gone) this.tellBuilding({ o: "x", id, ds: 1 });
  },

  // The sweep: upgrade work that ran out finished, host answers that never came refused.
  async buildingSweep(now) {
    if (!this.blds) return;
    for (const b of this.blds.values()) if (b.to && workLeft(b, now) <= 0) await this.finishWork(b, now);
    for (const [q, p] of this.pendingB) {
      if (now - p.at < HOST_ANSWER_MS) continue;
      this.pendingB.delete(q);
      if (p.cost) await this.ledgerCredit(p.pid, p.cost);
      await p.answer({ ok: 0, w: "host_slow" });
    }
  },

  // The host gone: what waited on its game is refused now (nothing was built or taken down).
  async buildingHostGone() {
    if (!this.pendingB) return;
    for (const [q, p] of this.pendingB) {
      this.pendingB.delete(q);
      if (p.cost) await this.ledgerCredit(p.pid, p.cost);
      await p.answer({ ok: 0, w: "host_away" });
    }
  },
};
