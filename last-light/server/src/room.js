// MP1 (MULTIPLAYER_MP1_NETWORKING_FOUNDATION.md): a game room, one Durable
// Object per room code. It holds the room's WebSocket connections (up to
// MAX_PLAYERS players), checks every join ticket itself, keeps who's in the
// room and who has dropped out (their seat kept for GRACE_MS), answers
// heartbeats, and removes itself once it has been empty for EMPTY_ROOM_MS.
//
// It uses the WebSocket Hibernation API (state.acceptWebSocket): between
// messages and alarms the object may be evicted from memory while the
// connections stay open, so a quiet room isn't billed as running. What must
// survive that lives in each socket's attachment (who it is, when it was last
// heard) and in the object's storage (the room, its members, used tickets);
// the rate buckets are in memory only (after a wake they start full).
//
// MP1 holds no game state: no positions, no world. MP2 adds the messages that
// carry play; this object stays the room's coordinator either way.
import {
  CLOSE, MAX_PLAYERS, HEARTBEAT_MS, TIMEOUT_MS, AUTH_TIMEOUT_MS, GRACE_MS, EMPTY_ROOM_MS, MAX_BAD,
  PROTOCOL_MAX, parseMessage, takeToken, verifyTicket, negotiate, validateMove, validateLook, validateBuild, validateChest,
  MAX_WORLD_CHUNKS, INVITE_TTL_MS, INVITE_SECRET, FAIL_WINDOW_MS, FAIL_PID_MAX, FAIL_ROOM_MAX, DIRECTORY,
  DIRECTORY_PAGE, DIRECTORY_STALE_MS, ROOMS_PER_WINDOW, ROOM_WINDOW_MS, newInviteSecret, cleanLobbyName, validateSettings,
} from "./mp.js";
import {
  CHANGE_TYPES, LOOT, REACH_GATHER_M, REACH_LOOT_M, REACH_FIND_M, STRIKE_MIN_MS, inWorld, cellIndex, propAt, strike,
  regrown, cleanChange, place, distToCell, fullYield, DAY_LENGTH_S,
} from "./world.js";
import { WORLD_SIZE } from "./world_table.js";
import {
  ENEMY_KINDS, BITE_RANGE_M, BITE_MIN_MS, MAX_ENEMIES, MAX_TARGETS, weaponFor, minGap, reachM, enemyInfo, armyMaxHit, applyBlow,
  SOLDIER_KINDS, MAX_SOLDIERS, SOLDIER_SLACK_M, SOLDIER_GAP, soldierInfo, TILE,
} from "./combat.js";
import { BuildingRoom } from "./room_building.js";
import { TradeRoom } from "./room_trade.js";
import { WorldRoom } from "./room_world.js";
import { ASK_TTL_MS, OPEN_TTL_MS, CHECK_TTL_MS } from "./trade.js";

const WORLD_CHUNK_TEXT = 12000;   // MP4: characters of the room's world snapshot per message
const MAX_CHANGES = 80000;        // ... and at most this many changed cells in it

const SWEEP_MS = 2_500;
const ROOM_CODE_RE = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$/;

// MP3: who the host is now (rooms from before MP3 had only a creator).
function hostOf(meta) {
  return meta?.host ?? meta?.creator ?? null;
}

// The next host: whoever has been in the lobby longest, connected before away.
function nextHost(members) {
  const all = Object.entries(members).sort(([, a], [, b]) => (a.away ? 1 : 0) - (b.away ? 1 : 0) || a.joined - b.joined);
  return all.length ? all[0][0] : null;
}
// Open sockets a room accepts at once (players plus connections still
// authenticating or being replaced); beyond it a new socket is refused, so
// unauthenticated sockets can't pile up while they wait for their timeout.
const MAX_SOCKETS = MAX_PLAYERS * 3;

