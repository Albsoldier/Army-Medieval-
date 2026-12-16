// Tests for the read-only download Worker, against a fake R2 bucket (no Cloudflare).
//   npm test   (in last-light/downloads)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import worker, { route } from '../src/index.js';

const HOST = 'https://downloads.example.test';
const MANIFEST = 'last-light/windows/stable/manifest.json';
const SIG = 'last-light/windows/stable/manifest.json.sig';
const ZIP = 'last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip';
const HIDDEN = 'last-light/private/notes.txt';   // in the bucket, but never servable

/** A minimal stand-in for an R2 bucket binding: get / head, plus a log of keys asked for. */
function fakeBucket(files, { failWith } = {}) {
  const calls = [];
  const meta = (key) => {
    const data = files[key];
    const etag = createHash('md5').update(data).digest('hex');
    return { key, size: data.length, etag, httpEtag: `"${etag}"`, uploaded: new Date('2027-01-10T12:00:00Z') };
  };
  return {
    calls,
    async head(key) {
      calls.push(['head', key]);
      if (failWith) throw failWith;
      return key in files ? meta(key) : null;
    },
    async get(key, opts) {
      calls.push(['get', key]);
      if (failWith) throw failWith;
      if (!(key in files)) return null;
      const m = meta(key);
      const inm = opts?.onlyIf instanceof Headers ? opts.onlyIf.get('If-None-Match') : null;
      if (inm && inm === m.httpEtag) return m;   // precondition failed: no body (as R2 does)
      const data = files[key];
      return { ...m, body: new Blob([data]).stream() };
    },
  };
}

const FILES = {
  [MANIFEST]: Buffer.from('{\n  "schema": 1,\n  "version": "0.2.0"\n}\n'),
  [SIG]: Buffer.from('c2lnbmF0dXJl\n'),
  [ZIP]: Buffer.alloc(70000, 9),
  [HIDDEN]: Buffer.from('not for the public'),
};

async function call(path, { method = 'GET', headers = {}, bucket = fakeBucket(FILES) } = {}) {
  const res = await worker.fetch(new Request(HOST + path, { method, headers }), { RELEASES: bucket });
  const body = method === 'HEAD' ? null : Buffer.from(await res.arrayBuffer());
  return { res, body, bucket };
}

test('GET manifest.json: exact bytes, JSON type, length, ETag, short cache', async () => {
  const { res, body } = await call('/' + MANIFEST);
  assert.equal(res.status, 200);
  assert.deepEqual(body, FILES[MANIFEST]);
  assert.equal(res.headers.get('Content-Type'), 'application/json; charset=utf-8');
  assert.equal(res.headers.get('Content-Length'), String(FILES[MANIFEST].length));
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=60');
  assert.match(res.headers.get('ETag'), /^"[0-9a-f]{32}"$/);
  assert.equal(res.headers.get('Last-Modified'), 'Sun, 10 Jan 2027 12:00:00 GMT');
  assert.equal(res.headers.get('X-Content-Type-Options'), 'nosniff');
});

test('GET manifest.json.sig: plain text, short cache', async () => {
  const { res, body } = await call('/' + SIG);
  assert.equal(res.status, 200);
  assert.deepEqual(body, FILES[SIG]);
  assert.equal(res.headers.get('Content-Type'), 'text/plain; charset=utf-8');
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=60');
});

test('GET a versioned package: exact bytes, zip type, immutable cache, no ranges', async () => {
  const { res, body } = await call('/' + ZIP);
  assert.equal(res.status, 200);
  assert.deepEqual(body, FILES[ZIP]);
  assert.equal(res.headers.get('Content-Type'), 'application/zip');
  assert.equal(res.headers.get('Content-Length'), '70000');
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
  assert.equal(res.headers.get('Accept-Ranges'), 'none');
});

test('HEAD: same headers, no body, uses head() not get()', async () => {
  const { res, bucket } = await call('/' + ZIP, { method: 'HEAD' });
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Content-Length'), '70000');
  assert.equal(res.headers.get('Content-Type'), 'application/zip');
  assert.equal(res.body, null);
  assert.deepEqual(bucket.calls, [['head', ZIP]]);
  const missing = await call('/last-light/windows/stable/9.9.9/LastLight-9.9.9-windows-x86_64.zip', { method: 'HEAD' });
  assert.equal(missing.res.status, 404);
});

test('only GET and HEAD: other methods get 405 with Allow, and never touch the bucket', async () => {
  for (const method of ['POST', 'PUT', 'DELETE', 'PATCH', 'OPTIONS']) {
    const bucket = fakeBucket(FILES);
    const res = await worker.fetch(new Request(HOST + '/' + MANIFEST, { method, body: ['POST', 'PUT', 'PATCH'].includes(method) ? 'x' : undefined }), { RELEASES: bucket });
    assert.equal(res.status, 405, method);
    assert.equal(res.headers.get('Allow'), 'GET, HEAD');
    assert.deepEqual(bucket.calls, [], method);
  }
});

