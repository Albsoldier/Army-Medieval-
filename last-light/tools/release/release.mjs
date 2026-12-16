#!/usr/bin/env node
// Last Light release tool (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md). Node 18+, no
// dependencies. Runs on the release maintainer's own computer; nothing here
// uploads, deploys or talks to the network.
//
//   node tools/release/release.mjs genkey --out-dir <folder outside the repo>
//   node tools/release/release.mjs keyinfo --public <public.pem>
//   node tools/release/release.mjs check-key --key <private.pem> [--passphrase-env NAME]
//   node tools/release/release.mjs install-public-key --public <public.pem> [--next]
//   node tools/release/release.mjs package --version 0.2.0 --game-dir build/windows \
//        --notes notes.txt --out <folder> [--base-url https://downloads.<domain>/last-light/windows/stable]
//        [--channel stable] [--min-launcher 0.1.0] [--released YYYY-MM-DD]
//   node tools/release/release.mjs sign --manifest <out>/manifest.json --key <private.pem> --production
//        [--passphrase-env NAME]
//   node tools/release/release.mjs sign --manifest ... --key <test-private.pem> --test
//   node tools/release/release.mjs verify --manifest <out>/manifest.json [--test-public <test.pem>]
//   node tools/release/release.mjs scan [--tracked] [paths...]
//
// Signature format (what the launcher's Manifest.signature_ok checks): RSA PKCS#1
// v1.5 over SHA-256 of the exact bytes of manifest.json (no canonicalisation:
// the bytes signed are the bytes served), base64 on one line in manifest.json.sig.
// The manifest names its key: "signing": {"environment": "production"|"test",
// "key_id": <SHA-256 hex of the public key's DER SubjectPublicKeyInfo>}.
//
// The private key is NEVER printed, logged, copied into the repository, or read
// from anywhere but the --key path given; there is no default and no fallback.

import { createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign as rsaSign, verify as rsaVerify } from 'node:crypto';
import { readFileSync, writeFileSync, mkdirSync, existsSync, statSync, realpathSync, readdirSync } from 'node:fs';
import { join, resolve, dirname, basename, relative, isAbsolute, sep } from 'node:path';
import { deflateRawSync } from 'node:zlib';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const HERE = dirname(fileURLToPath(import.meta.url));
export const LIGHT = resolve(HERE, '..', '..');            // last-light/
export const REPO = resolve(LIGHT, '..');                  // repository root
// The launcher's key folder. LAST_LIGHT_TEST_KEYS_DIR points the tool's own tests
// at a scratch folder instead; it is never needed for a real release.
const KEYS_DIR = process.env.LAST_LIGHT_TEST_KEYS_DIR || join(LIGHT, 'launcher', 'keys');
export const KEY_FILES = [join(KEYS_DIR, 'manifest_public.pem'), join(KEYS_DIR, 'manifest_public_next.pem')];
const VERSION = /^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$/;
const PLACEHOLDER_HOST = 'downloads.example.invalid';
const MIN_BITS = 3072;

export class ReleaseError extends Error {}
const fail = (msg) => { throw new ReleaseError(msg); };

// ---------------------------------------------------------------- keys

/** SHA-256 hex of a public key's DER SubjectPublicKeyInfo: the manifest's key_id. */
export function keyId(publicKey) {
  return createHash('sha256').update(publicKey.export({ type: 'spki', format: 'der' })).digest('hex');
}

function loadPublic(path) {
  if (!existsSync(path)) fail(`public key not found: ${path}`);
  const text = readFileSync(path, 'utf8');
  if (/PRIVATE KEY-----/.test(text)) fail(`${path} contains a PRIVATE key. Only the public key may be used here.`);
  let k;
  try { k = createPublicKey(text); } catch { fail(`${path} is not a PEM public key`); }
  if (k.asymmetricKeyType !== 'rsa') fail(`${path}: the launcher only verifies RSA keys`);
  return k;
}

/** The production public keys committed in launcher/keys/: [{path, key, id}]. */
export function committedKeys() {
  return KEY_FILES.filter(existsSync).map((p) => { const key = loadPublic(p); return { path: p, key, id: keyId(key) }; });
}

