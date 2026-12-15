#!/usr/bin/env node
// Last Light launcher (LAST_LIGHT_LAUNCHER_STEP1_REPORT.md): writes the update
// manifest for a release, and optionally signs it. Nothing is uploaded.
//
//   node tools/make_update_manifest.mjs --version 0.2.0 --notes notes.txt \
//     --zip build/LastLight-0.2.0-windows-x86_64.zip --dir build/windows \
//     --base https://<downloads host>/last-light/windows/stable \
//     [--min-launcher 0.1.0] [--released 2027-01-10] [--channel stable] \
//     [--key /path/outside/the/repo/manifest_private.pem] [--out build/manifest]
//
// Writes <out>/manifest.json, and with --key also <out>/manifest.json.sig: an RSA
// PKCS#1 v1.5 signature over SHA-256 of the exact manifest bytes, base64. The
// private key must live outside the repository (never committed, never in CI
// logs); the launcher holds only the public key (launcher/keys/manifest_public.pem).
//   Make a key pair once, offline:
//     openssl genrsa -out manifest_private.pem 3072
//     openssl rsa -in manifest_private.pem -pubout -out launcher/keys/manifest_public.pem
import { createHash, sign, createPrivateKey } from 'node:crypto';
import { readFileSync, writeFileSync, mkdirSync, statSync } from 'node:fs';
import { join, basename } from 'node:path';

const args = {};
for (let i = 2; i < process.argv.length; i += 2) args[process.argv[i].replace(/^--/, '')] = process.argv[i + 1];
const need = (k) => { if (!args[k]) { console.error(`missing --${k}`); process.exit(1); } return args[k]; };
const VERSION = /^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$/;

const version = need('version');
const minLauncher = args['min-launcher'] || '0.1.0';
if (!VERSION.test(version) || !VERSION.test(minLauncher)) { console.error('versions must be MAJOR.MINOR.PATCH'); process.exit(1); }
const base = need('base').replace(/\/$/, '');
if (!base.startsWith('https://')) { console.error('--base must be https://'); process.exit(1); }
const zip = need('zip');
const dir = need('dir');
const notes = readFileSync(need('notes'), 'utf8').replace(/\r\n/g, '\n').trim();
if (notes.length > 4000) { console.error('notes: at most 4000 characters'); process.exit(1); }
const released = args.released || new Date().toISOString().slice(0, 10);
const channel = args.channel || 'stable';

const sha = (p) => createHash('sha256').update(readFileSync(p)).digest('hex');
const manifest = {
  schema: 1,
  product: 'last-light',
  channel,
  platform: 'windows-x86_64',
  version,
  released,
  min_launcher: minLauncher,
  notes,
  package: { url: `${base}/${version}/${basename(zip)}`, size: statSync(zip).size, sha256: sha(zip) },
  files: ['LastLight.exe', 'LastLight.pck'].map((f) => ({ path: f, size: statSync(join(dir, f)).size, sha256: sha(join(dir, f)) })),
};
const out = args.out || 'build/manifest';
mkdirSync(out, { recursive: true });
const bytes = Buffer.from(JSON.stringify(manifest, null, 2) + '\n', 'utf8');
writeFileSync(join(out, 'manifest.json'), bytes);
console.log(`wrote ${join(out, 'manifest.json')} (${bytes.length} bytes)`);
if (args.key) {
  const key = createPrivateKey(readFileSync(args.key));
  const sig = sign('sha256', bytes, key).toString('base64');   // RSA: PKCS#1 v1.5
  writeFileSync(join(out, 'manifest.json.sig'), sig + '\n');
  console.log(`wrote ${join(out, 'manifest.json.sig')} (signed)`);
} else {
  console.log('not signed (no --key)');
}
