// last-light-downloads: a read-only file server for launcher updates
// (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md, section 5).
//
// The bucket (binding RELEASES -> R2 "last-light-releases") is private; this Worker
// is the only public way in. It:
//   - answers GET and HEAD only (anything else: 405);
//   - serves only these bucket keys, matched exactly (anything else: 404, and the
//     bucket is never even asked):
//       last-light/windows/<channel>/manifest.json
//       last-light/windows/<channel>/manifest.json.sig
//       last-light/windows/<channel>/<version>/LastLight-<version>-windows-x86_64.zip
//   - never redirects (the launcher refuses redirects) and never lists the bucket;
//   - never writes: uploads go to R2 directly with a scoped token (see the guide).
//
// Nothing here is secret. The bucket key comes only from the path; the query
// string is ignored.

const VERSION = '(?:0|[1-9]\\d{0,8})\\.(?:0|[1-9]\\d{0,8})\\.(?:0|[1-9]\\d{0,8})';
const CHANNEL = '[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?';
const META_PATH = new RegExp(`^/last-light/windows/(${CHANNEL})/(manifest\\.json|manifest\\.json\\.sig)$`);
const PACKAGE_PATH = new RegExp(`^/last-light/windows/(${CHANNEL})/(${VERSION})/LastLight-(${VERSION})-windows-x86_64\\.zip$`);

// Short cache for the files that change with every release; a year for versioned
// packages, which are never replaced (a fix is a new version).
const META_CACHE = 'public, max-age=60';
const PACKAGE_CACHE = 'public, max-age=31536000, immutable';

/** The bucket key and response settings for a request path, or null if it isn't a release file. */
export function route(pathname) {
  if (typeof pathname !== 'string' || pathname.length > 200) return null;
  let m = META_PATH.exec(pathname);
  if (m) {
    const sig = m[2] === 'manifest.json.sig';
    return {
      key: pathname.slice(1),
      type: sig ? 'text/plain; charset=utf-8' : 'application/json; charset=utf-8',
      cache: META_CACHE,
    };
  }
  m = PACKAGE_PATH.exec(pathname);
  if (m && m[2] === m[3]) {
    return { key: pathname.slice(1), type: 'application/zip', cache: PACKAGE_CACHE };
  }
  return null;
}

function plain(status, text, extra = {}) {
  return new Response(status === 304 ? null : text + '\n', {
    status,
    headers: {
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      ...extra,
    },
  });
}

function fileHeaders(r, obj) {
  const h = new Headers();
  h.set('Content-Type', r.type);
  h.set('Content-Length', String(obj.size));
  h.set('Cache-Control', r.cache);
  h.set('ETag', obj.httpEtag);
  if (obj.uploaded instanceof Date) h.set('Last-Modified', obj.uploaded.toUTCString());
  h.set('Accept-Ranges', 'none');
  h.set('X-Content-Type-Options', 'nosniff');
  return h;
}

export default {
  async fetch(request, env) {
    const method = request.method;
    if (method !== 'GET' && method !== 'HEAD') {
      return plain(405, 'Method not allowed.', { Allow: 'GET, HEAD' });
    }
    let url;
    try { url = new URL(request.url); } catch { return plain(400, 'Bad request.'); }
    const r = route(url.pathname);
    if (!r) return plain(404, 'Not found.');
    if (!env || !env.RELEASES) return plain(503, 'Downloads are not available right now.');

    try {
      if (method === 'HEAD') {
        const obj = await env.RELEASES.head(r.key);
        if (!obj) return plain(404, 'Not found.');
        return new Response(null, { status: 200, headers: fileHeaders(r, obj) });
      }
      // Conditional GET: R2 checks If-None-Match / If-Modified-Since and then
      // returns the object without a body.
      // Only these two headers are passed on, so a missing body always means
      // "not modified" (other preconditions such as If-Match are ignored).
      const cond = new Headers();
      for (const name of ['If-None-Match', 'If-Modified-Since']) {
        const v = request.headers.get(name);
        if (v) cond.set(name, v);
      }
      const obj = await env.RELEASES.get(r.key, [...cond.keys()].length ? { onlyIf: cond } : undefined);
      if (!obj) return plain(404, 'Not found.');
      if (!('body' in obj) || obj.body == null) {
        return new Response(null, { status: 304, headers: { ETag: obj.httpEtag, 'Cache-Control': r.cache } });
      }
      return new Response(obj.body, { status: 200, headers: fileHeaders(r, obj) });
    } catch {
      // No details: storage errors could name internal keys or settings.
      return plain(503, 'Downloads are not available right now.');
    }
  },
};
