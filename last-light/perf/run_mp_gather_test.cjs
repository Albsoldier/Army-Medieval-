// MP4 (MULTIPLAYER_MP4_SHARED_WORLD_INTERACTION.md): N players in real browsers
// gathering in one shared world. Player 1 makes the room (and is its host); the
// others join with its invitation. Then, with the game's own E (through the
// ?nettest=1 hook window.llTest, which only stands you by a tree and presses E):
//   1. everyone at the same tree (3 strikes in it), striking at once: exactly
//      three get wood, the rest are told it's gone; everyone sees each strike;
//   2. everyone at their own tree, three strikes each: all felled, and everyone
//      sees every tree fall;
//   3. player 2 refreshes: back with the room's world as it is (no strikes replayed).
// usage: node run_mp_gather_test.cjs <game url> <api url> <out prefix> <players> [--dev]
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
  const ready = (i) => lines(i, i === 0 ? /^NET_PROPS room has the host's world/ : /^NET_PROPS snapshot applied/).length > 0;
  step('everyone_has_shared_world', await waitFor(() => pages.every((_, i) => ready(i)), 180), pages.map((_, i) => ready(i)).join(','));
  // 1. The same tree, everyone at once.
  for (let i = 0; i < N; i++) await test(i, 'tree 0');
  await waitFor(() => pages.every((_, i) => lines(i, /^NET_TEST tree 0 at /).length > 0), 60);
  const at0 = lines(0, /^NET_TEST tree 0 at /)[0].text.split(' at ')[1];
  await sleep(N >= 8 ? 9000 : 4000);   // (the room hears each jump; one every 2 s, and slow pages here)
  const mark = pages.map((_, i) => logs[i].length);
  await Promise.all(pages.map((_, i) => test(i, 'e')));
  const answered = () => pages.every((_, i) => lines(i, new RegExp(`^NET_PROPS strike (ok|refused) ${at0} `), mark[i]).length > 0);
  await waitFor(answered, 90);
  const oks = pages.filter((_, i) => lines(i, new RegExp(`^NET_PROPS strike ok ${at0} wood 1`), mark[i]).length > 0).length;
  const gone = pages.filter((_, i) => lines(i, new RegExp(`^NET_PROPS strike refused ${at0} nothing_there`), mark[i]).length > 0).length;
  await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_PROPS change ${at0} `), mark[i]).length >= Math.min(N, 3)), 60);
  const seen = pages.map((_, i) => lines(i, new RegExp(`^NET_PROPS change ${at0} `), mark[i]).length);
  step('same_tree_at_once', oks === Math.min(N, 3) && gone === N - oks && seen.every((s) => s === oks), `tree ${at0}: ${oks} got wood, ${gone} told it was gone; strikes seen by each: ${seen.join(',')}`);
  const refused = pages.findIndex((_, i) => lines(i, /^NET_PROPS strike refused .* nothing_there/, mark[i]).length > 0);
  if (refused >= 0 && pages[refused].big) await pages[refused].page.screenshot({ path: `${out}-too-late.png`, timeout: 120000 });
  // 2. Each at their own tree: three strikes.
  const cells = [];
  for (let i = 0; i < N; i++) await test(i, `tree ${i + 1}`);
  await waitFor(() => pages.every((_, i) => lines(i, new RegExp(`^NET_TEST tree ${i + 1} at `)).length > 0), 60);
  for (let i = 0; i < N; i++) cells.push(lines(i, new RegExp(`^NET_TEST tree ${i + 1} at `))[0].text.split(' at ')[1]);
  await sleep(N >= 8 ? 9000 : 4000);
  const mark2 = pages.map((_, i) => logs[i].length);
  const answerMs = [];
  for (let k = 0; k < 3; k++) {
    const before = pages.map((_, i) => logs[i].length);
    await Promise.all(pages.map((_, i) => test(i, 'e')));
    await waitFor(() => pages.every((_, i) => lines(i, /^NET_PROPS strike (ok|refused) /, before[i]).length > 0), 90);
    for (let i = 0; i < N; i++) for (const l of lines(i, /^NET_PROPS strike ok .* \((\d+) ms\)/, before[i])) answerMs.push(Number(/\((\d+) ms\)/.exec(l.text)[1]));
    await sleep(800);
  }
  const mine = pages.map((_, i) => lines(i, new RegExp(`^NET_PROPS strike ok ${cells[i]} wood 1`), mark2[i]).length);
  const felled = () => pages.map((_, i) => cells.filter((c) => lines(i, new RegExp(`^NET_PROPS change ${c} 1 0`), mark2[i]).length > 0).length);
  await waitFor(() => felled().every((f) => f === N), 60);
  answerMs.sort((a, b) => a - b);
  result.answer_ms = { n: answerMs.length, p50: answerMs[Math.floor(answerMs.length / 2)], max: answerMs[answerMs.length - 1] };
  step('own_trees_felled_seen_by_all', mine.every((m) => m === 3) && felled().every((f) => f === N),
    `strikes each ${mine.join(',')}; trees seen felled by each ${felled().join(',')} of ${N}; answers p50 ${result.answer_ms.p50} ms, max ${result.answer_ms.max} ms (software-rendered pages)`);
  await test(0, 'inv');
  await sleep(500);
  await pages[0].page.screenshot({ path: `${out}-felled.png`, timeout: 120000 });
  // 3. Player 2 refreshes: the room's world as it is now.
  if (N >= 2) {
    const before = logs[1].length;
    const s = Date.now();
    await pages[1].page.reload({ waitUntil: 'load' });
    await pages[1].page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
    await pages[1].page.mouse.click(pages[1].big ? 640 : 240, pages[1].big ? 360 : 135);
    await pages[1].page.keyboard.press('Enter');
    const back = await waitFor(() => lines(1, /^NET_PROPS snapshot applied/, before).length > 0, 120);
    const l = back ? lines(1, /^NET_PROPS snapshot applied/, before)[0].text : '';
    const n = Number((/applied: (\d+) changes/.exec(l) || [0, 0])[1]);
    const replayed = lines(1, /^NET_PROPS strike ok/, before).length;
    result.refresh_ms = Date.now() - s;
    step('refresh_gets_world_as_it_is', back && n >= N + 1 && replayed === 0, `${l.replace('NET_PROPS ', '')}; strikes replayed ${replayed}; ${(result.refresh_ms / 1000).toFixed(1)} s from reload`);
  }
  result.errors = [...new Set(errors.map((e) => e.replace(/^P\d+: /, '')))].slice(0, 20);
  result.error_count = errors.length;
  result.props_lines = logs.map((l) => l.filter((x) => /^NET_(PROPS|TEST)/.test(x.text)).slice(0, 80).map((x) => `${(x.at / 1000).toFixed(0)}s ${x.text}`));
  result.ok = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps }));
  for (const b of browsers) { try { await b.close(); } catch {} }
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
