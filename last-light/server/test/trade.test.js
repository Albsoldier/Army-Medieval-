// MP7: the rules for trades and gifts (src/trade.js) and their messages (src/mp.js).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ITEMS, cleanOffer, hasAll, fits, delta, applyDelta, MAX_COUNT } from "../src/trade.js";
import { cleanPackSeed, packFromSave, parseMessage, signTicket, verifyTicket, MAX_TICKET } from "../src/mp.js";

test("the tradeable items are the game's own (main.gd ITEM_NAMES)", () => {
  const gd = readFileSync(new URL("../../game/scripts/main.gd", import.meta.url), "utf8");
  const block = gd.slice(gd.indexOf("const ITEM_NAMES := {"), gd.indexOf("}", gd.indexOf("const ITEM_NAMES := {")));
  const keys = [...block.matchAll(/"(\w+)": "/g)].map((m) => m[1]).sort();
  assert.deepEqual(keys, [...ITEMS].sort());
  assert.equal(ITEMS.length, 15);
});

test("offers: known items, whole non-negative counts, no more than the game holds", () => {
  assert.deepEqual(cleanOffer({ wood: 5, stone: 0 }), { items: { wood: 5 } });
  assert.equal(cleanOffer({ diamonds: 1 }).why, "unknown_item");
  assert.equal(cleanOffer({ wood: -1 }).why, "bad_count");
  assert.equal(cleanOffer({ wood: 1.5 }).why, "bad_count");
  assert.equal(cleanOffer({ wood: MAX_COUNT + 1 }).why, "bad_count");
  assert.equal(cleanOffer(["wood"]).why, "bad_items");
  assert.equal(cleanOffer(null).why, "bad_items");
});

test("a trade's two sides: what each gets less what it gives; nothing below zero", () => {
  const A = { wood: 10, stone: 1 };
  const B = { iron: 3 };
  const oa = { wood: 4 };
  const ob = { iron: 2 };
  assert.ok(hasAll(A, oa) && hasAll(B, ob) && !hasAll(B, { iron: 4 }));
  const dA = delta(oa, ob);
  const dB = delta(ob, oa);
  assert.deepEqual(dA, { iron: 2, wood: -4 });
  assert.deepEqual(dB, { wood: 4, iron: -2 });
  applyDelta(A, dA);
  applyDelta(B, dB);
  assert.deepEqual(A, { wood: 6, stone: 1, iron: 2 });
  assert.deepEqual(B, { iron: 1, wood: 4 });
  // the total of each item is the same before and after
  assert.equal(A.wood + B.wood, 10);
  assert.equal(A.iron + B.iron, 3);
  assert.ok(!fits({ wood: MAX_COUNT }, { wood: 1 }) && fits({ wood: 5 }, { wood: 1 }));
});

test("a ticket carries the save's applied trades and when the Worker stored it", async () => {
  const save = { player: { inventory: { wood: 9 } }, mp_trades: ["ABC234.1", "ABC234.2", "bad id", 7] };
  const p = packFromSave(save, 1700000000.5, 1700000123456);
  assert.deepEqual(p.a, ["ABC234.1", "ABC234.2"]);
  assert.equal(p.u, 1700000123456);
  const many = Array.from({ length: 40 }, (_, i) => `ABCDEF.${100000 + i}`);
  assert.equal(cleanPackSeed({ i: {}, a: many }).a.length, 16);
  const inv = {};
  for (const k of ITEMS) inv[k] = 999999;
  const t = await signTicket("dev-secret-0123456789abcdef", { pid: "p1", name: "A", room: "ABCDEF", kit: { a: 1, p: 1, w: 3, q: 3, f: 2 },
    pack: packFromSave({ player: { inventory: inv }, mp_trades: many }, 1700000000, 1700000123456) });
  assert.ok(t.length <= MAX_TICKET, `the fullest ticket: ${t.length} chars`);
  assert.deepEqual((await verifyTicket("dev-secret-0123456789abcdef", t, { room: "ABCDEF" })).b.a.length, 16);
  assert.ok(parseMessage(JSON.stringify({ v: 1, t: "auth", ticket: t })).msg);
});

test("trade messages are checked", () => {
  const ok = (m) => parseMessage(JSON.stringify({ v: 1, ...m })).msg;
  const err = (m) => parseMessage(JSON.stringify({ v: 1, ...m })).error;
  assert.ok(ok({ t: "tr", o: "ask", r: 1, n: 2 }));
  assert.ok(ok({ t: "tr", o: "offer", r: 2, id: 1, it: { wood: 4 } }));
  assert.ok(ok({ t: "gv", n: 2, it: { berries: 3 }, r: 3 }));
  assert.ok(ok({ t: "tv", q: 1, ok: 1 }));
  assert.ok(ok({ t: "tk", x: "ABCDEF.1" }));
  assert.equal(err({ t: "tr", o: "offer", r: 2, id: 1, it: { wood: -4 } }), "bad_field");
  assert.equal(err({ t: "gv", n: 2, it: { wood: 1 }, r: 3, to_pid: "someone" }), "unknown_field");
  assert.equal(err({ t: "tr", o: "offer", r: 2, id: 1, it: { wood: 4 }, lg: { wood: 9999 } }), "unknown_field");
});
