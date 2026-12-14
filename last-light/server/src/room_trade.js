// MP7 (MULTIPLAYER_MP7_SHARED_INVENTORY_AND_TRADING.md): trades and gifts
// between players in a room, run by the room (GameRoom, room.js; the rules are
// in trade.js). Mixed into GameRoom's prototype, so `this` is the room.
//
// A trade: one player asks another (tr ask); they accept (or decline); each puts
// up an offer (tr offer: items from their pack); both confirm the offers as they
// stand (tr confirm, with the offers' version ov: a change unconfirms both). Then
// each giver's game is asked whether it still holds its offer (tc -> tv), and
// the room checks both ledgers again. Only then, in one storage write, both
// ledgers change and the trade is recorded in each player's journal; each game
// is told what to add and take away (tx), and says when it has (tk). A gift is
// the same with one side, and needs no acceptance.
//
// Storage (the Durable Object's own):
//   trn          the room's next trade number
//   tr:<n>       a trade under way: who, its state, the offers, confirmations, checks
//   trp:<pid>    the trade a player is in
//   tq:<pid>     their last trade request and its answer (sent again if repeated)
//   lg:<pid>     their ledger (room_building.js), with its journal (j): this room's
//                trades for them, each applied once by their game and acknowledged
import { PROTOCOL_MAX } from "./mp.js";
import {
  cleanOffer, hasAll, fits, isEmpty, delta, applyDelta, TRADE_MIN_MS, JOURNAL_MAX,
} from "./trade.js";

const OPS = ["ask", "accept", "decline", "cancel", "offer", "confirm"];

