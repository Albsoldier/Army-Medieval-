// MP7 (MULTIPLAYER_MP7_SHARED_INVENTORY_AND_TRADING.md): N players in real
// browsers trading. Player 1 makes the room; the others join with its
// invitation. Through the ?nettest=1 hook window.llTest (which only gives
// materials and calls the game's own trade functions: ask, accept, offer,
// confirm, give):
//   1. players pair up (1-2, 3-4, ...) and trade at once, 5 wood for 2 iron:
//      every pair's packs change by exactly that, once;
//   2. player 2 gives player 1 one iron;
//   3. player 2 refreshes: its pack holds what it traded for and was given
//      (from its save, plus any exchange the room sends again because that save
//      doesn't list it: each applied once).
// usage: node run_mp_trade_test.cjs <game url> <api url> <out prefix> <players> [--dev]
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
  const q = `perf=1&mp=1&nettest=1&savetest=1&api=${encodeURIComponent(api)}${dev ? '&mpdev=1' : ''}`;
  // The save as the browser keeps it (IndexedDB "/userfs": the game's user:// copy): {wood, iron, trades, at} or a note.
  const idbSave = (i) => pages[i].page.evaluate(() => new Promise((res) => {
    const r = indexedDB.open('/userfs');
    r.onerror = () => res({ note: 'no database' });
    r.onsuccess = () => {
      try {
        const st = r.result.transaction('FILE_DATA', 'readonly').objectStore('FILE_DATA');
        const keys = st.getAllKeys();
        const vals = st.getAll();
        vals.onsuccess = () => {
          const k = keys.result.findIndex((x) => String(x).endsWith('/save.json'));
          if (k < 0) return res({ note: 'no save.json' });
          const c = vals.result[k].contents;
          try {
            const s = JSON.parse(new TextDecoder().decode(c instanceof ArrayBuffer || ArrayBuffer.isView(c) ? c : new Uint8Array(Object.values(c))));
            res({ wood: s.player?.inventory?.wood, iron: s.player?.inventory?.iron, trades: s.mp_trades ?? null, at: s.saved_at, ts: vals.result[k].timestamp });
          } catch (e) { res({ note: 'unreadable ' + e }); }
        };
      } catch (e) { res({ note: 'error ' + e }); }
    };
  }));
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
  const ready = (i) => logs[i].some((l) => /^NET_JOINED /.test(l.text));
  step('everyone_joined', await waitFor(() => pages.every((_, i) => ready(i)), 180), pages.map((_, i) => ready(i)).join(','));
  for (let i = 0; i < N; i++) await test(i, 'pack');
  await sleep(N >= 8 ? 15000 : 5000);   // (the room reads each fresh pack; slow pages here)
  const seat = (i) => i + 1;   // (seats go 1, 2, 3, ... in the order players join)
  const pairs = [];
  for (let i = 0; i + 1 < N; i += 2) pairs.push([i, i + 1]);
  const mark = pages.map((_, i) => logs[i].length);
  const s1 = Date.now();
  for (const [a, b] of pairs) await test(a, `trade ${seat(b)}`);
  await sleep(N >= 8 ? 12000 : 3000);
  for (const [, b] of pairs) await test(b, 'accept');
  await sleep(N >= 8 ? 12000 : 3000);
  for (const [a, b] of pairs) { await test(a, 'offer wood 5'); await test(b, 'offer iron 2'); }
  await sleep(N >= 8 ? 15000 : 4000);
  for (const [a, b] of pairs) { await test(a, 'confirm'); await test(b, 'confirm'); }
  const applied = (i) => lines(i, /^NET_TRADE applied /, mark[i]).length;
  await waitFor(() => pairs.every(([a, b]) => applied(a) >= 1 && applied(b) >= 1), N >= 8 ? 400 : 120);
  result.trade_done_s = (Date.now() - s1) / 1000;
  for (let i = 0; i < N; i++) await test(i, 'inv7');
  await waitFor(() => pages.every((_, i) => lines(i, /^NET_TEST inv7 /, mark[i]).length > 0), 60);
  const inv = (i) => JSON.parse((lines(i, /^NET_TEST inv7 /, mark[i]).pop() || { text: 'NET_TEST inv7 {} ' }).text.split(' ')[2] || '{}');
  const good = pairs.map(([a, b]) => inv(a).wood === 75 && inv(a).iron === 8 && inv(b).wood === 85 && inv(b).iron === 4);
  step('pairs_trade_at_once', good.every(Boolean) && pairs.every(([a, b]) => applied(a) === 1 && applied(b) === 1),
    `${pairs.length} trades: packs right ${good.join(',')}; applied once each ${pairs.map(([a, b]) => `${applied(a)}/${applied(b)}`).join(',')}; all done in ${result.trade_done_s.toFixed(1)} s (software-rendered pages)`);
  try { await pages[0].page.screenshot({ path: `${out}-after.png`, timeout: 120000 }); } catch (e) { result.screenshot = String(e).slice(0, 80); }
  // 2. A gift.
  const mark2 = pages.map((_, i) => logs[i].length);
  await test(1, `give ${seat(0)} iron 1`);
  const got = await waitFor(() => lines(0, /^NET_TRADE applied .*"iron":1/, mark2[0]).length > 0 && lines(1, /^NET_TRADE applied .*"iron":-1/, mark2[1]).length > 0, N >= 8 ? 300 : 90);
  step('gift', got, `received ${got}`);
  // 3. Player 2 refreshes: the pack as traded. (After a few seconds: a browser keeps
  // a save it has just written a moment later; the room sends again any exchange
  // the save it joins with doesn't list.)
  await sleep(10000);
  // What the browser holds for player 2 just before the reload, and what the game holds in memory.
  result.before_reload = { browser: await idbSave(1) };
  await pages[1].page.evaluate(() => window.llSave && window.llSave('inv'));
  await sleep(500);
  result.before_reload.game = (lines(1, /^SAVE_TEST inv /).pop() || { text: '' }).text;
  const before = logs[1].length;
  const s = Date.now();
  await pages[1].page.reload({ waitUntil: 'load' });
  await pages[1].page.waitForFunction(() => window.llAmbience, null, { timeout: 300000 });
  // Straight after it loads, before the title screen is passed: what the game read, and what the browser holds.
  await pages[1].page.waitForFunction(() => window.llSave, null, { timeout: 60000 });
  await pages[1].page.evaluate(() => window.llSave('inv'));
  await sleep(500);
  result.after_load = { game: (lines(1, /^SAVE_TEST inv /, before).pop() || { text: '' }).text, browser: await idbSave(1) };
  await pages[1].page.mouse.click(pages[1].big ? 640 : 240, pages[1].big ? 360 : 135);
  await pages[1].page.keyboard.press('Enter');
  await waitFor(() => lines(1, /^NET_JOINED /, before).length > 0, 150);
  await sleep(4000);
  await test(1, 'inv7');
  await waitFor(() => lines(1, /^NET_TEST inv7 /, before).length > 0, 30);
  const after = JSON.parse((lines(1, /^NET_TEST inv7 /, before).pop() || { text: 'x x {}' }).text.split(' ')[2] || '{}');
  const again = lines(1, /^NET_TRADE applied /, before).length;
  result.refresh_ms = Date.now() - s;
  result.after_rejoin = { browser: await idbSave(1) };
  console.log('SAVE_PROBE ' + JSON.stringify({ before: result.before_reload, after_load: result.after_load, after_rejoin: result.after_rejoin }));
  step('refresh_keeps_trade', after.iron === 3 && after.wood === 85, `after reload: wood ${after.wood}, iron ${after.iron}; exchanges the room sent again and the game applied (its save didn't list them) ${again}; ${(result.refresh_ms / 1000).toFixed(1)} s`);
  result.errors = [...new Set(errors.map((e) => e.replace(/^P\d+: /, '')))].slice(0, 20);
  result.error_count = errors.length;
  result.trade_lines = logs.map((l) => l.filter((x) => /^NET_(TRADE|TEST)/.test(x.text)).slice(0, 60).map((x) => `${(x.at / 1000).toFixed(0)}s ${x.text}`));
  result.ok = Object.values(result.steps).every(Boolean);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps }));
  for (const b of browsers) { try { await b.close(); } catch {} }
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
