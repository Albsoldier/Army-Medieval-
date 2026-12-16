// Tests for tools/release/release.mjs, with disposable keys only (made here, in a
// scratch folder outside the repository, and deleted afterwards).
//   node --test tools/release/release.test.mjs
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, rmSync, copyFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, basename } from 'node:path';
import { generateKeyPairSync, createPublicKey } from 'node:crypto';
import { execFileSync, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const SCRATCH = mkdtempSync(join(tmpdir(), 'll-release-test-'));
process.env.LAST_LIGHT_TEST_KEYS_DIR = join(SCRATCH, 'launcher-keys');
mkdirSync(process.env.LAST_LIGHT_TEST_KEYS_DIR);
const R = await import('./release.mjs');
const TOOL = fileURLToPath(new URL('./release.mjs', import.meta.url));
const PASS = 'correct horse battery staple';
const keysDir = join(SCRATCH, 'keys');
const game = join(SCRATCH, 'game');
const notes = join(SCRATCH, 'notes.txt');
let prod, test2, other;

/** A tiny stand-in LastLight.exe: MZ/PE headers and a .rsrc section holding VS_FIXEDFILEINFO. */
function fakeExe(version) {
  const [a, b, c] = version.split('.').map(Number);
  const buf = Buffer.alloc(4096);
  buf.writeUInt16LE(0x5a4d, 0); buf.writeUInt32LE(0x80, 0x3c);
  buf.writeUInt32LE(0x4550, 0x80); buf.writeUInt16LE(1, 0x86); buf.writeUInt16LE(0xf0, 0x94);
  const sec = 0x80 + 24 + 0xf0;
  buf.write('.rsrc', sec, 'latin1'); buf.writeUInt32LE(0x200, sec + 16); buf.writeUInt32LE(0x400, sec + 20);
  const vi = 0x400 + 0x40;
  Buffer.from([0xbd, 0x04, 0xef, 0xfe]).copy(buf, vi);
  buf.writeUInt32LE((a << 16) | b, vi + 8); buf.writeUInt32LE(c << 16, vi + 12);
  return buf;
}

function makeKey(dir, name, { encrypted = true, bits = 3072 } = {}) {
  const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: bits });
  mkdirSync(dir, { recursive: true });
  const priv = join(dir, `${name}-private.pem`), pub = join(dir, `${name}-public.pem`);
  writeFileSync(priv, privateKey.export(encrypted ? { type: 'pkcs8', format: 'pem', cipher: 'aes-256-cbc', passphrase: PASS } : { type: 'pkcs8', format: 'pem' }));
  writeFileSync(pub, publicKey.export({ type: 'spki', format: 'pem' }));
  return { priv, pub, id: R.keyId(publicKey) };
}

function packageTo(out, extra = {}) {
  return R.pack({ version: '0.2.0', 'game-dir': game, notes, out, released: '2027-01-10', ...extra });
}

before(() => {
  process.env.LL_PASS = PASS;
  mkdirSync(game);
  writeFileSync(join(game, 'LastLight.exe'), fakeExe('0.2.0'));
  writeFileSync(join(game, 'LastLight.pck'), Buffer.alloc(200000, 7));
  writeFileSync(notes, 'Better boats.\r\nFewer bugs.\r\n');
  prod = makeKey(keysDir, 'prod');
  test2 = makeKey(keysDir, 'test', { encrypted: false, bits: 2048 });
  other = makeKey(keysDir, 'other');
  R.installPublicKey({ public: prod.pub });
});
after(() => rmSync(SCRATCH, { recursive: true, force: true }));

test('key_id is SHA-256 of the DER public key, the same from the PEM file and from the private key', () => {
  assert.match(prod.id, /^[0-9a-f]{64}$/);
  assert.equal(R.keyinfo({ public: prod.pub }).key_id, prod.id);
  assert.equal(R.keyId(createPublicKey(readFileSync(prod.pub))), prod.id);
  assert.equal(R.keyinfo({ public: prod.pub }).committed !== null, true);
});

test('install-public-key: public keys only, at least 3072 bits', () => {
  assert.throws(() => R.installPublicKey({ public: prod.priv }), /PRIVATE key/);
  assert.throws(() => R.installPublicKey({ public: test2.pub }), /at least 3072/);
  const k = readFileSync(R.KEY_FILES[0], 'utf8');
  assert.match(k, /BEGIN PUBLIC KEY/);
  assert.doesNotMatch(k, /PRIVATE/);
});