export const TradeRoom = {
  async loadTrades() {
    if (this.trades) return this.trades;
    this.trades = new Map();
    for (const [key, rec] of await this.state.storage.list({ prefix: "tr:" })) {
      if (rec.st === "closed") await this.state.storage.delete(key);   // (done, then the object stopped before tidying up)
      else this.trades.set(Number(key.slice(3)), rec);
    }
    this.tradeOfPid = new Map();
    for (const rec of this.trades.values()) {
      this.tradeOfPid.set(rec.a, rec.n);
      if (rec.b) this.tradeOfPid.set(rec.b, rec.n);
    }
    this.tradeStats ??= { asks: 0, done: 0, gifts: 0, refused: 0, cancelled: 0, expired: 0, checks: 0, repeats: 0 };
    return this.trades;
  },

  memberSocket(n) {
    for (const other of this.state.getWebSockets()) {
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.n === n) return [other, a];
    }
    return [null, null];
  },

  // What both parties are told about a trade.
  tradeView(rec, extra = {}) {
    return { t: "tw", id: rec.n, k: rec.kind, st: rec.st, a: rec.na, b: rec.nb, an: rec.an, bn: rec.bn, oa: rec.oa, ob: rec.ob,
      ca: rec.ca, cb: rec.cb, ov: rec.v, ...extra };
  },

  tellParties(rec, extra = {}) {
    const text = JSON.stringify({ v: PROTOCOL_MAX, ...this.tradeView(rec, extra) });
    for (const pid of [rec.a, rec.b]) {
      const ws = pid && this.socketOfPid(pid);
      if (ws) {
        try {
          ws.send(text);
        } catch {
          /* gone */
        }
      }
    }
  },

  async putTrade(rec) {
    this.trades.set(rec.n, rec);
    const put = { [`tr:${rec.n}`]: rec, [`trp:${rec.a}`]: rec.n };
    this.tradeOfPid.set(rec.a, rec.n);
    if (rec.b && rec.kind === "trade") {
      put[`trp:${rec.b}`] = rec.n;
      this.tradeOfPid.set(rec.b, rec.n);
    }
    await this.state.storage.put(put);
  },

  // A trade over (done, declined, cancelled, expired, a party away): forgotten.
  async closeTrade(rec, w, done = false) {
    rec.st = "closed";
    this.trades.delete(rec.n);
    const del = [`tr:${rec.n}`];
    for (const pid of [rec.a, rec.b]) {
      if (pid && this.tradeOfPid.get(pid) === rec.n) {
        this.tradeOfPid.delete(pid);
        del.push(`trp:${pid}`);
      }
    }
    await this.state.storage.delete(del);
    if (!done) {
      if (w === "expired") this.tradeStats.expired += 1;
      else this.tradeStats.cancelled += 1;
    }
    this.tellParties(rec, { w, done: done ? 1 : 0 });
  },

  busy(pid) {
    const n = this.tradeOfPid.get(pid);
    return n !== undefined && this.trades.has(n);
  },

  // ---------- Requests ----------

  async onTrade(ws, att, msg, now) {
    await this.loadTrades();
    const answer = async (ans) => {
      const a = { t: "ta", r: msg.r, o: msg.o, ...ans };
      if (!a.ok) this.tradeStats.refused += 1;
      this.lastTq.set(att.pid, { r: msg.r, ans: a });
      await this.state.storage.put(`tq:${att.pid}`, { r: msg.r, ans: a });
      this.send(this.socketOfPid(att.pid) ?? ws, a);
    };
    const no = (w) => answer({ ok: 0, w });
    if (!Number.isInteger(msg.r) || msg.r < 0) return this.send(ws, { t: "ta", r: msg.r, ok: 0, w: "bad_request" });
    // Once per request (the same number again gets the same answer; an older one is refused).
    this.lastTq ??= new Map();
    const last = this.lastTq.get(att.pid) ?? (await this.state.storage.get(`tq:${att.pid}`));
    if (last && msg.r === last.r) {
      this.tradeStats.repeats += 1;
      return this.send(ws, { ...last.ans, again: 1 });
    }
    if (last && msg.r < last.r) return this.send(ws, { t: "ta", r: msg.r, o: msg.o, ok: 0, w: "old_request" });
    const meta = await this.state.storage.get("meta");
    if (meta?.phase !== "playing") return no("not_started");
    this.lastTrade ??= new Map();
    if (now - (this.lastTrade.get(att.pid) ?? 0) < TRADE_MIN_MS) return no("too_fast");
    this.lastTrade.set(att.pid, now);
    if (msg.t === "gv") return this.giveGift(att, msg, now, answer, no);
    if (!OPS.includes(msg.o)) return no("bad_request");
    if (msg.o === "ask") return this.askTrade(att, msg, now, answer, no);
    const rec = this.trades.get(msg.id);
    if (!rec || rec.kind !== "trade" || (rec.a !== att.pid && rec.b !== att.pid)) return no("no_such_trade");
    const side = rec.a === att.pid ? "a" : "b";
    rec.at = now;
    switch (msg.o) {
      case "accept":
        if (rec.st !== "asked" || side !== "b") return no("not_now");
        rec.st = "open";
        await this.putTrade(rec);
        await answer({ ok: 1, id: rec.n });
        return this.tellParties(rec);
      case "decline":
        if (rec.st !== "asked" || side !== "b") return no("not_now");
        await answer({ ok: 1, id: rec.n });
        return this.closeTrade(rec, "declined");
      case "cancel":
        if (rec.st === "checking") return no("too_late");
        await answer({ ok: 1, id: rec.n });
        return this.closeTrade(rec, "cancelled");
      case "offer": {
        if (rec.st !== "open") return no("not_now");
        const { items, why } = cleanOffer(msg.it);
        if (why) return no(why);
        const lg = await this.ledgerOf(att.pid);
        if (!hasAll(lg.i, items)) return no("not_enough");
        rec[`o${side}`] = items;
        rec.v += 1;
        rec.ca = 0;
        rec.cb = 0;
        await this.putTrade(rec);
        await answer({ ok: 1, id: rec.n });
        return this.tellParties(rec);
      }
      case "confirm": {
        if (rec.st !== "open") return no("not_now");
        if (msg.ov !== rec.v) return no("offer_changed");
        if (isEmpty(rec.oa) && isEmpty(rec.ob)) return no("nothing_offered");
        rec[`c${side}`] = 1;
        await answer({ ok: 1, id: rec.n });
        if (rec.ca && rec.cb) return this.startChecks(rec, now);
        await this.putTrade(rec);
        return this.tellParties(rec);
      }
    }
  },

  async askTrade(att, msg, now, answer, no) {
    const [other, oa] = this.memberSocket(msg.n);
    if (!other || !oa.play) return no("no_such_player");
    if (oa.pid === att.pid) return no("not_yourself");
    if (this.busy(att.pid)) return no("busy");
    if (this.busy(oa.pid)) return no("they_are_busy");
    this.tradeStats.asks += 1;
    const n = await this.nextTradeNo();
    const rec = { n, kind: "trade", a: att.pid, b: oa.pid, na: att.n, nb: oa.n, an: att.name, bn: oa.name, st: "asked",
      oa: {}, ob: {}, ca: 0, cb: 0, v: 0, at: now, born: now };
    await this.putTrade(rec);
    await answer({ ok: 1, id: n });
    return this.tellParties(rec);
  },

  async giveGift(att, msg, now, answer, no) {
    const [other, oa] = this.memberSocket(msg.n);
    if (!other || !oa.play) return no("no_such_player");
    if (oa.pid === att.pid) return no("not_yourself");
    if (this.busy(att.pid)) return no("busy");
    const { items, why } = cleanOffer(msg.it);
    if (why) return no(why);
    if (isEmpty(items)) return no("nothing_offered");
    const lg = await this.ledgerOf(att.pid);
    if (!hasAll(lg.i, items)) return no("not_enough");
    const theirs = await this.ledgerOf(oa.pid);
    if (!fits(theirs.i, items)) return no("no_room");
    const n = await this.nextTradeNo();
    const rec = { n, kind: "gift", a: att.pid, b: oa.pid, na: att.n, nb: oa.n, an: att.name, bn: oa.name, st: "open",
      oa: items, ob: {}, ca: 1, cb: 1, v: 1, at: now, born: now };
    await answer({ ok: 1, id: n });
    return this.startChecks(rec, now);
  },

  async nextTradeNo() {
    const n = ((await this.state.storage.get("trn")) ?? 0) + 1;
    await this.state.storage.put("trn", n);
    return n;
  },

  // Both sides agreed: each giver's game says whether it still holds its offer.
  async startChecks(rec, now) {
    rec.st = "checking";
    rec.at = now;
    rec.chk = {};
    for (const side of ["a", "b"]) {
      if (isEmpty(rec[`o${side}`])) {
        rec.chk[side] = 1;
        continue;
      }
      const ws = this.socketOfPid(rec[side]);
      if (!ws) return this.closeTrade(rec, "away");
      this.send(ws, { t: "tc", q: rec.n, it: rec[`o${side}`] });
      this.tradeStats.checks += 1;
    }
    await this.putTrade(rec);
    this.tellParties(rec);
    if (rec.chk.a && rec.chk.b) return this.commitTrade(rec, now);
  },

  async onTradeCheck(ws, att, msg, now) {
    await this.loadTrades();
    const rec = this.trades.get(msg.q);
    if (!rec || rec.st !== "checking") return;
    const side = rec.a === att.pid ? "a" : rec.b === att.pid ? "b" : null;
    if (!side || isEmpty(rec[`o${side}`])) return;
    if (!msg.ok) {
      if (rec.kind === "gift") return this.closeTrade(rec, "not_in_pack");
      rec.st = "open";
      rec.ca = 0;
      rec.cb = 0;
      rec.chk = {};
      await this.putTrade(rec);
      return this.tellParties(rec, { w: "not_in_pack", by: att.n });
    }
    rec.chk[side] = 1;
    if (rec.chk.a && rec.chk.b) return this.commitTrade(rec, now);
    await this.putTrade(rec);
  },

  // The exchange itself: both ledgers checked again, then changed together, the
  // trade recorded for each and the trade forgotten, in one storage write
  // (all or nothing); then each game is told what to add and take away.
  async commitTrade(rec, now) {
    const A = await this.ledgerOf(rec.a);
    const B = await this.ledgerOf(rec.b);
    const bad = !hasAll(A.i, rec.oa) ? "not_enough" : !hasAll(B.i, rec.ob) ? "they_lack" : null;
    const dA = delta(rec.oa, rec.ob);
    const dB = delta(rec.ob, rec.oa);
    const room = fits(A.i, rec.ob) && fits(B.i, rec.oa);
    if (bad || !room) {
      if (rec.kind === "gift") return this.closeTrade(rec, bad ?? "no_room");
      rec.st = "open";
      rec.ca = 0;
      rec.cb = 0;
      await this.putTrade(rec);
      return this.tellParties(rec, { w: bad ?? "no_room" });
    }
    const meta = await this.state.storage.get("meta");
    const id = `${meta.code}.${rec.n}`;
    applyDelta(A.i, dA);
    applyDelta(B.i, dB);
    for (const [lg, d] of [[A, dA], [B, dB]]) {
      lg.j = [...(lg.j ?? []), { id, d, at: now, ack: 0 }].slice(-JOURNAL_MAX);
    }
    rec.st = "closed";
    this.trades.delete(rec.n);
    const del = [`tr:${rec.n}`];
    for (const pid of [rec.a, rec.b]) {
      if (this.tradeOfPid.get(pid) === rec.n) {
        this.tradeOfPid.delete(pid);
        del.push(`trp:${pid}`);
      }
    }
    // One write: both ledgers, both journals and the trade marked done (all or nothing).
    await this.state.storage.put({ [`lg:${rec.a}`]: A, [`lg:${rec.b}`]: B, [`tr:${rec.n}`]: rec });
    await this.state.storage.delete(del);
    if (rec.kind === "gift") this.tradeStats.gifts += 1;
    else this.tradeStats.done += 1;
    for (const [pid, d, other] of [[rec.a, dA, rec.nb], [rec.b, dB, rec.na]]) {
      const ws = this.socketOfPid(pid);
      if (ws) this.send(ws, { t: "tx", id, k: rec.kind, d, n: other, lg: (pid === rec.a ? A : B).i });
    }
    this.tellParties(rec, { done: 1, xid: id });
  },

  // A game has applied a trade to its pack.
  async onTradeAck(ws, att, msg) {
    if (typeof msg.x !== "string") return;
    const lg = await this.ledgerOf(att.pid);
    const e = (lg.j ?? []).find((y) => y.id === msg.x);
    if (!e || e.ack) return;
    e.ack = 1;
    await this.state.storage.put(`lg:${att.pid}`, lg);
  },

  // Joining (or back): the room's count of your pack, and any trade made for you
  // that your game hasn't said it applied (it applies each id once).
  // Also any it did say it applied that the save it joined with doesn't list (that
  // save was made before, or a browser lost it): the game skips any it already has.
  async tradeOnSeat(ws, pid, seed = null) {
    await this.loadTrades();
    const lg = await this.ledgerOf(pid);
    this.send(ws, { t: "lg", i: lg.i });
    const applied = seed?.a ?? null;
    for (const e of lg.j ?? []) {
      if (!e.ack || (applied && !applied.includes(e.id))) this.send(ws, { t: "tx", id: e.id, d: e.d, again: 1, lg: lg.i });
    }
  },

  // A player gone (dropped or left): a trade they were asked into or setting up is off.
  async tradeOnLeave(pid) {
    await this.loadTrades();
    const n = this.tradeOfPid.get(pid);
    const rec = n !== undefined ? this.trades.get(n) : null;
    if (rec && rec.st !== "checking") await this.closeTrade(rec, "away");
  },

  // The sweep: requests nobody answered, trades left alone, checks that never came.
  async tradeSweep(now) {
    if (!this.trades) return;
    for (const rec of [...this.trades.values()]) {
      const ttl = rec.st === "asked" ? this.t.tradeAsk : rec.st === "checking" ? this.t.tradeCheck : this.t.tradeOpen;
      if (now - rec.at > ttl) await this.closeTrade(rec, rec.st === "checking" ? "no_answer" : "expired");
    }
  },
};
