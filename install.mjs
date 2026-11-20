// Copy only this port's verified files; never replace an existing different file.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {execFileSync, spawnSync} from 'node:child_process';
import policy from './policy.mjs';

const root = path.dirname(fileURLToPath(import.meta.url));
const sd = process.argv[2];
if (!sd) throw new Error('Pass the mounted microSD directory or mtp:// card URI');
const remote = sd.startsWith('mtp://');
if (!remote && !fs.statSync(sd).isDirectory()) throw new Error('microSD directory missing');
const gio = args => execFileSync('gio', args, {timeout: 120000, maxBuffer: 128 * 1024 * 1024});
const exists = target => {
  if (!remote) return fs.existsSync(target);
  const r = spawnSync('gio', ['info', '-a', 'standard::type', target],
    {encoding: 'utf8', timeout: 15000, env: {...process.env, LC_ALL: 'C'}});
  if (r.status === 0) return true;
  if (!r.error && /does not exist|not found|No such file|Arquivo não encontrado/i.test(r.stderr)) return false;
  throw new Error(`Cannot inspect ${target}: ${r.stderr || r.error}`);
};
const cardHash = target => remote
  ? crypto.createHash('sha256').update(gio(['cat', target])).digest('hex') : hash(target);
const allowed = new Set([
  'switch/gen1recomp/gen1recomp.nro',
  'switch/gen1recomp/game.love',
  'switch/gen1recomp/pokemon-love2d/imports/leafgreen-1.1.gba',
]);
const hash = p => crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'dist/install-manifest.json')));
const jobs = Object.entries(manifest).map(([rel, expected]) => {
  if (!allowed.has(rel)) throw new Error(`Not a port file: ${rel}`);
  const source = path.join(root, 'dist/sd', rel);
  const target = remote ? sd.replace(/\/$/, '') + '/' + rel : path.join(sd, rel);
  const verified = hash(source) === expected;
  if (!verified) throw new Error(`Source checksum mismatch: ${rel}`);
  if (exists(target)) {
    if (cardHash(target) !== expected) throw new Error(`Preserving existing different file: ${target}`);
    return {rel, skip: true};
  }
  if (!policy.write(allowed.has(rel), verified, true)) throw new Error(`Policy rejected ${rel}`);
  return {rel, source, target, expected};
});
for (const job of jobs) {
  if (job.skip) { console.log(`Already verified: ${job.rel}`); continue; }
  if (remote) {
    const parent = job.target.slice(0, job.target.lastIndexOf('/'));
    if (!exists(parent)) gio(['mkdir', '-p', parent]);
  }
  else fs.mkdirSync(path.dirname(job.target), {recursive: true});
  const pending = job.target + '.uploading';
  if (exists(pending)) {
    if (cardHash(pending) !== job.expected) throw new Error(`Incomplete upload preserved: ${pending}`);
    console.log(`Resuming verified upload: ${job.rel}`);
  } else {
    console.log(`Copying: ${job.rel}`);
    gio(['copy', job.source, pending]);
  }
  if (cardHash(pending) !== job.expected) throw new Error(`Card readback mismatch: ${pending}`);
  // Do not replace a file created since preflight; gio copy also refuses an
  // existing destination by default. Publish only after full card readback.
  if (exists(job.target)) throw new Error(`Destination appeared: ${job.target}`);
  gio(['move', '-T', pending, job.target]);
  if (!exists(job.target)) throw new Error(`Published file missing: ${job.target}`);
  console.log(`Installed and read back: ${job.rel}`);
}
