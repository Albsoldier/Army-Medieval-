// MP7 save reliability (MULTIPLAYER_MP8 report, "MP7 save reliability"): what
// happens to the game's local save around a page reload, in a real browser.
// The game keeps user:// in memory and copies it to the browser's IndexedDB
// (Emscripten IDBFS, database "/userfs"); this reads that database directly, so
// it can tell a save written in memory from one actually kept by the browser.
// Through the ?savetest=1 hook window.llSave ("set wood N", "save", "inv"):
//   A. save, then reload at once (before the browser has the copy);
//   B. save, wait until the browser has the copy, then reload;
//   C. change the pack without saving, then reload (only the page-close save
//      can keep it);
// and, with --throttle=N (Chrome's CPU throttling, N times slower: a page as slow
// as the 8-player test's), the same again.
// usage: node run_save_test.cjs <game url> <out prefix> [--throttle=N]
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [game, out] = process.argv.slice(2);
  const throttle = Number((process.argv.find((a) => a.startsWith('--throttle=')) || '=1').split('=')[1]);
  const t0 = Date.now();
  const logs = [];
  const errors = [];
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const browser = await chromium.launch({ headless: !process.env.HEADFUL, args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const page = await ctx.newPage();
  page.on('console', (m) => { logs.push({ at: Date.now() - t0, text: m.text() }); if (m.type() === 'error') errors.push(m.text()); });
  if (throttle > 1) {
    const cdp = await ctx.newCDPSession(page);
    await cdp.send('Emulation.setCPUThrottlingRate', { rate: throttle });
  }
  const result = { throttle, cases: {}, timeline: [] };
  const note = (s) => { result.timeline.push(`${((Date.now() - t0) / 1000).toFixed(1)}s ${s}`); console.log(result.timeline[result.timeline.length - 1]); };
  // The save as the browser keeps it (IndexedDB), or null.
  const idbSave = () => page.evaluate(() => new Promise((res) => {
    const r = indexedDB.open('/userfs');
    r.onerror = () => res('ERR');
    r.onsuccess = () => {
      try {
        const st = r.result.transaction('FILE_DATA', 'readonly').objectStore('FILE_DATA');
        const keys = st.getAllKeys();
        const vals = st.getAll();
        vals.onsuccess = () => {
          const i = keys.result.findIndex((k) => String(k).endsWith('/save.json'));
          if (i < 0) return res(null);
          const c = vals.result[i].contents;
          try { res(new TextDecoder().decode(c instanceof ArrayBuffer || ArrayBuffer.isView(c) ? c : new Uint8Array(Object.values(c)))); } catch (e) { res('DECODE ' + e + ' ' + Object.prototype.toString.call(c)); }
        };
      } catch (e) { res('ERR ' + e); }
    };
  }));
  const woodIn = (text) => { try { return JSON.parse(text).player.inventory.wood; } catch { return text === null ? 'none' : 'unreadable:' + String(text).slice(0, 60); } };
  const save = (cmd) => page.evaluate((c) => window.llSave && window.llSave(c), cmd);
  const lastInv = (from) => [...logs.slice(from)].reverse().find((l) => /^SAVE_TEST inv /.test(l.text))?.text ?? '';
  async function start() {
    await page.waitForFunction(() => window.llAmbience && window.llSave, null, { timeout: 300000 });
    await page.mouse.click(640, 360);
    await page.keyboard.press('Enter');
    for (let i = 0; i < 120; i++) {
      const from = logs.length;
      await save('inv');
      await sleep(500);
      if (/started true/.test(lastInv(from))) return true;
      await page.keyboard.press('Enter');
    }
    return false;
  }
  async function waitIdb(wood, ms) {
    const s = Date.now();
    while (Date.now() - s < ms) {
      if (woodIn(await idbSave()) === wood) return Date.now() - s;
      await sleep(100);
    }
    return -1;
  }
  async function reloadAndRead() {
    const before = logs.length;
    await page.reload({ waitUntil: 'load' });
    const ok = await start();
    const from = logs.length;
    await save('inv');
    await sleep(800);
    return { started: ok, inv: lastInv(from) || lastInv(before), idb: woodIn(await idbSave()) };
  }
  await page.goto(`${game}?perf=1&savetest=1${process.argv.includes('--mp') ? '&mp=1&nettest=1' : ''}`, { waitUntil: 'load' });
  note(`started ${await start()}`);
  if (process.argv.includes('--probe')) {
    await save('set wood 111');
    await save('save');
    const d0 = await waitIdb(111, 20000);
    const from = logs.length;
    await save('inv');
    await sleep(800);
    note(`probe: ${lastInv(from)}; the browser had the save after ${d0} ms`);
    note('reader: ' + woodIn(await idbSave()));
    const dbs = await page.evaluate(async () => {
      const out = [];
      for (const d of (await indexedDB.databases())) {
        const db = await new Promise((res) => { const r = indexedDB.open(d.name); r.onsuccess = () => res(r.result); r.onerror = () => res(null); });
        if (!db) { out.push(d.name + ' (could not open)'); continue; }
        for (const s of db.objectStoreNames) {
          const keys = await new Promise((res) => { const q = db.transaction(s, 'readonly').objectStore(s).getAllKeys(); q.onsuccess = () => res(q.result.map(String)); q.onerror = () => res(['ERR']); });
          out.push(`${d.name} / ${s}: ${keys.length} keys: ${keys.slice(0, 12).join(', ')}`);
        }
        db.close();
      }
      return out;
    });
    note('IndexedDB: ' + JSON.stringify(dbs));
    result.all_lines = logs.slice(0, 200).map((l) => `${(l.at / 1000).toFixed(1)}s ${l.text}`);
    fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
    await browser.close();
    return;
  }
  // A: save, reload at once.
  await save('set wood 111');
  await save('save');
  const idbBeforeA = woodIn(await idbSave());
  const a = await reloadAndRead();
  result.cases.A = { idb_right_after_save: idbBeforeA, after_reload: a };
  note(`A save then reload at once: the browser had ${idbBeforeA} just after the save; after reload ${a.inv} (browser copy ${a.idb})`);
  // B: save, wait for the browser's copy, reload.
  await save('set wood 222');
  await save('save');
  const delay = await waitIdb(222, 60000);
  const b = await reloadAndRead();
  result.cases.B = { idb_delay_ms: delay, after_reload: b };
  note(`B save, browser had it after ${delay} ms, reload: ${b.inv} (browser copy ${b.idb})`);
  // C: change without saving, reload (the page-close save).
  await save('set wood 333');
  const c = await reloadAndRead();
  result.cases.C = { after_reload: c };
  note(`C no save, reload: ${c.inv} (browser copy ${c.idb})`);
  // D: the game's own timed saves (every 6 s): how long until the browser has one.
  await save('set wood 444');
  const s = Date.now();
  const d = await waitIdb(444, 90000);
  result.cases.D = { timed_save_in_browser_ms: d };
  note(`D the timed save reached the browser after ${d} ms (from the change)`);
  result.errors = [...new Set(errors)].slice(0, 10);
  result.save_lines = logs.filter((l) => /^SAVE_TEST/.test(l.text)).map((l) => `${(l.at / 1000).toFixed(1)}s ${l.text}`);
  result.all_lines = logs.filter((l) => !/^SAVE_TEST inv/.test(l.text)).slice(0, 200).map((l) => `${(l.at / 1000).toFixed(1)}s ${l.text}`);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  void s;
  await browser.close();
})().catch((e) => { console.error(e); process.exit(1); });