test('package: deterministic ZIP, sizes and hashes, placeholder URL, exe version checked', () => {
  const a = packageTo(join(SCRATCH, 'pa'));
  const b = packageTo(join(SCRATCH, 'pb'));
  assert.equal(a.sha256, b.sha256, 'same inputs give the same ZIP');
  assert.equal(a.placeholder_url, true);
  const m = JSON.parse(readFileSync(a.manifest, 'utf8'));
  assert.equal(m.package.url, 'https://downloads.example.invalid/last-light/windows/stable/0.2.0/LastLight-0.2.0-windows-x86_64.zip');
  assert.equal(m.package.size, readFileSync(a.zip).length);
  assert.equal(m.files[1].size, 200000);
  assert.equal(m.notes, 'Better boats.\nFewer bugs.');
  assert.equal(m.signing, undefined);
  assert.match(readFileSync(join(SCRATCH, 'pa', 'SHA256SUMS'), 'utf8'), /LastLight-0\.2\.0-windows-x86_64\.zip/);
  assert.throws(() => packageTo(join(SCRATCH, 'pc'), { version: '0.3.0' }), /says version "0.2.0", not 0.3.0/);
  assert.throws(() => packageTo(join(SCRATCH, 'pc'), { 'base-url': 'http://downloads.example.com/x' }), /https/);
  // The ZIP unpacks with a standard tool to exactly the input files.
  const un = join(SCRATCH, 'unzip');
  const r = spawnSync('python3', ['-I', '-c', 'import zipfile,sys; z=zipfile.ZipFile(sys.argv[1]); print(z.testzip()); z.extractall(sys.argv[2]); print(" ".join(z.namelist()))', a.zip, un], { encoding: 'utf8' });
  if (r.status === 0) {
    assert.match(r.stdout, /^None\n/);
    assert.match(r.stdout, /LastLight-0\.2\.0-windows-x86_64\/LastLight\.exe LastLight-0\.2\.0-windows-x86_64\/LastLight\.pck LastLight-0\.2\.0-windows-x86_64\/README\.txt/);
    assert.deepEqual(readFileSync(join(un, 'LastLight-0.2.0-windows-x86_64', 'LastLight.pck')), readFileSync(join(game, 'LastLight.pck')));
  }
});

test('sign --production: signs, adds the signing block, verifies like a release launcher', async () => {
  const out = join(SCRATCH, 'p1');
  packageTo(out, { 'base-url': 'https://downloads.example.com/last-light/windows/stable/' });
  const r = await R.signManifest({ manifest: join(out, 'manifest.json'), key: prod.priv, production: true, 'passphrase-env': 'LL_PASS' });
  assert.equal(r.key_id, prod.id);
  const m = JSON.parse(readFileSync(join(out, 'manifest.json'), 'utf8'));
  assert.deepEqual(m.signing, { environment: 'production', key_id: prod.id });
  assert.match(readFileSync(join(out, 'manifest.json.sig'), 'utf8'), /^[A-Za-z0-9+/]+=*\n$/);
  assert.deepEqual(R.verifyManifest({ manifest: join(out, 'manifest.json') }), { ok: true, environment: 'production', key_id: prod.id });
  // Signing again replaces the block rather than stacking.
  await R.signManifest({ manifest: join(out, 'manifest.json'), key: prod.priv, production: true, 'passphrase-env': 'LL_PASS' });
  assert.equal(R.verifyManifest({ manifest: join(out, 'manifest.json') }).ok, true);
});

