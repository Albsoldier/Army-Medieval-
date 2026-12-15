// MP1 (MULTIPLAYER_MP1_NETWORKING_FOUNDATION.md): two players in real browsers
// (WebGL 2), joined to one room on a LOCAL room server (wrangler dev).
// Page A makes a room (?mp=1&room=new); the code is written into its address.
// Page B (another browser profile: another player) joins with that code. Then:
// B refreshes (A should see B away and back, or B's new tab take the seat), B
// loses the network for a while (Playwright offline) and comes back, and B
// leaves by closing the page. Reports the game's NET_* lines and any errors.
// usage: node run_mp_test.cjs <game url> <api url> <out prefix> [--panel]
const { chromium } = require('playwright');
(async () => {
  const game = process.argv[2];
  const api = process.argv[3];
  const out = process.argv[4];
  const panel = process.argv.includes('--panel');
  // Each player gets a browser of their own (two people, two computers): with one
  // browser the two pages share a GPU process, and on a software renderer one
  // page loading stalls the other's frames.
  const browsers = [];
  const errors = [];
  const pages = {};
  const logs = { A: [], B: [] };
  const timeline = [];
  const t0 = Date.now();
  const note = (who, l) => { logs[who].push(l); if (/^NET_/.test(l)) timeline.push(`${((Date.now() - t0) / 1000).toFixed(1)}s ${who} ${l}`); };
  async function open(who, url) {
    const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    browsers.push(browser);
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
    // Network loss for the open socket (Playwright's offline mode leaves open
    // WebSockets alone): while window.__cut is set, nothing this page's sockets
    // send or receive gets through, like a dead link.
    await ctx.addInitScript(() => {
      const WS = window.WebSocket;
      window.WebSocket = function (...a) {
        const ws = new WS(...a);
        ws.addEventListener('message', e => { if (window.__cut) e.stopImmediatePropagation(); });
        return ws;
      };
      window.WebSocket.prototype = WS.prototype;
      Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
      const send = WS.prototype.send;
      WS.prototype.send = function (d) { if (!window.__cut) return send.call(this, d); };
    });
    const page = await ctx.newPage();
    page.on('console', m => { const t = m.text(); if (m.type() === 'error') errors.push(`${who}: ${t}`); note(who, t); });
    page.on('pageerror', e => errors.push(`${who}: ${e}`));
    const s = Date.now();
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForFunction(() => window.llAmbience, null, { timeout: 240000 });
    pages[who] = { ctx, page, load_ms: Date.now() - s };
    await page.mouse.click(640, 360);
    await page.keyboard.press('Enter');
    return page;
  }
  const waitLog = async (who, re, secs) => {
    for (let i = 0; i < secs * 4; i++) { if (logs[who].some(l => re.test(l))) return true; await new Promise(r => setTimeout(r, 250)); }
    return logs[who].some(l => re.test(l));
  };
  const q = `perf=1&mp=1&mpdev=1&nettest=1&api=${encodeURIComponent(api)}${panel ? '&netdebug=1' : ''}`;
  const result = { steps: {} };
  const A = await open('A', `${game}?${q}&room=new`);
  result.steps.a_joined = await waitLog('A', /^NET_JOINED /, 60);
  const joined = logs.A.find(l => /^NET_JOINED /.test(l)) || '';
  const code = joined.split(' ')[1];
  result.room = code;
  result.a_url_has_room = (await A.url()).includes(`room=${code}`) || (await A.url()).includes(`invite=${code}-`);   // (MP3 on: the invitation, which names the room)
  result.panel_line_A = logs.A.find(l => /^NET_PANEL/.test(l)) || null;
  // (MP3 on: a private room takes newcomers with its invitation, which page A's address carries)
  const inv = new URL(await A.url()).searchParams.get('invite');
  const B = await open('B', `${game}?${q}&${inv ? `invite=${inv}` : `room=${code}`}`);
  result.steps.b_joined = await waitLog('B', /^NET_JOINED /, 60);
  result.steps.a_sees_b = await waitLog('A', /^NET_PRESENCE join .* 2$/, 30);
  await A.waitForTimeout(3000);
  await A.screenshot({ path: `${out}-A-joined.png`, timeout: 120000 });
  await B.screenshot({ path: `${out}-B-joined.png`, timeout: 120000 });
  // A's frames stopped for 30 s, as a browser does to a hidden tab: the game draws
  // nothing, but the connection must stay up (the heartbeat runs off a browser timer).
  const beforeHide = { A: logs.A.length, B: logs.B.length };
  await A.evaluate(() => {
    window.__rafHeld = []; window.__rafOrig = window.requestAnimationFrame;
    window.requestAnimationFrame = cb => { window.__rafHeld.push(cb); return 0; };
  });
  await A.waitForTimeout(30000);
  result.frames_while_hidden = await A.evaluate(() => window.__rafHeld.length);
  await A.evaluate(() => { window.requestAnimationFrame = window.__rafOrig; window.__rafHeld.forEach(cb => window.__rafOrig(cb)); });
  await A.waitForTimeout(3000);
  result.steps.a_kept_seat_while_hidden = !logs.B.slice(beforeHide.B).some(l => /^NET_PRESENCE away /.test(l))
    && !logs.A.slice(beforeHide.A).some(l => /^NET_JOINED /.test(l));
  // A refresh of B: the same player (its profile keeps its id) comes back to the room.
  const beforeRefresh = logs.A.length;
  const rs = Date.now();
  await B.reload({ waitUntil: 'load' });
  await B.waitForFunction(() => window.llAmbience, null, { timeout: 240000 });
  await B.mouse.click(640, 360);
  await B.keyboard.press('Enter');
  const refreshJoined = async () => logs.B.filter(l => /^NET_JOINED /.test(l)).length >= 2;
  for (let i = 0; i < 240 && !(await refreshJoined()); i++) await new Promise(r => setTimeout(r, 250));
  result.steps.b_refresh_rejoined = await refreshJoined();
  result.refresh_rejoin_ms = Date.now() - rs;
  result.a_after_refresh = logs.A.slice(beforeRefresh).filter(l => /^NET_/.test(l));
  // A's own connection through B's load and refresh: reconnects it needed (none expected).
  result.a_reconnects_so_far = logs.A.filter(l => /^NET_JOINED /.test(l)).length - 1;
  // B loses the network for 30 s (longer than the 20 s timeout), then gets it back.
  const beforeDrop = { A: logs.A.length, B: logs.B.length };
  const since = (who, re) => logs[who].slice(beforeDrop[who]).some(l => re.test(l));
  const until = async (f, secs) => { for (let i = 0; i < secs * 4 && !f(); i++) await new Promise(r => setTimeout(r, 250)); return f(); };
  const cutAt = Date.now();
  await pages.B.ctx.setOffline(true);
  await B.evaluate(() => { window.__cut = true; });
  result.steps.a_sees_b_away = await until(() => since('A', /^NET_PRESENCE away /), 40);
  result.outage_detected_ms = Date.now() - cutAt;
  await new Promise(r => setTimeout(r, Math.max(0, 30000 - (Date.now() - cutAt))));
  await B.evaluate(() => { window.__cut = false; });
  await pages.B.ctx.setOffline(false);
  const backAt = Date.now();
  result.steps.b_back_after_outage = await until(() => since('B', /^NET_JOINED /), 60);
  result.outage_rejoin_ms = Date.now() - backAt;
  result.steps.a_sees_b_back = await until(() => since('A', /^NET_PRESENCE back /), 30);
  await B.waitForTimeout(3000);
  await B.screenshot({ path: `${out}-B-after-outage.png`, timeout: 120000 });
  // B closes its page: A sees B away (seat kept for the grace period).
  await pages.B.ctx.close();
  result.steps.a_sees_b_gone = await waitLog('A', /^NET_PRESENCE (away|leave) .* /, 30);
  await A.waitForTimeout(2000);
  await A.screenshot({ path: `${out}-A-end.png`, timeout: 120000 });
  result.a_reconnects_total = logs.A.filter(l => /^NET_JOINED /.test(l)).length - 1;
  result.load_ms = { A: pages.A.load_ms, B: pages.B.load_ms };
  result.timeline = timeline;
  result.errors = errors;
  result.ok = Object.values(result.steps).every(Boolean) && result.a_url_has_room && result.a_reconnects_total === 0;
  require('fs').writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps, room: code, errors: errors.length }));
  for (const b of browsers) await b.close();
  process.exit(result.ok ? 0 : 2);
})().catch(e => { console.error(e); process.exit(1); });
