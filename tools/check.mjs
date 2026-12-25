#!/usr/bin/env node
// npm test: the web checks. No browser, no provider.
import { readFileSync, readdirSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (p) => readFileSync(join(root, p), 'utf8');
let failed = 0;
const report = (name, err) => { console.log(`${err ? 'FAIL' : 'ok  '} ${name}${err ? '\n' + String(err).trim() : ''}`); if (err) failed++; };

// The page's scripts are classic scripts in one scope: joined in index.html's order, they must parse as one file.
// (Checked one by one, a top-level name declared in two of them passes, and then the second file never loads.)
const html = read('public/index.html');
const scripts = [...html.matchAll(/<script src="\/([^"]+)"/g)].map((m) => m[1]).filter((s) => !s.startsWith('lib/'));
try { new vm.Script(scripts.map((s) => read('public/' + s)).join('\n;\n'), { filename: 'joined.js' }); report(`${scripts.length} web scripts share one scope`); } catch (e) { report('web scripts share one scope', e.stack.split('\n').slice(0, 5).join('\n')); }

// Every script in public/ is on the page.
const missing = readdirSync(join(root, 'public')).filter((f) => f.endsWith('.js') && !scripts.includes(f));
report('every web script is on the page', missing.length && `not in index.html: ${missing.join(', ')}`);

const run = (name, args) => new Promise((done) => {
  const p = spawn(process.execPath, args, { cwd: root });
  let out = '';
  p.stdout.on('data', (d) => (out += d)); p.stderr.on('data', (d) => (out += d));
  p.on('close', (code) => { report(name, code && (out || `exit ${code}`)); done(); });
});
await Promise.all([
  run('server.js parses', ['--check', 'server.js']),
  run('fake-provider.mjs parses', ['--check', 'tools/fake-provider.mjs']),
  run('design tokens are current', ['tools/tokens.mjs', '--check']),
  run('covers are current', ['tools/covers.mjs', '--check']),
]);
process.exit(failed ? 1 : 0);