test('sign refuses: no key, missing key, key inside the repo, unencrypted or wrong passphrase, unknown key, placeholder URL', async () => {
  const out = join(SCRATCH, 'p2');
  packageTo(out, { 'base-url': 'https://downloads.example.com/x' });
  const mf = join(out, 'manifest.json');
  const base = { manifest: mf, production: true, 'passphrase-env': 'LL_PASS' };
  await assert.rejects(R.signManifest({ ...base, key: undefined }), /needs --key/);
  await assert.rejects(R.signManifest({ ...base, key: join(SCRATCH, 'nope.pem') }), /not found/);
  const inRepo = join(R.LIGHT, 'tools', 'release', '.tmp-test-key.pem');
  copyFileSync(prod.priv, inRepo);
  try { await assert.rejects(R.signManifest({ ...base, key: inRepo }), /inside the repository/); } finally { rmSync(inRepo); }
  const plain = makeKey(join(SCRATCH, 'k2'), 'plain', { encrypted: false });
  await assert.rejects(R.signManifest({ ...base, key: plain.priv }), /passphrase-protected/);
  process.env.LL_WRONG = 'not the passphrase';
  await assert.rejects(R.signManifest({ ...base, key: prod.priv, 'passphrase-env': 'LL_WRONG' }), /could not open the private key/);
  await assert.rejects(R.signManifest({ ...base, key: prod.priv, 'passphrase-env': 'LL_UNSET_VAR' }), /empty or not set/);
  await assert.rejects(R.signManifest({ ...base, key: other.priv }), /not one of the launcher's production keys/);
  await assert.rejects(R.signManifest({ ...base, key: prod.priv, production: false }), /--production or --test/);
  const ph = join(SCRATCH, 'p3');
  packageTo(ph);
  await assert.rejects(R.signManifest({ ...base, manifest: join(ph, 'manifest.json'), key: prod.priv }), /placeholder host/);
  assert.equal(existsSync(mf + '.sig'), false, 'nothing was written by the failed attempts');
  assert.equal(JSON.parse(readFileSync(mf, 'utf8')).signing, undefined);
});

test('test signatures: allowed only with a test key, and refused by a release launcher', async () => {
  const out = join(SCRATCH, 't1');
  packageTo(out);
  const mf = join(out, 'manifest.json');
  await assert.rejects(R.signManifest({ manifest: mf, key: prod.priv, test: true, 'passphrase-env': 'LL_PASS' }), /PRODUCTION key/);
  const r = await R.signManifest({ manifest: mf, key: test2.priv, test: true });
  assert.equal(r.environment, 'test');
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'test_signed');
  assert.equal(R.verifyManifest({ manifest: mf, 'test-public': test2.pub }).ok, true);
  assert.equal(R.verifyManifest({ manifest: mf, 'test-public': other.pub }).reason, 'unknown_key');
  // Relabelled as production, with a test key's signature: still refused.
  const m = JSON.parse(readFileSync(mf, 'utf8'));
  m.signing.environment = 'production';
  writeFileSync(mf, JSON.stringify(m, null, 2) + '\n');
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'unknown_key');
  m.signing.key_id = prod.id;
  writeFileSync(mf, JSON.stringify(m, null, 2) + '\n');
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'bad_signature');
});

test('tampered and unsigned manifests are refused', async () => {
  const out = join(SCRATCH, 'v1');
  packageTo(out, { 'base-url': 'https://downloads.example.com/x' });
  const mf = join(out, 'manifest.json');
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'unsigned');
  await R.signManifest({ manifest: mf, key: prod.priv, production: true, 'passphrase-env': 'LL_PASS' });
  const good = readFileSync(mf);
  writeFileSync(mf, good.toString('utf8').replace('Better boats.', 'Better boats!'));
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'bad_signature');
  writeFileSync(mf, good.toString('utf8').replace(/"sha256": "[0-9a-f]{4}/, '"sha256": "0000'));
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'bad_signature');
  writeFileSync(mf, Buffer.concat([good, Buffer.from(' ')]));
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'bad_signature', 'even one extra byte');
  writeFileSync(mf, good);
  assert.equal(R.verifyManifest({ manifest: mf }).ok, true);
  const noBlock = JSON.parse(good.toString('utf8')); delete noBlock.signing;
  writeFileSync(mf, JSON.stringify(noBlock, null, 2) + '\n');
  assert.equal(R.verifyManifest({ manifest: mf }).reason, 'unsigned_metadata');
});

test('check-key: opens a (backup) key with its passphrase and reports only its key_id', async () => {
  const r = await R.checkKey({ key: prod.priv, 'passphrase-env': 'LL_PASS' });
  assert.deepEqual(r, { ok: true, key_id: prod.id, bits: 3072, encrypted: true, embedded_in_launcher: 'manifest_public.pem' });
  const backup = join(SCRATCH, 'usb1');
  mkdirSync(backup);
  copyFileSync(prod.priv, join(backup, 'copy.pem'));
  assert.equal((await R.checkKey({ key: join(backup, 'copy.pem'), 'passphrase-env': 'LL_PASS' })).key_id, prod.id);
  process.env.LL_WRONG2 = 'definitely wrong';
  await assert.rejects(R.checkKey({ key: prod.priv, 'passphrase-env': 'LL_WRONG2' }), /could not open the private key/);
  await assert.rejects(R.checkKey({ key: prod.pub, 'passphrase-env': 'LL_PASS' }), /not a PEM private key/);
  const inRepo = join(R.LIGHT, 'tools', 'release', '.tmp-check-key.pem');
  copyFileSync(prod.priv, inRepo);
  try { await assert.rejects(R.checkKey({ key: inRepo, 'passphrase-env': 'LL_PASS' }), /inside the repository/); } finally { rmSync(inRepo); }
});

