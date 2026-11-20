// Copy only this port's verified files; never replace an existing different file.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {execFileSync} from 'node:child_process';
import policy from './policy.mjs';

const root = path.dirname(fileURLToPath(import.meta.url));
const sd = process.argv[2];
if (!sd || !fs.statSync(sd).isDirectory()) throw new Error('Pass the mounted microSD directory');
const allowed = new Set([
  'switch/gen1recomp/gen1recomp.nro',
  'switch/gen1recomp/game.love',
  'switch/gen1recomp/pokemon-love2d/imports/leafgreen-1.1.gba',
]);
const hash = p => crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'dist/install-manifest.json')));
const jobs = Object.entries(manifest).map(([rel, expected]) => {
  if (!allowed.has(rel)) throw new Error(`Not a port file: ${rel}`);
  const source = path.join(root, 'dist/sd', rel), target = path.join(sd, rel);
  const verified = hash(source) === expected;
  if (!verified) throw new Error(`Source checksum mismatch: ${rel}`);
  if (fs.existsSync(target)) {
    if (hash(target) !== expected) throw new Error(`Preserving existing different file: ${target}`);
    return {rel, skip: true};
  }
  if (!policy.write(allowed.has(rel), verified, true)) throw new Error(`Policy rejected ${rel}`);
  return {rel, source, target, expected};
});
for (const job of jobs) {
  if (job.skip) { console.log(`Already verified: ${job.rel}`); continue; }
  fs.mkdirSync(path.dirname(job.target), {recursive: true});
  const pending = job.target + '.uploading';
  if (fs.existsSync(pending)) throw new Error(`Partial upload exists: ${pending}`);
  execFileSync('gio', ['copy', job.source, pending], {stdio: 'inherit'});
  if (hash(pending) !== job.expected) throw new Error(`Card readback mismatch: ${pending}`);
  // Do not replace a file created since preflight; gio copy also refuses an
  // existing destination by default. Publish only after full card readback.
  if (fs.existsSync(job.target)) throw new Error(`Destination appeared: ${job.target}`);
  execFileSync('gio', ['move', '-T', pending, job.target], {stdio: 'inherit'});
  if (hash(job.target) !== job.expected) throw new Error(`Published checksum mismatch: ${job.target}`);
  console.log(`Installed and read back: ${job.rel}`);
}
