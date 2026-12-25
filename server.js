// Lumen: local IPTV player server.
// - Serves the UI
// - Proxies streams and provider API calls (no CORS problems in the browser)
// - Caches channel logos on disk and matches missing logos against the iptv-org open database
// Binds to 127.0.0.1 only. Zero dependencies (Node 18+).

import http from 'node:http';
import { createReadStream } from 'node:fs';
import { stat, mkdir, readFile, writeFile, rename } from 'node:fs/promises';
import { extname, join, normalize, sep } from 'node:path';
import { Readable } from 'node:stream';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import { createGunzip, gzipSync } from 'node:zlib';
import { spawn } from 'node:child_process';

const PORT = Number(process.env.PORT) || 4747;
// Video goes through its own port. A browser opens at most 6 connections to one address, and the page's
// posters, logos and lookups would otherwise queue in front of the next piece of the stream.
const STREAM_PORT = PORT + 1;
const HOST = '127.0.0.1';
const DIR = fileURLToPath(new URL('.', import.meta.url));
const ROOT = join(DIR, 'public');
const CACHE = join(DIR, '.cache');
const IMG_CACHE = join(CACHE, 'img');
const DATA = join(DIR, 'data');
const STATE_FILE = join(DATA, 'lumen.json');
const CONFIG_FILE = join(DIR, 'lumen.config.json');
// IPTV panels often whitelist specific player apps and answer anything else with odd codes (403, 458, 461…).
// Try the common ones in order and remember, per host, which one the provider accepts.
const UAS = [
  ...(process.env.IPTV_UA ? [process.env.IPTV_UA] : []),
  'VLC/3.0.20 LibVLC/3.0.20',
  'IPTVSmartersPro',
  'okhttp/4.12.0',
  'TiviMate/4.7.0 (Linux; Android 12)',
  'Lavf/60.16.100',
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
];
const hostUA = new Map();
const hostOf = (u) => { try { return new URL(u).host; } catch { return ''; } };
const rejected = (s) => s >= 400 && s !== 401 && s !== 404 && s !== 416;
const WEEK = 7 * 864e5;

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.json': 'application/json',
  '.m3u': 'audio/x-mpegurl; charset=utf-8',
};

const crossSite = (req) => req.headers['sec-fetch-site'] === 'cross-site';
const proxify = (u) => '/proxy?url=' + encodeURIComponent(u);
// Text goes out gzipped: reached through a tunnel, everything travels on the home upload.
const wantsGzip = (req) => /\bgzip\b/.test(req?.headers['accept-encoding'] || '');
const send = (res, code, body, type = 'text/plain', extra = {}) => {
  if (body && body.length > 1024 && wantsGzip(res.req)) {
    res.writeHead(code, { 'content-type': type, 'content-encoding': 'gzip', vary: 'accept-encoding', ...extra });
    return res.end(gzipSync(body));
  }
  res.writeHead(code, { 'content-type': type, ...extra });
  res.end(body);
};

// Provider catalogue calls (channel list, categories, account info) are slow and large, and change rarely.
// Keep the last answer and serve it at once, refreshing in the background when it is older than CATALOG_FRESH.
const CATALOG_FRESH = 15 * 60e3;
const catalog = new Map(); // url -> { at, status, type, gz, raw, refreshing }
const isCatalog = (u) => { try { return /\/player_api\.php$/i.test(new URL(u).pathname); } catch { return false; } };

/* ---------------- stream / API proxy ---------------- */

// Rewrite every URI inside an HLS playlist so segments, keys and variants also go through the proxy.
function rewritePlaylist(text, base) {
  return text.split(/\r?\n/).map((line) => {
    const t = line.trim();
    if (!t) return line;
    if (t.startsWith('#')) {
      return line.replace(/URI="([^"]+)"/g, (m, u) => {
        try { return `URI="${proxify(new URL(u, base).href)}"`; } catch { return m; }
      });
    }
    try { return proxify(new URL(t, base).href); } catch { return line; }
  }).join('\n');
}

