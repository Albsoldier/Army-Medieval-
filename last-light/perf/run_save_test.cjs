// MP7 save reliability (the MP8 report, "MP7 save reliability"): what happens to
// the game's local save when a page is reloaded or the browser closed, in a real
// browser. One browser profile on disk (so closing and opening the browser again
// is real); the game's two copies are read directly: the file Godot copies to
// IndexedDB ("/userfs") and, with the fix, the localStorage copy.
// Through the ?savetest=1 hook window.llSave ("set wood N", "save", "start", "inv"):
//   A. save, then reload at once;
//   C. change the pack without saving, then reload (only the save made as the
//      page closes can keep it);
//   E. save, then close the whole browser at once, and open it again;
//   F. change without saving, close the tab and the browser, open it again;
//   plus, for the record: how long the IndexedDB copy took to arrive.
// Each case passes if the game, opened again, has the pack as it was.
// usage: node run_save_test.cjs <game url> <out prefix> [--throttle=N]
const { chromium } = require('playwright');
const fs = require('fs');
const os = require('os');
const path = require('path');
(async () => {
  const [game, out] = process.argv.slice(2);
  const throttle = Number((process.argv.find((a) => a.startsWith('--throttle=')) || '=1').split('=')[1]);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'll-save-'));
  const t0 = Date.now();
  const logs = [];
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const result = { throttle, steps: {}, timeline: [], loaded: [] };
  const note = (s) => { result.timeline.push(`${((Date.now() - t0) / 1000).toFixed(1)}s ${s}`); console.log(result.timeline[result.timeline.length - 1]); };
  const step = (k, ok, detail) => { result.steps[k] = ok; note(`${k} ${ok ? 'PASS' : 'FAIL'} ${detail}`); };
  let ctx = null;
  let page = null;
  async function openBrowser() {
    ctx = await chromium.launchPersistentContext(profile, { headless: !process.env.HEADFUL, viewport: { width: 1280, height: 720 },
      args: ['--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=gl'] });
    page = ctx.pages()[0] ?? await ctx.newPage();
    page.on('console', (m) => logs.push({ at: Date.now() - t0, text: m.text() }));
    if (throttle > 1) await (await ctx.newCDPSession(page)).send('Emulation.setCPUThrottlingRate', { rate: throttle });
    await page.goto(`${game}?perf=1&savetest=1`, { waitUntil: 'load' });
  }
  const idbWood = () => page.evaluate(() => new Promise((res) => {
    const r = indexedDB.open('/userfs');
    r.onerror = () => res('none');
    r.onsuccess = () => {
      try {
        const st = r.result.transaction('FILE_DATA', 'readonly').objectStore('FILE_DATA');
        const keys = st.getAllKeys();
        const vals = st.getAll();
        vals.onsuccess = () => {
          const i = keys.result.findIndex((k) => String(k).endsWith('/save.json'));
          if (i < 0) return res('none');
          const c = vals.result[i].contents;
          try { res(JSON.parse(new TextDecoder().decode(ArrayBuffer.isView(c) || c instanceof ArrayBuffer ? c : new Uint8Array(Object.values(c)))).player.inventory.wood); } catch (e) { res('unreadable'); }
        };
      } catch (e) { res('none'); }
    };
  }));
  const mirrorWood = () => page.evaluate(() => { try { const t = localStorage.getItem('islander_save'); return t ? JSON.parse(t).player.inventory.wood : 'none'; } catch (e) { return 'unreadable'; } });
  const cmd = (c) => page.evaluate((x) => window.llSave && window.llSave(x), c);
  const lastInv = (from) => [...logs.slice(from)].reverse().find((l) => /^SAVE_TEST inv /.test(l.text))?.text ?? '';
  // Into the game: first what it read as the page loaded (wood, and from which copy).
  async function start() {
    await page.waitForFunction(() => window.llAmbience && window.llSave, null, { timeout: 300000 });
    const from0 = logs.length;
    await cmd('inv');
    await sleep(600);
    const loaded = lastInv(from0);
    result.loaded.push(loaded);
    await cmd('start');
    for (let i = 0; i < 60; i++) {
      const from = logs.length;
      await cmd('inv');
      await sleep(500);
      if (/started true/.test(lastInv(from))) break;
    }
    const m = /mem (\S+) .* source (\S+)/.exec(loaded) || [];
    return { wood: Number(m[1]), source: m[2] ?? '?' };
  }
  await openBrowser();
  await start();
  // A: save, reload at once.
  await cmd('set wood 111');
  await cmd('save');
  const aIdb = await idbWood();
  const aMirror = await mirrorWood();
  await page.reload({ waitUntil: 'load' });
  const a = await start();
  step('A_save_then_reload_at_once', a.wood === 111, `straight after the save the browser had: IndexedDB ${aIdb}, localStorage ${aMirror}; after the reload the game read wood ${a.wood} (from the ${a.source})`);
  // For the record: how long until the IndexedDB copy arrives after a save.
  await cmd('set wood 222');
  await cmd('save');
  const s = Date.now();
  let delay = -1;
  while (Date.now() - s < 90000) {
    if ((await idbWood()) === 222) { delay = Date.now() - s; break; }
    await sleep(200);
  }
  result.idb_copy_ms = delay;
  note(`the IndexedDB copy of a save arrived after ${delay} ms (localStorage: at once)`);
  // C: change without saving, reload (the save made as the page closes).
  await cmd('set wood 333');
  await page.reload({ waitUntil: 'load' });
  const c = await start();
  step('C_unsaved_change_then_reload', c.wood === 333, `the game read wood ${c.wood} (from the ${c.source})`);
  // E: save, then close the browser at once; open it again.
  await cmd('set wood 555');
  await cmd('save');
  await ctx.close();
  await openBrowser();
  const e = await start();
  step('E_save_then_close_browser', e.wood === 555, `opened again: the game read wood ${e.wood} (from the ${e.source})`);
  // F: change without saving; close the tab (as a person does), then the browser; open again.
  await cmd('set wood 777');
  await page.close({ runBeforeUnload: true });
  await sleep(300);
  await ctx.close();
  await openBrowser();
  const f = await start();
  step('F_unsaved_change_then_close_tab', f.wood === 777, `opened again: the game read wood ${f.wood} (from the ${f.source})`);
  result.ok = Object.values(result.steps).every(Boolean);
  result.save_lines = logs.filter((l) => /^SAVE_TEST/.test(l.text) && !/started false/.test(l.text)).map((l) => `${(l.at / 1000).toFixed(1)}s ${l.text}`);
  fs.writeFileSync(`${out}.json`, JSON.stringify(result, null, 1));
  console.log(JSON.stringify({ ok: result.ok, steps: result.steps, idb_copy_ms: delay }));
  await ctx.close();
  fs.rmSync(profile, { recursive: true, force: true });
  process.exit(result.ok ? 0 : 2);
})().catch((e) => { console.error(e); process.exit(1); });
