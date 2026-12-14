// MP8: a local stand-in for Turso, for tests only (never deployed). It answers
// the libSQL "Hrana over HTTP" v2 protocol (what @libsql/client/web speaks) from
// a SQLite file, so a local room server (wrangler dev) can read and save worlds
// as it would on Cloudflare:
//
//   node scripts/dev-db.mjs --port 8799 --file /tmp/worlds.sqlite
//   npx wrangler dev ... --var TURSO_DATABASE_URL:http://127.0.0.1:8799
//
// For tests it can also fail on purpose (POST /_fail):
//   {"mode": "error", "n": 3}      the next 3 requests fail (HTTP 500, nothing done)
//   {"mode": "drop", "n": 1}       the next request is done, then its answer is lost
//   {"mode": "slow", "ms": 4000}   every request waits that long first (until {"mode": "off"})
//   {"mode": "off"}
// GET /_stats counts requests, statements and failures; POST /_sql {sql, args}
// runs one statement (tests use it to look at or tamper with a world's row).
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";

const arg = (name, fallback) => {
  const i = process.argv.indexOf(`--${name}`);
  return i > 0 ? process.argv[i + 1] : fallback;
};
const PORT = Number(arg("port", "8799"));
const FILE = arg("file", ":memory:");
const db = new DatabaseSync(FILE);
db.exec(readFileSync(new URL("../schema.sql", import.meta.url), "utf8"));

const stats = { pipelines: 0, statements: 0, failed: 0, dropped: 0 };
let fail = { mode: "off", n: 0, ms: 0 };
const stored = new Map();   // sql ids (store_sql)

function toArg(v) {
  if (!v || v.type === "null") return null;
  if (v.type === "integer") return BigInt(v.value);
  if (v.type === "float") return Number(v.value);
  if (v.type === "text") return v.value;
  if (v.type === "blob") return Buffer.from(v.base64, "base64");
  return null;
}

function toValue(x) {
  if (x === null || x === undefined) return { type: "null" };
  if (typeof x === "bigint") return { type: "integer", value: String(x) };
  if (typeof x === "number") return Number.isInteger(x) ? { type: "integer", value: String(x) } : { type: "float", value: x };
  if (typeof x === "string") return { type: "text", value: x };
  if (x instanceof Uint8Array) return { type: "blob", base64: Buffer.from(x).toString("base64") };
  return { type: "text", value: String(x) };
}

function execute(stmt) {
  stats.statements += 1;
  const sql = stmt.sql ?? stored.get(stmt.sql_id);
  const st = db.prepare(sql);
  st.setReadBigInts(true);
  const args = (stmt.args ?? []).map(toArg);
  const named = {};
  for (const na of stmt.named_args ?? []) named[na.name.replace(/^[:@$]/, "")] = toArg(na.value);
  const params = Object.keys(named).length ? [named, ...args] : args;
  const cols = st.columns();
  if (cols.length) {
    const rows = st.all(...params);
    return {
      cols: cols.map((c) => ({ name: c.name, decltype: c.type ?? null })),
      rows: rows.map((r) => cols.map((c) => toValue(r[c.name]))),
      affected_row_count: 0,
      last_insert_rowid: null,
    };
  }
  const r = st.run(...params);
  return { cols: [], rows: [], affected_row_count: Number(r.changes), last_insert_rowid: String(r.lastInsertRowid) };
}

function errorOf(e) {
  return { message: String(e?.message ?? e), code: "SQLITE_ERROR" };
}

function cond(c, ok, errs) {
  if (!c) return true;
  switch (c.type) {
    case "ok": return ok[c.step] === true;
    case "error": return errs[c.step] === true;
    case "not": return !cond(c.cond, ok, errs);
    case "and": return c.conds.every((x) => cond(x, ok, errs));
    case "or": return c.conds.some((x) => cond(x, ok, errs));
    case "is_autocommit": return !db.isTransaction;
    default: return false;
  }
}

function request(r) {
  switch (r.type) {
    case "close": return { type: "close" };
    case "execute": return { type: "execute", result: execute(r.stmt) };
    case "batch": {
      const results = [];
      const errors = [];
      const ok = [];
      const errs = [];
      r.batch.steps.forEach((step, i) => {
        results.push(null);
        errors.push(null);
        if (!cond(step.condition, ok, errs)) return;
        try {
          results[i] = execute(step.stmt);
          ok[i] = true;
        } catch (e) {
          errors[i] = errorOf(e);
          errs[i] = true;
        }
      });
      return { type: "batch", result: { step_results: results, step_errors: errors } };
    }
    case "sequence":
      stats.statements += 1;
      db.exec(r.sql ?? stored.get(r.sql_id));
      return { type: "sequence" };
    case "store_sql":
      stored.set(r.sql_id, r.sql);
      return { type: "store_sql" };
    case "close_sql":
      stored.delete(r.sql_id);
      return { type: "close_sql" };
    case "get_autocommit":
      return { type: "get_autocommit", is_autocommit: !db.isTransaction };
    default:
      throw new Error(`unsupported request ${r.type}`);
  }
}

function body(req) {
  return new Promise((resolve) => {
    let s = "";
    req.on("data", (c) => (s += c));
    req.on("end", () => resolve(s));
  });
}

const send = (res, status, obj) => {
  res.writeHead(status, { "Content-Type": "application/json" });
  res.end(JSON.stringify(obj));
};

createServer(async (req, res) => {
  const path = new URL(req.url, "http://x").pathname;
  if (req.method === "GET" && path === "/v2") return send(res, 200, { ok: true });
  if (req.method === "GET" && path === "/_stats") return send(res, 200, { ...stats, fail });
  if (req.method === "POST" && path === "/_fail") {
    const f = JSON.parse((await body(req)) || "{}");
    fail = { mode: f.mode ?? "off", n: Number(f.n) || 0, ms: Number(f.ms) || 0 };
    return send(res, 200, fail);
  }
  if (req.method === "POST" && path === "/_sql") {
    const q = JSON.parse(await body(req));
    try {
      const st = db.prepare(q.sql);
      const out = st.columns().length ? { rows: st.all(...(q.args ?? [])) } : { changes: Number(st.run(...(q.args ?? [])).changes) };
      return send(res, 200, out);
    } catch (e) {
      return send(res, 400, { error: String(e.message) });
    }
  }
  if (req.method === "POST" && path === "/v2/pipeline") {
    const text = await body(req);
    stats.pipelines += 1;
    if (fail.mode === "slow") await new Promise((r) => setTimeout(r, fail.ms));
    if (fail.mode === "error" && fail.n > 0) {
      fail.n -= 1;
      stats.failed += 1;
      return send(res, 500, { error: "injected failure" });
    }
    const msg = JSON.parse(text);
    const results = [];
    for (const r of msg.requests ?? []) {
      try {
        results.push({ type: "ok", response: request(r) });
      } catch (e) {
        results.push({ type: "error", error: errorOf(e) });
      }
    }
    if (fail.mode === "drop" && fail.n > 0) {
      fail.n -= 1;
      stats.dropped += 1;
      return req.socket.destroy();   // (done, but the answer never arrives)
    }
    return send(res, 200, { baton: null, base_url: null, results });
  }
  return send(res, 404, { error: "not_found" });
}).listen(PORT, "127.0.0.1", () => console.log(`DEV_DB_READY ${PORT} ${FILE}`));
