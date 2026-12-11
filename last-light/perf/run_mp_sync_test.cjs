// MP2 (MULTIPLAYER_MP2_PLAYER_SYNCHRONIZATION.md): N players in real browsers
// (WebGL 2, one browser each, as N people on N computers), one room on a room
// server, all moving at once. Player 1 makes the room; the others join with its
// code, one after another (joining an empty room, then an occupied one). Then
// everyone runs forward, turns, and stops; player 2 sprints. The game's
// NET_SYNC lines (?nettest=1, every 2 s: where you are, who you see, where and
// with which clip) are compared across players: each must see the other N-1,
// moving, near where they say they are, then idle where they stopped. Then
// player 2 refreshes (must come back once, no duplicates) and the last player
// leaves (removed for the others). Screenshots of player 1's view.
// usage: node run_mp_sync_test.cjs <game url> <api url> <out prefix> <players> [--panel] [--dev]
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [game, api, out, nArg] = process.argv.slice(2);
  const N = Number(nArg || 2);
  const panel = process.argv.includes('--panel');
  const dev = process.argv.includes('--dev');
  const spreadArg = process.argv.find((a) => a.startsWith('--spread='));
  const spreadMs = spreadArg ? Number(spreadArg.split('=')[1]) : 0;   // screenshots: a short walk apart first
  const browsers = [];
  const pages = [];
  const logs = [];
  const errors = [];
  const t0 = Date.now();
  const q = `perf=1&mp=1&nettest=1&api=${encodeURIComponent(api)}${dev ? '&mpdev=1' : ''}${panel ? '&netdebug=1' : ''}`;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const syncs = (i) => logs[i].filter((l) => l.text.startsWith('NET_SYNC '));
  const lastSync = (i) => { const s = syncs(i); return s.length ? parse(s[s.length - 1]) : null; };
  function parse(l) {
    const o = { at: l.at, remotes: [] };
    for (const part of l.text.split(' ')) {
      const [k, v] = part.split('=');
      if (k === 'self' && v !== '-') { const [x, z] = v.split(',').map(Number); o.self = { x, z }; }
      else if (k === 'remotes') o.count = Number(v);
      else if (['me', 'sent', 'recv', 'snaps', 'late'].includes(k)) o[k] = Number(v);
      else if (['delay', 'lag', 'send_hz', 'recv_hz', 'buf'].includes(k)) o[k] = Number(v);
    }
    const at = l.text.split(' at=')[1] || '';
    for (const r of at.trim().split(' ').filter(Boolean)) {
      const [n, xz, anim] = r.split(':');
      const [x, z] = xz.split(',').map(Number);
      o.remotes.push({ n: Number(n), x, z, anim });
    }
    return o;
  }
  const waitFor = async (pred, secs) => { for (let i = 0; i < secs * 4; i++) { if (pred()) return true; await sleep(250); } return pred(); };
  async function open(i, url) {
    const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    browsers[i] = browser;
    const big = i === 0;
    const ctx = await browser.newContext({ viewport: big ? { width: 1280, height: 720 } : { width: 480, height: 270 }, deviceScaleFactor: 1 });
    const page = await ctx.newPage();
    logs[i] = logs[i] || [];
    page.on('console', (m) => { const text = m.text(); if (m.type() === 'error') errors.push(`P${i + 1}: ${text}`); logs[i].push({ at: Date.now() - t0, text }); });
    page.on('pageerror', (e) => errors.push(`P${i + 1}: ${e}`));
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await page.mouse.click(big ? 640 : 240, big ? 360 : 135);
    await page.keyboard.press('Enter');
    pages[i] = { page, ctx };
    return page;
  }
  const result = { players: N, steps: {}, timeline: [] };
  const step = (k, v, detail) => { result.steps[k] = v; result.timeline.push(`${((Date.now() - t0) / 1000).toFixed(0)}s ${k} ${v ? 'PASS' : 'FAIL'} ${detail ?? ''}`); console.log(result.timeline[result.timeline.length - 1]); };
  // Player 1 makes the room (an empty room).
  await open(0, `${game}?${q}&room=new`);
  await waitFor(() => logs[0].some((l) => l.text.startsWith('NET_JOINED ')), 90);
  const code = (logs[0].find((l) => l.text.startsWith('NET_JOINED ')) || { text: '' }).text.split(' ')[1];
  result.room = code;
  step('p1_made_room', !!code, code);
  // The others join, one by one (an occupied room).
  for (let i = 1; i < N; i++) {
    const s = Date.now();
    // (MP3: rooms are private: join with the invitation player 1's address now carries.)
    const inv = new URL(pages[0].page.url()).searchParams.get('invite');
    await open(i, `${game}?${q}&${inv ? `invite=${inv}` : `room=${code}`}`);
    const ok = await waitFor(() => logs[i].some((l) => l.text.startsWith('NET_JOINED ')), 90);
    result[`join_ms_p${i + 1}`] = Date.now() - s;
    if (!ok) step(`p${i + 1}_joined`, false);
  }
  const everyoneSeesAll = () => pages.every((_, i) => (lastSync(i)?.remotes.length ?? -1) === N - 1);
  step('everyone_sees_everyone', await waitFor(everyoneSeesAll, 120), pages.map((_, i) => lastSync(i)?.remotes.length).join(','));
  await pages[0].page.screenshot({ path: `${out}-together.png`, timeout: 120000 });
  const keys = async (fn) => Promise.all(pages.map(({ page }, i) => fn(page, i)));
  const DIRS = [['w'], ['s'], ['a'], ['d'], ['w', 'a'], ['w', 'd'], ['s', 'a'], ['s', 'd']];
  if (spreadMs > 0) {
    // For the screenshots: everyone but player 1 takes a few steps their own way, so
    // the group stands around player 1 rather than on one spot; the help hidden.
    await pages[0].page.keyboard.press('h');
    await keys(async (p, i) => { if (i > 0) for (const k of DIRS[i % 8]) await p.keyboard.down(k); });
    await sleep(spreadMs);
    await keys(async (p, i) => { if (i > 0) for (const k of ['w', 'a', 's', 'd']) await p.keyboard.up(k); });
    await sleep(6000 + 1500 * N);
    await pages[0].page.screenshot({ path: `${out}-spread.png`, timeout: 120000 });
    await pages[0].page.keyboard.press('h');
  }
  // Everyone runs forward (player 2 sprints), then turns, then stops.
  const moveStart = Date.now() - t0;
  const beforeMove = lastSync(0);
  // Each heads a different way (so they spread out), then all turn to the right.
  const TURN = { w: 'd', s: 'a', a: 'w', d: 's' };
  await keys(async (p, i) => { if (i === 1) await p.keyboard.down('Shift'); for (const k of DIRS[i % 8]) await p.keyboard.down(k); });
  await sleep(8000);
  await pages[0].page.screenshot({ path: `${out}-moving.png`, timeout: 120000 });
  await keys(async (p, i) => { const k = TURN[DIRS[i % 8][0]]; if (!DIRS[i % 8].includes(k)) await p.keyboard.down(k); });
  await sleep(5000);
  await keys(async (p, i) => { for (const k of ['w', 'a', 's', 'd']) await p.keyboard.up(k); if (i === 1) await p.keyboard.up('Shift'); });
  const moveEnd = Date.now() - t0;
  // (Each page reports every 2 s of its own game time; with many software-rendered
  // pages at once that's far longer in real time: wait long enough for fresh lines.)
  await sleep(6000 + 2500 * N);
  await pages[0].page.screenshot({ path: `${out}-stopped.png`, timeout: 120000 });
  // During the move: what player 1 saw of each other player (moving? running clip?).
  const during = syncs(0).map(parse).filter((o) => o.at > moveStart && o.at < moveEnd + 4000);
  const seen = {};
  for (const o of during) for (const r of o.remotes) { (seen[r.n] = seen[r.n] || []).push(r); }
  const ran = Object.values(seen).filter((rs) => rs.some((r) => r.anim === 'run')).length;
  // How far player 1 saw each of the others go, from before the move to after it.
  const after = lastSync(0);
  const dists = (beforeMove?.remotes ?? []).map((r0) => { const r1 = after?.remotes.find((r) => r.n === r0.n); return r1 ? Math.hypot(r1.x - r0.x, r1.z - r0.z) : 0; });
  const moved = dists.filter((d) => d > 1).length;
  result.seen_moved_m = dists.map((d) => +d.toFixed(1));
  step('p1_sees_others_moving_running', moved === N - 1 && ran === N - 1, `moved ${moved}/${N - 1} (${result.seen_moved_m.join(', ')} m), run clip during the move ${ran}/${N - 1}`);
  // After stopping: idle, where each player says they are (their own self= line).
  const endP1 = lastSync(0);
  let worst = 0;
  let idle = 0;
  const seatOf = (i) => lastSync(i)?.me;
  for (const r of endP1?.remotes ?? []) {
    const i = pages.findIndex((_, k) => seatOf(k) === r.n);
    const self = i >= 0 ? lastSync(i)?.self : null;
    if (self) worst = Math.max(worst, Math.hypot(self.x - r.x, self.z - r.z));
    if (r.anim === 'idle') idle++;
  }
  result.stop_error_m = +worst.toFixed(3);
  step('stopped_idle_where_they_are', idle === N - 1 && worst < 0.5, `idle ${idle}/${N - 1}, worst ${worst.toFixed(2)} m from their own position`);
  // And every player sees the others where they are (not just player 1).
  let pairs = 0;
  let good = 0;
  for (let i = 0; i < N; i++) {
    for (const r of lastSync(i)?.remotes ?? []) {
      const j = pages.findIndex((_, k) => seatOf(k) === r.n);
      const self = j >= 0 ? lastSync(j)?.self : null;
      pairs++;
      if (self && Math.hypot(self.x - r.x, self.z - r.z) < 0.5) good++;
    }
  }
  step('all_pairs_agree', pairs === N * (N - 1) && good === pairs, `${good}/${pairs} views within 0.5 m`);
  // Player 2 refreshes: back once, no duplicates.
  if (N >= 2) {
    const before = logs[1].length;
    let maxSeen = 0;
    const watch = setInterval(() => { maxSeen = Math.max(maxSeen, lastSync(0)?.remotes.length ?? 0); }, 250);
    await pages[1].page.reload({ waitUntil: 'load' });
    await pages[1].page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await pages[1].page.mouse.click(240, 135);
    await pages[1].page.keyboard.press('Enter');
    await waitFor(() => logs[1].slice(before).some((l) => l.text.startsWith('NET_JOINED ')), 90);
    const back = await waitFor(() => (lastSync(0)?.remotes.length ?? 0) === N - 1 && logs[0].slice(-3).some((l) => l.text.startsWith('NET_SYNC')), 60);
    await sleep(4000);
    clearInterval(watch);
    step('refresh_back_no_duplicates', back && maxSeen <= N - 1 && lastSync(0).remotes.length === N - 1, `max seen ${maxSeen}, now ${lastSync(0)?.remotes.length}`);
  }
  // The last player closes their browser: removed for the others.
  if (N >= 3) {
    await browsers[N - 1].close();
    const gone = await waitFor(() => (lastSync(0)?.remotes.length ?? 0) === N - 2, 60);
    step('closed_player_removed', gone, `p1 sees ${lastSync(0)?.remotes.length}`);
  }
  await pages[0].page.screenshot({ path: `${out}-end.png`, timeout: 120000 });
  result.p1_sync_last = lastSync(0);
  // Player 1's log lines (when each came, how many it saw, the first one's place), and the move's window.
  result.p1_syncs = syncs(0).map((l) => { const o = parse(l); return [+(o.at / 1000).toFixed(1), o.count, o.remotes[0] ? `${o.remotes[0].x},${o.remotes[0].z},${o.remotes[0].anim}` : '-', o.lag]; });
  result.move_window_s = [+(moveStart / 1000).toFixed(1), +(moveEnd / 1000).toFixed(1)];
  result.rates = pages.map((_, i) => { const s = lastSync(i); return s ? { send_hz: s.send_hz, recv_hz: s.recv_hz, delay: s.delay, lag: s.lag } : null; });
  result.net_lines = logs.map((l) => l.filter((x) => /^NET_(JOINED|PRESENCE|CLOSED|PANEL)/.test(x.text)).map((x) => `${(x.at / 1000).toFixed(0)}s ${x.text}`));
  result.errors = [...new Set(errors.map((e) => e.replace(/^P\d+: /, '')))].slice(0, 20);
  result.error_count = errors.length;
  result.ok = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps }));
  for (const b of browsers) { try { await b.close(); } catch {} }
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
