// MP6 (MULTIPLAYER_MP6_SHARED_BUILDING_AND_SETTLEMENTS.md): N players in real
// browsers building one settlement together. Player 1 makes the room (and is its
// host); the others join with its invitation. Through the ?nettest=1 hook
// window.llTest (which only gives materials, stands you on open ground and calls
// the game's own build, upgrade and help):
//   1. everyone builds a wall at once, each on their own ground: every game shows
//      all N walls (the room's decisions, the same ids everywhere);
//   2. player 2 improves its wall and helps the work along: every game shows the
//      work, then level 2;
//   3. player 2 refreshes: back with the room's settlement as it is (nothing doubled).
// usage: node run_mp_build_test.cjs <game url> <api url> <out prefix> <players> [--dev]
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
    const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    browsers[i] = browser;
    const big = i < 2 && N <= 4 || i === 0;
    const ctx = await browser.newContext({ viewport: big ? { width: 1280, height: 720 } : { width: 480, height: 270 }, deviceScaleFactor: 1 });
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
  await open(0, `${game}?${q}&room=new`);
  await waitFor(() => lines(0, /^NET_JOINED /).length > 0, 90);
  const code = (lines(0, /^NET_JOINED /)[0] || { text: '' }).text.split(' ')[1];
  result.room = code;
  for (let i = 1; i < N; i++) {
    const inv = new URL(pages[0].page.url()).searchParams.get('invite');
    await open(i, `${game}?${q}&${inv ? `invite=${inv}` : `room=${code}`}`);
    await waitFor(() => lines(i, /^NET_JOINED /).length > 0, 90);
  }
  const has = (i) => lines(i, /^NET_BUILD snapshot /).length > 0;
  step('everyone_has_room_settlement', await waitFor(() => pages.every((_, i) => has(i)), 180), pages.map((_, i) => has(i)).join(','));
  // 1. Everyone builds a wall at once, each on their own ground.
  for (let i = 0; i < N; i++) await test(i, 'pack');
  const spots = [];
  for (let i = 0; i < N; i++) await test(i, `spot ${i}`);
  await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_TEST spot ${i} at `)).length > 0), 60);
  for (let i = 0; i < N; i++) spots.push(lines(i, new RegExp(`^NET_TEST spot ${i} at `))[0].text.split(' at ')[1]);
  await sleep(N >= 8 ? 12000 : 5000);   // (the room hears each jump, and the fresh pack, before building; slow pages here)
  const mark = pages.map((_, i) => logs[i].length);
  const s1 = Date.now();
  await Promise.all(pages.map((_, i) => test(i, `build wood_wall ${spots[i].replace(',', ' ')}`)));
  const seen = () => pages.map((_, i) => spots.filter((c) => lines(i, new RegExp(`^NET_BUILD delta a id \\d+ at ${c} `), mark[i]).length > 0).length);
  await waitFor(() => seen().every((s) => s === N), N >= 8 ? 400 : 120);
  result.build_seen_by_all_s = (Date.now() - s1) / 1000;
  const oks = pages.map((_, i) => lines(i, /^NET_BUILD b wood_wall ok/, mark[i]).length);
  const ms = [];
  for (let i = 0; i < N; i++) for (const l of lines(i, /^NET_BUILD b wood_wall ok \((\d+) ms\)/, mark[i])) ms.push(Number(/\((\d+) ms\)/.exec(l.text)[1]));
  ms.sort((a, b) => a - b);
  result.answer_ms = { n: ms.length, p50: ms[Math.floor(ms.length / 2)], max: ms[ms.length - 1] };
  const idsOf = (i) => spots.map((c) => (lines(i, new RegExp(`^NET_BUILD delta a id (\\d+) at ${c} `), mark[i])[0] || { text: 'id -1' }).text.match(/id (\d+)/)?.[1]).join(',');
  const same = pages.every((_, i) => idsOf(i) === idsOf(0));
  step('everyone_builds_seen_by_all', oks.every((o) => o === 1) && seen().every((s) => s === N) && same,
    `answers ${oks.join(',')}; walls seen by each ${seen().join(',')} of ${N}; same ids everywhere ${same} (${idsOf(0)}); answers p50 ${result.answer_ms.p50} ms, max ${result.answer_ms.max} ms; all seen in ${result.build_seen_by_all_s.toFixed(1)} s (software-rendered pages)`);
  await sleep(500);
  try { await pages[0].page.screenshot({ path: `${out}-walls.png`, timeout: 120000 }); } catch (e) { result.screenshot = String(e).slice(0, 80); }
  // 2. Player 2 improves its wall and helps the work along.
  if (N >= 2) {
    const mark2 = pages.map((_, i) => logs[i].length);
    const wall = spots[1];
    await test(1, `up ${wall.replace(',', ' ')}`);
    const work = await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_BUILD delta w id \\d+ at ${wall} `), mark2[i]).length > 0), 60);
    for (let k = 0; k < 14; k++) {
      if (pages.every((_, i) => lines(i, new RegExp(`^NET_BUILD delta l id \\d+ at ${wall} lv 2`), mark2[i]).length > 0)) break;
      await test(1, `help ${wall.replace(',', ' ')}`);
      await sleep(500);
    }
    const done = await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_BUILD delta l id \\d+ at ${wall} lv 2`), mark2[i]).length > 0), 90);
    step('upgrade_and_help_seen_by_all', work && done, `work seen by all ${work}; level 2 seen by all ${done}`);
  }
  // 3. Player 2 refreshes: the room's settlement as it is now.
  if (N >= 2) {
    await test(0, 'builds');
    await sleep(500);
    const hostLine = (lines(0, /^NET_TEST builds /).pop() || { text: '' }).text;
    const before = logs[1].length;
    const s = Date.now();
    await pages[1].page.reload({ waitUntil: 'load' });
    await pages[1].page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await pages[1].page.mouse.click(pages[1].big ? 640 : 240, pages[1].big ? 360 : 135);
    await pages[1].page.keyboard.press('Enter');
    const back = await waitFor(() => lines(1, /^NET_BUILD snapshot /, before).length > 0, 150);
    await sleep(1500);
    await test(1, 'builds');
    await waitFor(() => lines(1, /^NET_TEST builds /, before).length > 0, 20);
    const l = (lines(1, /^NET_TEST builds /, before)[0] || { text: '' }).text;
    const hn = Number((/builds (\d+) ids (\d+)/.exec(hostLine) || [0, -1, -2])[2]);
    const [, nb, ni] = /builds (\d+) ids (\d+)/.exec(l) || [0, -1, -2];
    const lv2 = l.includes(`${spots[1]}:wood_wall:2`);
    result.refresh_ms = Date.now() - s;
    step('refresh_same_settlement', back && Number(ni) === hn && Number(nb) >= N && lv2,
      `back ${back}; ids ${ni} (host's ${hn}); buildings shown ${nb}; the improved wall at level 2 ${lv2}; ${(result.refresh_ms / 1000).toFixed(1)} s from reload`);
  }
  result.errors = [...new Set(errors.map((e) => e.replace(/^P\d+: /, '')))].slice(0, 20);
  result.error_count = errors.length;
  result.build_lines = logs.map((l) => l.filter((x) => /^NET_(BUILD|TEST)/.test(x.text)).slice(0, 80).map((x) => `${(x.at / 1000).toFixed(0)}s ${x.text}`));
  result.ok = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps }));
  for (const b of browsers) { try { await b.close(); } catch {} }
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