function insideRepo(p) {
  let real = resolve(p);
  try { real = realpathSync(real); } catch { try { real = join(realpathSync(dirname(real)), basename(real)); } catch { /* new path */ } }
  let root = REPO;
  try { root = realpathSync(REPO); } catch { /* */ }
  const rel = relative(root, real);
  return rel === '' || (!rel.startsWith('..') && !isAbsolute(rel));
}

async function passphrase(opts, confirm) {
  if (opts['passphrase-env']) {
    const v = process.env[opts['passphrase-env']];
    if (!v) fail(`environment variable ${opts['passphrase-env']} is empty or not set`);
    return v;
  }
  if (!process.stdin.isTTY) fail('no terminal to ask for the passphrase; use --passphrase-env NAME');
  const ask = (q) => new Promise((res, rej) => {
    process.stderr.write(q);
    const s = process.stdin; let buf = '';
    s.setRawMode(true); s.resume(); s.setEncoding('utf8');
    const on = (ch) => {
      for (const c of ch) {
        if (c === '\r' || c === '\n') { s.setRawMode(false); s.pause(); s.off('data', on); process.stderr.write('\n'); return res(buf); }
        if (c === '\u0003') { s.setRawMode(false); s.pause(); s.off('data', on); process.stderr.write('\n'); return rej(new ReleaseError('cancelled')); }
        if (c === '\u0008' || c === '\u007f') buf = buf.slice(0, -1); else buf += c;
      }
    };
    s.on('data', on);
  });
  const p = await ask('Passphrase (not shown): ');
  if (confirm) {
    if (p.length < 12) fail('the passphrase must be at least 12 characters');
    if ((await ask('Same passphrase again: ')) !== p) fail('the two passphrases differ');
  }
  return p;
}

export async function genkey(opts) {
  const dir = opts['out-dir'] || fail('genkey needs --out-dir <folder outside the repository>');
  if (insideRepo(dir)) fail(`refusing to write a private key inside the repository (${dir}). Choose a folder outside it.`);
  const priv = join(dir, 'last-light-release-private.pem');
  const pub = join(dir, 'last-light-release-public.pem');
  for (const f of [priv, pub]) if (existsSync(f)) fail(`${f} already exists; refusing to overwrite a key`);
  const pass = await passphrase(opts, true);
  const bits = Number(opts.bits || MIN_BITS);
  if (!(bits >= MIN_BITS)) fail(`keys must be at least ${MIN_BITS} bits`);
  const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: bits, publicExponent: 0x10001 });
  mkdirSync(dir, { recursive: true });
  writeFileSync(priv, privateKey.export({ type: 'pkcs8', format: 'pem', cipher: 'aes-256-cbc', passphrase: pass }), { mode: 0o600, flag: 'wx' });
  writeFileSync(pub, publicKey.export({ type: 'spki', format: 'pem' }), { flag: 'wx' });
  return { private: priv, public: pub, key_id: keyId(publicKey), bits };
}

export function keyinfo(opts) {
  const k = loadPublic(opts.public || fail('keyinfo needs --public <public.pem>'));
  const id = keyId(k);
  const committed = committedKeys().find((c) => c.id === id);
  return { key_id: id, bits: k.asymmetricKeyDetails.modulusLength, committed: committed ? relative(REPO, committed.path) : null };
}

/** Opens a private key with its passphrase (e.g. a backup copy) and reports only its key_id. */
export async function checkKey(opts) {
  const keyPath = opts.key || fail('check-key needs --key <private key file>');
  if (!existsSync(keyPath)) fail(`private key not found: ${keyPath}`);
  if (insideRepo(keyPath)) fail(`refusing a private key stored inside the repository (${keyPath}). Move it out, and never commit it.`);
  const pem = readFileSync(keyPath, 'utf8');
  if (!/-----BEGIN (ENCRYPTED |RSA )?PRIVATE KEY-----/.test(pem)) fail(`${keyPath} is not a PEM private key`);
  const encrypted = /-----BEGIN ENCRYPTED PRIVATE KEY-----|Proc-Type: 4,ENCRYPTED/.test(pem);
  let key;
  try { key = createPrivateKey(encrypted ? { key: pem, passphrase: await passphrase(opts, false) } : pem); }
  catch (e) { if (e instanceof ReleaseError) throw e; fail('could not open the private key (wrong passphrase, or not an RSA key)'); }
  if (key.asymmetricKeyType !== 'rsa') fail('the launcher only verifies RSA keys');
  const id = keyId(createPublicKey(key));
  const committed = committedKeys().find((c) => c.id === id);
  return { ok: true, key_id: id, bits: key.asymmetricKeyDetails.modulusLength, encrypted, embedded_in_launcher: committed ? basename(committed.path) : null };
}

