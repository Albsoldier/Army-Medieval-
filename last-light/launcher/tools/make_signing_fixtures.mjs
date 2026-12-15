// Makes the manifests for launcher/tools/signing_test.gd with the real release tool
// (tools/release/release.mjs) and DISPOSABLE keys, all inside <dir> (a scratch
// folder outside the repository, deleted by run_signing_test.sh).
//   node launcher/tools/make_signing_fixtures.mjs <dir>
import { mkdirSync, writeFileSync, readFileSync, copyFileSync } from 'node:fs';
import { join } from 'node:path';
import { generateKeyPairSync, sign } from 'node:crypto';

const dir = process.argv[2];
if (!dir) { console.error('usage: make_signing_fixtures.mjs <dir>'); process.exit(2); }
process.env.LAST_LIGHT_TEST_KEYS_DIR = join(dir, 'launcher-keys');   // "production" keys for this run only
mkdirSync(process.env.LAST_LIGHT_TEST_KEYS_DIR, { recursive: true });
const R = await import('../../tools/release/release.mjs');
const PASS = 'disposable-test-passphrase';
process.env.LL_FIXTURE_PASS = PASS;

function key(name, encrypted, bits) {
  const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: bits });
  writeFileSync(join(dir, `${name}_private.pem`), privateKey.export(encrypted ? { type: 'pkcs8', format: 'pem', cipher: 'aes-256-cbc', passphrase: PASS } : { type: 'pkcs8', format: 'pem' }));
  writeFileSync(join(dir, `${name}_public.pem`), publicKey.export({ type: 'spki', format: 'pem' }));
  return { privateKey, publicKey, priv: join(dir, `${name}_private.pem`), pub: join(dir, `${name}_public.pem`), id: R.keyId(publicKey) };
}
const prod = key('prod', true, 3072);
const next = key('next', true, 3072);
const test = key('test', false, 2048);
const other = key('other', true, 3072);
R.installPublicKey({ public: prod.pub });
R.installPublicKey({ public: next.pub, next: true });

// A stand-in game folder (the exe only needs its version resource).
const game = join(dir, 'game_src');
mkdirSync(game, { recursive: true });
const exe = Buffer.alloc(4096);
exe.writeUInt16LE(0x5a4d, 0); exe.writeUInt32LE(0x80, 0x3c); exe.writeUInt32LE(0x4550, 0x80); exe.writeUInt16LE(1, 0x86); exe.writeUInt16LE(0xf0, 0x94);
const sec = 0x80 + 24 + 0xf0; exe.write('.rsrc', sec, 'latin1'); exe.writeUInt32LE(0x200, sec + 16); exe.writeUInt32LE(0x400, sec + 20);
Buffer.from([0xbd, 0x04, 0xef, 0xfe]).copy(exe, 0x440); exe.writeUInt32LE(0 << 16 | 2, 0x448); exe.writeUInt32LE(0, 0x44c);
writeFileSync(join(game, 'LastLight.exe'), exe);
writeFileSync(join(game, 'LastLight.pck'), Buffer.alloc(5000, 3));
writeFileSync(join(dir, 'notes.txt'), 'Signing test release.\n');

const BASE = 'https://downloads.example.test/last-light/windows/stable';
const made = (name, extra = {}) => {
  const out = join(dir, 'pkg_' + name);
  R.pack({ version: '0.2.0', 'game-dir': game, notes: join(dir, 'notes.txt'), out, released: '2027-01-10', 'base-url': BASE, ...extra });
  const m = join(dir, `${name}.json`);
  copyFileSync(join(out, 'manifest.json'), m);
  return m;
};
const raw = (name, obj, signer) => {   // a hand-made manifest, signed with any key (for attacks the tool refuses to make)
  const bytes = Buffer.from(JSON.stringify(obj, null, 2) + '\n');
  writeFileSync(join(dir, `${name}.json`), bytes);
  if (signer) writeFileSync(join(dir, `${name}.json.sig`), sign('sha256', bytes, signer).toString('base64') + '\n');
};

const sp = { production: true, 'passphrase-env': 'LL_FIXTURE_PASS' };
await R.signManifest({ manifest: made('prod_good'), key: prod.priv, ...sp });
await R.signManifest({ manifest: made('next_good'), key: next.priv, ...sp });
await R.signManifest({ manifest: made('test_good'), key: test.priv, test: true });
made('unsigned');
const tm = made('tampered');
await R.signManifest({ manifest: tm, key: prod.priv, ...sp });
writeFileSync(tm, readFileSync(tm, 'utf8').replace('Signing test release.', 'Signing test release!'));
const base = JSON.parse(readFileSync(join(dir, 'pkg_unsigned', 'manifest.json'), 'utf8'));
raw('no_block', base, prod.privateKey);                                                               // signed, but no "signing" block
raw('other_claims_prod', { ...base, signing: { environment: 'production', key_id: prod.id } }, other.privateKey);
raw('other_own_id', { ...base, signing: { environment: 'production', key_id: other.id } }, other.privateKey);
raw('test_relabelled', { ...base, signing: { environment: 'production', key_id: test.id } }, test.privateKey);
raw('test_claims_prod_id', { ...base, signing: { environment: 'test', key_id: prod.id } }, prod.privateKey);
raw('bad_env', { ...base, signing: { environment: 'staging', key_id: prod.id } }, prod.privateKey);
raw('bad_key_id', { ...base, signing: { environment: 'production', key_id: 'xyz' } }, prod.privateKey);
writeFileSync(join(dir, 'ids.json'), JSON.stringify({ prod: prod.id, next: next.id, test: test.id, other: other.id }));
console.log('fixtures ready');