test('genkey: refuses a folder inside the repo and overwriting; writes an encrypted key', async () => {
  await assert.rejects(R.genkey({ 'out-dir': join(R.LIGHT, 'launcher', 'keys'), 'passphrase-env': 'LL_PASS' }), /inside the repository/);
  await assert.rejects(R.genkey({ 'out-dir': join(R.REPO, 'x'), 'passphrase-env': 'LL_PASS' }), /inside the repository/);
  const dir = join(SCRATCH, 'gen');
  const r = await R.genkey({ 'out-dir': dir, 'passphrase-env': 'LL_PASS' });
  assert.equal(r.bits, 3072);
  assert.match(readFileSync(r.private, 'utf8'), /^-----BEGIN ENCRYPTED PRIVATE KEY-----/);
  assert.equal(R.keyinfo({ public: r.public }).key_id, r.key_id);
  await assert.rejects(R.genkey({ 'out-dir': dir, 'passphrase-env': 'LL_PASS' }), /already exists/);
});

test('command line: errors are short and never print key material or the passphrase', () => {
  const run = (...a) => spawnSync(process.execPath, [TOOL, ...a], { encoding: 'utf8', env: { ...process.env, LL_PASS: PASS, LL_WRONG: 'wrong wrong wrong' } });
  const out = join(SCRATCH, 'c1');
  packageTo(out, { 'base-url': 'https://downloads.example.com/x' });
  const outputs = [];
  for (const args of [
    ['sign', '--manifest', join(out, 'manifest.json'), '--key', prod.priv, '--production', '--passphrase-env', 'LL_WRONG'],
    ['sign', '--manifest', join(out, 'manifest.json'), '--key', join(SCRATCH, 'missing.pem'), '--production'],
    ['sign', '--manifest', join(out, 'manifest.json'), '--key', prod.priv, '--production', '--passphrase-env', 'LL_PASS'],
    ['verify', '--manifest', join(out, 'manifest.json')],
    ['keyinfo', '--public', prod.pub],
    ['check-key', '--key', prod.priv, '--passphrase-env', 'LL_PASS'],
    ['check-key', '--key', prod.priv, '--passphrase-env', 'LL_WRONG'],
  ]) {
    const r = run(...args);
    outputs.push(r.stdout + r.stderr);
  }
  assert.match(outputs[0], /could not open the private key/);
  assert.match(outputs[1], /private key not found/);
  assert.match(outputs[3], /"ok": true/);
  assert.match(outputs[5], /"key_id": "[0-9a-f]{64}"/);
  assert.match(outputs[6], /could not open the private key/);
  const privBody = readFileSync(prod.priv, 'utf8').split('\n')[1];
  for (const o of outputs) {
    assert.doesNotMatch(o, /PRIVATE KEY-----/);
    assert.ok(!o.includes(privBody));
    assert.ok(!o.includes(PASS) && !o.includes('wrong wrong wrong'));
  }
});

test('secret scan finds private keys and R2 credentials, and nothing in generated public files', async () => {
  const d = join(SCRATCH, 'scan');
  mkdirSync(d);
  copyFileSync(prod.priv, join(d, 'leak.pem'));
  // Fake R2/S3 credentials, assembled at run time so this source file never holds a
  // credential-shaped assignment (the repository scan below also covers this file).
  const fakeIdName = ['aws', 'access', 'key', 'id'].join('_');
  const fakeSecretName = ['aws', 'secret', 'access', 'key'].join('_');
  const fakeId = '0123456789abcdef'.repeat(2); // 32 characters
  const fakeSecret = 'aB3/'.repeat(12); // 48 characters
  writeFileSync(join(d, 'creds.ini'), `[r2]\n${fakeIdName} = ${fakeId}\n${fakeSecretName} = ${fakeSecret}\n`);
  writeFileSync(join(d, 'doc.md'), 'Never commit a -----BEGIN PRIVATE KEY----- block. Set R2_SECRET_ACCESS_KEY= in your own shell.\n');
  const kinds = R.scanForSecrets([d]).map((f) => `${basename(f.file)}:${f.kind}`).sort();
  assert.deepEqual(kinds, ['creds.ini:R2/S3 access key id', 'creds.ini:R2/S3 secret key', 'leak.pem:private key']);
  // Generated public artifacts: manifest, signature, sums, ZIP, public key.
  const out = join(SCRATCH, 's1');
  packageTo(out, { 'base-url': 'https://downloads.example.com/x' });
  await R.signManifest({ manifest: join(out, 'manifest.json'), key: prod.priv, production: true, 'passphrase-env': 'LL_PASS' });
  assert.deepEqual(R.scanForSecrets([out, R.KEY_FILES[0]]), []);
});

test('the repository itself holds no private keys or R2/Cloudflare credentials', () => {
  let files;
  try { files = R.trackedFiles(); } catch { return; }   // (not a git checkout)
  assert.deepEqual(R.scanForSecrets(files).map((f) => f.file), []);
});
