import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import policy from './policy.mjs';

for (const a of [false, true]) for (const b of [false, true]) for (const c of [false, true]) {
  assert.equal(policy.write(a, b, c), a && b && c);
}
const root = path.dirname(fileURLToPath(import.meta.url));
const sd = fs.mkdtempSync(path.join(os.tmpdir(), 'gen1recomp-install-test-'));
try {
  const app = path.join(sd, 'switch/gen1recomp');
  fs.mkdirSync(path.join(app, 'pokemon-love2d/saves'), {recursive: true});
  fs.writeFileSync(path.join(app, 'gen1recomp.nro'), 'existing different app');
  fs.writeFileSync(path.join(app, 'pokemon-love2d/saves/test.sav'), 'existing save');
  const result = spawnSync(process.execPath, [path.join(root, 'install.mjs'), sd], {encoding: 'utf8'});
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Preserving existing different file/);
  assert.equal(fs.readFileSync(path.join(app, 'gen1recomp.nro'), 'utf8'), 'existing different app');
  assert.equal(fs.readFileSync(path.join(app, 'pokemon-love2d/saves/test.sav'), 'utf8'), 'existing save');
  assert.equal(fs.existsSync(path.join(app, 'game.love')), false, 'preflight must finish before any copy');
  console.log('PASS: generated policy, conflict preflight, existing app and save preservation');
} finally {
  fs.rmSync(sd, {recursive: true, force: true});
}