export class GameRoom {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.buckets = new Map();   // ws -> token bucket (memory only)
    // Timings: the defaults, or shorter ones a local test sets (wrangler dev --var).
    const n = (k, d) => (Number.isFinite(Number(env?.[k])) && Number(env[k]) > 0 ? Number(env[k]) : d);
    this.t = {
      timeout: n("MP_TIMEOUT_MS", TIMEOUT_MS),
      auth: n("MP_AUTH_TIMEOUT_MS", AUTH_TIMEOUT_MS),
      grace: n("MP_GRACE_MS", GRACE_MS),
      empty: n("MP_EMPTY_ROOM_MS", EMPTY_ROOM_MS),
      invite: n("MP_INVITE_TTL_MS", INVITE_TTL_MS),   // MP3 (a local test sets it short)
      tradeAsk: n("MP_TRADE_ASK_MS", ASK_TTL_MS),       // MP7 (likewise)
      tradeOpen: n("MP_TRADE_OPEN_MS", OPEN_TTL_MS),
      tradeCheck: n("MP_TRADE_CHECK_MS", CHECK_TTL_MS),
    };
  }

  // ---------- Requests from the Worker ----------

  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname.endsWith("/init") && request.method === "POST") {
      // A new room (the Worker made the code). Refused if the code is taken.
      const { code, creator, creatorName, now, name, pv, min, jig, quick, world } = await request.json();
      if (await this.state.storage.get("meta")) return Response.json({ error: "taken" }, { status: 409 });
      // MP8: a persistent world's room: its saved state becomes the room's shared world.
      if (world) {
        const got = await this.importWorld(world, now);
        if (!got.ok) {
          await this.state.storage.deleteAll();
          this.pwm = undefined;
          return Response.json({ error: got.why ?? "bad_world" }, { status: 422 });
        }
      }
      // MP3: a lobby: its settings, its host (the creator to begin with), its
      // invitation (made here), and its phase ("lobby" until the host starts it).
      const meta = {
        code, creator, created: now, host: creator, hostName: creatorName ?? "",
        name: cleanLobbyName(name, `${creatorName || "A survivor"}'s lobby`),
        pv: pv ? 1 : 0, min: Math.min(Math.max(Number(min) || 1, 1), MAX_PLAYERS), jig: jig === 0 ? 0 : 1,
        phase: quick ? "playing" : "lobby", invite: newInviteSecret(), inviteExp: now + this.t.invite, banned: [],
        ...(world ? { world: { id: world.id, name: world.name } } : {}),
      };
      await this.state.storage.put({ meta, members: {} });
      await this.state.storage.setAlarm(Date.now() + this.t.empty);   // (removed if nobody ever joins)
      await this.publish(meta, {});
      return Response.json({ room: code, invite: `${code}-${meta.invite}`, invite_exp: meta.inviteExp });
    }
    if (url.pathname.startsWith("/dir/")) return this.directory(url, request);
    if (url.pathname.endsWith("/ws")) {
      if (request.headers.get("Upgrade") !== "websocket") return new Response("expected a WebSocket", { status: 426 });
      if (this.state.getWebSockets().length >= MAX_SOCKETS) {
        return Response.json({ error: "room_busy" }, { status: 503 });
      }
      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);
      this.state.acceptWebSocket(server);
      server.serializeAttachment({ stage: "auth", opened: Date.now(), last: Date.now(), bad: 0 });
      const meta = await this.state.storage.get("meta");
      if (!meta) {
        this.send(server, { t: "error", code: "no_such_room" });
        this.close(server, CLOSE.no_such_room, "no_such_room");
      } else {
        await this.ensureAlarm();
      }
      return new Response(null, { status: 101, webSocket: client });
    }
    return new Response("not found", { status: 404 });
  }

  // ---------- Messages ----------

  async webSocketMessage(ws, raw) {
    const att = ws.deserializeAttachment() || { stage: "auth", opened: Date.now(), last: Date.now(), bad: 0 };
    const now = Date.now();
    att.last = now;
    let bucket = this.buckets.get(ws);
    if (!bucket) this.buckets.set(ws, (bucket = {}));
    if (!takeToken(bucket, now)) {
      att.bad += 1;
      ws.serializeAttachment(att);
      if (att.bad >= MAX_BAD) return this.close(ws, CLOSE.rate_limited, "rate_limited");
      return this.send(ws, { t: "error", code: "rate_limited" });
    }
    const { msg, error } = parseMessage(typeof raw === "string" ? raw : null);
    if (error) {
      att.bad += 1;
      ws.serializeAttachment(att);
      this.send(ws, { t: "error", code: error });
      if (error === "unsupported_version" || att.bad >= MAX_BAD) this.close(ws, CLOSE.bad_message, error);
      return;
    }
    if (att.stage !== "in" && msg.t !== "auth") {
      this.send(ws, { t: "error", code: "not_authenticated", ref: msg.id });
      return this.close(ws, CLOSE.unauthenticated, "not_authenticated");
    }
    switch (msg.t) {
      case "auth":
        return this.onAuth(ws, att, msg);
      case "ping":
        ws.serializeAttachment(att);
        return this.send(ws, { t: "pong", seq: msg.seq, ts: msg.ts, st: now });
      case "status": {
        ws.serializeAttachment(att);
        const meta = await this.state.storage.get("meta");
        return this.send(ws, { t: "room", room: meta?.code, members: await this.memberList(), max: MAX_PLAYERS, created: meta?.created, uptime: now - (meta?.created ?? now), ref: msg.id });
      }
      case "mv":
        if (!att.play) {
          if (!att.mvErrAt || now - att.mvErrAt > 1000) {
            att.mvErrAt = now;
            ws.serializeAttachment(att);
            this.send(ws, { t: "error", code: "not_started" });
          }
          return;
        }
        return this.onMove(ws, att, msg, now);
      case "rd":
      case "go":
      case "kick":
      case "host":
      case "close":
      case "set":
      case "inv":
        ws.serializeAttachment(att);
        return this.state.blockConcurrencyWhile(() => this.onLobby(ws, att, msg, now));
      case "lk":
        return this.onLook(ws, att, msg);
      case "wd":
        return this.onWorld(ws, att, msg);
      case "bq":
        return this.onBuildRequest(ws, att, msg);
      case "ba":
        return this.onBuildAnswer(ws, att, msg);
      case "ga":
      case "lt":
      case "dc":
      case "pw":
      case "pk":
      case "dy":
        return this.state.blockConcurrencyWhile(() => this.onShared(ws, att, msg, now));
      case "kt":
        return this.state.blockConcurrencyWhile(() => this.onKit(ws, att, msg));
      case "cq":
        return this.onChestRequest(ws, att, msg);
      case "es":
      case "ev":
      case "ex":
      case "bt":
      case "ad":
      case "at":
      case "cs":
      case "so":
      case "nw":
        return this.onCombat(ws, att, msg, now);
      case "ca":
        return this.onChestAnswer(ws, att, msg);
      case "bb":   // MP6: the shared settlement (room_building.js)
        return this.state.blockConcurrencyWhile(() => this.onBuildAction(ws, att, msg, now));
      case "bv":
        return this.state.blockConcurrencyWhile(() => this.onHostVerdict(ws, att, msg, now));
      case "bw":
        return this.state.blockConcurrencyWhile(() => this.onHostBuildings(ws, att, msg));
      case "bdm":
        return this.state.blockConcurrencyWhile(() => this.onHostDamage(ws, att, msg, now));
      case "tr":   // MP7: trades and gifts (room_trade.js)
      case "gv":
        if (!att.play) return this.send(ws, { t: "ta", r: msg.r, ok: 0, w: "not_started" });
        return this.state.blockConcurrencyWhile(() => this.onTrade(ws, att, msg, now));
      case "tv":
        return this.state.blockConcurrencyWhile(() => this.onTradeCheck(ws, att, msg, now));
      case "tk":
        return this.state.blockConcurrencyWhile(() => this.onTradeAck(ws, att, msg));
      case "wk":   // MP8: what the player's game loaded of the world
        return this.state.blockConcurrencyWhile(() => this.onWorldAck(ws, att, msg));
      case "leave": {
        att.stage = "left";
        ws.serializeAttachment(att);
        await this.state.blockConcurrencyWhile(() => this.removeMember(att.pid, "leave"));
        return this.close(ws, CLOSE.normal, "left");
      }
    }
  }

  // MP2: a player's own movement. Checked (validateMove), kept in the socket's
  // attachment (so a newcomer can be told where everyone is, even after the
  // object was evicted) and relayed to the others as "pm" with the sender's
  // seat number, which only the server sets: a client can't speak for another.
  // No storage, no database: it lives only as long as the connection.
  onMove(ws, att, msg, now) {
    const v = validateMove(att.mv ?? null, msg, now);
    if (!v.ok) {
      att.mvBad = (att.mvBad ?? 0) + 1;
      // One error a second at most: a client that's out of step hears why without a flood.
      if (!att.mvErrAt || now - att.mvErrAt > 1000) {
        att.mvErrAt = now;
        this.send(ws, { t: "error", code: "bad_move", msg: v.why });
      }
      ws.serializeAttachment(att);
      return;
    }
    att.mv = v.state;
    ws.serializeAttachment(att);
    const s = v.state;
    this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "pm", n: att.n, p: [s.x, s.y, s.z], y: s.r, s: s.s, f: s.f, q: s.q, st: now }), ws);
  }

  // MP2: how a player looks (appearance, gear, horse), kept and passed on.
  onLook(ws, att, msg) {
    const why = validateLook(msg);
    if (why) return this.send(ws, { t: "error", code: why });
    att.lk = { a: msg.a, g: msg.g, h: msg.h };
    ws.serializeAttachment(att);
    this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "pl", n: att.n, ...att.lk }), ws);
  }

  looksExcept(ws) {
    const out = [];
    for (const other of this.state.getWebSockets()) {
      if (other === ws) continue;
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.lk) out.push({ n: a.n, ...a.lk });
    }
    return out;
  }

  // MP2: the shared world is the host's (the player who made the room). Only the
  // host sends it, in chunks; each is passed on to the others at once, and the
  // latest complete snapshot is kept (in the object's storage) for anyone who
  // joins later, even while the host is away. Nothing goes to the database.
  async onWorld(ws, att, msg) {
    const meta = await this.state.storage.get("meta");
    if (!meta || att.pid !== hostOf(meta)) return this.send(ws, { t: "error", code: "not_host" });
    if (meta.phase !== "playing") return this.send(ws, { t: "error", code: "not_started" });
    if (msg.of < 1 || msg.of > MAX_WORLD_CHUNKS || msg.i < 0 || msg.i >= msg.of || msg.s < 0) {
      return this.send(ws, { t: "error", code: "bad_world" });
    }
    await this.state.storage.put(`wd:${msg.i}`, { s: msg.s, of: msg.of, d: msg.d });
    if (msg.i === msg.of - 1 && meta.world && !(await this.worldItemsOk(msg.s, msg.of))) {
      // MP9: a world's chests and fields are saved with it: only a well-formed snapshot of
      // the room's own buildings is kept (and passed on).
      return this.send(ws, { t: "error", code: "bad_world" });
    }
    if (msg.i === msg.of - 1) {
      await this.state.storage.put("wd_meta", { s: msg.s, of: msg.of });
      const stale = [];
      for (let i = msg.of; i < MAX_WORLD_CHUNKS; i++) stale.push(`wd:${i}`);
      await this.state.storage.delete(stale);
      await this.worldDirty();   // MP8: the chests and fields, saved with the world
    }
    this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "wd", n: att.n, s: msg.s, i: msg.i, of: msg.of, d: msg.d }), ws);
  }

  // The latest complete snapshot of the host's world, to one socket.
  async sendWorld(ws) {
    const wm = await this.state.storage.get("wd_meta");
    if (!wm) return;
    const keys = [];
    for (let i = 0; i < wm.of; i++) keys.push(`wd:${i}`);
    const chunks = await this.state.storage.get(keys);
    for (let i = 0; i < wm.of; i++) {
      const c = chunks.get(`wd:${i}`);
      if (!c || c.s !== wm.s) return;   // (mid-way through a newer one: it will reach them as it's sent)
    }
    for (let i = 0; i < wm.of; i++) {
      const c = chunks.get(`wd:${i}`);
      this.send(ws, { t: "wd", s: c.s, i, of: c.of, d: c.d, cached: 1 });
    }
  }

  hostSocket(meta) {
    for (const other of this.state.getWebSockets()) {
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.pid === hostOf(meta)) return other;
    }
    return null;
  }

  // MP2: a guest asks the host's game to build or take down. Passed to the host
  // with the guest's seat (set here, not by the guest); the host's game decides.
  async onBuildRequest(ws, att, msg) {
    const why = validateBuild(msg);
    if (why) return this.send(ws, { t: "error", code: why });
    const meta = await this.state.storage.get("meta");
    if (meta?.phase !== "playing") return this.send(ws, { t: "ba", r: msg.r, ok: 0, w: "not_started" });
    if (att.pid === hostOf(meta)) return this.send(ws, { t: "ba", r: msg.r, ok: 0, w: "you_are_host" });
    // MP6: a room that keeps the settlement itself takes building only as "bb"
    // (an older game's request would go round the room's own record).
    await this.loadBuildings();
    if (this.blMeta.src !== null) return this.send(ws, { t: "ba", r: msg.r, ok: 0, w: "update_game" });
    const host = this.hostSocket(meta);
    if (!host) return this.send(ws, { t: "ba", r: msg.r, ok: 0, w: "host_away" });
    this.send(host, { t: "bq", n: att.n, o: msg.o, k: msg.k, c: msg.c, f: msg.f, r: msg.r });
  }

  async onBuildAnswer(ws, att, msg) {
    const meta = await this.state.storage.get("meta");
    if (att.pid !== hostOf(meta)) return this.send(ws, { t: "error", code: "not_host" });
    for (const other of this.state.getWebSockets()) {
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.n === msg.to) {
        return this.send(other, { t: "ba", r: msg.r, ok: msg.ok ? 1 : 0, w: (msg.w ?? "").slice(0, 120) });
      }
    }
  }

  // Where everyone else last was, for the welcome.
  statesExcept(ws) {
    const out = [];
    for (const other of this.state.getWebSockets()) {
      if (other === ws) continue;
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.mv) out.push({ n: a.n, p: [a.mv.x, a.mv.y, a.mv.z], y: a.mv.r, s: a.mv.s, f: a.mv.f, q: a.mv.q, st: a.mv.at });
    }
    return out;
  }

  async onAuth(ws, att, msg) {
    if (att.stage === "in") return this.send(ws, { t: "error", code: "already_authenticated", ref: msg.id });
    const v = negotiate(msg.min, msg.max ?? msg.v);
    if (!v) {
      this.send(ws, { t: "error", code: "unsupported_version", msg: `server speaks ${PROTOCOL_MAX}` });
      return this.close(ws, CLOSE.bad_message, "unsupported_version");
    }
    const meta = await this.state.storage.get("meta");
    if (!meta) {
      this.send(ws, { t: "error", code: "no_such_room" });
      return this.close(ws, CLOSE.no_such_room, "no_such_room");
    }
    let ticket;
    try {
      ticket = await verifyTicket(this.env.MP_TICKET_SECRET, msg.ticket, { room: meta.code });
    } catch (e) {
      this.send(ws, { t: "error", code: e.message });
      return this.close(ws, CLOSE.unauthenticated, e.message);
    }
    // From here to the welcome runs alone (blockConcurrencyWhile): the seat count,
    // the ticket's single use and the replacement of an older connection are
    // read and written with no other join or drop in between, so two players
    // racing for the last seat can't both get it.
    return this.state.blockConcurrencyWhile(() => this.seat(ws, att, msg, v, meta, ticket));
  }

  async seat(ws, att, msg, v, meta, ticket) {
    if (att.stage === "in") return;
    // MP9: the room's settings as they are now, under the lock (a kick, a new or
    // cancelled invitation or a close may have landed since onAuth read them).
    meta = await this.state.storage.get("meta");
    if (!meta) {
      this.send(ws, { t: "error", code: "no_such_room" });
      return this.close(ws, CLOSE.no_such_room, "no_such_room");
    }
    // A ticket is good once (kept until it would have expired anyway).
    const nkey = "n:" + ticket.n;
    if (await this.state.storage.get(nkey)) {
      this.send(ws, { t: "error", code: "ticket_used" });
      return this.close(ws, CLOSE.unauthenticated, "ticket_used");
    }
    await this.state.storage.put(nkey, ticket.exp);
    const members = (await this.state.storage.get("members")) || {};
    const known = members[ticket.pid];
    // MP3: who may come in. Removed by the host: never. A player with a seat (back
    // after a refresh or a dropped connection) and the host: always. Anyone else:
    // not once it has started if the host said so, and into a private lobby only
    // with its current invitation (wrong ones counted: too many, and it's shut).
    const now = Date.now();
    if (meta.phase === "closed") {
      this.send(ws, { t: "error", code: "room_closed" });
      return this.close(ws, CLOSE.room_closed, "room_closed");
    }
    const pwm = await this.worldMetaP();   // MP8: a world's members come in without an invitation
    const worldMember = !!pwm && (pwm.members.includes(ticket.pid) || pwm.owner === ticket.pid);
    if ((meta.banned ?? []).includes(ticket.pid)) {
      this.send(ws, { t: "error", code: "kicked" });
      return this.close(ws, CLOSE.kicked, "kicked");
    }
    if (!known && ticket.pid !== hostOf(meta)) {
      if (meta.phase === "playing" && !meta.jig) {
        this.send(ws, { t: "error", code: "in_game" });
        return this.close(ws, CLOSE.in_game, "in_game");
      }
      if (!meta.pv && !worldMember) {
        if (await this.inviteLocked(ticket.pid, now)) {
          this.send(ws, { t: "error", code: "too_many_attempts" });
          return this.close(ws, CLOSE.rate_limited, "too_many_attempts");
        }
        const inv = typeof msg.inv === "string" ? msg.inv.trim().toUpperCase() : "";
        const why = !meta.invite ? "invite_revoked" : !INVITE_SECRET.test(inv) || inv !== meta.invite ? "bad_invite"
          : now > meta.inviteExp ? "invite_expired" : "";
        if (why) {
          await this.inviteFailed(ticket.pid, now);
          this.send(ws, { t: "error", code: why });
          return this.close(ws, CLOSE.unauthenticated, why);
        }
      }
    }
    if (!known && Object.keys(members).length >= MAX_PLAYERS) {
      this.send(ws, { t: "error", code: "room_full" });
      return this.close(ws, CLOSE.room_full, "room_full");
    }
    // The same player already connected: that older connection is replaced
    // (a refresh, a second tab): one session per player per room.
    let replaced = false;
    for (const other of this.state.getWebSockets()) {
      if (other === ws) continue;
      const oa = other.deserializeAttachment();
      if (oa?.stage === "in" && oa.pid === ticket.pid) {
        oa.stage = "replaced";
        other.serializeAttachment(oa);
        this.send(other, { t: "presence", event: "replaced", who: { id: ticket.pid, name: ticket.name } });
        this.close(other, CLOSE.replaced, "replaced");
        replaced = true;
      }
    }
    const event = known ? (known.away ? "back" : (replaced ? "back" : "join")) : "join";
    // MP2: a small seat number per player for this room (kept while they keep
    // their seat), so movement messages needn't carry the account id.
    let n = known?.n;
    if (!n) {
      const taken = new Set(Object.values(members).map((m) => m.n));
      n = 1;
      while (taken.has(n)) n++;
    }
    members[ticket.pid] = { name: ticket.name, joined: known?.joined ?? Date.now(), away: 0, n, ready: 0 };
    await this.state.storage.put("members", members);
    att.stage = "in";
    att.pid = ticket.pid;
    att.name = ticket.name;
    att.v = v;
    att.n = n;
    att.play = meta.phase === "playing";
    att.kit = ticket.k ?? null;   // MP4: tools and gathering skills, from the cloud save (signed)
    delete att.mv;
    await this.ledgerFromTicket(ticket.pid, ticket.b);   // MP6: what the room counts in their pack
    ws.serializeAttachment(att);
    const list = this.listOf(members);
    this.send(ws, { t: "welcome", v, room: meta.code, you: { id: ticket.pid, name: ticket.name, n }, members: list, max: MAX_PLAYERS,
      hb: HEARTBEAT_MS, timeout: this.t.timeout, grace: this.t.grace, ref: msg.id, states: this.statesExcept(ws), st: Date.now(),
      looks: this.looksExcept(ws), host: { id: hostOf(meta), n: members[hostOf(meta)]?.n ?? 0 } });
    this.broadcast({ t: "presence", event, who: { id: ticket.pid, name: ticket.name, n }, members: list }, ws);
    await this.lobbyChanged(meta, members);
    if ((pwm || ticket.pid !== hostOf(meta)) && meta.phase === "playing") await this.sendWorld(ws);   // MP2: the host's world, as last sent (MP8: a world's, to its host too)
    if (meta.phase === "playing") await this.sharedOnSeat(ws, meta);   // MP4: the shared trees, rocks and finds
    if (meta.phase === "playing") await this.combatOnSeat(ws);       // MP5: the enemies (and everyone's soldiers) there are now
    if (meta.phase === "playing") await this.buildingOnSeat(ws, meta);   // MP6: the settlement, as the room keeps it
    if (meta.phase === "playing") await this.tradeOnSeat(ws, ticket.pid, ticket.b);   // MP7: your pack as the room counts it, trades not yet applied
    if (pwm) await this.worldOnSeat(ws, ticket.pid, meta);   // MP8: which world, and its version
    await this.ensureAlarm();
  }

  // ---------- Disconnects ----------

  async webSocketClose(ws, code, reason) {
    await this.state.blockConcurrencyWhile(() => this.dropped(ws));
  }

  async webSocketError(ws) {
    await this.state.blockConcurrencyWhile(() => this.dropped(ws));
  }

  // A connection gone: if it was a player's current one, their seat is kept
  // (away) for the grace period, for a reconnect.
  async dropped(ws) {
    this.buckets.delete(ws);
    const att = ws.deserializeAttachment();
    if (att?.stage !== "in") return;
    att.stage = "closed";
    ws.serializeAttachment(att);
    const members = (await this.state.storage.get("members")) || {};
    if (!members[att.pid]) return;
    members[att.pid].away = Date.now();
    members[att.pid].ready = 0;   // MP3: gone (for now): not counted as ready
    await this.state.storage.put("members", members);
    await this.tradeOnLeave(att.pid);   // MP7: a trade being set up with them is off
    this.broadcast({ t: "presence", event: "away", who: { id: att.pid, name: att.name, n: att.n ?? 0 }, members: this.listOf(members) }, ws);
    await this.lobbyChanged(await this.state.storage.get("meta"), members);
    await this.ensureAlarm();
  }

  async removeMember(pid, event) {
    const members = (await this.state.storage.get("members")) || {};
    const m = members[pid];
    if (!m) return;
    delete members[pid];
    await this.state.storage.put("members", members);
    await this.tradeOnLeave(pid);   // MP7
    this.broadcast({ t: "presence", event, who: { id: pid, name: m.name, n: m.n ?? 0 }, members: this.listOf(members) });
    if (this.armies?.delete(m.n)) this.broadcast({ t: "sp", n: m.n, f: 1, s: [] });   // (MP5+: their soldiers leave with them)
    // MP3: the host gone for good: the lobby passes to whoever has been in it
    // longest (connected first). Their world becomes the shared one (MP2).
    const meta = await this.state.storage.get("meta");
    if (meta && pid === hostOf(meta)) await this.setHost(meta, members, nextHost(members));
    await this.lobbyChanged(meta, members);
    await this.ensureAlarm();
  }

  // ---------- The sweep (an alarm, while there's anything to watch) ----------

  async alarm() {
    // Alone, like seating: it changes the member list too.
    await this.state.blockConcurrencyWhile(() => this.sweep());
    // MP8: a world's saves (and letting it go) after the sweep, outside its lock:
    // a slow database never holds up the game.
    await this.worldAfterSweep(Date.now());
  }

  async sweep() {
    const now = Date.now();
    const meta = await this.state.storage.get("meta");
    if (!meta) return;
    // Sockets: not authenticated in time, or silent too long.
    for (const ws of this.state.getWebSockets()) {
      const att = ws.deserializeAttachment();
      if (!att) continue;
      if (att.stage === "auth" && now - att.opened > this.t.auth) {
        this.send(ws, { t: "error", code: "auth_timeout" });
        this.close(ws, CLOSE.unauthenticated, "auth_timeout");
      } else if (att.stage === "in" && now - att.last > this.t.timeout) {
        this.send(ws, { t: "error", code: "timeout" });
        this.close(ws, CLOSE.timeout, "timeout");
        await this.dropped(ws);
      }
    }
    // Seats kept past their grace: gone.
    const members = (await this.state.storage.get("members")) || {};
    for (const [pid, m] of Object.entries(members)) {
      if (m.away && now - m.away > this.t.grace) await this.removeMember(pid, "leave");
    }
    // Used tickets past their expiry: forgotten.
    const used = await this.state.storage.list({ prefix: "n:" });
    const old = [...used].filter(([, exp]) => exp < now).map(([k]) => k);
    if (old.length) await this.state.storage.delete(old);
    // An empty room (no members, no sockets) for long enough: removed.
    const left = (await this.state.storage.get("members")) || {};
    const open = this.state.getWebSockets().filter((w) => w.deserializeAttachment()?.stage !== "closed").length;
    if (Object.keys(left).length === 0 && open === 0) {
      if (!meta.emptySince) {
        meta.emptySince = now;
        await this.state.storage.put("meta", meta);
      } else if (now - meta.emptySince > this.t.empty) {
        if (await this.worldMetaP()) {
          // MP8: a world is saved and let go first (worldAfterSweep); the room goes after.
          this.worldGoing = true;
          await this.state.storage.setAlarm(now + SWEEP_MS);
          return;
        }
        await this.unpublish(meta);
        await this.state.storage.deleteAll();   // the room is gone; its code is free again
        this.changes = null;   // (MP4: the shared world goes with it)
        this.blds = null;   // (MP6: and the settlement's registry; the host's save keeps it)
        this.ledgers = null;
        this.trades = null;   // (MP7)
        return;
      }
    } else if (meta.emptySince) {
      delete meta.emptySince;
      await this.state.storage.put("meta", meta);
    }
    await this.buildingSweep(now);   // MP6: upgrade work finished, host answers that never came
    await this.tradeSweep(now);      // MP7: trade requests and checks that ran out
    // MP3: a public lobby's listing refreshed now and then (dropped by the directory if not).
    if (meta.pv && now - (this.dirAt ?? 0) > DIRECTORY_STALE_MS / 3) {
      await this.publish(meta, (await this.state.storage.get("members")) || {}, true);
    }
    await this.state.storage.setAlarm(now + SWEEP_MS);
  }

  // ---------- MP3: the lobby ----------

  // Ready, start, kick, hand over, close, settings, invitation. All but "ready"
  // are the host's alone: checked here against the room's own record of who the
  // host is (meta.host), never against anything a client says.
  async onLobby(ws, att, msg, now) {
    const meta = await this.state.storage.get("meta");
    const members = (await this.state.storage.get("members")) || {};
    if (!meta || !members[att.pid]) return;
    const refuse = (code, text) => this.send(ws, { t: "error", code, msg: text, ref: msg.id });
    if (msg.t === "rd") {
      members[att.pid].ready = msg.r ? 1 : 0;
      await this.state.storage.put("members", members);
      return this.lobbyChanged(meta, members);
    }
    if (att.pid !== hostOf(meta)) return refuse("not_host", "Only the host can do that.");
    const target = (n) => Object.entries(members).find(([, m]) => m.n === n);
    switch (msg.t) {
      case "go": {
        if (meta.phase !== "lobby") return refuse("already_started");
        const here = Object.entries(members).filter(([, m]) => !m.away);
        if (here.length < meta.min) return refuse("not_enough_players", `${meta.min} needed, ${here.length} here.`);
        const waiting = here.filter(([pid, m]) => pid !== att.pid && !m.ready).map(([, m]) => m.name);
        if (waiting.length) return refuse("not_ready", `Waiting for ${waiting.join(", ")}.`);
        meta.phase = "playing";
        meta.started = now;
        await this.state.storage.put("meta", meta);
        for (const other of this.state.getWebSockets()) {
          const a = other.deserializeAttachment();
          if (a?.stage === "in") {
            a.play = true;
            other.serializeAttachment(a);
          }
        }
        await this.lobbyChanged(meta, members);
        for (const other of this.state.getWebSockets()) {
          if (other.deserializeAttachment()?.stage === "in") await this.buildingOnSeat(other, meta);   // MP6
        }
        return this.askHostForWorld(meta);   // MP4
      }
      case "kick": {
        const hit = target(msg.n);
        if (!hit) return refuse("no_such_player");
        if (hit[0] === att.pid) return refuse("bad_target", "You can't remove yourself; close the lobby or hand it over.");
        if (meta.world && (await this.worldMetaP())?.owner === hit[0]) return refuse("bad_target", "The world's owner can't be removed from it.");   // MP9
        await this.worldForget(hit[0]);   // MP9: removed from the world too (it no longer lets them in without an invitation)
        meta.banned = [...new Set([...(meta.banned ?? []), hit[0]])].slice(-64);
        await this.state.storage.put("meta", meta);
        for (const other of this.state.getWebSockets()) {
          const a = other.deserializeAttachment();
          if (a?.pid === hit[0] && a.stage === "in") {
            a.stage = "kicked";
            other.serializeAttachment(a);
            this.send(other, { t: "error", code: "kicked" });
            this.close(other, CLOSE.kicked, "kicked");
          }
        }
        return this.removeMember(hit[0], "leave");
      }
      case "host": {
        const hit = target(msg.n);
        if (!hit || hit[1].away) return refuse("no_such_player", "They must be here to take over.");
        if (hit[0] === att.pid) return refuse("bad_target");
        await this.setHost(meta, members, hit[0]);
        return this.lobbyChanged(meta, members);
      }
      case "close": {
        meta.phase = "closed";
        await this.unpublish(meta);
        for (const other of this.state.getWebSockets()) {
          const a = other.deserializeAttachment();
          if (a) {
            a.stage = "left";
            other.serializeAttachment(a);
          }
          this.send(other, { t: "error", code: "room_closed" });
          this.close(other, CLOSE.room_closed, "room_closed");
        }
        if (await this.worldMetaP()) {
          // MP8: a world's room is saved before it goes: emptied now, removed by the sweep.
          meta.emptySince = now - this.t.empty - 1;
          await this.state.storage.put({ meta, members: {} });
          await this.state.storage.setAlarm(Date.now() + 50);
          return;
        }
        await this.state.storage.deleteAll();
        this.changes = null;   // (MP4: the shared world goes with it)
        this.blds = null;
        this.ledgers = null;
        this.trades = null;
        return;
      }
      case "set": {
        const why = validateSettings(msg);
        if (why) return refuse(why);
        if (msg.name !== undefined) meta.name = cleanLobbyName(msg.name, meta.name);
        if (msg.pv !== undefined) meta.pv = msg.pv;
        if (msg.min !== undefined) meta.min = msg.min;
        if (msg.jig !== undefined) meta.jig = msg.jig;
        if (msg.bm !== undefined) meta.bm = msg.bm;   // MP6: who may build
        await this.state.storage.put("meta", meta);
        return this.lobbyChanged(meta, members);
      }
      case "inv": {
        if (msg.o === "new") {
          meta.invite = newInviteSecret();
          meta.inviteExp = now + this.t.invite;
        } else if (msg.o === "revoke") {
          meta.invite = null;
          meta.inviteExp = 0;
        } else return refuse("bad_request");
        await this.state.storage.put("meta", meta);
        return this.lobbyChanged(meta, members);
      }
    }
  }

  // A new host (or none). The shared world was the old host's: forgotten, so the
  // new host's game sends its own (MP2).
  async setHost(meta, members, pid) {
    meta.host = pid ?? null;
    meta.hostName = pid ? members[pid]?.name ?? "" : "";
    await this.state.storage.put("meta", meta);
    await this.buildingHostGone();   // MP6: what waited on the old host's game is refused (the settlement carries on)
    // MP4: the shared world carries on: the settlement (as last sent), the felled
    // trees, searched places and finds stay as they are, and the new host's game
    // takes charge of that same world (it already shows it, as a guest).
    const wm = await this.worldMeta();
    if (wm.from && !String(wm.from).startsWith("w:")) {   // (MP8: a world's stays the world's)
      wm.from = meta.host;
      await this.state.storage.put("wm", wm);
    }
  }

  lobbyState(meta, members) {
    const host = hostOf(meta);
    return {
      t: "lobby", room: meta.code, phase: meta.phase, name: meta.name, ...(meta.world ? { world: meta.world } : {}), pv: meta.pv, min: meta.min, jig: meta.jig, bm: meta.bm ?? 0, max: MAX_PLAYERS,
      host: { id: host, n: members[host]?.n ?? 0, name: members[host]?.name ?? meta.hostName ?? "" },
      invite: meta.invite ? `${meta.code}-${meta.invite}` : null, invite_exp: meta.invite ? meta.inviteExp : 0,
      members: Object.entries(members).map(([id, m]) => ({ id, n: m.n ?? 0, name: m.name, away: !!m.away, ready: !!m.ready, host: id === host }))
        .sort((a, b) => a.n - b.n),
    };
  }

  // Everyone in the lobby hears its new state (one message, serialized once);
  // the public directory hears a summary if that changed.
  async lobbyChanged(meta, members) {
    if (!meta) return;
    this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, ...this.lobbyState(meta, members) }));
    await this.publish(meta, members);
  }

  // ---------- MP3: the public lobby directory ----------
  // One GameRoom instance (named DIRECTORY) keeps a short listing of each public
  // lobby: rooms tell it when their summary changes (and refresh it every couple
  // of minutes); listing never visits the rooms. Private lobbies are never in it.

  async publish(meta, members, force = false) {
    if (!this.env?.ROOMS) return;
    if (!meta.pv || meta.phase === "closed") return this.unpublish(meta);
    const here = Object.values(members).filter((m) => !m.away).length;
    const entry = { code: meta.code, name: meta.name, host: meta.hostName ?? "", players: here, max: MAX_PLAYERS,
      phase: meta.phase, jig: meta.jig };
    const key = JSON.stringify(entry);
    if (!force && key === this.dirLast) return;
    this.dirLast = key;
    this.dirAt = Date.now();
    try {
      await this.env.ROOMS.get(this.env.ROOMS.idFromName(DIRECTORY)).fetch("https://dir/dir/put", { method: "POST", body: key });
    } catch (e) {
      console.error("directory put", e);
    }
  }

  async unpublish(meta) {
    if (!this.env?.ROOMS || this.dirLast === "gone") return;
    this.dirLast = "gone";
    try {
      await this.env.ROOMS.get(this.env.ROOMS.idFromName(DIRECTORY)).fetch("https://dir/dir/del", { method: "POST", body: JSON.stringify({ code: meta.code }) });
    } catch (e) {
      console.error("directory del", e);
    }
  }

  // The directory instance's own requests (from rooms, and the Worker's listing).
  async directory(url, request) {
    const now = Date.now();
    if (url.pathname === "/dir/put" && request.method === "POST") {
      const e = await request.json();
      if (!ROOM_CODE_RE.test(e.code)) return new Response("bad", { status: 400 });
      await this.state.storage.put(`e:${e.code}`, { ...e, at: now });
      return new Response("ok");
    }
    // MP9: may this account make another room? (ROOMS_PER_WINDOW in ROOM_WINDOW_MS)
    if (url.pathname === "/dir/limit" && request.method === "POST") {
      const { pid, max } = await request.json();
      if (typeof pid !== "string" || !pid || pid.length > 64) return Response.json({ ok: false });
      const most = Number.isInteger(max) && max > 0 ? max : ROOMS_PER_WINDOW;
      const key = `l:${pid}`;
      const l = await this.state.storage.get(key);
      const fresh = !l || now - l.t0 > ROOM_WINDOW_MS;
      const n = fresh ? 1 : l.n + 1;
      if (!fresh && l.n >= most) return Response.json({ ok: false, retry: Math.ceil((l.t0 + ROOM_WINDOW_MS - now) / 1000) });
      await this.state.storage.put(key, { t0: fresh ? now : l.t0, n });
      if (fresh && Math.random() < 0.05) {
        // (now and then: forget old counts)
        const old = [...(await this.state.storage.list({ prefix: "l:", limit: 500 }))].filter(([, v]) => now - v.t0 > ROOM_WINDOW_MS).map(([k]) => k);
        if (old.length) await this.state.storage.delete(old);
      }
      return Response.json({ ok: true });
    }
    if (url.pathname === "/dir/del" && request.method === "POST") {
      const e = await request.json();
      if (ROOM_CODE_RE.test(e.code)) await this.state.storage.delete(`e:${e.code}`);
      return new Response("ok");
    }
    if (url.pathname === "/dir/list") {
      const after = url.searchParams.get("after");
      const out = [];
      const stale = [];
      let next = null;
      const page = await this.state.storage.list({ prefix: "e:", startAfter: after && ROOM_CODE_RE.test(after) ? `e:${after}` : undefined, limit: DIRECTORY_PAGE * 3 });
      for (const [k, e] of page) {
        if (now - e.at > DIRECTORY_STALE_MS) {
          stale.push(k);
          continue;
        }
        if (out.length === DIRECTORY_PAGE) {
          next = out[out.length - 1].code;
          break;
        }
        out.push({ code: e.code, name: e.name, host: e.host, players: e.players, max: e.max, seats: Math.max(0, e.max - e.players),
          status: e.phase === "playing" ? (e.jig ? "in_game_open" : "in_game") : (e.players >= e.max ? "full" : "open") });
      }
      if (!next && page.size === DIRECTORY_PAGE * 3 && out.length) next = out[out.length - 1].code;
      if (stale.length) await this.state.storage.delete(stale);
      return Response.json({ lobbies: out, next });
    }
    return new Response("not found", { status: 404 });
  }

  // ---------- MP3: wrong invitations ----------

  async inviteLocked(pid, now) {
    const f = await this.state.storage.get("fails");
    if (!f || now - f.t0 > FAIL_WINDOW_MS) return false;
    return f.n >= FAIL_ROOM_MAX || (f.by?.[pid] ?? 0) >= FAIL_PID_MAX;
  }

  async inviteFailed(pid, now) {
    let f = await this.state.storage.get("fails");
    if (!f || now - f.t0 > FAIL_WINDOW_MS) f = { t0: now, n: 0, by: {} };
    f.n += 1;
    f.by[pid] = (f.by[pid] ?? 0) + 1;
    await this.state.storage.put("fails", f);
  }

  async ensureAlarm() {
    // (MP7: also brought forward when it's further off, as a new room's first one is:
    // trades, upgrade work and host answers are swept every SWEEP_MS while anyone's in.)
    const at = await this.state.storage.getAlarm();
    if (at == null || at > Date.now() + SWEEP_MS) await this.state.storage.setAlarm(Date.now() + SWEEP_MS);
  }

  // ---------- Helpers ----------

  async memberList() {
    return this.listOf((await this.state.storage.get("members")) || {});
  }

  listOf(members) {
    return Object.entries(members).map(([id, m]) => ({ id, name: m.name, away: !!m.away, n: m.n ?? 0 }));
  }

  // ---------- MP4: the shared world ----------
  // The room decides every strike, search and find. It knows what grew where
  // (world.js, from the game's own generation) and keeps what has changed since:
  // the host's world as its game sent it when the session started (pw), and every
  // change made in the room after that. Changes are kept in the object's storage
  // (by 32 x 32 area), so a reconnecting player, or the room after an eviction,
  // finds them as they were. Nothing goes to the database: the host's game keeps
  // its world in its own save (cloud save included), as before.

  async worldMeta() {
    return (await this.state.storage.get("wm")) ?? { from: null, day: 0, se: 0, lo: {}, dc: {}, seq: 0 };
  }

  async loadChanges() {
    if (this.changes) return this.changes;
    this.changes = new Map();
    const all = await this.state.storage.list({ prefix: "p:" });
    for (const v of all.values()) for (const [i, c] of Object.entries(v)) this.changes.set(Number(i), c);
    return this.changes;
  }

  areaKey(i) {
    const x = i % WORLD_SIZE;
    const z = Math.floor(i / WORLD_SIZE);
    return `p:${(z >> 5) * 32 + (x >> 5)}`;
  }

  // The stored areas holding these cells, rebuilt from memory.
  areasOf(indices) {
    const keys = new Set(indices.map((i) => this.areaKey(i)));
    const out = {};
    for (const k of keys) out[k] = {};
    for (const [i, c] of this.changes) {
      const k = this.areaKey(i);
      if (out[k]) out[k][i] = c;
    }
    return out;
  }

  async forgetSharedWorld() {
    const wm = await this.worldMeta();
    const keys = [...(await this.state.storage.list({ prefix: "p:" })).keys(), ...(await this.state.storage.list({ prefix: "pw:" })).keys()];
    for (let i = 0; i < keys.length; i += 128) await this.state.storage.delete(keys.slice(i, i + 128));
    this.changes = new Map();
    await this.state.storage.put("wm", { ...wm, from: null, lo: {}, seq: (wm.seq ?? 0) + 1 });
  }

  // The host's game is asked for its world's changes when the room has none of its.
  async askHostForWorld(meta) {
    const wm = await this.worldMeta();
    if (meta.world) {
      // MP8: a world's room has its world already: everyone gets it as they would on joining.
      for (const other of this.state.getWebSockets()) {
        const a = other.deserializeAttachment();
        if (a?.stage !== "in") continue;
        await this.sharedOnSeat(other, meta);
        await this.sendWorld(other);
        await this.worldOnSeat(other, a.pid, meta);
      }
      return;
    }
    if (wm.from && wm.from === hostOf(meta)) return;
    this.broadcast({ t: "pn" });   // (everyone: the shared world is on its way; gathering waits for it)
    const host = this.hostSocket(meta);
    if (host) this.send(host, { t: "wq" });
  }

  async sharedOnSeat(ws, meta) {
    const att = ws.deserializeAttachment();
    const wm = await this.worldMeta();
    if (!meta.world && att?.pid === hostOf(meta) && wm.from !== att.pid) return this.send(ws, { t: "wq" });
    if (wm.from) await this.sendSharedWorld(ws, wm);
    else this.send(ws, { t: "pn" });
    const tm = this.worldTime(wm);
    if (tm && (meta.world || att?.pid !== hostOf(meta))) this.send(ws, { t: "tm", ...tm });   // (MP8: a world's host takes its time too)
  }

  // The host's day and clock as of now (it moves on while the host is quiet).
  worldTime(wm) {
    if (wm.clock === undefined) return null;
    let c = wm.clock + (Date.now() - (wm.clockAt ?? Date.now())) / 1000;
    let d = wm.day ?? 0;
    while (c >= DAY_LENGTH_S) {
      c -= DAY_LENGTH_S;
      d += 1;
    }
    return { d, se: wm.se ?? 0, c: Math.round(c * 10) / 10 };
  }

  // A fresh ticket for the same player in this room: the kit as their latest cloud
  // save has it (after they saved a new tool or skill). Good once, like a join.
  async onKit(ws, att, msg) {
    const meta = await this.state.storage.get("meta");
    let t;
    try {
      t = await verifyTicket(this.env.MP_TICKET_SECRET, msg.ticket, { room: meta?.code });
    } catch (e) {
      return this.send(ws, { t: "error", code: e.message });
    }
    if (t.pid !== att.pid) return this.send(ws, { t: "error", code: "not_you" });
    const nkey = "n:" + t.n;
    if (await this.state.storage.get(nkey)) return this.send(ws, { t: "error", code: "ticket_used" });
    await this.state.storage.put(nkey, t.exp);
    att.kit = t.k ?? null;
    ws.serializeAttachment(att);
    const lg = await this.ledgerFromTicket(att.pid, t.b);   // MP6: a newer save: the ledger starts from it
    this.send(ws, { t: "kk", kit: att.kit, lg: lg.i });
  }

  // ---------- MP5: cooperative combat (combat.js says who decides what) ----------

  async loadEnemies() {
    if (this.enemies) return this.enemies;
    this.enemies = new Map();
    const saved = (await this.state.storage.get("en")) ?? {};
    for (const [id, e] of Object.entries(saved)) this.enemies.set(Number(id), e);
    this.deadIds ??= new Set();
    return this.enemies;
  }

  async saveEnemies() {
    const out = {};
    for (const [id, e] of this.enemies) if (!e.dead) out[id] = e;
    await this.state.storage.put("en", out);
  }

  enemyRows(withHp = true) {
    const rows = [];
    for (const [id, e] of this.enemies) if (!e.dead) rows.push(withHp ? [id, ENEMY_KINDS.indexOf(e.k), e.x, e.z, e.hp] : [id, e.x, e.z, e.y ?? 0, e.s ?? 0]);
    return rows;
  }

  async combatOnSeat(ws) {
    const en = await this.loadEnemies();
    if (en.size) this.send(ws, { t: "es", e: this.enemyRows(), all: 1 });
    const me = ws.deserializeAttachment()?.n;
    for (const [n, army] of this.armies ?? new Map()) {
      if (n === me || !army.size) continue;
      this.send(ws, { t: "sp", n, f: 1, s: [...army].map(([id, s]) => [id, SOLDIER_KINDS.indexOf(s.k), s.x, s.z, s.y, 0, s.h]) });
    }
  }

  async onCombat(ws, att, msg, now) {
    const meta = await this.state.storage.get("meta");
    if (meta?.phase !== "playing") return this.send(ws, msg.t === "at" ? { t: "ar", r: msg.r, h: [], x: msg.g, w: "not_started" } : { t: "error", code: "not_started" });
    const isHost = att.pid === hostOf(meta);
    const hostOnly = ["es", "ev", "ex", "bt", "nw"].includes(msg.t);
    if (hostOnly && !isHost) return this.send(ws, { t: "error", code: "not_host" });
    const en = await this.loadEnemies();
    this.combatStats ??= { attacks: 0, blows: 0, refused: 0, deaths: 0, bites: 0, army: 0 };
    switch (msg.t) {
      case "es": {
        const out = [];
        for (const row of msg.e) {
          const [id, k, x, z] = row;
          const kind = ENEMY_KINDS[k];
          if (!kind || en.has(id) || this.deadIds.has(id) || en.size >= MAX_ENEMIES) continue;
          if (Math.abs(x) > 11000 || Math.abs(z) > 11000) continue;
          const e = { k: kind, hp: enemyInfo(kind).hp, x, z, y: 0, s: 0, dead: false };
          en.set(id, e);
          out.push([id, k, x, z, e.hp]);
        }
        if (!out.length) return;
        await this.saveEnemies();
        return this.broadcast({ t: "es", e: out }, ws);
      }
      case "ev": {
        const out = [];
        for (const row of msg.e) {
          const e = en.get(row[0]);
          if (!e || e.dead || row.length < 5) continue;
          [, e.x, e.z, e.y, e.s] = row;
          out.push(row);
        }
        if (out.length) this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "ev", e: out }), ws);
        return;
      }
      case "ex": {
        const gone = msg.e.filter((id) => en.has(id));
        for (const id of gone) en.delete(id);
        if (!gone.length) return;
        await this.saveEnemies();
        return this.broadcast({ t: "ex", e: gone }, ws);
      }
      case "bt": {
        // An enemy bites a player: it must be alive, near them, and not biting too often;
        // the damage is the enemy's own. Only that player's game applies it (block, armour).
        const e = en.get(msg.e);
        if (!e || e.dead) return this.send(ws, { t: "error", code: "no_such_enemy" });
        const victim = this.socketOfSeat(msg.n);
        const va = victim?.deserializeAttachment();
        if (!victim || !va) return;
        // The bitten: the player, or one of their soldiers (where their game last said it was).
        const so = msg.so !== undefined ? this.armies?.get(msg.n)?.get(msg.so) : null;
        if (msg.so !== undefined && !so) return this.send(ws, { t: "error", code: "no_such_soldier" });
        const at = so ? { x: so.x / 10, z: so.z / 10 } : va.mv;
        if (!at) return;
        if (Math.hypot(at.x - e.x / 10, at.z - e.z / 10) > BITE_RANGE_M) return this.send(ws, { t: "error", code: "bite_too_far" });
        if (now - (e.bitAt ?? 0) < BITE_MIN_MS) return this.send(ws, { t: "error", code: "bite_too_soon" });
        e.bitAt = now;
        this.combatStats.bites++;
        return this.send(victim, { t: "hb", e: msg.e, d: enemyInfo(e.k).bite, k: e.k, ...(so ? { so: msg.so } : {}) });
      }
      case "ad": {
        // Soldiers' blows (anyone's: each player's own army) and the host's defences
        // (its settlement's, as in MP2). A soldier's must come from one the room has
        // seen (so), within its reach, no sooner than its time between strikes, for
        // no more than it can do; traps and boiling oil only from the host. Numbered.
        if (msg.d < 1 || msg.d > armyMaxHit() || ![0, 1, 2, 3, 4].includes(msg.s)) return this.send(ws, { t: "error", code: "bad_blow" });
        this.armyR ??= new Map();
        if (msg.r <= (this.armyR.get(att.n) ?? -1)) return;   // (sent again: applied already)
        const e = en.get(msg.e);
        if (!e || e.dead) return;
        let soldier = null;
        if (msg.s >= 2 || msg.o === undefined) {
          if (!isHost) return this.send(ws, { t: "error", code: "bad_blow" });   // (defences: the settlement's, the host's)
        } else {
          soldier = this.armies?.get(att.n)?.get(msg.o);
          const info = soldier && soldierInfo(soldier.k);
          if (!info) return this.send(ws, { t: "error", code: "no_such_soldier" });
          if (msg.d > info.d) return this.send(ws, { t: "error", code: "bad_blow" });
          if (Math.hypot(soldier.x / 10 - e.x / 10, soldier.z / 10 - e.z / 10) > info.r / TILE + SOLDIER_SLACK_M) return this.send(ws, { t: "error", code: "out_of_reach" });
          if (now - (soldier.at ?? 0) < info.c * SOLDIER_GAP * 1000) return this.send(ws, { t: "error", code: "too_soon" });
          soldier.at = now;
        }
        this.armyR.set(att.n, msg.r);
        const res = applyBlow(e, msg.d);
        this.combatStats.army++;
        const from = Array.isArray(msg.f) && msg.f.length === 2 ? msg.f : undefined;
        this.broadcast({ t: "eh", n: att.n, a2: 1, s: msg.s, ...(msg.o !== undefined ? { o: msg.o } : {}), h: [[msg.e, msg.d, res.hp]], ...(from ? { a: from } : {}) });
        if (res.died) {
          this.enemies.delete(msg.e);
          this.deadIds.add(msg.e);
          this.combatStats.deaths++;
          await this.saveEnemies();
          this.broadcast({ t: "ed", e: msg.e, n: att.n, a: 1, ...(msg.o !== undefined ? { o: msg.o } : {}), k: e.k });   // (the loot is the army's owner's, as alone)
          if (msg.o !== undefined) await this.ledgerCredit(att.pid, { ...enemyInfo(e.k).loot });   // MP6
        } else await this.saveEnemies();
        return;
      }
      case "so": {
        // A player's own soldiers, for the others to see (their game decides where
        // they are, as their army is theirs); kept for checking their blows and bites.
        this.armies ??= new Map();
        let army = this.armies.get(att.n);
        if (!army || msg.f) army = new Map();
        const rows = [];
        for (const row of msg.s) {
          if (row.length !== 7 || !SOLDIER_KINDS[row[1]] || Math.abs(row[2]) > 11000 || Math.abs(row[3]) > 11000) continue;
          if (!army.has(row[0]) && army.size >= MAX_SOLDIERS) continue;
          const old = army.get(row[0]);
          army.set(row[0], { k: SOLDIER_KINDS[row[1]], x: row[2], z: row[3], y: row[4], h: Math.max(0, Math.min(100, row[6])), at: old?.at ?? 0 });
          rows.push(row);
        }
        this.armies.set(att.n, army);
        return this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "sp", n: att.n, ...(msg.f ? { f: 1 } : {}), s: rows }), ws);
      }
      case "nw": {
        // The host's news for the party: a camp cleared, a purge begun, a wave, a purge over.
        if (!["camp", "purge", "wave", "purge_end"].includes(msg.k) || (msg.d ?? "").length > 120) return this.send(ws, { t: "error", code: "bad_news" });
        return this.broadcast({ t: "nw", k: msg.k, d: msg.d ?? "", a: msg.a ?? 0, b: msg.b ?? 0 }, ws);
      }
      case "at":
        return this.onAttack(ws, att, msg, now, en);
      case "cs": {
        if (msg.h < 0 || msg.h > 100 || ![0, 1].includes(msg.b) || ![0, 1].includes(msg.d)) return this.send(ws, { t: "error", code: "bad_state" });
        att.cs = { h: msg.h, b: msg.b, d: msg.d };
        ws.serializeAttachment(att);
        return this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "cp", n: att.n, ...att.cs }), ws);
      }
    }
  }

  // A player's strike: the weapon must be in their saved kit (MP4's kit, now
  // with the spear's and sword's tiers), not too soon after the last, and each
  // target alive and within the weapon's reach of where the room last had them.
  // The damage is the weapon's. Each request number is answered once.
  async onAttack(ws, att, msg, now, en) {
    this.lastAttack ??= new Map();
    const last = this.lastAttack.get(att.pid);
    if (last && msg.r === last.r) return this.send(ws, { ...last.ans, again: 1 });
    if (last && msg.r < last.r) return this.send(ws, { t: "ar", r: msg.r, h: [], x: msg.g, w: "old_request" });
    const refuse = (w) => {
      this.combatStats.refused++;
      const ans = { t: "ar", r: msg.r, h: [], x: msg.g.slice(0, MAX_TARGETS), w };
      this.lastAttack.set(att.pid, { r: msg.r, ans, at: last?.at ?? 0 });
      return this.send(ws, ans);
    };
    const weapon = weaponFor(msg.w, att.kit);
    if (!weapon) return refuse("no_weapon");
    if (last && now - last.at < minGap(weapon, att.kit) * 1000) return refuse("too_soon");
    if (!att.mv) return refuse("no_position");
    this.combatStats.attacks++;
    const hits = [];
    const missed = [];
    const deaths = [];
    for (const id of [...new Set(msg.g)].slice(0, MAX_TARGETS)) {
      const e = en.get(id);
      if (!e || e.dead) {
        missed.push(id);
        continue;
      }
      if (Math.hypot(att.mv.x - e.x / 10, att.mv.z - e.z / 10) > reachM(weapon)) {
        missed.push(id);
        continue;
      }
      const res = applyBlow(e, weapon.d);
      hits.push([id, weapon.d, res.hp, res.died ? 1 : 0]);
      this.combatStats.blows++;
      if (res.died) deaths.push([id, e]);
    }
    let loot = null;
    for (const [id, e] of deaths) loot = await this.enemyDied(id, e, att.n, loot ?? {}, true);
    if (!deaths.length && hits.length) await this.saveEnemies();
    const ans = { t: "ar", r: msg.r, h: hits, x: missed, ...(loot && Object.keys(loot).length ? { l: loot } : {}) };
    if (ans.l) await this.ledgerCredit(att.pid, ans.l);   // MP6
    this.lastAttack.set(att.pid, { r: msg.r, ans, at: now });
    this.send(ws, ans);   // (the answer first: the striker's game credits the kill, then hears it fell)
    for (const [id, e] of deaths) this.broadcast({ t: "ed", e: id, n: att.n, k: e.k });
    this.broadcastRaw(JSON.stringify({ v: PROTOCOL_MAX, t: "ax", n: att.n, w: msg.w }), ws);   // (the swing, for everyone's view)
    if (hits.length) this.broadcast({ t: "eh", n: att.n, w: msg.w, h: hits.map((h) => h.slice(0, 3)) }, ws);
  }

  // A death, once: everyone told (the host's game takes it out of its fight),
  // its loot to whoever struck it (the host's own, for its soldiers and defences).
  async enemyDied(id, e, seat, loot, later = false) {
    this.enemies.delete(id);
    this.deadIds.add(id);
    this.combatStats.deaths++;
    await this.saveEnemies();
    if (!later) this.broadcast({ t: "ed", e: id, n: seat, k: e.k });
    if (loot) for (const [item, n] of Object.entries(enemyInfo(e.k).loot)) loot[item] = (loot[item] ?? 0) + n;
    return loot;
  }

  socketOfSeat(n) {
    for (const other of this.state.getWebSockets()) {
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.n === n) return other;
    }
    return null;
  }

  // MP4: a guest's chest move, passed to the host's game (whose settlement it is)
  // with the guest's seat; the host's game does it and answers how many moved.
  async onChestRequest(ws, att, msg) {
    const why = validateChest(msg);
    if (why) return this.send(ws, { t: "error", code: why });
    const meta = await this.state.storage.get("meta");
    const no = (w) => this.send(ws, { t: "ca", r: msg.r, ok: 0, a: 0, w });
    if (meta?.phase !== "playing") return no("not_started");
    if (att.pid === hostOf(meta)) return no("you_are_host");
    const host = this.hostSocket(meta);
    if (!host) return no("host_away");
    this.chestAsks ??= new Map();
    this.chestAsks.set(`${att.n}:${msg.r}`, { pid: att.pid, o: msg.o, k: msg.k, a: msg.a });   // MP6: for the ledger, when it's done (MP9: and its amount)
    this.send(host, { t: "cq", n: att.n, o: msg.o, c: msg.c, k: msg.k, a: msg.a, r: msg.r });
  }

  async onChestAnswer(ws, att, msg) {
    const meta = await this.state.storage.get("meta");
    if (att.pid !== hostOf(meta)) return this.send(ws, { t: "error", code: "not_host" });
    for (const other of this.state.getWebSockets()) {
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && a.n === msg.to) {
        const ask = this.chestAsks?.get(`${msg.to}:${msg.r}`);
        if (!ask) return;   // MP9: an answer to nothing this player asked: dropped
        this.chestAsks.delete(`${msg.to}:${msg.r}`);
        const moved = Math.max(0, Math.min(ask.a ?? 0, msg.a ?? 0));   // MP9: never more than was asked
        if (ask && msg.ok && moved > 0 && ask.o === "take") await this.ledgerCredit(ask.pid, { [ask.k]: moved });   // MP6
        if (ask && msg.ok && moved > 0 && ask.o === "put") await this.ledgerCharge(ask.pid, { [ask.k]: moved });
        return this.send(other, { t: "ca", r: msg.r, ok: msg.ok ? 1 : 0, a: moved, w: (msg.w ?? "").slice(0, 120) });
      }
    }
  }

  // Everything changed in the room's world, to one player (on joining, or when a host's world arrives).
  async sendSharedWorld(ws, wm) {
    const ch = await this.loadChanges();
    const p = [];
    for (const [i, c] of ch) p.push([i % WORLD_SIZE, Math.floor(i / WORLD_SIZE), ...c]);
    const text = JSON.stringify({ p, lo: Object.keys(wm.lo ?? {}), dc: Object.entries(wm.dc ?? {}).map(([id, d]) => [id, d.n, d.name]), d: wm.day, se: wm.se });
    const of = Math.max(1, Math.ceil(text.length / WORLD_CHUNK_TEXT));
    this.sentWorld = (this.sentWorld ?? 0) + 1;
    for (let i = 0; i < of; i++) this.send(ws, { t: "ps", s: this.sentWorld, i, of, d: text.slice(i * WORLD_CHUNK_TEXT, (i + 1) * WORLD_CHUNK_TEXT) });
  }

  async onShared(ws, att, msg, now) {
    const meta = await this.state.storage.get("meta");
    const isHost = att.pid === hostOf(meta);
    const answer = msg.t === "ga" ? "gr" : msg.t === "lt" ? "lr" : null;
    if (meta?.phase !== "playing") {
      return this.send(ws, answer ? { t: answer, r: msg.r, ok: 0, w: "not_started" } : { t: "error", code: "not_started" });
    }
    switch (msg.t) {
      case "pw":
        if (meta.world) return this.send(ws, { t: "error", code: "world_room" });   // (MP8: never a game's world over a saved one)
        return isHost ? this.onHostWorld(ws, att, msg) : this.send(ws, { t: "error", code: "not_host" });
      case "pk": return isHost ? this.onCleared(ws, att, msg) : this.send(ws, { t: "error", code: "not_host" });
      case "dy": return isHost ? this.onDay(ws, msg) : this.send(ws, { t: "error", code: "not_host" });
      case "dc": return this.onDiscover(ws, att, msg);
    }
    // A strike or a search: once per request. Each player's requests are
    // numbered upwards (r); the room keeps the last one and its answer, so a
    // request sent again (after a reconnect) gets the same answer and changes nothing.
    const gkey = `g:${att.pid}`;
    const last = await this.state.storage.get(gkey);
    if (last && msg.r === last.r) return this.send(ws, { ...last.ans, again: 1 });
    if (last && msg.r < last.r) return this.send(ws, { t: answer, r: msg.r, ok: 0, w: "old_request" });
    const wm = await this.worldMeta();
    const res = msg.t === "ga" ? await this.gather(att, msg, wm, now) : await this.searchPlace(att, msg, wm);
    const ans = { t: answer, r: msg.r, ...res.ans };
    await this.state.storage.put({ [gkey]: { r: msg.r, ans }, ...(res.put ?? {}) });
    if (ans.ok) await this.ledgerCredit(att.pid, msg.t === "ga" ? { [ans.i]: ans.a } : ans.it);   // MP6
    this.send(ws, ans);
    if (res.tell) this.broadcast(res.tell);
    if (ans.ok) await this.worldDirty();   // MP8
  }

  async gather(att, msg, wm, now) {
    const fail = (w) => ({ ans: { ok: 0, w } });
    if (!wm.from) return fail("world_loading");
    if (msg.c.length !== 2 || !inWorld(msg.c[0], msg.c[1])) return fail("bad_cell");
    if (!att.mv) return fail("no_position");
    const [x, z] = msg.c;
    if (distToCell(att.mv.x, att.mv.z, x, z) > REACH_GATHER_M) return fail("too_far");
    this.lastStrike ??= new Map();
    if (now - (this.lastStrike.get(att.pid) ?? 0) < STRIKE_MIN_MS) return fail("too_fast");
    this.lastStrike.set(att.pid, now);
    const ch = await this.loadChanges();
    const s = strike(propAt(ch, x, z), wm.day ?? 0, ["spring", "summer", "autumn", "winter"][wm.se ?? 0]);
    if (s.why) return fail(s.why);
    const i = cellIndex(x, z);
    ch.set(i, s.entry);
    // The full yield: the tool in hand, if the saved kit has it, and the skills.
    this.carry ??= new Map();
    if (!this.carry.has(att.pid)) this.carry.set(att.pid, {});
    const y = fullYield(s.item, s.amount, msg.h ?? 0, att.kit, this.carry.get(att.pid));
    return {
      ans: { ok: 1, i: s.item, a: y.amount, b: s.amount, c: [x, z], ...(y.toolMissing ? { nt: 1 } : {}) },
      put: this.areasOf([i]),
      tell: { t: "pc", n: att.n, c: [[x, z, ...s.entry]] },
    };
  }

  async searchPlace(att, msg, wm) {
    const fail = (w) => ({ ans: { ok: 0, w, p: msg.p } });
    const pl = place(msg.p);
    if (!pl) return fail("no_such_place");
    const loot = LOOT[pl.kind] ?? {};
    if (!Object.keys(loot).length) return fail("nothing_to_take");
    if (!wm.from) return fail("world_loading");
    if (!att.mv) return fail("no_position");
    if (distToCell(att.mv.x, att.mv.z, pl.x, pl.z) > REACH_LOOT_M) return fail("too_far");
    if (wm.lo?.[pl.id]) return fail("already_taken");
    wm.lo = { ...(wm.lo ?? {}), [pl.id]: att.pid };
    return {
      ans: { ok: 1, p: pl.id, it: loot },
      put: { wm },
      tell: { t: "lx", p: pl.id, n: att.n },
    };
  }

  // A place found: shared with everyone as news (each player's own record of
  // what they found, and its reward, stays theirs: see the report, section 4).
  async onDiscover(ws, att, msg) {
    const pl = place(msg.p);
    if (!pl) return this.send(ws, { t: "error", code: "no_such_place" });
    if (!att.mv || distToCell(att.mv.x, att.mv.z, pl.x, pl.z) > REACH_FIND_M) return this.send(ws, { t: "error", code: "too_far" });
    const wm = await this.worldMeta();
    if (wm.dc?.[pl.id]) return this.send(ws, { t: "dx", p: pl.id, n: wm.dc[pl.id].n, name: wm.dc[pl.id].name, again: 1 });
    wm.dc = { ...(wm.dc ?? {}), [pl.id]: { n: att.n, name: att.name } };
    await this.state.storage.put("wm", wm);
    await this.worldDirty();   // MP8
    this.broadcast({ t: "dx", p: pl.id, n: att.n, name: att.name });   // (the finder too: it's their confirmation)
  }

  // The host's world's changes, sent in chunks when asked (wq).
  async onHostWorld(ws, att, msg) {
    if (msg.of < 1 || msg.of > MAX_WORLD_CHUNKS || msg.i < 0 || msg.i >= msg.of || msg.s < 0) return this.send(ws, { t: "error", code: "bad_world" });
    await this.state.storage.put(`pw:${msg.i}`, { s: msg.s, d: msg.d });
    if (msg.i !== msg.of - 1) return;
    const keys = [];
    for (let i = 0; i < msg.of; i++) keys.push(`pw:${i}`);
    const parts = await this.state.storage.get(keys);
    let text = "";
    for (let i = 0; i < msg.of; i++) {
      const c = parts.get(`pw:${i}`);
      if (!c || c.s !== msg.s) return this.send(ws, { t: "error", code: "bad_world" });
      text += c.d;
    }
    await this.state.storage.delete(keys);
    let w;
    try {
      w = JSON.parse(text);
    } catch {
      return this.send(ws, { t: "error", code: "bad_world" });
    }
    if (!w || !Array.isArray(w.p) || w.p.length > MAX_CHANGES) return this.send(ws, { t: "error", code: "bad_world" });
    await this.forgetSharedWorld();
    const ch = await this.loadChanges();
    for (const row of w.p) {
      const c = cleanChange(row);
      if (c) ch.set(cellIndex(c[0], c[1]), c.slice(2));
    }
    const areas = {};
    for (const [i, c] of ch) (areas[this.areaKey(i)] ??= {})[i] = c;
    const entries = Object.entries(areas);
    for (let i = 0; i < entries.length; i += 64) await this.state.storage.put(Object.fromEntries(entries.slice(i, i + 64)));
    const wm = await this.worldMeta();
    wm.from = att.pid;
    wm.day = Number.isInteger(w.d) && w.d >= 0 && w.d < 1e6 ? w.d : 0;
    wm.se = [0, 1, 2, 3].includes(w.se) ? w.se : 0;
    wm.lo = {};
    for (const id of Array.isArray(w.lo) ? w.lo.slice(0, 200) : []) if (place(id)) wm.lo[id] = att.pid;
    await this.state.storage.put("wm", wm);
    for (const other of this.state.getWebSockets()) {
      const a = other.deserializeAttachment();
      if (a?.stage === "in" && other !== ws) await this.sendSharedWorld(other, wm);
    }
    this.send(ws, { t: "pa", n: ch.size });   // (the host: the room has it)
  }

  // Ground the host's game cleared (a building, its road): no longer gatherable.
  async onCleared(ws, att, msg) {
    const ch = await this.loadChanges();
    const done = [];
    for (const [x, z] of msg.c) {
      if (!inWorld(x, z)) continue;
      ch.set(cellIndex(x, z), [CHANGE_TYPES.indexOf("cleared"), 0, 0]);
      done.push(cellIndex(x, z));
    }
    if (!done.length) return;
    await this.state.storage.put(this.areasOf(done));
    await this.worldDirty();   // MP8
    this.broadcast({ t: "pc", n: att.n, c: done.map((i) => [i % WORLD_SIZE, Math.floor(i / WORLD_SIZE), ...this.changes.get(i)]) }, ws);
  }

  // The host's day and season: what grows back, and whether bushes bear.
  async onDay(ws, msg) {
    if (msg.d < 0 || msg.d >= 1e6 || ![0, 1, 2, 3].includes(msg.se)) return this.send(ws, { t: "error", code: "bad_day" });
    if (msg.c !== undefined && (msg.c < 0 || msg.c > DAY_LENGTH_S)) return this.send(ws, { t: "error", code: "bad_day" });
    const wm = await this.worldMeta();
    // The host's clock: everyone's time of day, season and weather follow it (tm).
    if (msg.c !== undefined) {
      wm.clock = msg.c;
      wm.clockAt = Date.now();
      this.broadcast({ t: "tm", d: msg.d, se: msg.se, c: msg.c }, ws);
    }
    if (wm.day === msg.d && wm.se === msg.se) {
      if (msg.c !== undefined) await this.state.storage.put("wm", wm);
      return;
    }
    wm.day = msg.d;
    wm.se = msg.se;
    await this.state.storage.put("wm", wm);
    await this.worldDirty();   // MP8
    const ch = await this.loadChanges();
    const back = regrown(ch, msg.d);
    if (!back.length) return;
    for (const i of back) ch.delete(i);
    await this.state.storage.put(this.areasOf(back));
    this.broadcast({ t: "pc", c: back.map((i) => [i % WORLD_SIZE, Math.floor(i / WORLD_SIZE), -1, 0, 0]) });
  }

  send(ws, data) {
    try {
      ws.send(JSON.stringify({ v: PROTOCOL_MAX, ...data }));
    } catch {
      /* the socket is already gone */
    }
  }

  close(ws, code, reason) {
    this.send(ws, { t: "bye", code, reason });
    try {
      ws.close(code, reason);
    } catch {
      /* already closed */
    }
  }

  // The same text to every player but one (serialized once).
  broadcastRaw(text, except = null) {
    for (const ws of this.state.getWebSockets()) {
      if (ws === except) continue;
      if (ws.deserializeAttachment()?.stage !== "in") continue;
      try {
        ws.send(text);
      } catch {
        /* gone */
      }
    }
  }

  broadcast(data, except = null) {
    for (const ws of this.state.getWebSockets()) {
      if (ws === except) continue;
      if (ws.deserializeAttachment()?.stage === "in") this.send(ws, data);
    }
  }
}

Object.assign(GameRoom.prototype, BuildingRoom);   // MP6: the shared settlement (room_building.js)
Object.assign(GameRoom.prototype, TradeRoom);      // MP7: trades and gifts (room_trade.js)
Object.assign(GameRoom.prototype, WorldRoom);      // MP8: persistent worlds (room_world.js)
