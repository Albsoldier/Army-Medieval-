// MP7 (MULTIPLAYER_MP7_SHARED_INVENTORY_AND_TRADING.md): the rules for trades
// and gifts between players in a room. Pure functions (the node tests run them).
//
// A player's pack is their own game's (and their save's), as always. The room
// keeps its count of it, the ledger (building.js, MP6): what their cloud save
// held when their ticket was made, plus what the room gave them and less what it
// charged. A trade or a gift moves items between two ledgers at once and tells
// each game what to add and take away; nothing else changes a pack.
import { ITEMS } from "./item_table.js";

export { ITEMS };
export const MAX_COUNT = 1_000_000;       // the most of one item a ledger may hold (the game has no other limit)
export const MAX_KINDS = 15;              // kinds in one offer (there are 15 items)
export const ASK_TTL_MS = 30_000;         // a request nobody answered: gone
export const OPEN_TTL_MS = 180_000;       // an open trade nobody touched: gone
export const CHECK_TTL_MS = 15_000;       // the games' checks before it's done: refused if they don't come
export const TRADE_MIN_MS = 150;          // one trade action per player per 150 ms
export const JOURNAL_MAX = 16;            // trades kept per player for a newer save to be squared with
export const REPLAY_WINDOW_MS = 120_000;  // a trade within this long before a save's upload, missing from it: applied again

// An offer (item -> count): checked against the game's items. Returns {items} or {why}.
export function cleanOffer(it) {
  if (!it || typeof it !== "object" || Array.isArray(it)) return { why: "bad_items" };
  const out = {};
  const keys = Object.keys(it);
  if (keys.length > MAX_KINDS) return { why: "bad_items" };
  for (const k of keys) {
    if (!ITEMS.includes(k)) return { why: "unknown_item" };
    const n = it[k];
    if (!Number.isInteger(n) || n < 0 || n > MAX_COUNT) return { why: "bad_count" };
    if (n > 0) out[k] = n;
  }
  return { items: out };
}

export function hasAll(ledger, items) {
  return Object.entries(items).every(([k, n]) => (ledger[k] ?? 0) >= n);
}

// Room for it (no item past MAX_COUNT).
export function fits(ledger, items) {
  return Object.entries(items).every(([k, n]) => (ledger[k] ?? 0) + n <= MAX_COUNT);
}

export function isEmpty(items) {
  return !items || Object.keys(items).length === 0;
}

// What one side's pack changes by: what it gets, less what it gives.
export function delta(gives, gets) {
  const d = {};
  for (const [k, n] of Object.entries(gets ?? {})) d[k] = (d[k] ?? 0) + n;
  for (const [k, n] of Object.entries(gives ?? {})) d[k] = (d[k] ?? 0) - n;
  for (const k of Object.keys(d)) if (d[k] === 0) delete d[k];
  return d;
}

export function applyDelta(ledger, d) {
  for (const [k, n] of Object.entries(d)) ledger[k] = Math.max(0, (ledger[k] ?? 0) + n);
}