test('anything off the allowlist is 404 without asking the bucket', async () => {
  const bad = [
    '/', '/index.html', '/' + HIDDEN, '/last-light/', '/last-light/windows/', '/last-light/windows/stable/',
    '/last-light/windows/stable/0.2.0/', '/last-light/windows/stable/manifest.json/', '/last-light/windows/stable/manifest.jsonx',
    '/last-light/windows/stable/other.json', '/last-light/windows/Stable/manifest.json', '/last-light/windows/-stable/manifest.json',
    '/last-light/windows/stable-/manifest.json', '/last-light/windows/st_able/manifest.json', '/last-light/linux/stable/manifest.json',
    '/last-light/windows/stable/0.2.0/LastLight-0.3.0-windows-x86_64.zip',   // folder and file versions differ
    '/last-light/windows/stable/02.0.0/LastLight-02.0.0-windows-x86_64.zip', // leading zero
    '/last-light/windows/stable/0.2/LastLight-0.2-windows-x86_64.zip',
    '/last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip.sig',
    '/last-light/windows/stable/0.2.0/LastLight.exe', '/last-light/windows/stable/0.2.0/LastLight.pck',
    '//last-light/windows/stable/manifest.json', '/last-light//windows/stable/manifest.json',
    '/last-light/windows/stable/%2e%2e/manifest.json', '/last-light/windows/stable%2Fmanifest.json',
    '/last-light/windows/stable/manifest%2Ejson', '/last-light/windows/stable/manifest.json%00',
    '/last-light/windows/stable/../../private/notes.txt', '/last-light/windows/stable/..%2f..%2fprivate/notes.txt',
    '/last-light/windows/' + 'a'.repeat(40) + '/manifest.json',
    '/' + 'x'.repeat(500),
  ];
  for (const path of bad) {
    const { res, bucket } = await call(path);
    assert.equal(res.status, 404, path);
    assert.deepEqual(bucket.calls, [], `bucket asked for ${path}`);
    assert.equal(res.headers.get('Cache-Control'), 'no-store');
  }
});

test('".." and "\\" are resolved by the URL first, and can never reach a key outside the allowlist', async () => {
  const { res, bucket } = await call('/last-light/windows/stable/x/../manifest.json');   // resolves to the real manifest path
  assert.equal(res.status, 200);
  assert.deepEqual(bucket.calls, [['get', MANIFEST]]);
  // A URL parser treats "\\" as "/" in https addresses, so this is just the manifest's own path.
  const bs = await call('/last-light\\windows\\stable\\manifest.json');
  assert.equal(bs.res.status, 200);
  assert.deepEqual(bs.bucket.calls, [['get', MANIFEST]]);
  const bsOut = await call('/last-light\\windows\\..\\private\\notes.txt');
  assert.equal(bsOut.res.status, 404);
  assert.deepEqual(bsOut.bucket.calls, []);
  const out = await call('/last-light/windows/../private/notes.txt');
  assert.equal(out.res.status, 404);
  assert.deepEqual(out.bucket.calls, []);
});

test('the query string is ignored: the key comes from the path only', async () => {
  const { res, bucket } = await call('/' + MANIFEST + '?key=last-light/private/notes.txt&v=2');
  assert.equal(res.status, 200);
  assert.deepEqual(bucket.calls, [['get', MANIFEST]]);
});

test('an allowed file that isn\'t uploaded is a plain 404', async () => {
  const { res, body } = await call('/last-light/windows/beta/manifest.json');
  assert.equal(res.status, 404);
  assert.equal(body.toString(), 'Not found.\n');
});

test('If-None-Match with the current ETag gives 304 without a body; other preconditions are ignored', async () => {
  const first = await call('/' + MANIFEST);
  const etag = first.res.headers.get('ETag');
  const again = await call('/' + MANIFEST, { headers: { 'If-None-Match': etag } });
  assert.equal(again.res.status, 304);
  assert.equal(again.body.length, 0);
  assert.equal(again.res.headers.get('ETag'), etag);
  const stale = await call('/' + MANIFEST, { headers: { 'If-None-Match': '"0000"' } });
  assert.equal(stale.res.status, 200);
  const ifMatch = await call('/' + MANIFEST, { headers: { 'If-Match': '"0000"' } });
  assert.equal(ifMatch.res.status, 200, 'If-Match is not passed to R2, so it cannot cause a 304');
});

test('never redirects', async () => {
  const paths = ['/', '/' + MANIFEST, '/' + ZIP, '/last-light/windows/stable', '/last-light/windows/stable/manifest.json/'];
  for (const p of paths) for (const method of ['GET', 'HEAD', 'POST']) {
    const { res } = await call(p, { method });
    assert.ok(res.status < 300 || res.status >= 400, `${method} ${p} -> ${res.status}`);
    assert.equal(res.headers.get('Location'), null);
  }
});

test('storage errors give 503 without details; a missing binding gives 503', async () => {
  const bucket = fakeBucket(FILES, { failWith: new Error('internal R2 detail: bucket last-light-releases token xyz') });
  for (const method of ['GET', 'HEAD']) {
    const { res, body } = await call('/' + MANIFEST, { method, bucket });
    assert.equal(res.status, 503);
    if (body) assert.equal(body.toString(), 'Downloads are not available right now.\n');
  }
  const res = await worker.fetch(new Request(HOST + '/' + MANIFEST), {});
  assert.equal(res.status, 503);
});

test('route(): the allowlist itself', () => {
  assert.deepEqual(route('/' + MANIFEST), { key: MANIFEST, type: 'application/json; charset=utf-8', cache: 'public, max-age=60' });
  assert.equal(route('/' + SIG).key, SIG);
  assert.equal(route('/' + ZIP).key, ZIP);
  assert.equal(route('/last-light/windows/beta-2/10.20.30/LastLight-10.20.30-windows-x86_64.zip').key, 'last-light/windows/beta-2/10.20.30/LastLight-10.20.30-windows-x86_64.zip');
  assert.equal(route(null), null);
  assert.equal(route('/' + HIDDEN), null);
});
