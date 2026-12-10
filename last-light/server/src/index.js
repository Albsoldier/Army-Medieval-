// Cloudflare Worker entry point for the Islander island server.
// Secrets (set with `npx wrangler secret put NAME`):
//   TURSO_DATABASE_URL  libsql://<db>-<org>.turso.io
//   TURSO_AUTH_TOKEN    from `turso db tokens create <db>`
//   MP_TICKET_SECRET    MP1: signs multiplayer join tickets (32+ random characters).
//                       Without it, multiplayer is off (the routes answer 503).
// Variable (wrangler.toml):
//   ALLOWED_ORIGIN      where the game is hosted, or * (the API uses bearer tokens, not cookies)
// Durable Object (wrangler.toml):
//   ROOMS               MP1: one GameRoom per multiplayer room code.

import { createClient } from "@libsql/client/web";
import { handle } from "./app.js";
import { handleMultiplayer } from "./mp_routes.js";
export { GameRoom } from "./room.js";

export default {
  async fetch(request, env) {
    // MP1: rooms and their WebSockets never touch the database.
    const mp = await handleMultiplayer(request, env);
    if (mp) return mp;
    const db = createClient({ url: env.TURSO_DATABASE_URL, authToken: env.TURSO_AUTH_TOKEN });
    return handle(request, env, db);
  },
};