export function installPublicKey(opts) {
  const src = opts.public || fail('install-public-key needs --public <public.pem>');
  const k = loadPublic(src);
  const bits = k.asymmetricKeyDetails.modulusLength;
  if (bits < MIN_BITS) fail(`the key is ${bits} bits; production keys must be at least ${MIN_BITS}`);
  const dest = KEY_FILES[opts.next ? 1 : 0];
  const other = committedKeys().find((c) => c.path !== dest && c.id === keyId(k));
  if (other) fail(`that key is already installed as ${basename(other.path)}`);
  writeFileSync(dest, k.export({ type: 'spki', format: 'pem' }));
  writeFileSync(dest.replace(/\.pem$/, '.key_id.txt'), keyId(k) + '\n');
  return { installed: relative(REPO, dest), key_id: keyId(k), bits };
}

// ---------------------------------------------------------------- package

/** FileVersion from the exe's VS_FIXEDFILEINFO, as MAJOR.MINOR.PATCH (as the launcher reads it). */
export function exeVersion(path) {
  const b = readFileSync(path);
  if (b.length < 512 || b.readUInt16LE(0) !== 0x5a4d) return '';
  const pe = b.readUInt32LE(0x3c);
  if (pe <= 0 || pe > b.length - 248 || b.readUInt32LE(pe) !== 0x4550) return '';
  const sections = b.readUInt16LE(pe + 6), optSize = b.readUInt16LE(pe + 20);
  for (let i = 0; i < Math.min(sections, 96); i++) {
    const t = pe + 24 + optSize + i * 40;
    if (b.toString('latin1', t, t + 8).replace(/\0+$/, '') !== '.rsrc') continue;
    const size = b.readUInt32LE(t + 16), at = b.readUInt32LE(t + 20);
    const data = b.subarray(at, at + size);
    const f = data.indexOf(Buffer.from([0xbd, 0x04, 0xef, 0xfe]));
    if (f < 0 || f + 16 > data.length) return '';
    const ms = data.readUInt32LE(f + 8), ls = data.readUInt32LE(f + 12);
    return `${ms >>> 16}.${ms & 0xffff}.${ls >>> 16}`;
  }
  return '';
}

const CRC_TABLE = (() => { const t = new Uint32Array(256); for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; } return t; })();
export function crc32(buf) { let c = 0xffffffff; for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; }

/** A plain, deterministic ZIP (deflate, no data descriptors, no ZIP64, forward slashes, fixed time). */
export function writeZip(entries, released) {
  const [y, m, d] = released.split('-').map(Number);
  const dosDate = ((y - 1980) << 9) | (m << 5) | d, dosTime = 12 << 11;
  const locals = [], central = []; let offset = 0;
  for (const { name, data } of entries) {
    if (!/^[A-Za-z0-9._-]+(\/[A-Za-z0-9._-]+)?$/.test(name)) fail(`bad name in package: ${name}`);
    const comp = deflateRawSync(data, { level: 9 });
    const nameBuf = Buffer.from(name, 'ascii'), crc = crc32(data);
    if (data.length >= 0xffffffff || comp.length >= 0xffffffff) fail(`${name} is too large for a plain ZIP`);
    const lh = Buffer.alloc(30);
    lh.writeUInt32LE(0x04034b50, 0); lh.writeUInt16LE(20, 4); lh.writeUInt16LE(0, 6); lh.writeUInt16LE(8, 8);
    lh.writeUInt16LE(dosTime, 10); lh.writeUInt16LE(dosDate, 12); lh.writeUInt32LE(crc, 14);
    lh.writeUInt32LE(comp.length, 18); lh.writeUInt32LE(data.length, 22); lh.writeUInt16LE(nameBuf.length, 26); lh.writeUInt16LE(0, 28);
    const ch = Buffer.alloc(46);
    ch.writeUInt32LE(0x02014b50, 0); ch.writeUInt16LE(20, 4); ch.writeUInt16LE(20, 6); ch.writeUInt16LE(0, 8); ch.writeUInt16LE(8, 10);
    ch.writeUInt16LE(dosTime, 12); ch.writeUInt16LE(dosDate, 14); ch.writeUInt32LE(crc, 16); ch.writeUInt32LE(comp.length, 20);
    ch.writeUInt32LE(data.length, 24); ch.writeUInt16LE(nameBuf.length, 28); ch.writeUInt32LE(offset, 42);
    locals.push(lh, nameBuf, comp); central.push(ch, nameBuf);
    offset += 30 + nameBuf.length + comp.length;
  }
  const cd = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(entries.length, 8); end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(cd.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...locals, cd, end]);
}