async function handleProxy(req, res, reqUrl) {
  if (crossSite(req)) return send(res, 403, 'forbidden');
  const target = reqUrl.searchParams.get('url');
  if (!target || !/^https?:\/\//i.test(target)) return send(res, 400, 'Missing or invalid url');
  if (isCatalog(target) && !req.headers.range) return handleCatalog(req, res, target);

  // Abort upstream the moment the browser hangs up (channel switch).
  // IPTV providers often allow 1 connection, so leaking these breaks the next channel.
  const ac = new AbortController();
  res.on('close', () => ac.abort());

  const host = hostOf(target);
  const known = hostUA.get(host);
  const order = known ? [known, ...UAS.filter((u) => u !== known)] : UAS;
  let up;
  try {
    for (let i = 0; i < order.length; i++) {
      const h = { 'User-Agent': order[i], Accept: '*/*' };
      if (req.headers.range) h.Range = req.headers.range;
      up = await fetch(target, { headers: h, redirect: 'follow', signal: ac.signal });
      if (!rejected(up.status)) {
        if (order[i] !== known) { hostUA.set(host, order[i]); if (known || i) console.log(`  ${host}: accepted as "${order[i]}"`); }
        break;
      }
      console.log(`  ${host}: ${up.status} as "${order[i].slice(0, 40)}"${i < order.length - 1 ? ', retrying' : ''}`);
      if (i < order.length - 1) await up.body?.cancel().catch(() => {});
    }
  } catch (e) {
    if (!res.headersSent && !ac.signal.aborted) send(res, 502, 'Upstream error: ' + (e.cause?.code || e.message));
    return;
  }

  const finalUrl = up.url || target;
  const ct = up.headers.get('content-type') || '';
  let path = '';
  try { path = new URL(finalUrl).pathname.toLowerCase(); } catch {}
  const headers = { 'cache-control': 'no-store' };
  const looksHls = !reqUrl.searchParams.has('raw') && (/mpegurl/i.test(ct) || path.endsWith('.m3u8'));

  if (looksHls) {
    let text;
    try { text = await up.text(); } catch { return res.destroy(); }
    const isHls = text.includes('#EXT-X-');
    headers['content-type'] = isHls ? 'application/vnd.apple.mpegurl' : (ct || 'text/plain');
    res.writeHead(up.status, headers);
    return res.end(isHls ? rewritePlaylist(text, finalUrl) : text);
  }

  if (ct) headers['content-type'] = ct;
  for (const k of ['content-length', 'content-range', 'accept-ranges']) { const v = up.headers.get(k); if (v) headers[k] = v; }
  res.writeHead(up.status, headers);
  if (!up.body) return res.end();
  Readable.fromWeb(up.body).on('error', () => res.destroy()).pipe(res);
}

const catalogLoads = new Map();
async function loadCatalog(target) {
  const up = await fetchUA(target, AbortSignal.timeout(90e3));
  const raw = Buffer.from(await up.arrayBuffer());
  const entry = { at: Date.now(), status: up.status, type: up.headers.get('content-type') || 'application/json', raw, gz: gzipSync(raw) };
  if (up.ok && raw.length) catalog.set(target, entry);
  return entry;
}
function getCatalog(target) {
  if (!catalogLoads.has(target)) catalogLoads.set(target, loadCatalog(target).finally(() => catalogLoads.delete(target)));
  return catalogLoads.get(target);
}
async function handleCatalog(req, res, target) {
  let e = catalog.get(target);
  if (!e) {
    try { e = await getCatalog(target); }
    catch (err) { return send(res, 502, 'Upstream error: ' + (err.cause?.code || err.message)); }
  } else if (Date.now() - e.at > CATALOG_FRESH) getCatalog(target).catch(() => {});
  const h = { 'content-type': e.type, 'cache-control': 'no-store' };
  if (wantsGzip(req)) { h['content-encoding'] = 'gzip'; h.vary = 'accept-encoding'; }
  res.writeHead(e.status, h);
  res.end(h['content-encoding'] ? e.gz : e.raw);
}

/* ---------------- logo image cache ---------------- */

const inflight = new Map();
// About a third of provider logo links are dead. Remember those for a while so a page of tiles doesn't refetch them every time.
const IMG_FAIL_MS = 6 * 3600e3;
const imgFailed = new Map();
async function fetchImage(url) {
  const id = createHash('sha1').update(url).digest('hex');
  const file = join(IMG_CACHE, id);
  try {
    const [buf, type] = await Promise.all([readFile(file), readFile(file + '.type', 'utf8')]);
    return { buf, type };
  } catch {}
  if (Date.now() - (imgFailed.get(id) || 0) < IMG_FAIL_MS) throw new Error('failed recently');
  if (inflight.has(id)) return inflight.get(id);
  const p = (async () => {
    const r = await fetch(url, { headers: { 'User-Agent': 'Mozilla/5.0 Lumen/1.0', Accept: 'image/*' }, redirect: 'follow', signal: AbortSignal.timeout(10000) });
    const type = (r.headers.get('content-type') || '').split(';')[0].trim();
    if (!r.ok || !/^image\//i.test(type)) throw new Error('not an image');
    const buf = Buffer.from(await r.arrayBuffer());
    if (buf.length > 3e6) throw new Error('too large');
    await mkdir(IMG_CACHE, { recursive: true });
    await Promise.all([writeFile(file, buf), writeFile(file + '.type', type)]);
    return { buf, type };
  })().catch((e) => { imgFailed.set(id, Date.now()); throw e; }).finally(() => inflight.delete(id));
  inflight.set(id, p);
  return p;
}

async function handleImg(req, res, reqUrl) {
  if (crossSite(req)) return send(res, 403, 'forbidden');
  const url = reqUrl.searchParams.get('url');
  if (!url || !/^https?:\/\//i.test(url)) return send(res, 400, 'bad url');
  try {
    const { buf, type } = await fetchImage(url);
    res.writeHead(200, { 'content-type': type, 'cache-control': 'public, max-age=604800, immutable', 'x-content-type-options': 'nosniff', 'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'" });
    res.end(buf);
  } catch {
    res.writeHead(404, { 'content-type': 'text/plain', 'cache-control': 'public, max-age=21600' });
    res.end('no image');
  }
}

/* ---------------- logo matching (iptv-org database) ---------------- */

const COUNTRY_ALIAS = { GB: 'UK', EN: 'UK', ENG: 'UK', USA: 'US', SP: 'ES', ESP: 'ES', GER: 'DE', DEU: 'DE', FRA: 'FR', ITA: 'IT', POR: 'PT', NOR: 'NO', SWE: 'SE', DEN: 'DK', NL: 'NL', AR: 'AR' };
const QUALITY = /\b(hd|fhd|uhd|sd|hq|lq|4k|8k|hevc|h ?265|h ?264|1080[pi]?|720p?|2160p|50fps|60fps|25fps|raw|vip|backup|bak|multi|multisub|vo|vose|orig|original|live|tv hd)\b/g;

function nameKey(name) {
  let s = String(name || '').normalize('NFKD').replace(/[̀-ͯ]/g, '').toLowerCase();
  let country = null;
  const m = s.match(/^\s*[[(|]?\s*([a-z]{2,3})\s*[\])|:\-•·⋅]+\s*/);
  if (m) { country = m[1].toUpperCase(); s = s.slice(m[0].length); }
  const tail = s.match(/[([]\s*([a-z]{2})\s*[)\]]\s*$/);
  if (!country && tail) country = tail[1].toUpperCase();
  s = s.replace(/\([^)]*\)|\[[^\]]*\]/g, ' ')
    .replace(/&/g, ' and ')
    .replace(/\+/g, ' plus ')
    .replace(QUALITY, ' ')
    .replace(/[^a-z0-9]+/g, '');
  if (country) country = COUNTRY_ALIAS[country] || country;
  return { key: s, country };
}

let logoIndex = null; // Map key -> [[country, url], ...]
let logoIndexPromise = null;

async function buildLogoIndex() {
  const file = join(CACHE, 'logo-index.json');
  try {
    const s = await stat(file);
    if (Date.now() - s.mtimeMs < WEEK) return new Map(JSON.parse(await readFile(file, 'utf8')));
  } catch {}
  console.log('  Downloading channel logo database (iptv-org)…');
  const [channels, logos] = await Promise.all([
    fetch('https://iptv-org.github.io/api/channels.json', { signal: AbortSignal.timeout(60000) }).then((r) => r.json()),
    fetch('https://iptv-org.github.io/api/logos.json', { signal: AbortSignal.timeout(60000) }).then((r) => r.json()),
  ]);
  const best = new Map();
  for (const l of logos) {
    if (!l.url || !l.channel) continue;
    const ratio = l.width && l.height ? l.width / l.height : 1.5;
    const score = (l.feed ? 0 : 100) + (l.in_use ? 50 : 0) + Math.min(l.width || 0, 512) / 8 + (ratio >= 0.9 && ratio <= 3.2 ? 20 : 0) + (l.format === 'PNG' ? 4 : 0);
    const prev = best.get(l.channel);
    if (!prev || score > prev.score) best.set(l.channel, { url: l.url, score });
  }
  const index = new Map();
  for (const c of channels) {
    const logo = best.get(c.id);
    if (!logo || c.closed) continue;
    for (const n of [c.name, ...(c.alt_names || [])]) {
      const { key } = nameKey(n);
      if (key.length < 2) continue;
      const list = index.get(key) || [];
      if (!list.some((x) => x[0] === c.country)) list.push([c.country, logo.url]);
      index.set(key, list);
    }
  }
  await mkdir(CACHE, { recursive: true });
  await writeFile(file, JSON.stringify([...index]));
  console.log(`  Logo database ready (${index.size.toLocaleString()} names)`);
  return index;
}

function matchLogo(name) {
  const { key, country } = nameKey(name);
  if (!key) return null;
  const tries = [key, key + 'tv', key.replace(/^channel/, ''), key.replace(/(tv|channel)$/, ''), key.replace(/english$|international$/, ''), key.replace(/\d+$/, '')]
    .filter((k, i, a) => k.length >= 2 && a.indexOf(k) === i);
  // Pass 1: same country as the channel's prefix (UK:, ES|, [NO] …). Pass 2: any country.
  if (country) {
    for (const k of tries) {
      const hit = (logoIndex.get(k) || []).find((x) => x[0] === country);
      if (hit) return hit[1];
    }
  }
  const INTL = ['US', 'UK', 'INT'];
  for (const k of tries) {
    if (k.length < 3) continue;
    const list = logoIndex.get(k);
    if (!list) continue;
    // Short generic names ("Channel 4", "TV3") collide across countries: only borrow another country's logo when the name is distinctive or unique.
    if (country && k.length < 10 && list.length > 1) continue;
    return (list.find((x) => INTL.includes(x[0])) || list[0])[1];
  }
  return null;
}

async function handleLogos(req, res) {
  if (crossSite(req) || req.method !== 'POST') return send(res, 403, 'forbidden');
  let body = '';
  for await (const chunk of req) { body += chunk; if (body.length > 8e6) return send(res, 413, 'too large'); }
  let names = [];
  try { names = JSON.parse(body).names || []; } catch { return send(res, 400, 'bad json'); }
  try {
    if (!logoIndex) logoIndex = await (logoIndexPromise ||= buildLogoIndex());
  } catch (e) {
    logoIndexPromise = null;
    return send(res, 200, JSON.stringify({ logos: {}, error: 'logo database unavailable' }), 'application/json');
  }
  const out = {};
  for (const n of names) { const u = matchLogo(n); if (u) out[n] = u; }
  send(res, 200, JSON.stringify({ logos: out }), 'application/json');
}

/* ---------------- Team badges (TheSportsDB) ---------------- */
// The free API allows a handful of lookups a minute, so names are looked up one at a time in the
// background and the answers (misses too) are kept on disk. The page asks again for the ones still pending.
const BADGE_FILE = join(CACHE, 'badges.json');
let badges = null;
const badgeQueue = [];
let badgeBusy = false, badgePauseUntil = 0, badgeSaveTimer = null;
const badgeKey = (n) => String(n || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/\s+/g, ' ').trim();
const clubCore = (n) => badgeKey(n).replace(/\b(fc|cf|sc|ac|sl|scu|cd|ud|sv|afc|ssc|as|rc|ca|cp|fk|sk|nk|bk|if|ik|club|clube|de|da|do)\b/g, ' ').replace(/[^\p{L}0-9]+/gu, '');
async function loadBadges() {
  if (badges) return badges;
  try { badges = JSON.parse(await readFile(BADGE_FILE, 'utf8')); } catch { badges = {}; }
  return badges;
}
function saveBadges() {
  clearTimeout(badgeSaveTimer);
  badgeSaveTimer = setTimeout(() => { mkdir(CACHE, { recursive: true }).then(() => writeFile(BADGE_FILE, JSON.stringify(badges))).catch(() => {}); }, 2000);
}
async function sportsDbSearch(q) {
  const r = await fetch('https://www.thesportsdb.com/api/v1/json/123/searchteams.php?t=' + encodeURIComponent(q), { signal: AbortSignal.timeout(12000) });
  const text = await r.text();
  if (!r.ok || !text.startsWith('{')) { const e = new Error('limited'); e.limited = true; throw e; }
  return (JSON.parse(text).teams || []);
}
// Accept a hit only when it really is that club: "Lyon" for "Olympique Lyon", never "Novo Hamburgo" for "Hamburgo".
function pickBadge(name, teams) {
  const core = clubCore(name);
  for (const t of teams) {
    if (!t.strBadge) continue;
    const names = [t.strTeam, ...String(t.strTeamAlternate || '').split(',')].map(clubCore).filter((x) => x.length >= 3);
    if (names.some((x) => x === core || core.includes(x) || (x.includes(core) && core.length >= 5 && x.startsWith(core)))) return t.strBadge;
  }
  return null;
}
async function pumpBadges() {
  if (badgeBusy) return;
  badgeBusy = true;
  try {
    while (badgeQueue.length) {
      const wait = badgePauseUntil - Date.now();
      if (wait > 0) await new Promise((r) => setTimeout(r, wait));
      const name = badgeQueue[0];
      const tries = [...new Set([name, name.replace(/\b(fc|cf|sc|ac|sl|scu|cd|ud|sv|afc|ssc|fk|sk|nk)\b\.?/gi, '').replace(/\s{2,}/g, ' ').trim()])].filter(Boolean);
      let url = null, limited = false;
      for (const q of tries) {
        try { url = pickBadge(name, await sportsDbSearch(q)); } catch (e) { if (e.limited) { limited = true; break; } }
        await new Promise((r) => setTimeout(r, 2500));
        if (url) break;
      }
      if (limited) { badgePauseUntil = Date.now() + 65e3; continue; }
      badgeQueue.shift();
      badges[badgeKey(name)] = { u: url, at: Date.now() };
      saveBadges();
    }
  } finally { badgeBusy = false; }
}
async function handleBadges(req, res) {
  if (crossSite(req) || req.method !== 'POST') return send(res, 403, 'forbidden');
  let body = '';
  for await (const chunk of req) { body += chunk; if (body.length > 2e5) return send(res, 413, 'too large'); }
  let names = [];
  try { names = (JSON.parse(body).names || []).filter((n) => typeof n === 'string' && n.length < 60).slice(0, 400); } catch { return send(res, 400, 'bad json'); }
  await loadBadges();
  const out = {};
  let pending = 0;
  for (const n of names) {
    const hit = badges[badgeKey(n)];
    // Misses are retried after a month: TheSportsDB keeps growing.
    if (hit && (hit.u || Date.now() - hit.at < 30 * 864e5)) { out[n] = hit.u; continue; }
    pending++;
    if (!badgeQueue.includes(n)) badgeQueue.push(n);
  }
  if (pending) pumpBadges();
  send(res, 200, JSON.stringify({ badges: out, pending }), 'application/json');
}

/* ---------------- TV guide: XMLTV files ---------------- */
// Providers publish full schedules as XMLTV (often gzipped, often 50MB+). We stream-parse it once,
// keep a window around now, and cache the result for a few hours.
const EPG_DIR = join(CACHE, 'epg');
const EPG_TTL = 3 * 3600e3;
const epgMem = new Map();
const epgInflight = new Map();
const XML_ENT = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
const xmlText = (s) => String(s || '').replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1').replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, (m, e) =>
  e[0] === '#' ? String.fromCodePoint(e[1].toLowerCase() === 'x' ? parseInt(e.slice(2), 16) : Number(e.slice(1))) : XML_ENT[e.toLowerCase()] ?? m).trim();
function xmltvTime(v) {
  const m = /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?\s*([+-]\d{4})?/.exec(v || '');
  if (!m) return 0;
  let t = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +(m[6] || 0));
  if (m[7]) t -= (m[7][0] === '-' ? -1 : 1) * (Number(m[7].slice(1, 3)) * 60 + Number(m[7].slice(3, 5))) * 60e3;
  return t;
}
async function fetchUA(url, signal) {
  const host = hostOf(url), known = hostUA.get(host);
  const order = known ? [known, ...UAS.filter((u) => u !== known)] : UAS;
  let up;
  for (let i = 0; i < order.length; i++) {
    up = await fetch(url, { headers: { 'User-Agent': order[i], Accept: '*/*' }, redirect: 'follow', signal });
    if (!rejected(up.status)) { hostUA.set(host, order[i]); return up; }
    if (i < order.length - 1) await up.body?.cancel().catch(() => {});
  }
  return up;
}
async function buildEPG(url) {
  const up = await fetchUA(url, AbortSignal.timeout(180e3));
  if (!up.ok || !up.body) throw new Error(`Guide file responded ${up.status}`);
  const it = Readable.fromWeb(up.body)[Symbol.asyncIterator]();
  const first = await it.next();
  if (first.done) throw new Error('Guide file is empty');
  const head = first.value;
  const raw = Readable.from((async function* () { yield head; for (let n = await it.next(); !n.done; n = await it.next()) yield n.value; })());
  const stream = head[0] === 0x1f && head[1] === 0x8b ? raw.pipe(createGunzip()) : raw;
  const now = Date.now(), lo = now - 4 * 3600e3, hi = now + 36 * 3600e3;
  const names = {}, progs = {};
  const dec = new TextDecoder();
  let buf = '', count = 0;
  const reChan = /<channel\b[^>]*?\bid="([^"]*)"[^>]*>([\s\S]*?)<\/channel>/g;
  const reProg = /<programme\b([^>]*)>([\s\S]*?)<\/programme>/g;
  for await (const chunk of stream) {
    buf += dec.decode(chunk, { stream: true });
    let cut = 0, m;
    reChan.lastIndex = 0;
    while ((m = reChan.exec(buf))) {
      cut = Math.max(cut, reChan.lastIndex);
      const list = [];
      m[2].replace(/<display-name[^>]*>([\s\S]*?)<\/display-name>/g, (_, x) => { list.push(xmlText(x)); return ''; });
      names[xmlText(m[1])] = list;
    }
    reProg.lastIndex = 0;
    while ((m = reProg.exec(buf))) {
      cut = Math.max(cut, reProg.lastIndex);
      const a = m[1];
      const start = xmltvTime((/\bstart="([^"]*)"/.exec(a) || [])[1]);
      const stop = xmltvTime((/\bstop="([^"]*)"/.exec(a) || [])[1]);
      if (!start || !stop || stop < lo || start > hi) continue;
      const ch = xmlText((/\bchannel="([^"]*)"/.exec(a) || [])[1]);
      const title = xmlText((/<title[^>]*>([\s\S]*?)<\/title>/.exec(m[2]) || [])[1]);
      if (!ch || !title) continue;
      const desc = xmlText((/<desc[^>]*>([\s\S]*?)<\/desc>/.exec(m[2]) || [])[1]).slice(0, 300);
      (progs[ch] ||= []).push([start, stop, title, desc]);
      count++;
    }
    buf = cut ? buf.slice(cut) : buf.length > 4e6 ? buf.slice(-2e5) : buf;
  }
  for (const k in progs) progs[k].sort((x, y) => x[0] - y[0]);
  return { at: Date.now(), count, names, progs };
}
async function handleEPG(req, res, reqUrl) {
  if (crossSite(req) || !localHost(req)) return send(res, 403, 'forbidden');
  const url = reqUrl.searchParams.get('url');
  if (!url || !/^https?:\/\//i.test(url)) return send(res, 400, 'Missing or invalid url');
  const key = createHash('sha1').update(url).digest('hex');
  const file = join(EPG_DIR, key + '.json');
  let data = epgMem.get(key);
  if (!data || Date.now() - data.at > EPG_TTL) {
    try { const disk = JSON.parse(await readFile(file, 'utf8')); if (Date.now() - disk.at < EPG_TTL) data = disk; } catch {}
  }
  if (!data || Date.now() - data.at > EPG_TTL) {
    try {
      if (!epgInflight.has(key)) epgInflight.set(key, buildEPG(url).finally(() => epgInflight.delete(key)));
      data = await epgInflight.get(key);
      await mkdir(EPG_DIR, { recursive: true });
      await writeFile(file, JSON.stringify(data));
      console.log(`  guide: ${data.count} programmes from ${hostOf(url)}`);
    } catch (e) {
      return send(res, 502, String(e.message || e));
    }
  }
  epgMem.set(key, data);
  send(res, 200, JSON.stringify(data), 'application/json');
}

/* ---------------- TMDB (film and series artwork, ratings) ---------------- */
// The key lives in data/lumen.json. Responses are cached on disk so big libraries stay fast.
const TMDB_DIR = join(CACHE, 'tmdb');
let tmdbKey = { v: '', at: 0 };
async function getTmdbKey() {
  if (Date.now() - tmdbKey.at < 15e3) return tmdbKey.v;
  let v = '';
  try { v = String(JSON.parse(await readFile(CONFIG_FILE, 'utf8'))?.tmdbKey || '').trim(); } catch {}
  if (!v) try { v = String(JSON.parse(await readFile(STATE_FILE, 'utf8'))?.house?.tmdbKey || '').trim(); } catch {}
  tmdbKey = { v, at: Date.now() };
  return v;
}
// The browser keeps TMDB answers for an hour, so reopening Home doesn't redo a couple of hundred lookups.
const TMDB_BROWSER_CACHE = { 'cache-control': 'private, max-age=3600' };
async function handleTmdb(req, res, reqUrl) {
  if (crossSite(req) || !localHost(req)) return send(res, 403, 'forbidden');
  const path = reqUrl.searchParams.get('path') || '';
  if (!/^\/(search\/(movie|tv|person)|trending\/(all|movie|tv)\/(day|week)|(movie|tv)\/\d+(\/images|\/videos|\/credits|\/aggregate_credits|\/recommendations|\/similar)?|person\/\d+(\/combined_credits)?|search\/company|discover\/(movie|tv)|watch\/providers\/(movie|tv)|configuration)$/.test(path)) return send(res, 400, 'bad path');
  const key = reqUrl.searchParams.get('key') || (await getTmdbKey());
  if (!key) return send(res, 401, JSON.stringify({ error: 'no key' }), 'application/json');
  const qs = new URLSearchParams(reqUrl.searchParams);
  qs.delete('path'); qs.delete('key');
  const v4 = key.startsWith('eyJ');
  if (!v4) qs.set('api_key', key);
  const target = `https://api.themoviedb.org/3${path}?${qs}`;
  const hash = createHash('sha1').update(path + '?' + [...qs].filter(([k]) => k !== 'api_key').sort().join('&')).digest('hex');
  const file = join(TMDB_DIR, hash + '.json');
  const ttl = path.startsWith('/trending') ? 6 * 3600e3 : path.startsWith('/search') ? 3 * 864e5 : path.startsWith('/discover') ? 7 * 864e5 : 14 * 864e5;
  if (!reqUrl.searchParams.get('key')) {
    try { const s = await stat(file); if (Date.now() - s.mtimeMs < ttl) return send(res, 200, await readFile(file, 'utf8'), 'application/json', TMDB_BROWSER_CACHE); } catch {}
  }
  try {
    const r = await fetch(target, { headers: v4 ? { Authorization: 'Bearer ' + key, Accept: 'application/json' } : { Accept: 'application/json' }, signal: AbortSignal.timeout(15000) });
    const body = await r.text();
    if (r.ok && !reqUrl.searchParams.get('key')) { await mkdir(TMDB_DIR, { recursive: true }); await writeFile(file, body); }
    send(res, r.status, body, 'application/json', r.ok && !reqUrl.searchParams.get('key') ? TMDB_BROWSER_CACHE : {});
  } catch (e) {
    send(res, 502, JSON.stringify({ error: String(e.message || e) }), 'application/json');
  }
}

/* ---------------- playback reports ---------------- */
// One line per finished playback: device, player, stalls, dropped frames. No titles.
const DIAG_FILE = join(CACHE, 'playback.log');
async function handleDiag(req, res) {
  if (crossSite(req) || req.method !== 'POST') return send(res, 403, 'forbidden');
  let body = '';
  for await (const chunk of req) { body += chunk; if (body.length > 4096) return send(res, 413, 'too large'); }
  let d;
  try { d = JSON.parse(body); } catch { return send(res, 400, 'bad json'); }
  const line = JSON.stringify({ at: new Date().toISOString(), ua: String(req.headers['user-agent'] || '').slice(0, 200), ...d }) + '\n';
  try { await mkdir(CACHE, { recursive: true }); await writeFile(DIAG_FILE, line, { flag: 'a' }); } catch {}
  res.writeHead(204); res.end();
}

/* ---------------- state (profiles, sources, playlists) ---------------- */
// Saved as one JSON file next to the app. Only this machine's own pages may read or write it.
const localHost = (req) => /^(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/.test(req.headers.host || '');
let writeChain = Promise.resolve();

async function handleState(req, res) {
  if (crossSite(req) || !localHost(req)) return send(res, 403, 'forbidden');
  if (req.method === 'GET') {
    try { return send(res, 200, await readFile(STATE_FILE, 'utf8'), 'application/json'); }
    catch { return send(res, 200, 'null', 'application/json'); }
  }
  if (req.method !== 'PUT') return send(res, 405, '');
  if (!String(req.headers['content-type'] || '').startsWith('application/json')) return send(res, 415, 'json only');
  let body = '';
  for await (const chunk of req) { body += chunk; if (body.length > 60e6) return send(res, 413, 'too large'); }
  try { JSON.parse(body); } catch { return send(res, 400, 'bad json'); }
  writeChain = writeChain.then(async () => {
    await mkdir(DATA, { recursive: true });
    const tmp = STATE_FILE + '.tmp';
    await writeFile(tmp, body, { mode: 0o600 });
    await rename(tmp, STATE_FILE);
  });
  try { await writeChain; send(res, 204, ''); }
  catch (e) { writeChain = Promise.resolve(); send(res, 500, String(e.message || e)); }
}

// Your provider, written once by hand in lumen.config.json. Lumen connects to it on every launch.
async function handleConfig(req, res) {
  if (crossSite(req) || !localHost(req)) return send(res, 403, 'forbidden');
  let cfg = {};
  try { cfg = JSON.parse(await readFile(CONFIG_FILE, 'utf8')); }
  catch (e) { if (e.code !== 'ENOENT') return send(res, 200, JSON.stringify({ error: 'lumen.config.json is not valid JSON: ' + e.message }), 'application/json'); }
  send(res, 200, JSON.stringify(cfg), 'application/json');
}

/* ---------------- subtitles (OpenSubtitles) ---------------- */
// Needs "openSubtitlesKey" in lumen.config.json. "openSubtitlesUser" and "openSubtitlesPassword" raise the daily download limit.
const SUBS_DIR = join(CACHE, 'subs');
const OS_API = 'https://api.opensubtitles.com/api/v1';
let osToken = { v: '', at: 0 };
async function osConfig() {
  try { const c = JSON.parse(await readFile(CONFIG_FILE, 'utf8')); return { key: String(c.openSubtitlesKey || '').trim(), user: c.openSubtitlesUser, pass: c.openSubtitlesPassword }; } catch { return { key: '' }; }
}
const osHeaders = (key, token) => ({ 'Api-Key': key, 'User-Agent': 'Lumen v2.0', Accept: 'application/json', 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) });
async function osLogin(cfg) {
  if (!cfg.user || !cfg.pass) return '';
  if (osToken.v && Date.now() - osToken.at < 12 * 3600e3) return osToken.v;
  const r = await fetch(OS_API + '/login', { method: 'POST', headers: osHeaders(cfg.key), body: JSON.stringify({ username: cfg.user, password: cfg.pass }), signal: AbortSignal.timeout(15000) });
  const d = await r.json().catch(() => ({}));
  osToken = { v: d.token || '', at: Date.now() };
  return osToken.v;
}
async function handleSubs(req, res, reqUrl, action) {
  if (crossSite(req) || !localHost(req)) return send(res, 403, 'forbidden');
  const cfg = await osConfig();
  const json = (code, o) => send(res, code, JSON.stringify(o), 'application/json');
  if (action === 'status') return json(200, { search: !!cfg.key });
  if (!cfg.key) return json(401, { error: 'Add an OpenSubtitles API key to lumen.config.json to search for subtitles.' });
  try {
    if (action === 'search') {
      const p = reqUrl.searchParams, qs = new URLSearchParams();
      const lang = (p.get('lang') || 'en').toLowerCase().replace(/[^a-z,-]/g, '');
      qs.set('languages', lang);
      if (p.get('type') === 'episode') {
        if (p.get('tmdb')) qs.set('parent_tmdb_id', p.get('tmdb')); else qs.set('query', p.get('query') || '');
        qs.set('season_number', p.get('season') || '1'); qs.set('episode_number', p.get('episode') || '1'); qs.set('type', 'episode');
      } else {
        if (p.get('tmdb')) qs.set('tmdb_id', p.get('tmdb')); else qs.set('query', p.get('query') || '');
        if (p.get('year') && !p.get('tmdb')) qs.set('year', p.get('year'));
        qs.set('type', 'movie');
      }
      qs.sort();
      const r = await fetch(`${OS_API}/subtitles?${qs}`, { headers: osHeaders(cfg.key), signal: AbortSignal.timeout(15000) });
      const d = await r.json().catch(() => ({}));
      if (!r.ok) return json(r.status, { error: d.message || d.errors?.[0] || `OpenSubtitles answered ${r.status}` });
      const list = (d.data || []).map((x) => {
        const a = x.attributes || {}, f = (a.files || [])[0] || {};
        return { id: f.file_id, name: a.release || f.file_name || '', lang: a.language, downloads: a.download_count || 0, hi: !!a.hearing_impaired, forced: !!a.foreign_parts_only, ai: !!(a.ai_translated || a.machine_translated), trusted: !!a.from_trusted };
      }).filter((x) => x.id);
      return json(200, { results: list });
    }
    if (action === 'file') {
      const id = String(reqUrl.searchParams.get('id') || '').replace(/\D/g, '');
      if (!id) return json(400, { error: 'missing id' });
      const file = join(SUBS_DIR, id + '.vtt');
      try { return send(res, 200, await readFile(file, 'utf8'), 'text/vtt; charset=utf-8'); } catch {}
      const token = await osLogin(cfg).catch(() => '');
      const r = await fetch(OS_API + '/download', { method: 'POST', headers: osHeaders(cfg.key, token), body: JSON.stringify({ file_id: Number(id), sub_format: 'webvtt' }), signal: AbortSignal.timeout(15000) });
      const d = await r.json().catch(() => ({}));
      if (!r.ok || !d.link) return json(r.status === 200 ? 502 : r.status, { error: d.message || `OpenSubtitles answered ${r.status}`, remaining: d.remaining });
      const t = await fetch(d.link, { signal: AbortSignal.timeout(20000) });
      const text = await t.text();
      await mkdir(SUBS_DIR, { recursive: true });
      await writeFile(file, text);
      return send(res, 200, text, 'text/vtt; charset=utf-8');
    }
    return json(404, { error: 'unknown' });
  } catch (e) {
    return json(502, { error: String(e.message || e) });
  }
}

/* ---------------- static ---------------- */

// The browser keeps app files and only asks "changed?" (ETag) on each visit; text is gzipped once and kept in memory.
const COMPRESSIBLE = new Set(['.html', '.js', '.css', '.svg', '.json', '.m3u']);
const gzCache = new Map(); // file -> { tag, gz }
// A CDN in front (Cloudflare, say) can replace "no-cache" with its own browser cache, so a changed app.js wouldn't reach the browser.
// index.html therefore links every script and stylesheet with ?v=<file version>: a new version is a new URL,
// and a versioned URL can be cached for good.
const fileTag = (s) => `${s.size.toString(36)}-${Math.floor(s.mtimeMs).toString(36)}`;
async function versionedIndex(file) {
  const html = await readFile(file, 'utf8');
  const refs = [...new Set([...html.matchAll(/(?:src|href)="\/([^"?#]+\.(?:js|css))"/g)].map((m) => m[1]))];
  const tags = new Map(await Promise.all(refs.map(async (r) => [r, await stat(join(ROOT, r)).then(fileTag, () => '')])));
  return html.replace(/((?:src|href)=")\/([^"?#]+\.(?:js|css))"/g, (m, a, r) => (tags.get(r) ? `${a}/${r}?v=${tags.get(r)}"` : m));
}
async function handleStatic(req, res, pathname, versioned = false) {
  let p = decodeURIComponent(pathname);
  if (p === '/' || p === '') p = '/index.html';
  const file = normalize(join(ROOT, p));
  if (!file.startsWith(ROOT + sep)) return send(res, 403, '');
  try {
    const s = await stat(file);
    if (!s.isFile()) throw new Error();
    const ext = extname(file);
    if (p === '/index.html') return send(res, 200, await versionedIndex(file), MIME['.html'], { 'cache-control': 'no-store' });
    const tag = `"${fileTag(s)}"`;
    const headers = { 'content-type': MIME[ext] || 'application/octet-stream', 'cache-control': versioned ? 'public, max-age=31536000, immutable' : 'no-cache', etag: tag, vary: 'accept-encoding' };
    if (req.headers['if-none-match'] === tag) { res.writeHead(304, headers); return res.end(); }
    if (COMPRESSIBLE.has(ext) && wantsGzip(req)) {
      let c = gzCache.get(file);
      if (!c || c.tag !== tag) { c = { tag, gz: gzipSync(await readFile(file)) }; gzCache.set(file, c); }
      res.writeHead(200, { ...headers, 'content-encoding': 'gzip' });
      return res.end(req.method === 'HEAD' ? undefined : c.gz);
    }
    res.writeHead(200, headers);
    createReadStream(file).pipe(res);
  } catch {
    send(res, 404, 'Not found');
  }
}

// A path like "//x" would be read as a host name by new URL(path, base), so build the URL from a fixed origin.
const parseReq = (req) => { try { return new URL('http://lumen' + (req.url.startsWith('/') ? req.url : '/' + req.url)); } catch { return null; } };

const server = http.createServer((req, res) => {
  // Every route, not only the ones with private data: a web page that points its own domain at 127.0.0.1 (DNS
  // rebinding) would otherwise be "same origin" here and could use /proxy to read the home network.
  if (!localHost(req)) return send(res, 403, 'forbidden');
  const reqUrl = parseReq(req);
  if (!reqUrl) return send(res, 400, 'Bad request');
  switch (reqUrl.pathname) {
    case '/proxy': return handleProxy(req, res, reqUrl);
    case '/img': return handleImg(req, res, reqUrl);
    case '/api/logos': return handleLogos(req, res);
    case '/api/badges': return handleBadges(req, res);
    case '/api/state': return handleState(req, res);
    case '/api/config': return handleConfig(req, res);
    case '/api/diag': return handleDiag(req, res);
    case '/api/subs/status': return handleSubs(req, res, reqUrl, 'status');
    case '/api/subs/search': return handleSubs(req, res, reqUrl, 'search');
    case '/api/subs/file': return handleSubs(req, res, reqUrl, 'file');
    case '/api/epg': return handleEPG(req, res, reqUrl);
    case '/api/tmdb': return handleTmdb(req, res, reqUrl);
  }
  if (req.method !== 'GET' && req.method !== 'HEAD') return send(res, 405, '');
  return handleStatic(req, res, reqUrl.pathname, reqUrl.searchParams.has('v'));
});

const pageOrigin = new RegExp(`^http://(localhost|127\\.0\\.0\\.1|\\[::1\\]):${PORT}$`);
const streamServer = http.createServer((req, res) => {
  if (!localHost(req)) return send(res, 403, 'forbidden');
  const origin = req.headers.origin;
  if (origin && pageOrigin.test(origin)) {
    res.setHeader('access-control-allow-origin', origin);
    res.setHeader('vary', 'origin');
  }
  const reqUrl = parseReq(req);
  if (!reqUrl) return send(res, 400, 'Bad request');
  if (req.method === 'OPTIONS') {
    res.writeHead(204, { 'access-control-allow-methods': 'GET', 'access-control-allow-headers': 'range', 'access-control-max-age': '86400' });
    return res.end();
  }
  if (reqUrl.pathname === '/ping') return send(res, 200, 'ok');
  if (reqUrl.pathname === '/proxy') return handleProxy(req, res, reqUrl);
  send(res, 404, 'Not found');
});
// If the port is taken, video simply shares the main one.
streamServer.on('error', () => {});
streamServer.listen(STREAM_PORT, HOST);

server.listen(PORT, HOST, () => {
  const url = `http://localhost:${PORT}`;
  console.log(`\n  Lumen is running → ${url}\n`);
  if (process.argv.includes('--open') && process.platform === 'darwin') spawn('open', [url], { stdio: 'ignore', detached: true }).unref();
  // Warm the logo database in the background so the first source loads with logos.
  logoIndexPromise = buildLogoIndex().then((i) => (logoIndex = i)).catch(() => { logoIndexPromise = null; });
});
