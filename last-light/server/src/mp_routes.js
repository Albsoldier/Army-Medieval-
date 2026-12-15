// MP1 (MULTIPLAYER_MP1_NETWORKING_FOUNDATION.md): the Worker's multiplayer
// routes that need no database (the ticket itself is issued in app.js, after
// checking your account token against Turso):
//   POST /api/mp/rooms              {ticket}  a new room; its code
//   GET  /api/mp/rooms/:code/ws     the room's WebSocket (handed to its Durable Object)
//   POST /api/mp/dev-ticket         {name}    local development only (MP_DEV_TICKETS=1 and a
//                                             localhost request): a ticket without an account
// Returns a Response, or null for any other path.
import { ROOM_CODE, newRoomCode, verifyTicket, signTicket, MAX_PLAYERS, DIRECTORY } from "./mp.js";

export async function handleMultiplayer(request, env) {
  const url = new URL(request.url);
  const parts = url.pathname.replace(/\/+$/, "").split("/").filter(Boolean);
  if (parts[0] !== "api" || parts[1] !== "mp") return null;
  if (parts[2] === "ticket" || parts[2] === "worlds") return null;   // (app.js: they need the account and the database)
  const cors = {
    "Access-Control-Allow-Origin": env.ALLOWED_ORIGIN || "*",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, Authorization",
  };
  const json = (status, data) => new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (!env.ROOMS || !env.MP_TICKET_SECRET) return json(503, { error: "multiplayer_off" });
  try {
    // A new room.
    if (parts[2] === "rooms" && parts.length === 3 && request.method === "POST") {
      const body = await readJson(request);
      let ticket;
      try {
        ticket = await verifyTicket(env.MP_TICKET_SECRET, body.ticket);
      } catch (e) {
        return json(401, { error: e.message });
      }
      // MP9: at most ROOMS_PER_WINDOW new rooms per account in ROOM_WINDOW_MS.
      const allowed = await makeRoom.allowed(env, ticket.pid);
      if (allowed.ok === false) return json(429, { error: "too_many_rooms", retry_after: allowed.retry ?? 60 });
      for (let tries = 0; tries < 5; tries++) {
        const code = newRoomCode();
        const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
        // MP3: the lobby's settings (name, public or private, fewest players to start,
        // whether people may join once it has started); the room makes its invitation.
        const res = await stub.fetch("https://room/init", { method: "POST", body: JSON.stringify({
          code, creator: ticket.pid, creatorName: ticket.name, now: Date.now(),
          name: typeof body.name === "string" ? body.name.slice(0, 64) : "", pv: body.public ? 1 : 0,
          min: Number.isInteger(body.min) ? body.min : 1, jig: body.join_in_game === false ? 0 : 1,
          quick: body.quick === true,   // started at once, no lobby (MP2's ?room=new, and tests)
        }) });
        if (res.status === 200) {
          const made = await res.json();
          return json(201, { room: code, max: MAX_PLAYERS, invite: made.invite, invite_exp: made.invite_exp });
        }
      }
      return json(503, { error: "no_free_code" });
    }
    // A room's WebSocket.
    if (parts[2] === "rooms" && parts[4] === "ws" && parts.length === 5 && request.method === "GET") {
      const code = parts[3];
      if (!ROOM_CODE.test(code)) return json(400, { error: "bad_room_code" });
      if (request.headers.get("Upgrade") !== "websocket") return json(426, { error: "expected_websocket" });
      const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
      return stub.fetch(new Request("https://room/ws", request));
    }
    // MP3: public lobbies, a page at a time (from the directory, not the rooms).
    if (parts[2] === "lobbies" && parts.length === 3 && request.method === "GET") {
      const after = url.searchParams.get("after") ?? "";
      const dir = env.ROOMS.get(env.ROOMS.idFromName(DIRECTORY));
      const res = await dir.fetch(`https://dir/dir/list?after=${encodeURIComponent(ROOM_CODE.test(after) ? after : "")}`);
      return json(200, await res.json());
    }
    // Local development only.
    if (parts[2] === "dev-ticket" && request.method === "POST") {
      const local = ["localhost", "127.0.0.1"].includes(url.hostname);
      if (env.MP_DEV_TICKETS !== "1" || !local) return json(404, { error: "not_found" });
      const body = await readJson(request);
      const name = String(body.name ?? "Tester").replace(/[^\w ]/g, "").slice(0, 20) || "Tester";
      const pid = typeof body.pid === "string" && /^[\w-]{1,40}$/.test(body.pid) ? body.pid : "dev-" + crypto.randomUUID();
      return json(201, { ticket: await signTicket(env.MP_TICKET_SECRET, { pid, name, room: body.room ?? "*", kit: body.kit, pack: body.pack }), pid, dev: true });
    }
    return json(404, { error: "not_found" });
  } catch (e) {
    if (e.message === "too_large" || e.message === "bad_json") return json(400, { error: e.message });
    console.error(e);
    return json(500, { error: "server_error" });
  }
}

// A room made by the Worker: its /init with these settings. {ok, invite, invite_exp}
// or {ok: false, status, error} (409: the code is taken).
export async function makeRoom(env, code, init) {
  const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
  const res = await stub.fetch("https://room/init", { method: "POST", body: JSON.stringify({ code, ...init }) });
  const data = await res.json().catch(() => ({}));
  if (res.status === 200) return { ok: true, invite: data.invite, invite_exp: data.invite_exp };
  return { ok: false, status: res.status, error: data.error };
}
makeRoom.newCode = () => newRoomCode();
// MP9: may this account make another room? {ok}
makeRoom.allowed = async (env, pid) => {
  try {
    const res = await env.ROOMS.get(env.ROOMS.idFromName(DIRECTORY)).fetch("https://dir/dir/limit", { method: "POST",
      body: JSON.stringify({ pid, max: Number(env.MP_ROOMS_PER_WINDOW) || undefined }) });
    return await res.json();
  } catch {
    return { ok: true };   // (the directory unreachable: not a reason to refuse)
  }
};

async function readJson(request) {
  const text = await request.text();
  if (text.length > 2048) throw new Error("too_large");
  try {
    const v = JSON.parse(text || "{}");
    if (!v || typeof v !== "object") throw new Error();
    return v;
  } catch {
    throw new Error("bad_json");
  }
}
