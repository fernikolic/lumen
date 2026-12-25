#!/usr/bin/env node
// Lumen's cover picks: public/covers.json is the one list. The web and the Android app read it as it is;
// this script checks it and writes the copy the Apple TV app compiles in.
//
//   node tools/covers.mjs          check covers.json and write apple/LumenCore/Sources/LumenCore/CuratedCovers.swift
//   node tools/covers.mjs --check  only say whether the Apple TV copy is current (exit 1 when it is stale)
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const src = join(root, 'public/covers.json');
const out = join(root, 'apple/LumenCore/Sources/LumenCore/CuratedCovers.swift');

const doc = JSON.parse(readFileSync(src, 'utf8'));
const picks = doc.picks || {};
const bad = [];
for (const [k, v] of Object.entries(picks)) {
  if (!/^(movie|tv):\d+$/.test(k)) bad.push(`${k}: the key must be movie:<tmdb id> or tv:<tmdb id>`);
  else if (!v || typeof v.p !== 'string' || !/^\/[A-Za-z0-9]+\.(jpg|png)$/.test(v.p)) bad.push(`${k}: p must be a TMDB poster path like /abc123.jpg`);
}
if (bad.length) { console.error('covers.json has problems:\n  ' + bad.join('\n  ')); process.exit(1); }

const esc = (s) => String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"');
const keys = Object.keys(picks).sort();
const swift = `// Generated from public/covers.json by tools/covers.mjs. Don't edit this file: change covers.json and run \`node tools/covers.mjs\`.

/// Lumen's own cover picks (curatedFor() in media.js): a TMDB poster path per title, chosen by eye.
/// A viewer's own choice in Choose a cover wins; then this list; then TMDB's default; then the provider's art.
public enum CuratedCovers {
    /// "movie:<tmdb id>" or "tv:<tmdb id>" to a poster path.
    public static let picks: [String: String] = [
${keys.map((k) => `        "${k}": "${esc(picks[k].p)}",${picks[k].t ? ` // ${String(picks[k].t).replace(/[\r\n]+/g, ' ')}` : ''}`).join('\n')}
    ]
    /// The pick for a title, or nil when the default stands.
    public static func poster(type: String, id: Int) -> String? { picks["\\(type):\\(id)"] }
}
`;

if (process.argv.includes('--check')) {
  const cur = existsSync(out) ? readFileSync(out, 'utf8') : '';
  if (cur !== swift) { console.error('CuratedCovers.swift is out of date: run `node tools/covers.mjs`'); process.exit(1); }
  console.log(`covers are up to date (${keys.length} picks)`);
} else {
  writeFileSync(out, swift);
  console.log(`checked ${keys.length} picks, wrote apple/LumenCore/Sources/LumenCore/CuratedCovers.swift`);
}