const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');

export function pack(opts) {
  const version = opts.version || fail('package needs --version MAJOR.MINOR.PATCH');
  if (!VERSION.test(version)) fail('--version must be MAJOR.MINOR.PATCH');
  const minLauncher = opts['min-launcher'] || '0.1.0';
  if (!VERSION.test(minLauncher)) fail('--min-launcher must be MAJOR.MINOR.PATCH');
  const channel = opts.channel || 'stable';
  if (!/^[a-z0-9-]{1,32}$/.test(channel)) fail('--channel: lowercase letters, digits and dashes');
  const released = opts.released || new Date().toISOString().slice(0, 10);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(released)) fail('--released must be YYYY-MM-DD');
  const gameDir = opts['game-dir'] || fail('package needs --game-dir (the folder with LastLight.exe and LastLight.pck)');
  const out = opts.out || fail('package needs --out <folder>');
  const notes = readFileSync(opts.notes || fail('package needs --notes <text file>'), 'utf8').replace(/\r\n/g, '\n').trim();
  if (notes.length > 4000) fail('release notes: at most 4000 characters');
  let base = opts['base-url'];
  if (base) {
    base = base.replace(/\/+$/, '');
    let u; try { u = new URL(base); } catch { fail('--base-url is not a URL'); }
    if (u.protocol !== 'https:' || u.username || u.password || u.search || u.hash) fail('--base-url must be a plain https:// address');
  } else {
    base = `https://${PLACEHOLDER_HOST}/last-light/windows/${channel}`;   // never served; sign --production refuses it
  }
  const files = ['LastLight.exe', 'LastLight.pck'].map((f) => {
    const p = join(gameDir, f);
    if (!existsSync(p)) fail(`missing ${p}`);
    return { path: f, data: readFileSync(p) };
  });
  const exeV = exeVersion(join(gameDir, 'LastLight.exe'));
  if (exeV !== version) fail(`LastLight.exe says version "${exeV || 'none'}", not ${version}. Rebuild the game with that version first.`);
  const top = `LastLight-${version}-windows-x86_64`;
  const readme = Buffer.from(`Last Light ${version} (Windows x86_64)\r\nInstalled by the Last Light launcher. Released ${released}.\r\n`, 'ascii');
  const zip = writeZip([...files.map((f) => ({ name: `${top}/${f.path}`, data: f.data })), { name: `${top}/README.txt`, data: readme }], released);
  const zipName = `${top}.zip`;
  mkdirSync(out, { recursive: true });
  writeFileSync(join(out, zipName), zip);
  const manifest = {
    schema: 1, product: 'last-light', channel, platform: 'windows-x86_64', version, released, min_launcher: minLauncher, notes,
    package: { url: `${base}/${version}/${zipName}`, size: zip.length, sha256: sha256(zip) },
    files: files.map((f) => ({ path: f.path, size: f.data.length, sha256: sha256(f.data) })),
  };
  writeFileSync(join(out, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
  writeFileSync(join(out, 'SHA256SUMS'), [[manifest.package.sha256, zipName], ...manifest.files.map((f) => [f.sha256, f.path])].map(([h, n]) => `${h}  ${n}`).join('\n') + '\n');
  return { zip: join(out, zipName), size: zip.length, sha256: manifest.package.sha256, manifest: join(out, 'manifest.json'), placeholder_url: !opts['base-url'] };
}

// ---------------------------------------------------------------- sign / verify

export async function signManifest(opts) {
  const mode = opts.production ? 'production' : opts.test ? 'test' : fail('sign needs --production or --test');
  if (opts.production && opts.test) fail('choose one of --production and --test');
  const mpath = opts.manifest || fail('sign needs --manifest <manifest.json>');
  const keyPath = opts.key || fail('sign needs --key <private key file>; there is no default key');
  if (!existsSync(keyPath)) fail(`private key not found: ${keyPath}`);
  if (insideRepo(keyPath)) fail(`refusing a private key stored inside the repository (${keyPath}). Keep it outside, and never commit it.`);
  const pem = readFileSync(keyPath, 'utf8');
  if (!/-----BEGIN (ENCRYPTED |RSA )?PRIVATE KEY-----/.test(pem)) fail(`${keyPath} is not a PEM private key`);
  const encrypted = /-----BEGIN ENCRYPTED PRIVATE KEY-----|Proc-Type: 4,ENCRYPTED/.test(pem);
  if (mode === 'production' && !encrypted) fail('production keys must be passphrase-protected (an ENCRYPTED PRIVATE KEY)');
  let key;
  try { key = createPrivateKey(encrypted ? { key: pem, passphrase: await passphrase(opts, false) } : pem); }
  catch (e) { if (e instanceof ReleaseError) throw e; fail('could not open the private key (wrong passphrase, or not an RSA key)'); }
  if (key.asymmetricKeyType !== 'rsa') fail('the launcher only verifies RSA keys');
  const pub = createPublicKey(key);
  const id = keyId(pub);
  const committed = committedKeys();
  let m;
  try { m = JSON.parse(readFileSync(mpath, 'utf8')); } catch { fail(`${mpath} is not valid JSON`); }
  if (m.schema !== 1 || m.product !== 'last-light' || !m.package || !Array.isArray(m.files)) fail(`${mpath} is not a Last Light manifest`);
  if (mode === 'production') {
    if (key.asymmetricKeyDetails.modulusLength < MIN_BITS) fail(`production keys must be at least ${MIN_BITS} bits`);
    if (!committed.some((c) => c.id === id)) fail(`this key (key_id ${id}) is not one of the launcher's production keys in launcher/keys/. Refusing to sign.`);
    let u; try { u = new URL(m.package.url); } catch { fail('package.url is not a URL'); }
    if (u.protocol !== 'https:') fail('package.url must be https:// for a production release');
    if (u.hostname.endsWith('.invalid')) fail(`package.url still uses the placeholder host ${u.hostname}; package again with --base-url`);
  } else if (committed.some((c) => c.id === id)) {
    fail('that is a PRODUCTION key; test manifests must be signed with a separate test key');
  }
  delete m.signing;
  m.signing = { environment: mode, key_id: id };
  const bytes = Buffer.from(JSON.stringify(m, null, 2) + '\n', 'utf8');
  const sig = rsaSign('sha256', bytes, key).toString('base64');
  // Check at once, as the launcher will: the same bytes, the derived public key,
  // and (production) the committed key file itself.
  const checkKeys = [pub, ...(mode === 'production' ? committed.filter((c) => c.id === id).map((c) => c.key) : [])];
  for (const k of checkKeys) if (!rsaVerify('sha256', bytes, k, Buffer.from(sig, 'base64'))) fail('the new signature did not verify; nothing was written');
  writeFileSync(mpath, bytes);
  writeFileSync(mpath + '.sig', sig + '\n');
  return { manifest: mpath, signature: mpath + '.sig', environment: mode, key_id: id };
}

/** Checks a manifest and its .sig the way a RELEASE launcher does (plus an optional test key, like a debug --dev one). */
export function verifyManifest(opts) {
  const mpath = opts.manifest || fail('verify needs --manifest <manifest.json>');
  const sigPath = opts.sig || mpath + '.sig';
  if (!existsSync(sigPath)) return { ok: false, reason: 'unsigned', detail: `no ${basename(sigPath)}` };
  const bytes = readFileSync(mpath);
  const sig = Buffer.from(readFileSync(sigPath, 'utf8').trim(), 'base64');
  let m; try { m = JSON.parse(bytes.toString('utf8')); } catch { return { ok: false, reason: 'bad_json' }; }
  const s = m.signing;
  if (!s || typeof s !== 'object') return { ok: false, reason: 'unsigned_metadata', detail: 'no "signing" block' };
  if (s.environment === 'production') {
    const k = committedKeys().find((c) => c.id === s.key_id);
    if (!k) return { ok: false, reason: 'unknown_key', key_id: s.key_id };
    return rsaVerify('sha256', bytes, k.key, sig) ? { ok: true, environment: 'production', key_id: s.key_id } : { ok: false, reason: 'bad_signature' };
  }
  if (s.environment === 'test') {
    if (!opts['test-public']) return { ok: false, reason: 'test_signed', detail: 'a release launcher refuses test-signed manifests' };
    const tk = loadPublic(opts['test-public']);
    if (keyId(tk) !== s.key_id) return { ok: false, reason: 'unknown_key' };
    return rsaVerify('sha256', bytes, tk, sig) ? { ok: true, environment: 'test', key_id: s.key_id } : { ok: false, reason: 'bad_signature' };
  }
  return { ok: false, reason: 'bad_environment' };
}

// ---------------------------------------------------------------- secret scan

const SECRET_PATTERNS = [
  ['private key', /-----BEGIN (?:RSA |EC |DSA |ENCRYPTED |OPENSSH )?PRIVATE KEY-----\s*\r?\n(?:Proc-Type[^\n]*\n)?(?:DEK-Info[^\n]*\n)?\s*[A-Za-z0-9+/=]{40,}/],
  ['R2/S3 secret key', /(?:aws_secret_access_key|secret_access_key|R2_SECRET_ACCESS_KEY|AWS_SECRET_ACCESS_KEY)\s*[=:]\s*["']?[A-Za-z0-9/+]{32,}/i],
  ['R2/S3 access key id', /(?:aws_access_key_id|R2_ACCESS_KEY_ID|AWS_ACCESS_KEY_ID)\s*[=:]\s*["']?[A-Za-z0-9]{20,}/i],
  ['Cloudflare API token', /(?:CLOUDFLARE_API_TOKEN|CF_API_TOKEN)\s*[=:]\s*["']?[A-Za-z0-9_-]{30,}/],
];

/** Returns [{file, kind}] for secrets found (never the matched text). */
export function scanForSecrets(paths) {
  const found = [];
  const visit = (p) => {
    let st; try { st = statSync(p); } catch { return; }
    if (st.isDirectory()) { for (const n of readdirSync(p)) if (n !== '.git' && n !== 'node_modules' && n !== '.godot') visit(join(p, n)); return; }
    if (st.size > 256 * 1024 * 1024) return;
    const text = readFileSync(p).toString('latin1');
    for (const [kind, re] of SECRET_PATTERNS) if (re.test(text)) found.push({ file: p, kind });
  };
  for (const p of paths) visit(p);
  return found;
}

export function trackedFiles() {
  return execFileSync('git', ['-C', REPO, 'ls-files', '-z']).toString('utf8').split('\0').filter(Boolean).map((f) => join(REPO, f));
}

// ---------------------------------------------------------------- command line

function parseArgs(argv) {
  const opts = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('--')) { opts._.push(a); continue; }
    const k = a.slice(2);
    if (['production', 'test', 'next', 'tracked', 'json'].includes(k)) opts[k] = true;
    else { if (i + 1 >= argv.length) fail(`--${k} needs a value`); opts[k] = argv[++i]; }
  }
  return opts;
}

async function main() {
  const [cmd, ...rest] = process.argv.slice(2);
  const opts = parseArgs(rest);
  let r;
  switch (cmd) {
    case 'genkey': r = await genkey(opts); break;
    case 'keyinfo': r = keyinfo(opts); break;
    case 'check-key': r = await checkKey(opts); break;
    case 'install-public-key': r = installPublicKey(opts); break;
    case 'package': r = pack(opts); break;
    case 'sign': r = await signManifest(opts); break;
    case 'verify': r = verifyManifest(opts); break;
    case 'scan': {
      const paths = [...(opts.tracked ? trackedFiles() : []), ...opts._];
      if (!paths.length) fail('scan needs --tracked and/or paths');
      const f = scanForSecrets(paths);
      r = { scanned: paths.length, found: f.map((x) => ({ file: relative(process.cwd(), x.file), kind: x.kind })) };
      console.log(JSON.stringify(r, null, 2));
      process.exit(f.length ? 3 : 0);
    }
    default:
      console.error('usage: release.mjs genkey|keyinfo|check-key|install-public-key|package|sign|verify|scan [options]  (see the top of this file)');
      process.exit(2);
  }
  console.log(JSON.stringify(r, null, 2));
  if (cmd === 'verify' && !r.ok) process.exit(4);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((e) => { console.error(e instanceof ReleaseError ? `error: ${e.message}` : `error: ${e.message.split('\n')[0]}`); process.exit(1); });
}
