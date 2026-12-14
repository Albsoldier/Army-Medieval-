// MP8 (MULTIPLAYER_MP8_PERSISTENT_WORLDS.md): a persistent world in real
// browsers. Player 1 makes a world and opens it (?world=new: it's the owner and
// host); the others join with its invitation. Through the ?nettest=1 hook
// window.llTest (materials, a spot, the game's own build):
//   1. everyone's game loads the world and the room confirms it (wk/wko);
//   2. everyone builds a wall, each on their own ground; the room saves the world (wsv);
//   3. everyone closes the game (the tab); the room saves and lets the world go;
//   4. later, player 1 opens a new tab (same browser profile: same account) with
//      ?world=<id>; the others come back by the room's code (members now: no
//      invitation): every game shows all the walls, and confirms the load.
// Needs a local server whose Turso is server/scripts/dev-db.mjs (short timings).
// usage: node run_mp_world_test.cjs <game url> <api url> <out prefix> <players> [--dev]
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [game, api, out, nArg] = process.argv.slice(2);
  const N = Number(nArg || 2);
  const dev = process.argv.includes('--dev');
  const browsers = [];
  const pages = [];
  const logs = [];
  const errors = [];
  const t0 = Date.now();
  const q = `perf=1&mp=1&nettest=1&api=${encodeURIComponent(api)}${dev ? '&mpdev=1' : ''}`;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const waitFor = async (pred, secs) => { for (let i = 0; i < secs * 4; i++) { if (pred()) return true; await sleep(250); } return pred(); };
  const lines = (i, re, from = 0) => logs[i].slice(from).filter((l) => re.test(l.text));
  async function open(i, url) {
    if (!browsers[i]) {
      browsers[i] = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    }
    const big = i === 0;
    const ctx = pages[i]?.ctx ?? await browsers[i].newContext({ viewport: big ? { width: 1280, height: 720 } : { width: 480, height: 270 }, deviceScaleFactor: 1 });
    const page = await ctx.newPage();
    logs[i] = logs[i] || [];
    page.on('console', (m) => { const text = m.text(); if (m.type() === 'error') errors.push(`P${i + 1}: ${text}`); logs[i].push({ at: Date.now() - t0, text }); });
    page.on('pageerror', (e) => errors.push(`P${i + 1}: ${e}`));
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await page.mouse.click(big ? 640 : 240, big ? 360 : 135);
    await page.keyboard.press('Enter');
    pages[i] = { page, ctx, big };
    return page;
  }
  const test = (i, cmd) => pages[i].page.evaluate((c) => window.llTest && window.llTest(c), cmd);
  const result = { players: N, steps: {}, timeline: [] };
  const step = (k, v, detail) => { result.steps[k] = v; result.timeline.push(`${((Date.now() - t0) / 1000).toFixed(0)}s ${k} ${v ? 'PASS' : 'FAIL'} ${detail ?? ''}`); console.log(result.timeline[result.timeline.length - 1]); };
  const loaded = (i, from = 0) => lines(i, /^NET_WORLDS wko v\d+ ok/, from).length > 0;

  // 1. The world: made and opened by player 1; the others join with the invitation.
  await open(0, `${game}?${q}&world=new&worldname=Browser%20world`);
  await waitFor(() => lines(0, /^NET_JOINED /).length > 0, 120);
  const code = (lines(0, /^NET_JOINED /)[0] || { text: '' }).text.split(' ')[1];
  const wid = ((lines(0, /^NET_WORLDS open /)[0] || { text: '' }).text.split(' ')[2]) || '';
  result.room = code;
  result.world = wid;
  for (let i = 1; i < N; i++) {
    const inv = new URL(pages[0].page.url()).searchParams.get('invite');
    await open(i, `${game}?${q}&${inv ? `invite=${inv}` : `room=${code}`}`);
    await waitFor(() => lines(i, /^NET_JOINED /).length > 0, 120);
  }
  step('everyone_loads_the_world', await waitFor(() => pages.every((_, i) => loaded(i)), 240),
    `world ${wid}; loads confirmed by the room: ${pages.map((_, i) => loaded(i)).join(',')}`);
  fs.writeFileSync(`${out}-load.log`, logs.map((l, i) => l.filter((x) => /^NET_|SCRIPT|ERROR/.test(x.text)).slice(0, 120).map((x) => `P${i + 1} ${(x.at / 1000).toFixed(0)}s ${x.text}`).join('\n')).join('\n'));
  if (!result.steps.everyone_loads_the_world) throw new Error('not loaded: see -load.log');
  // 2. Everyone builds a wall; the room saves.
  for (let i = 0; i < N; i++) await test(i, 'pack');
  for (let i = 0; i < N; i++) await test(i, `spot ${i}`);
  await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_TEST spot ${i} at `)).length > 0), 60);
  const spots = pages.map((_, i) => lines(i, new RegExp(`^NET_TEST spot ${i} at `))[0].text.split(' at ')[1]);
  await sleep(N >= 4 ? 10000 : 5000);
  const mark = pages.map((_, i) => logs[i].length);
  await Promise.all(pages.map((_, i) => test(i, `build wood_wall ${spots[i].replace(',', ' ')}`)));
  const seen = () => pages.map((_, i) => spots.filter((c) => lines(i, new RegExp(`^NET_BUILD delta a id \\d+ at ${c} `), mark[i]).length > 0).length);
  const built = await waitFor(() => seen().every((s) => s === N), 240);
  const saved = await waitFor(() => lines(0, /^NET_WORLDS wsv v\d+ saved/, mark[0]).length > 0, 60);
  step('everyone_builds_world_saved', built && saved, `walls seen by each ${seen().join(',')} of ${N}; the room saved the world after: ${saved}`);
  fs.writeFileSync(`${out}-build.log`, logs.map((l, i) => l.filter((x) => /^NET_(BUILD|WORLDS|TEST)/.test(x.text)).map((x) => `P${i + 1} ${(x.at / 1000).toFixed(0)}s ${x.text}`).join('\n')).join('\n'));
  try { await pages[0].page.screenshot({ path: `${out}-built.png`, timeout: 60000 }); } catch (e) { result.screenshot = String(e).slice(0, 80); }
  // 3. Everyone closes the game. (Same browser profiles kept: same accounts.)
  for (const p of pages) { try { await p.page.close(); } catch {} }
  await sleep(Number(process.env.GONE_WAIT_MS || 45000));   // (the room's grace and its empty wait, then its last save)
  // 4. Back later: player 1 opens the world again; the others come back by its code.
  const before = pages.map((_, i) => logs[i].length);
  await open(0, `${game}?${q}&world=${wid}`);
  await waitFor(() => lines(0, /^NET_JOINED /, before[0]).length > 0, 120);
  const code2 = (lines(0, /^NET_JOINED /, before[0])[0] || { text: '' }).text.split(' ')[1];
  for (let i = 1; i < N; i++) {
    await open(i, `${game}?${q}&room=${code2}`);
    await waitFor(() => lines(i, /^NET_JOINED /, before[i]).length > 0, 120);
  }
  const back = await waitFor(() => pages.every((_, i) => loaded(i, before[i])), 240);
  await sleep(1500);
  for (let i = 0; i < N; i++) await test(i, 'builds');
  await waitFor(() => pages.every((_, i) => lines(i, /^NET_TEST builds /, before[i]).length > 0), 30);
  const walls = pages.map((_, i) => { const l = (lines(i, /^NET_TEST builds /, before[i])[0] || { text: '' }).text; return spots.filter((c) => l.includes(`${c}:wood_wall:`)).length; });
  step('world_as_left_for_everyone', code2 && code2 !== code && back && walls.every((w) => w === N),
    `a new room ${code2} (was ${code}); loads confirmed ${pages.map((_, i) => loaded(i, before[i])).join(',')}; walls each game shows: ${walls.join(',')} of ${N}`);
  try { await pages[0].page.screenshot({ path: `${out}-back.png`, timeout: 60000 }); } catch (e) { result.screenshot2 = String(e).slice(0, 80); }
  fs.writeFileSync(`${out}-all.log`, logs.map((l, i) => l.filter((x) => /^NET_(BUILD|WORLDS|JOINED|TEST|CLOSED|PROPS strike)|SCRIPT/.test(x.text)).map((x) => `P${i + 1} ${(x.at / 1000).toFixed(0)}s ${x.text}`).join('\n')).join('\n'));
  result.errors = [...new Set(errors.map((e) => e.replace(/^P\d+: /, '')))].slice(0, 20);
  result.error_count = errors.length;
  result.world_lines = logs.map((l) => l.filter((x) => /^NET_(WORLDS|JOINED|TEST)/.test(x.text)).slice(0, 60).map((x) => `${(x.at / 1000).toFixed(0)}s ${x.text}`));
  result.ok = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps }));
  for (const b of browsers) { try { await b.close(); } catch {} }
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
