'use strict';

/* =========================================================
   Utilities
   ========================================================= */
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
const uid = () => Math.random().toString(36).slice(2, 10);
const fmt = (n) => Number(n || 0).toLocaleString('en-US');
const isMac = /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent);
const MOD = isMac ? '⌘' : 'Ctrl';
const proxy = (url, raw) => `${location.origin}/proxy?${raw ? 'raw=1&' : ''}url=${encodeURIComponent(url)}`;
// Video through the server's second port (see STREAM_PORT in server.js), once it answers.
let streamBase = location.origin;
if (!window.LumenNative && location.port) {
  const base = `${location.protocol}//${location.hostname}:${Number(location.port) + 1}`;
  fetch(base + '/ping', { signal: AbortSignal.timeout(2000) }).then((r) => { if (r.ok) streamBase = base; }).catch(() => {});
}
const streamProxy = (url) => `${streamBase}/proxy?url=${encodeURIComponent(url)}`;
const imgUrl = (u) => '/img?url=' + encodeURIComponent(u);
const hue = (s) => { let h = 0; for (const ch of String(s)) h = (h * 31 + ch.charCodeAt(0)) >>> 0; return h % 360; };
const clock = (t) => new Date(t).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Per-browser conveniences (logo tints, last profile) stay in localStorage.
const LS = {
  get(k, d) { try { const v = localStorage.getItem('lumen:' + k); return v == null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem('lumen:' + k, JSON.stringify(v)); return true; } catch { return false; } },
};
// Everything else is saved to data/lumen.json by the local server.
// house = shared by every profile (provider logins); data[profileId] = that profile's own things.
const HOUSE = new Set(['sources', 'active', 'tmdbKey']);
let DB = { v: 1, house: {}, profiles: [], data: {} };
let PID = null;
let saveTimer = null;
const store = {
  get(k, d) {
    if (k === 'tints') return LS.get(k, d);
    const bag = HOUSE.has(k) ? DB.house : DB.data[PID] || {};
    return bag[k] === undefined ? d : bag[k];
  },
  set(k, v) {
    if (k === 'tints') return LS.set(k, v);
    if (HOUSE.has(k)) DB.house[k] = v;
    else { if (!PID) return false; (DB.data[PID] ||= {})[k] = v; }
    saveDB();
    return true;
  },
};
function saveDB(now) {
  clearTimeout(saveTimer);
  const put = () => fetch('/api/state', { method: 'PUT', headers: { 'content-type': 'application/json' }, body: JSON.stringify(DB) })
    .then((r) => { if (!r.ok) throw new Error(r.status); });
  const later = (ms) => new Promise((r) => setTimeout(r, ms));
  // The app's own server can drop a connection it had kept open (seen on Android TV as the player closed, with the
  // save going through a moment later). Two more tries, each with the state as it is by then, before saying anything.
  const run = () => put().catch(() => later(400).then(put)).catch(() => later(1500).then(put))
    .catch(() => toast('Could not save your changes. Is Lumen still running?', 'error'));
  if (now) return run();
  saveTimer = setTimeout(run, 350);
}
async function loadDB() {
  let db = null;
  try { db = await (await fetch('/api/state', { cache: 'no-store' })).json(); } catch {}
  if (db && Array.isArray(db.profiles)) return { db, fresh: false };
  // First run of this version: bring over what the older browser-only build saved.
  const old = (k, d) => { try { const v = localStorage.getItem('zap:' + k); return v == null ? d : JSON.parse(v); } catch { return d; } };
  const id = uid();
  return { fresh: true, db: {
    v: 1,
    house: { sources: old('sources', []), active: old('active', null) },
    profiles: [{ id, name: 'Me', hue: 28, pin: null }],
    data: { [id]: { favorites: old('favorites', []), hidden: old('hidden', {}), prefs: old('prefs', {}), last: old('last', null), playlists: [] } },
  } };
}

/* =========================================================
   Icons
   ========================================================= */
const ICONS = {
  search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  star: '<path d="M12 2.8l2.8 5.7 6.3.9-4.55 4.43 1.07 6.27L12 17.13l-5.62 2.97 1.07-6.27L2.9 9.4l6.3-.9z"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  tv: '<rect width="20" height="14" x="2" y="7" rx="2"/><path d="m17 2-5 5-5-5"/>',
  settings: '<path d="M20 7h-9"/><path d="M14 17H5"/><circle cx="17" cy="17" r="3"/><circle cx="7" cy="7" r="3"/>',
  keyboard: '<rect width="20" height="14" x="2" y="5" rx="2"/><path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M8 13h.01M12 13h.01M16 13h.01M7 16h10"/>',
  play: '<path d="M7 4.5v15l12.5-7.5z" fill="currentColor"/>',
  pause: '<rect x="6" y="4.5" width="4" height="15" rx="1" fill="currentColor"/><rect x="14" y="4.5" width="4" height="15" rx="1" fill="currentColor"/>',
  volume: '<path d="M11 5 6 9H3v6h3l5 4z"/><path d="M15.5 8.5a5 5 0 0 1 0 7"/><path d="M18.5 5.5a9 9 0 0 1 0 13"/>',
  mute: '<path d="M11 5 6 9H3v6h3l5 4z"/><path d="m22 9-6 6"/><path d="m16 9 6 6"/>',
  pip: '<path d="M21 10V6a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h4"/><rect width="10" height="7" x="12" y="13" rx="2"/>',
  maximize: '<path d="M8 3H5a2 2 0 0 0-2 2v3"/><path d="M21 8V5a2 2 0 0 0-2-2h-3"/><path d="M3 16v3a2 2 0 0 0 2 2h3"/><path d="M16 21h3a2 2 0 0 0 2-2v-3"/>',
  chevUp: '<path d="m18 15-6-6-6 6"/>',
  chevDown: '<path d="m6 9 6 6 6-6"/>',
  chevLeft: '<path d="m15 18-6-6 6-6"/>',
  chevRight: '<path d="m9 18 6-6-6-6"/>',
  arrowLeft: '<path d="M19 12H5"/><path d="m12 19-7-7 7-7"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  x: '<path d="M18 6 6 18M6 6l12 12"/>',
  eyeOff: '<path d="M9.9 4.24A9.1 9.1 0 0 1 12 4c6.5 0 10 8 10 8a17.6 17.6 0 0 1-2.16 3.19"/><path d="M6.6 6.6C3.6 8.6 2 12 2 12s3.5 8 10 8a9.7 9.7 0 0 0 5.4-1.6"/><path d="M14.1 14.1a3 3 0 1 1-4.2-4.2"/><path d="m2 2 20 20"/>',
  refresh: '<path d="M3 12a9 9 0 0 1 15.5-6.2L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-15.5 6.2L3 16"/><path d="M3 21v-5h5"/>',
  alert: '<circle cx="12" cy="12" r="9"/><path d="M12 8v4.5M12 16h.01"/>',
  link: '<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7"/><path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/>',
  server: '<rect width="20" height="8" x="2" y="2" rx="2"/><rect width="20" height="8" x="2" y="14" rx="2"/><path d="M6 6h.01M6 18h.01"/>',
  file: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6"/>',
  upload: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m17 8-5-5-5 5"/><path d="M12 3v12"/>',
  trash: '<path d="M3 6h18"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6"/><path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>',
  check: '<path d="M20 6 9 17l-5-5"/>',
  globe: '<circle cx="12" cy="12" r="10"/><path d="M2 12h20"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/>',
  enter: '<path d="m9 10-5 5 5 5"/><path d="M20 4v7a4 4 0 0 1-4 4H4"/>',
  lock: '<rect width="16" height="11" x="4" y="11" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
  pencil: '<path d="M17 3a2.85 2.85 0 0 1 4 4L7.5 20.5 2 22l1.5-5.5z"/>',
  users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>',
  list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
  listPlus: '<path d="M11 12H3M16 6H3M16 18H3M18 9v6M21 12h-6"/>',
  more: '<circle cx="5" cy="12" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="19" cy="12" r="1.3" fill="currentColor"/>',
  calendar: '<rect width="18" height="18" x="3" y="4" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>',
  rewind: '<path d="M3 12a9 9 0 1 0 3-6.7"/><path d="M3 4v4h4"/><path d="M10 9.5v5M13 10.5a1.5 1.5 0 0 1 3 0v3a1.5 1.5 0 0 1-3 0z"/>',
  forward: '<path d="M21 12a9 9 0 1 1-3-6.7"/><path d="M21 4v4h-4"/><path d="M8 9.5v5M11 10.5a1.5 1.5 0 0 1 3 0v3a1.5 1.5 0 0 1-3 0z"/>',
  film: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18M17 3v18M3 8h4M3 16h4M17 8h4M17 16h4M3 12h18"/>',
  cc: '<rect x="2.5" y="5" width="19" height="14" rx="3"/><path d="M10 10.2a2.3 2.3 0 1 0 0 3.6M16.5 10.2a2.3 2.3 0 1 0 0 3.6"/>',
  skipBack: '<path d="M19 4.5v15L9 12z" fill="currentColor"/><path d="M5 5v14"/>',
  episodes: '<path d="M12 12H3"/><path d="M16 6H3"/><path d="M12 18H3"/><path d="m16 12 5 3-5 3v-6Z"/>',
  airplay: '<path d="M5 17H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-1"/><path d="m12 15 5 6H7Z"/>',
  skip: '<path d="M5 4.5v15l10-7.5z" fill="currentColor"/><path d="M19 5v14"/>',
  grid: '<rect width="7" height="7" x="3" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="3" rx="1.5"/><rect width="7" height="7" x="3" y="14" rx="1.5"/><rect width="7" height="7" x="14" y="14" rx="1.5"/>',
};
const I = (n, cls = '') => `<svg class="i ${cls}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICONS[n] || ''}</svg>`;
const starIcon = (on) => (on ? I('star', 'fill') : I('star'));

/* =========================================================
   State
   ========================================================= */
const S = {
  sources: [],
  activeId: null,
  favorites: [],
  hidden: {},
  playlists: [],
  plId: null,
  prefs: { format: 'hls', volume: 0.9, muted: false },
  page: 'home',
  chip: null,
  filter: '',
  channels: [],
  byKey: new Map(),
  groups: [],
  account: null,
  current: null,
  previous: null,
  zapList: [],
  loading: false,
  loadError: null,
  engineType: null,
  mode: 'hero',
};
let favSet = new Set(S.favorites);
const activeSource = () => S.sources.find((s) => s.id === S.activeId) || null;
// What the person hid by hand. hiddenSet() adds every group from a country they didn't pick.
const baseHidden = () => new Set(S.hidden[S.activeId] || []);
// Adult groups stay out of Live TV, Home rows, the guide and zapping. Search in the laptop browser
// still finds them (never in the TV app, never on a Kids profile).
const ADULT_RE = /adult|xxx|18\+/i;
const hiddenSet = () => { const h = baseHidden(); if (typeof countryHidden === 'function') for (const g of countryHidden()) h.add(g); for (const g of S.groups || []) if (ADULT_RE.test(g.name)) h.add(g.name); return h; };
const visibleChannels = () => { const h = hiddenSet(); return h.size ? S.channels.filter((c) => !h.has(c.group)) : S.channels; };
const adultSearch = () => !window.LumenNative && !curProfile()?.kids;
const searchableChannels = () => { const h = hiddenSet(); const kids = !adultSearch(); return S.channels.filter((c) => !h.has(c.group) || (!kids && ADULT_RE.test(c.group) && !baseHidden().has(c.group))); };
const favList = () => S.favorites.map((k) => S.byKey.get(k)).filter(Boolean);
const groupList = (g) => S.channels.filter((c) => c.group === g);
const curProfile = () => DB.profiles.find((p) => p.id === PID) || null;
const plList = (pl) => (pl ? pl.keys.map((k) => S.byKey.get(k)).filter(Boolean) : []);
function loadProfileState() {
  S.sources = store.get('sources', []);
  S.activeId = store.get('active', null);
  S.favorites = store.get('favorites', []);
  // Lumen keeps where you got to in films and series (progress, eps) and nothing else. Clear the old list of recent channels.
  if (store.get('recents', null) !== null) store.set('recents', undefined);
  S.hidden = store.get('hidden', {});
  S.playlists = store.get('playlists', []);
  S.prefs = Object.assign({ format: 'hls', volume: 0.9, muted: false }, store.get('prefs', {}));
  favSet = new Set(S.favorites);
}

/* =========================================================
   Sources: Xtream Codes + M3U
   ========================================================= */
function normServer(s) {
  s = String(s || '').trim();
  if (!s) throw new Error('Enter the server address your provider gave you');
  if (!/^https?:\/\//i.test(s)) s = 'http://' + s;
  const u = new URL(s);
  return u.origin + u.pathname.replace(/\/(player_api|get|xmltv|panel_api)\.php$/i, '').replace(/\/+$/, '');
}
function xtreamFromUrl(url) {
  try {
    const u = new URL(url);
    const username = u.searchParams.get('username');
    const password = u.searchParams.get('password');
    if (username && password && /\/(get|player_api)\.php$/i.test(u.pathname)) return { server: normServer(u.origin + u.pathname), username, password };
  } catch {}
  return null;
}
async function fetchText(url) {
  const r = await fetch(url.startsWith('/') ? url : proxy(url, true));
  if (!r.ok) {
    const body = await r.text().catch(() => '');
    if (r.status === 502) throw new Error(body || 'Could not reach the server');
    // Some panels answer a wrong login with 511 or 512 instead of 401.
    if (r.status === 401 || ((r.status === 511 || r.status === 512) && /[?&]password=/.test(url))) throw new Error('Login failed. Check the username and password.');
    if (r.status === 404) throw new Error('Server not found at that address. Check the URL and port.');
    throw new Error(`Your provider refused the connection (code ${r.status}). This usually means it only allows certain apps, or it blocks your IP or VPN. Check that your subscription is active and try again with any VPN turned off.`);
  }
  return r.text();
}
// A load error in words a viewer can act on. A connection failure arrives as a browser or Java exception, on
// Android with the provider's address and port in it; that text never reaches the screen. Other errors keep their own words.
const NO_ANSWER = 'Your provider did not answer. Check the internet connection on this device, then try again.';
function plainError(msg) {
  const m = String(msg || '');
  return /failed to connect|timed? ?out|timeout|Failed to fetch|NetworkError|Load failed|ECONN|ENOTFOUND|EAI_AGAIN|EHOSTUNREACH|ENETUNREACH|Unable to resolve host|No address associated|unreachable|after \d+ ?ms/i.test(m) ? NO_ANSWER : m;
}
async function fetchJSON(url) {
  const t = await fetchText(url);
  try { return JSON.parse(t); } catch { throw new Error('Unexpected response from server (not JSON)'); }
}
function xUrl(src, params = {}) {
  const u = new URL(src.server + '/player_api.php');
  u.searchParams.set('username', src.username);
  u.searchParams.set('password', src.password);
  for (const k in params) u.searchParams.set(k, params[k]);
  return u.href;
}
const liveUrl = (src, id, ext) => `${src.server}/live/${encodeURIComponent(src.username)}/${encodeURIComponent(src.password)}/${id}.${ext}`;

function mkChannel(c) {
  c.name = String(c.name || 'Untitled').trim();
  c.group = String(c.group || 'Uncategorized').trim() || 'Uncategorized';
  c.lc = norm(c.name);
  // LyngSat answers a hotlinked logo with its own watermark: treat those as no logo, so the open logo database gets asked.
  c.logo = /^https?:\/\//i.test(c.logo || '') && !/^https?:\/\/([^/]*\.)?lyngsat\.com(\/|$)/i.test(c.logo) ? c.logo : '';
  return c;
}

async function loadXtream(src) {
  const info = await fetchJSON(xUrl(src));
  const ui = info && info.user_info;
  if (!ui || Number(ui.auth) === 0) throw new Error('Login failed. Check the server, username and password.');
  if (ui.status && !/active/i.test(ui.status)) throw new Error(`Account status: ${ui.status}`);
  const [cats, streams] = await Promise.all([fetchJSON(xUrl(src, { action: 'get_live_categories' })), fetchJSON(xUrl(src, { action: 'get_live_streams' }))]);
  const catList = Array.isArray(cats) ? cats : [];
  const catName = new Map(catList.map((c) => [String(c.category_id), c.category_name]));
  const channels = (Array.isArray(streams) ? streams : []).map((s, i) => mkChannel({
    key: `${src.id}:${s.stream_id}`, num: Number(s.num) || i + 1, name: s.name, logo: s.stream_icon,
    group: catName.get(String(s.category_id)), streamId: s.stream_id, epgId: s.epg_channel_id || '',
  }));
  return {
    channels,
    epgUrls: [`${src.server}/xmltv.php?username=${encodeURIComponent(src.username)}&password=${encodeURIComponent(src.password)}`],
    order: catList.map((c) => String(c.category_name).trim()),
    account: {
      expires: ui.exp_date ? Number(ui.exp_date) * 1000 : null, maxConnections: ui.max_connections, active: ui.active_cons,
      status: ui.status, formats: Array.isArray(ui.allowed_output_formats) ? ui.allowed_output_formats : [],
    },
  };
}

function parseM3U(text, src) {
  if (!/#EXTM3U/i.test(text) && !/#EXTINF/i.test(text)) throw new Error("That doesn't look like an M3U playlist");
  const out = [];
  let cur = null, grp = null;
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    if (line.startsWith('#EXTINF')) {
      const attrs = {};
      line.replace(/([\w-]+)="([^"]*)"/g, (_, k, v) => { attrs[k.toLowerCase()] = v; return ''; });
      const stripped = line.replace(/([\w-]+)="[^"]*"/g, '');
      const ci = stripped.indexOf(',');
      cur = { name: ci >= 0 ? stripped.slice(ci + 1).trim() : attrs['tvg-name'], logo: attrs['tvg-logo'], group: attrs['group-title'], epgId: attrs['tvg-id'], chno: attrs['tvg-chno'] };
    } else if (line.startsWith('#EXTGRP:')) grp = line.slice(8).trim();
    else if (!line.startsWith('#')) {
      const c = cur || { name: line.split('/').pop() };
      out.push(mkChannel({ key: `${src.id}:${line}`, num: Number(c.chno) || out.length + 1, name: c.name || c.epgId || 'Channel ' + (out.length + 1), logo: c.logo, group: c.group || grp, url: line, epgId: c.epgId || '' }));
      cur = null; grp = null;
    }
  }
  if (!out.length) throw new Error('No channels found in this playlist');
  return out;
}

async function loadM3U(src) {
  const text = src.text || (await fetchText(src.url));
  const head = (text.match(/^#EXTM3U[^\n]*/i) || [''])[0];
  const epgUrls = [];
  head.replace(/(?:x-tvg-url|url-tvg|tvg-url)="([^"]+)"/gi, (_, v) => { v.split(',').forEach((u) => /^https?:\/\//i.test(u.trim()) && epgUrls.push(u.trim())); return ''; });
  return { channels: parseM3U(text, src), epgUrls, order: [], account: null };
}
const loadSource = (src) => (src.type === 'xtream' ? loadXtream(src) : loadM3U(src));

function applyChannels(res) {
  xmltv = { urls: res.epgUrls || [], state: 'idle', progs: null, ids: null, names: null };
  epgCache.clear();
  res.channels = res.channels.filter((c) => !isDivider(c.name));
  S.channels = res.channels;
  S.byKey = new Map(res.channels.map((c) => [c.key, c]));
  S.account = res.account;
  const counts = new Map();
  for (const c of res.channels) counts.set(c.group, (counts.get(c.group) || 0) + 1);
  const ordered = [];
  for (const g of res.order || []) if (counts.has(g) && !ordered.includes(g)) ordered.push(g);
  for (const g of counts.keys()) if (!ordered.includes(g)) ordered.push(g);
  S.groups = ordered.map((name) => ({ name, count: counts.get(name) }));
  if (S.chip && !S.chip.startsWith('@') && !counts.has(S.chip)) S.chip = null;
}

// Fill in logos the provider didn't send, from the iptv-org open database (matched on the local server).
async function enrichLogos() {
  const names = [...new Set(S.channels.map((c) => c.name))];
  if (!names.length) return;
  try {
    const r = await fetch('/api/logos', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ names }) });
    const { logos } = await r.json();
    let added = 0;
    for (const c of S.channels) {
      const alt = logos[c.name];
      if (alt && alt !== c.logo) { c.alt = alt; if (!c.logo) added++; }
    }
    if (added || Object.keys(logos).length) refreshTiles();
  } catch {}
}

let activateRun = 0;
async function activate(src, preloaded) {
  const run = ++activateRun;
  teardown();
  S.activeId = src.id; store.set('active', src.id);
  S.current = null; S.previous = null; S.loadError = null; S.zapList = [];
  S.loading = !preloaded;
  S.channels = []; S.groups = []; S.byKey = new Map();
  setPlayerState('idle');
  renderTopbar(); renderView(); syncMode();
  let res = null, failed = null;
  try { res = preloaded || (await loadSource(src)); } catch (e) { failed = e; }
  // Another source was picked while this one was still answering (a slow or silent provider, then the demo channels):
  // this answer belongs to a source nobody is looking at any more. Without this check its late failure replaced the
  // new source's Home with "Couldn't load channels".
  if (run !== activateRun) return;
  if (!failed) { try { applyChannels(res); } catch (e) { failed = e; } }
  if (failed) {
    S.loadError = failed.message;
    toast(plainError(failed.message), 'error');
  }
  S.loading = false;
  renderTopbar(); renderView(); syncMode();
  enrichLogos();
  const last = store.get('last', null);
  const ch = last && S.byKey.get(last);
  // Live TV starts only when you pick a channel: opening Lumen shouldn't use one of your provider connections.
  if (ch && !(typeof spotlightOn === 'function' && spotlightOn()) && !/[?&]quiet\b/.test(location.search)) tune(ch);
}

/* =========================================================
   Logos + tints
   ========================================================= */
const tints = new Map(Object.entries(store.get('tints', {})));
let tintSaveTimer;
function saveTints() {
  clearTimeout(tintSaveTimer);
  tintSaveTimer = setTimeout(() => {
    const entries = [...tints.entries()].slice(-3000);
    store.set('tints', Object.fromEntries(entries));
  }, 1500);
}
const badLogos = new Set();
const logoChain = (c) => [c.logo, c.alt].filter((u, i, a) => u && !badLogos.has(u) && a.indexOf(u) === i);

// Reads a logo's colors (same-origin via /img) to tint its card and decide whether a dark logo should be shown white.
function analyze(img) {
  try {
    const cv = analyze.cv || (analyze.cv = document.createElement('canvas'));
    cv.width = cv.height = 24;
    const ctx = cv.getContext('2d', { willReadFrequently: true });
    ctx.clearRect(0, 0, 24, 24);
    ctx.drawImage(img, 0, 0, 24, 24);
    const d = ctx.getImageData(0, 0, 24, 24).data;
    let n = 0, lum = 0, sr = 0, sg = 0, sb = 0, sn = 0, sat = 0, dk = 0;
    let x0 = 24, y0 = 24, x1 = -1, y1 = -1;
    for (let i = 0; i < d.length; i += 4) {
      if (d[i + 3] < 140) continue;
      const px = (i / 4) % 24, py = Math.floor(i / 96);
      if (px < x0) x0 = px; if (px > x1) x1 = px; if (py < y0) y0 = py; if (py > y1) y1 = py;
      const r = d[i], g = d[i + 1], b = d[i + 2];
      const mx = Math.max(r, g, b), mn = Math.min(r, g, b);
      const s = mx ? (mx - mn) / mx : 0;
      const l = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
      n++; lum += l; sat += s; if (l < 0.2) dk++;
      if (s > 0.25 && mx > 50) { sr += r; sg += g; sb += b; sn++; }
    }
    if (!n) return null;
    lum /= n; sat /= n;
    const tint = sn > n * 0.08 ? [Math.round(sr / sn), Math.round(sg / sn), Math.round(sb / sn)] : null;
    // A logo with its own solid background (three of its four corners are opaque) would sit on the card like a sticker:
    // its card takes the colour of those corners instead, and the logo fills it. Apple TV applies the same rule (LogoTint).
    const cs = [0, 23, 23 * 24, 23 * 24 + 23].map((k) => k * 4).filter((i) => d[i + 3] >= 230);
    const plate = cs.length >= 3 ? [0, 1, 2].map((c) => Math.round(cs.reduce((a, i) => a + d[i + c], 0) / cs.length)) : null;
    const dark = !plate && ((lum < 0.3 && sat < 0.3) || dk / n > 0.45);
    // Colour with dark lettering (a peacock over black "CNBC"): the lettering disappears on a dark card and inverting would
    // wreck the colours, so the card turns to warm paper under it. One in five drawn pixels dark is the line.
    const paper = !plate && !dark && dk / n >= 0.2;
    // Where the drawn part sits in the image: its width and height as fractions, and how far its centre is from the middle.
    // Many logos float small inside an empty image; logoZoom() enlarges and centres them from this.
    const r3 = (x) => Math.round(x * 1000) / 1000;
    const box = plate ? null : [r3((x1 - x0 + 1) / 24), r3((y1 - y0 + 1) / 24), r3(0.5 - (x0 + x1 + 1) / 48), r3(0.5 - (y0 + y1 + 1) / 48)];
    return { t: tint, d: dark ? 1 : 0, p: plate, w: paper ? 1 : 0, b: box, v: 5 };
  } catch { return null; }
}
// Trims a logo's empty margins: the drawn part is enlarged (three times at most) until it fills 92% of the logo's box
// one way, and centred. Every logo then comes out the same visual size. Apple TV crops the image to the same box (LogoTint).
function logoZoom(img, info) {
  const b = info && info.b, W = img.clientWidth, H = img.clientHeight, nw = img.naturalWidth, nh = img.naturalHeight;
  let z = 1, fx = 1, fy = 1;
  if (b && W && H && nw && nh) {
    // The picture is fitted inside the box (object-fit: contain): how much of the box it covers each way.
    const k = (nw / nh) / (W / H);
    fx = Math.min(1, k); fy = Math.min(1, 1 / k);
    z = Math.min(0.92 / (b[0] * fx), 0.92 / (b[1] * fy), 3);
  }
  if (z > 1.08) { img.style.setProperty('--lz', z.toFixed(2)); img.style.setProperty('--lx', (b[2] * fx * 100).toFixed(1) + '%'); img.style.setProperty('--ly', (b[3] * fy * 100).toFixed(1) + '%'); }
  else { img.style.removeProperty('--lz'); img.style.removeProperty('--lx'); img.style.removeProperty('--ly'); }
}
function applyTint(card, info) {
  if (!card || !info) return;
  if (info.t) card.style.setProperty('--tint', info.t.join(' '));
  card.classList.toggle('plate', !!info.p);
  card.classList.toggle('paper', !!info.w);
  if (info.p) card.style.setProperty('--plate', info.p.join(', ')); else card.style.removeProperty('--plate');
  const img = card.querySelector('img');
  if (img) { img.classList.toggle('inv', !!info.d); logoZoom(img, info); }
}

function cardHTML(c, extra = '') {
  const chain = logoChain(c);
  const h = hue(c.name);
  const first = chain[0];
  const info = first && tints.get(first);
  const tint = info && info.t ? info.t.join(' ') : `${hslToRgb(h, 0.35, 0.55).join(' ')}`;
  const word = `<span class="word">${esc(cleanName(c.name))}</span>`;
  const img = first ? `<img src="${esc(imgUrl(first))}" data-src="${esc(first)}" data-chain="${esc(chain.slice(1).join('|'))}" alt="" loading="lazy" decoding="async" class="${info && info.d ? 'inv' : ''}">` : '';
  return `<span class="card${info && info.p ? ' plate' : ''}${info && info.w ? ' paper' : ''}" style="--tint:${tint}${info && info.p ? `;--plate:${info.p.join(', ')}` : ''}">${first ? '' : word}${img}${extra}</span>`;
}
function cleanName(name) {
  let s = String(name || '');
  s = s.replace(/^\s*[[(|]?\s*[A-Za-z]{2,3}\s*[\])|:\-•·]+\s*/, '');
  s = s.replace(/^\s*[A-Z0-9][A-Z0-9 &+.]{1,12}:\s+/, '');
  for (let i = 0; i < 3; i++) s = s.replace(/\s*[([][^)\]]*[)\]]\s*$/, '');
  s = s.replace(/\b(FHD|UHD|HD|SD|4K|HEVC|H\.?265|RAW|50 ?FPS|60 ?FPS)\b/gi, '');
  s = s.replace(/[\u02B0-\u02FF\u1D2C-\u1DBF\u2070-\u209F]+/g, ''); // superscript tags like ʰᵉᵛᶜ
  s = s.replace(/[|#]+/g, ' ').replace(/\s{2,}/g, ' ').replace(/[\s\-:•·]+$/, '').trim();
  return s || name;
}
// Picture quality and feed tags from the provider's raw name, shown as small badges.
function chanBadges(name) {
  const n = String(name || '');
  const out = [];
  if (/\b(4K|UHD)\b/i.test(n)) out.push('4K');
  else if (/\bFHD\b/i.test(n)) out.push('FHD');
  else if (/\bHD\b/i.test(n)) out.push('HD');
  else if (/\bSD\b/i.test(n)) out.push('SD');
  return out.filter((b) => b === '4K' || b === 'SD');
}
const badgesHTML = (name) => chanBadges(name).map((b) => `<i class="qb">${esc(b)}</i>`).join('');
// Provider section headers dressed up as channels ("### Portugal TV ###").
const isDivider = (name) => /^\s*[#*=~_\-|•.]{3,}/.test(name) || /[#*=~_\-]{3,}\s*$/.test(name);
// One tile per channel: keep the best version of each (FHD over HD over 4K over SD, plain over HEVC).
const variantScore = (n) => (/\bFHD\b/i.test(n) ? 4 : /\bHD\b/i.test(n) ? 3 : /\b(4K|UHD)\b/i.test(n) ? 2.5 : /\bSD\b/i.test(n) ? 1 : 2) - (/HEVC|H\.?265/i.test(n) ? 0.5 : 0);
// Other versions of the same channel in the same group, best first.
function channelVariants(ch) {
  const k = cleanName(ch.name).toLowerCase();
  return S.channels.filter((c) => c !== ch && c.group === ch.group && !c.vod && cleanName(c.name).toLowerCase() === k).sort((x, y) => variantScore(y.name) - variantScore(x.name));
}
// Keep the first entry per channel (lists already in the order that matters, like most recent first).
function firstPerChannel(list) {
  const seen = new Set();
  return list.filter((c) => { const k = c.vod ? c.key : cleanName(c.name).toLowerCase(); if (seen.has(k)) return false; seen.add(k); return true; });
}
function collapseVariants(list) {
  const score = variantScore;
  const best = new Map();
  for (const c of list) {
    const k = cleanName(c.name).toLowerCase();
    const cur = best.get(k);
    if (!cur || score(c.name) > score(cur.name)) best.set(k, c);
  }
  const keep = new Set(best.values());
  return list.filter((c) => keep.has(c));
}
function hslToRgb(h, s, l) {
  const a = s * Math.min(l, 1 - l);
  const f = (n) => { const k = (n + h / 30) % 12; return Math.round(255 * (l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)))); };
  return [f(0), f(8), f(4)];
}

// Image load / error handling for every logo on the page (capture phase).
document.addEventListener('load', (e) => {
  const img = e.target;
  if (!(img instanceof HTMLImageElement) || !img.dataset.src) return;
  img.classList.add('ok');
  const src = img.dataset.src;
  let info = tints.get(src);
  if (!info || info.v !== 5) { info = analyze(img) || { t: null, d: 0, p: null, w: 0, b: null, v: 5 }; tints.set(src, info); saveTints(); }
  applyTint(img.closest('.card'), info);
  if (img.closest('.hero-logo')) img.classList.toggle('inv', !!info.d);
}, true);
document.addEventListener('error', (e) => {
  const img = e.target;
  if (!(img instanceof HTMLImageElement) || !img.dataset.src) return;
  badLogos.add(img.dataset.src);
  const chain = (img.dataset.chain || '').split('|').filter((u) => u && !badLogos.has(u));
  if (chain.length) {
    img.dataset.src = chain[0];
    img.dataset.chain = chain.slice(1).join('|');
    img.src = imgUrl(chain[0]);
    return;
  }
  const card = img.closest('.card');
  const name = img.closest('[data-name]')?.dataset.name;
  if (card && name) { const w = document.createElement('span'); w.className = 'word'; w.textContent = cleanName(name); card.prepend(w); }
  else if (img.closest('.hero-logo') && name) img.closest('.hero-logo').innerHTML = `<span class="word">${esc(cleanName(name))}</span>`;
  img.remove();
}, true);

/* =========================================================
   Tiles
   ========================================================= */
// "52 min left", "1h 12m left".
const leftText = (ms) => { const m = Math.max(1, Math.round(ms / 60000)); return `${m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m} min`} left`; };
const nowLine = (e) => `<span>${esc(e.title)}</span><em>${leftText(e.end - Date.now())}</em>`;
// Placeholder listings some providers send instead of a schedule.
const EPG_NONE = /informa[cç][aã]o n[aã]o dispon|sem transmiss|sem emiss[aã]o|off air|no information|not available|no programme info|no program info|keine (sendung|information)|sin informaci/i;
function tileHTML(c, { badge, small, idx } = {}) {
  const on = S.current && S.current.key === c.key;
  const fav = favSet.has(c.key);
  const epg = epgNow(c);
  const pct = epg ? Math.min(100, Math.max(0, ((Date.now() - epg.start) / (epg.end - epg.start)) * 100)) : 0;
  const extra =
    (epg ? `<span class="prog"><i style="width:${pct.toFixed(1)}%"></i></span>` : '') +
    (badge ? `<span class="badge"><kbd class="kbd">${badge}</kbd></span>` : '') +
    (fav && !badge ? `<span class="fav-dot">${I('star', 'fill')}</span>` : '') +
    `<span class="live-eq"><span class="eq"><i></i><i></i><i></i></span>Live</span>` +
    (small ? '' : `<span class="tile-more" data-more title="Add to playlist">${I('more')}</span>`);
  return `<button class="${small ? 'stile' : 'tile'}${on ? ' on' : ''}" type="button" data-key="${esc(c.key)}" data-name="${esc(c.name)}"${idx != null ? ` data-i="${idx}"` : ''}>
    ${cardHTML(c, extra)}
    <span class="cap" title="${esc(c.name)}"><b><span class="cn">${esc(cleanName(c.name))}</span>${badgesHTML(c.name)}</b>${small ? '' : `<small class="now">${epg ? nowLine(epg) : ''}</small>`}</span>
  </button>`;
}

function markPlaying() {
  $$('.tile.on, .stile.on').forEach((t) => t.classList.remove('on'));
  if (!S.current) return;
  $$(`[data-key="${CSS.escape(S.current.key)}"]`).forEach((t) => t.classList.add('on'));
}
function refreshTiles() {
  // Re-render visible logo content after logos are enriched.
  if (S.page === 'home') renderHome(true); else paintGrid(true);
  renderHero(); renderStrip(); renderWatchInfo();
}

/* =========================================================
   Views
   ========================================================= */
const view = $('#view');
const page = $('#page');

// Over the home picture the bar is white type on the image; once you scroll it turns to frosted glass.
function syncTopbar() {
  const bar = $('#topbar');
  const sub = $('#mSub');
  // See-through only at the very top of a page with a hero. Once the page moves, the bar (and the Films/Series
  // bar under it) turns solid, so nothing in the hero slides underneath its labels.
  const hero = S.page === 'home' ? $('#spot') : ['films', 'series'].includes(S.page) ? $('#mHero') : null;
  const edge = bar.offsetHeight + (sub && S.page !== 'home' ? sub.offsetHeight : 0);
  const overHero = !!hero && page.scrollTop <= 20 && hero.getBoundingClientRect().bottom > edge;
  bar.classList.toggle('on-dark', overHero);
  bar.classList.toggle('solid', !overHero && (page.scrollTop > 20 || !['home', 'films', 'series'].includes(S.page)));
  if (sub) sub.classList.toggle('stuck', page.scrollTop > 20 && !overHero);
}
// A detail or person page scrolls by itself: its bar turns solid the same way, and the round Back button moves up into it.
document.addEventListener('scroll', (e) => {
  const t = e.target;
  if (t && (t.id === 'detail' || t.id === 'person')) document.body.classList.toggle('d-scrolled', t.scrollTop > 20);
}, true);
new MutationObserver(() => {
  const b = document.body.classList;
  // Only when it is set: removing a class that isn't there still rewrites the attribute, which would call this again, forever.
  if (b.contains('d-scrolled') && !b.contains('in-detail') && !b.contains('in-person')) b.remove('d-scrolled');
}).observe(document.body, { attributes: true, attributeFilter: ['class'] });
function renderTopbar() {
  const navPage = S.page === 'playlist' ? 'fav' : S.page === 'guide' ? 'channels' : S.page;
  $$('#nav [data-page]').forEach((b) => b.classList.toggle('on', b.dataset.page === navPage));
  const on = $('#nav .on');
  const ind = $('#navInd');
  if (on) { ind.style.left = on.offsetLeft + 'px'; ind.style.width = on.offsetWidth + 'px'; ind.style.opacity = 1; } else ind.style.opacity = 0;
  syncTopbar();
  const src = activeSource();
  const prof = curProfile();
  $('#avatarText').textContent = prof ? initial(prof.name) : '';
  $('#avatarBtn').style.setProperty('--h', prof ? prof.hue : 220);
  $('#statusDot').className = 'status-dot ' + (S.loading ? 'busy' : S.loadError ? 'err' : src ? 'ok' : '');
}

function goPage(p, opts = {}) {
  if (typeof closeDetail === 'function') closeDetail();
  if (S.mode === 'watch') setMode(browseMode());
  // On a TV the corner player can't be reached with the remote, so a live channel only keeps playing on Home and Live TV.
  if (typeof TV !== 'undefined' && TV.on && !['home', 'channels', 'guide'].includes(p) && S.current && !S.current.vod) stop();
  const changed = S.page !== p || (opts.chip !== undefined && opts.chip !== S.chip) || (opts.pl !== undefined && opts.pl !== S.plId);
  S.page = p;
  // Live TV opens on your favorites the first time; after that it stays where you left it.
  if (p === 'channels' && opts.chip === undefined && !S.chipSet) { S.chipSet = true; if (favList().length) S.chip = '@fav'; }
  if (opts.chip !== undefined) { S.chip = opts.chip; S.chipSet = true; }
  if (opts.pl !== undefined) S.plId = opts.pl;
  S.filter = '';
  renderTopbar();
  if (changed || opts.force) {
    renderView();
    page.scrollTop = 0;
    view.classList.remove('enter'); void view.offsetWidth; view.classList.add('enter');
  }
  syncMode();
}

function renderView() {
  if (S.page === 'home') renderHome();
  else if (S.page === 'guide') renderGuide();
  else if (S.page === 'films' || S.page === 'series') renderMedia(S.page);
  else renderGridPage();
  // The bar's look depends on what the new page puts behind it, so set it once that page exists.
  syncTopbar();
  requestAnimationFrame(syncTopbar);
}

/* ---------- Home ---------- */
let rowObserver = null;
let homeRows = [];

// Home is fourteen rows at most, five of them rows of films and series (the Top 10 not counted).
const HOME_ROWS = 14, HOME_MEDIA_ROWS = 5;
function renderHome(keepScroll) {
  const top = page.scrollTop;
  const saved = {};
  if (keepScroll) $$('.row[data-id]', view).forEach((r) => { const t = $('.track', r); saved[r.dataset.id] = [t.scrollLeft, t.children.length]; });
  const src = activeSource();
  if (!src && !S.loading) {
    view.innerHTML = onboardHTML();
    return;
  }
  if (S.loading) {
    view.innerHTML = `<section class="hero"><div class="hero-inner"><div class="skel" style="width:260px;height:70px;margin-bottom:24px"></div><div class="skel" style="width:380px;height:22px;margin-bottom:12px"></div><div class="skel" style="width:300px;height:16px"></div></div></section>
      <section class="rows">${[0, 1, 2].map(() => `<div class="row"><div class="row-head"><div class="skel" style="width:160px;height:18px"></div></div><div class="track">${Array.from({ length: 8 }, () => `<div><div class="skel" style="aspect-ratio:16/9"></div><div class="skel" style="height:12px;width:70%;margin-top:12px"></div></div>`).join('')}</div></div>`).join('')}</section>`;
    return;
  }
  if (S.loadError) {
    view.innerHTML = `<section class="empty" style="min-height:100vh">${I('alert')}<h3>Couldn't load channels</h3><p>${esc(plainError(S.loadError))}</p><button class="btn light" data-act="reload">${I('refresh')}Try again</button></section>`;
    return;
  }
  homeRows = [];
  const hp = homePrefs();
  const favs = hp.favs ? favList() : [];
  if (favs.length) homeRows.push({ id: 'fav', title: 'Favorites', list: favs, badges: true, see: () => goPage('fav') });
  if (hp.lists) for (const pl of S.playlists) { const list = plList(pl); if (list.length) homeRows.push({ id: 'pl:' + pl.id, title: pl.name, list, see: () => goPage('playlist', { pl: pl.id }) }); }
  const spot = typeof spotlightOn === 'function' && spotlightOn();
  // The recipe, top to bottom: Continue watching, Favorites, My teams, Live sports, Top 10, up to five rows of films and
  // series, your playlists, then category rows. HOME_ROWS lines at most. What you chose yourself always shows (favorites,
  // playlists, categories picked by hand); categories picked for you take what room is left, two at least.
  const groups = homeGroups();
  const byHand = Array.isArray(hp.rows);
  const fixed = (spot && typeof continueList === 'function' && (continueList('movie').length || continueList('series').length) ? 1 : 0)
    + homeRows.length + (hp.teamsRow ? 1 : 0) + (hp.sportsRow ? 1 : 0) + (spot ? 1 + HOME_MEDIA_ROWS : 0);
  for (const g of byHand ? groups : groups.slice(0, Math.max(2, HOME_ROWS - fixed))) homeRows.push({ id: 'g:' + g, title: groupLabel(g), group: g, list: collapseVariants(groupList(g)), see: () => goPage('channels', { chip: g }) });

  const rowHTML = (r, i) => `
        <div class="row" data-row="${i}" data-id="${esc(r.id)}">
          <div class="row-head">
            <h2>${esc(r.title)}</h2><span class="count mono">${fmt(r.list.length)}</span>
            <button class="see" data-see="${i}" type="button">See all${I('chevRight')}</button>
            ${r.group ? `<button class="hide-row" data-hide="${esc(r.group)}" type="button">${I('eyeOff')}Remove from Home</button>` : ''}
          </div>
          <div class="track-wrap">
            <button class="arrow l hidden" data-scroll="-1" type="button" aria-label="Scroll left">${I('chevLeft')}</button>
            <div class="track" data-track="${i}"></div>
            <button class="arrow r" data-scroll="1" type="button" aria-label="Scroll right">${I('chevRight')}</button>
          </div>
        </div>`;
  const favAt = homeRows.findIndex((r) => r.id === 'fav');
  view.innerHTML = `
    ${spot ? '<section class="m-hero spot sf-hero" id="spot"></section>' : '<section class="hero" id="hero"></section>'}
    <section class="rows" id="rows">
      ${spot ? '<div id="upRow"></div>' : ''}
      ${favAt >= 0 ? rowHTML(homeRows[favAt], favAt) : ''}
      <div id="sportRows" class="sport-rows"></div>
      ${spot ? '<div id="spotRow"></div><div id="mediaRows"></div>' : ''}
      ${homeRows.map((r, i) => i === favAt ? '' : `
        <div class="row" data-row="${i}" data-id="${esc(r.id)}">
          <div class="row-head">
            <h2>${esc(r.title)}</h2><span class="count mono">${fmt(r.list.length)}</span>
            <button class="see" data-see="${i}" type="button">See all${I('chevRight')}</button>
            ${r.group ? `<button class="hide-row" data-hide="${esc(r.group)}" type="button">${I('eyeOff')}Remove from Home</button>` : ''}
          </div>
          <div class="track-wrap">
            <button class="arrow l hidden" data-scroll="-1" type="button" aria-label="Scroll left">${I('chevLeft')}</button>
            <div class="track" data-track="${i}"></div>
            <button class="arrow r" data-scroll="1" type="button" aria-label="Scroll right">${I('chevRight')}</button>
          </div>
        </div>`).join('')}
      <div class="home-foot"><button class="btn sm line" type="button" data-act="customize" data-tab="home">${I('settings')}Customize Home</button>${!homeRows.some((r) => r.group) ? '<span>No category rows on Home. Pick some in Customize.</span>' : ''}</div>
    </section>`;
  renderHero();
  if (spot) renderSpotlight();
  paintSportRows();

  if (rowObserver) rowObserver.disconnect();
  rowObserver = new IntersectionObserver((entries) => {
    for (const e of entries) if (e.isIntersecting) { fillTrack(e.target, 24); rowObserver.unobserve(e.target); }
  }, { root: page, rootMargin: '600px 0px' });
  $$('[data-track]', view).forEach((t) => {
    const sv = saved[t.closest('.row').dataset.id];
    if (sv && sv[1]) { fillTrack(t, sv[1]); t.style.scrollBehavior = 'auto'; t.scrollLeft = sv[0]; t.style.scrollBehavior = ''; updateArrows(t); }
    else rowObserver.observe(t);
  });
  if (keepScroll) page.scrollTop = top;
}

function fillTrack(track, n) {
  const r = homeRows[Number(track.dataset.track)];
  if (!r) return;
  const have = track.children.length;
  if (have >= r.list.length) return;
  const html = r.list.slice(have, have + n).map((c, j) => tileHTML(c, { badge: r.badges && have + j < 9 ? have + j + 1 : null, idx: have + j })).join('');
  track.insertAdjacentHTML('beforeend', html);
  updateArrows(track);
}
function updateArrows(track) {
  const wrap = track.parentElement;
  const r = homeRows[Number(track.dataset.track)];
  const more = r && track.children.length < r.list.length;
  // Rows without arrows (the Top 10) scroll too.
  wrap.querySelector('.arrow.l')?.classList.toggle('hidden', track.scrollLeft < 8);
  wrap.querySelector('.arrow.r')?.classList.toggle('hidden', !more && track.scrollLeft + track.clientWidth >= track.scrollWidth - 8);
}

/* ---------- Hero ---------- */
function featured() { return (S.current && !S.current.vod ? S.current : null) || (typeof teamLiveChannel === 'function' && teamLiveChannel()) || favList()[0] || visibleChannels()[0] || null; }

const WALL = ['News', 'Sports', 'Cinema', 'Kids', 'Docs', 'Music', 'Live', 'Series', 'Comedy', 'Nature', 'Football', 'Weather', 'Drama', 'Classics', 'Tennis', 'Science', 'Travel', 'Formula', 'History', 'Late Night', 'Food', 'Anime', 'Business', 'Culture'];
function onboardHTML() {
  const rows = [0, 1, 2, 3, 4].map((r) => {
    const items = Array.from({ length: 12 }, (_, i) => WALL[(i * 5 + r * 7) % WALL.length]);
    const tiles = items.map((w) => `<span class="card ob-card" style="--tint:${hslToRgb(hue(w), 0.45, 0.55).join(' ')}"><span class="word">${w}</span></span>`).join('');
    return `<div class="ob-row" style="--dur:${70 + r * 14}s;--dir:${r % 2 ? 'reverse' : 'normal'}"><div class="ob-strip">${tiles}${tiles}</div></div>`;
  }).join('');
  return `<section class="onboard"><div class="ob-wall" aria-hidden="true">${rows}</div><div class="ob-veil"></div>
    <div class="onboard-copy"><span class="mark big"><svg viewBox="0 0 64 64" aria-hidden="true"><rect x="6.78" y="17.30" width="0.45" height="29.40" rx="0.23" style="--i:0" class="h"/><rect x="6.43" y="20.95" width="1.15" height="21.25" rx="0.57" style="--i:0" class="b"/><rect x="10.35" y="11.07" width="0.45" height="41.85" rx="0.23" style="--i:1" class="h"/><rect x="10.13" y="15.57" width="0.88" height="3.58" rx="0.44" style="--i:1" class="t"/><rect x="10.13" y="22.56" width="0.88" height="25.87" rx="0.44" style="--i:1" class="b"/><rect x="13.92" y="7.25" width="0.45" height="49.50" rx="0.23" style="--i:2" class="h"/><rect x="13.30" y="11.75" width="1.68" height="9.02" rx="0.84" style="--i:2" class="t"/><rect x="13.30" y="24.16" width="1.68" height="28.09" rx="0.84" style="--i:2" class="b"/><rect x="17.49" y="4.59" width="0.45" height="54.82" rx="0.23" style="--i:3" class="h"/><rect x="17.11" y="9.09" width="1.20" height="13.28" rx="0.60" style="--i:3" class="t"/><rect x="17.11" y="25.77" width="1.20" height="29.14" rx="0.60" style="--i:3" class="b"/><rect x="21.06" y="2.72" width="0.45" height="58.57" rx="0.23" style="--i:4" class="h"/><rect x="20.18" y="7.22" width="2.21" height="16.76" rx="1.10" style="--i:4" class="t"/><rect x="20.18" y="27.38" width="2.21" height="29.40" rx="1.10" style="--i:4" class="b"/><rect x="24.63" y="1.46" width="0.45" height="61.08" rx="0.23" style="--i:5" class="h"/><rect x="24.09" y="5.96" width="1.53" height="19.62" rx="0.77" style="--i:5" class="t"/><rect x="24.09" y="28.99" width="1.53" height="29.05" rx="0.77" style="--i:5" class="b"/><rect x="28.20" y="0.74" width="0.45" height="62.53" rx="0.23" style="--i:6" class="h"/><rect x="27.06" y="5.24" width="2.74" height="21.96" rx="1.20" style="--i:6" class="t"/><rect x="27.06" y="30.59" width="2.74" height="28.17" rx="1.20" style="--i:6" class="b"/><rect x="31.77" y="0.50" width="0.45" height="63.00" rx="0.23" style="--i:7" class="h"/><rect x="31.07" y="5.00" width="1.86" height="23.80" rx="0.93" style="--i:7" class="t"/><rect x="31.07" y="32.20" width="1.86" height="26.80" rx="0.93" style="--i:7" class="b"/><rect x="35.35" y="0.74" width="0.45" height="62.53" rx="0.23" style="--i:8" class="h"/><rect x="34.20" y="5.24" width="2.74" height="25.17" rx="1.20" style="--i:8" class="t"/><rect x="34.20" y="33.81" width="2.74" height="24.96" rx="1.20" style="--i:8" class="b"/><rect x="38.92" y="1.46" width="0.45" height="61.08" rx="0.23" style="--i:9" class="h"/><rect x="38.38" y="5.96" width="1.53" height="26.05" rx="0.77" style="--i:9" class="t"/><rect x="38.38" y="35.41" width="1.53" height="22.62" rx="0.77" style="--i:9" class="b"/><rect x="42.49" y="2.72" width="0.45" height="58.57" rx="0.23" style="--i:10" class="h"/><rect x="41.61" y="7.22" width="2.21" height="26.40" rx="1.10" style="--i:10" class="t"/><rect x="41.61" y="37.02" width="2.21" height="19.76" rx="1.10" style="--i:10" class="b"/><rect x="46.06" y="4.59" width="0.45" height="54.82" rx="0.23" style="--i:11" class="h"/><rect x="45.68" y="9.09" width="1.20" height="26.14" rx="0.60" style="--i:11" class="t"/><rect x="45.68" y="38.63" width="1.20" height="16.28" rx="0.60" style="--i:11" class="b"/><rect x="49.63" y="7.25" width="0.45" height="49.50" rx="0.23" style="--i:12" class="h"/><rect x="49.02" y="11.75" width="1.68" height="25.09" rx="0.84" style="--i:12" class="t"/><rect x="49.02" y="40.24" width="1.68" height="12.02" rx="0.84" style="--i:12" class="b"/><rect x="53.20" y="11.07" width="0.45" height="41.85" rx="0.23" style="--i:13" class="h"/><rect x="52.99" y="15.57" width="0.88" height="22.87" rx="0.44" style="--i:13" class="t"/><rect x="52.99" y="41.84" width="0.88" height="6.58" rx="0.44" style="--i:13" class="b"/><rect x="56.77" y="17.30" width="0.45" height="29.40" rx="0.23" style="--i:14" class="h"/><rect x="56.43" y="21.80" width="1.15" height="18.25" rx="0.57" style="--i:14" class="t"/></svg></span><h1>Your TV, beautifully.</h1><p>Sign in with the username and password your TV provider sent you. Everything stays on this device.</p><button class="btn light" data-act="add-source">${I('plus')}Sign in</button></div></section>`;
}

function renderHero() {
  const hero = $('#hero');
  const c = featured();
  renderAmbient(c);
  if (!hero) return;
  if (!c) { hero.innerHTML = ''; return; }
  const isCur = S.current && S.current.key === c.key;
  const fav = favSet.has(c.key);
  const epg = epgFor(c);
  const now = epg && epg.cur;
  const next = epg && epg.next;
  const chain = logoChain(c);
  const logo = chain[0]
    ? `<img src="${esc(imgUrl(chain[0]))}" data-src="${esc(chain[0])}" data-chain="${esc(chain.slice(1).join('|'))}" alt="${esc(c.name)}" class="${tints.get(chain[0])?.d ? 'inv' : ''}">`
    : `<span class="word">${esc(cleanName(c.name))}</span>`;
  const tech = isCur && playerState === 'playing' ? techTags() : '';
  let state = '';
  if (isCur && playerState === 'loading') state = `<div class="hero-state"><div class="spinner"></div>Tuning in…</div>`;
  if (isCur && playerState === 'error') state = `<div class="hero-state err">${I('alert')}${esc(lastError || "Couldn't play this channel")}</div>`;
  const pct = now ? Math.min(100, Math.max(0, ((Date.now() - now.start) / (now.end - now.start)) * 100)) : 0;
  const key = c.key + '|' + (now ? now.title : '');
  const same = hero.dataset.key === key;
  hero.dataset.key = key;
  hero.innerHTML = `
    <div class="hero-inner" data-name="${esc(c.name)}" style="${same ? 'animation:none' : ''}">
      <div class="hero-logo">${logo}</div>
      <div class="hero-meta"><span class="live-pill">Live</span><span>${esc(now ? cleanName(c.name) : c.group)}</span><span class="sep"></span><span class="mono">CH ${c.num}</span>${tech}</div>
      ${now ? `<h1 class="hero-title">${esc(now.title)}</h1>` : chain[0] ? `<h1 class="hero-title">${esc(c.name)}</h1>` : ''}
      ${now && now.desc ? `<p class="hero-desc">${esc(now.desc)}</p>` : !now ? `<p class="hero-desc">${isCur ? 'Live now' : 'Ready to watch'} on ${esc(c.group)}.</p>` : ''}
      ${now ? `<div class="hero-progress"><span>${clock(now.start)}</span><span class="bar"><i style="width:${pct}%"></i></span><span>${Math.max(1, Math.round((now.end - Date.now()) / 60000))}m left</span></div>` : ''}
      ${state}
      <div class="hero-actions">
        <button class="btn light" data-act="hero-watch" type="button">${I('play')}${isCur ? 'Watch' : 'Play'}<kbd class="kbd">F</kbd></button>
        <button class="btn glass${fav ? ' on' : ''}" data-act="hero-fav" type="button">${starIcon(fav)}${fav ? 'Favorited' : 'Favorite'}</button>
        <button class="btn glass icon" data-act="hero-list" type="button" title="Add to playlist (L)" aria-label="Add to playlist">${I('listPlus')}</button>
        ${isCur && playerState === 'error' ? `<button class="btn glass" data-act="retry" type="button">${I('refresh')}Retry</button>` : ''}
      </div>
    </div>
    <div class="hero-side">
      ${next ? `<div class="up-next">Up next · ${clock(next.start)}<b>${esc(next.title)}</b></div>` : ''}
      ${isCur ? `<button class="round" data-act="mute" type="button" title="Mute (M)">${I(video.muted ? 'mute' : 'volume')}</button>` : ''}
    </div>`;
}

function renderAmbient(c) {
  const amb = $('#ambient');
  const key = c ? c.key : '';
  if (amb.dataset.key === key) return;
  amb.dataset.key = key;
  if (!c) { amb.innerHTML = ''; return; }
  // Films and episodes load over their own picture, dimmed.
  if (c.vod) {
    const it = c.item || (c.seriesKey && typeof mediaItem === 'function' && mediaItem(c.seriesKey));
    const bd = it && it._t && it._t.backdrop ? tmdbImg(it._t.backdrop, 'w1280') : c.still ? imgUrl(c.still) : '';
    amb.style.background = '';
    amb.innerHTML = bd ? `<img class="amb-bd" src="${esc(bd)}" alt="">` : '';
    return;
  }
  const chain = logoChain(c);
  const info = chain[0] && tints.get(chain[0]);
  const rgb = info && info.t ? info.t : hslToRgb(hue(c.name), 0.4, 0.45);
  amb.style.background = `radial-gradient(80% 70% at 70% 30%, rgb(${rgb.join(' ')} / 0.38), transparent 70%), radial-gradient(60% 60% at 20% 90%, rgb(${rgb.join(' ')} / 0.14), transparent 70%), var(--bg)`;
  amb.innerHTML = chain[0] ? `<img class="amb-logo${info && info.d ? ' inv' : ''}" src="${esc(imgUrl(chain[0]))}" alt="" style="${info && info.d ? 'filter:brightness(0) invert(1)' : ''}">` : '';
}

function techTags() {
  const h = video.videoHeight;
  return h ? `<span class="tag">${h >= 2000 ? '4K' : h >= 700 ? 'HD' : 'SD'}</span>` : '';
}

/* ---------- Grid pages ---------- */
function gridSource() {
  if (S.page === 'fav') return favList();
  if (S.page === 'playlist') return plList(S.playlists.find((p) => p.id === S.plId));
  if (S.chip === '@fav') return favList();
  if (S.chip === '@sports') { const l = liveSportsChannels(); l.forEach((c) => epgCache.has(c.key) || loadEPG(c)); return l; }
  if (S.chip && S.chip.startsWith('@reg:')) return collapseVariants(regionList(S.chip.slice(5)));
  return collapseVariants(S.chip ? groupList(S.chip) : visibleChannels());
}
let gridList = [];
let gridGeo = null;

function renderGridPage() {
  const titles = { channels: 'Channels', fav: 'My List' };
  const hidden = hiddenSet();
  const pl = S.page === 'playlist' ? S.playlists.find((p) => p.id === S.plId) : null;
  if (S.page === 'playlist' && !pl) { S.page = 'fav'; return renderGridPage(); }
  if (pl) titles.playlist = pl.name;
  const listChips = S.page === 'fav' || S.page === 'playlist'
    ? `<div class="chips" id="chips"><button class="chip${S.page === 'fav' ? ' on' : ''}" data-plchip="" type="button">${I('star')}Favorites<span class="n">${fmt(favList().length)}</span></button>${S.playlists.map((p) => `<button class="chip${pl && pl.id === p.id ? ' on' : ''}" data-plchip="${esc(p.id)}" type="button">${esc(p.name)}<span class="n">${fmt(plList(p).length)}</span></button>`).join('')}<button class="chip ghost" data-act="pl-new" type="button">${I('plus')}New playlist</button></div>`
    : '';
  const chips = listChips;
  if (S.page === 'channels') {
    railScroll = $('.rail-scroll', view)?.scrollTop ?? railScroll;
    view.innerHTML = `
    <section class="grid-page lt-page">
      <header class="gp-head">
        <h1>Live TV</h1><div class="seg" role="tablist" aria-label="View"><button type="button" role="tab" data-page="channels" class="on">Channels</button><button type="button" role="tab" data-page="guide">Guide</button></div>
        <label class="filter">${I('search')}<input id="filter" placeholder="Filter" autocomplete="off" spellcheck="false" value="${esc(S.filter)}"><kbd class="kbd">/</kbd></label>
      </header>
      <div class="lt-layout">
        ${S.groups.length ? railHTML('channels', S.chip || '') : ''}
        <div class="lt-main">
          <div class="lt-crumb"><span id="ltCrumb">${crumbHTML()}</span><span class="count mono" id="gridCount"></span></div>
          <div class="vgrid" id="vgrid"></div>
        </div>
        <aside class="lt-pv" id="ltPreview" aria-live="polite"></aside>
      </div>
    </section>`;
    bindRail(view);
    computeGrid();
    return;
  }
  view.innerHTML = `
    <section class="grid-page">
      <header class="gp-head">
        <h1>${S.page === 'channels' ? 'Live TV' : esc(titles[S.page])}</h1><span class="count" id="gridCount"></span>${S.page === 'channels' ? `<div class="seg" role="tablist" aria-label="View"><button type="button" role="tab" data-page="channels" class="${S.page === 'channels' ? 'on' : ''}">Channels</button><button type="button" role="tab" data-page="guide" class="${S.page === 'guide' ? 'on' : ''}">Guide</button></div>` : ''}
        ${pl ? `<button class="btn sm line" data-act="pl-rename" type="button">${I('pencil')}Rename</button><button class="btn sm line danger" data-act="pl-delete" type="button">${I('trash')}Delete</button>` : ''}
        <label class="filter">${I('search')}<input id="filter" placeholder="Filter" autocomplete="off" spellcheck="false" value="${esc(S.filter)}"><kbd class="kbd">/</kbd></label>
      </header>
      ${chips}
      <div class="vgrid" id="vgrid"></div>
    </section>`;
  const chipOn = $('#chips .chip.on');
  if (chipOn) chipOn.scrollIntoView({ block: 'nearest', inline: 'center' });
  computeGrid();
  if (typeof renderListMedia === 'function') renderListMedia(pl);
}

function computeGrid() {
  let list = gridSource();
  if (S.filter) {
    const toks = norm(S.filter).split(/\s+/).filter(Boolean);
    list = list.filter((c) => toks.every((t) => c.lc.includes(t)));
  }
  gridList = list;
  $('#gridCount').textContent = S.loading ? '' : fmt(list.length);
  const g = $('#vgrid');
  if (S.loading) { g.style.height = ''; g.innerHTML = `<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:18px">${Array.from({ length: 12 }, () => '<div class="skel" style="aspect-ratio:16/9"></div>').join('')}</div>`; return; }
  if (!list.length) {
    g.style.height = '';
    if (!S.filter && typeof listMediaCount === 'function' && listMediaCount(S.page === 'playlist' ? S.playlists.find((p) => p.id === S.plId) : null)) { g.innerHTML = ''; return; }
    const msg = S.filter ? ['search', 'No matches', `Nothing matches “${esc(S.filter)}”.`]
      : S.page === 'fav' ? ['star', 'No favorites yet', 'Press <kbd class="kbd">S</kbd> while watching to add a channel. Your first nine get number keys.']
      : S.page === 'playlist' ? ['list', 'This playlist is empty', 'Right-click any channel, film or series, or press <kbd class="kbd">L</kbd> while watching, to add it here.']
      : S.chip === '@sports' ? ['clock', 'No live sports right now', sportsReady() ? 'Nothing on in the categories you show. Matches appear here as they start.' : 'Reading your provider’s guide. This can take a minute the first time.']
      : S.chip === '@fav' ? ['star', 'No favorites yet', 'Press <kbd class="kbd">S</kbd> while watching to add a channel.']
      : ['tv', 'No channels', activeSource() ? 'This source has no channels.' : 'Add a source to start.'];
    g.innerHTML = `<div class="empty">${I(msg[0])}<h3>${msg[1]}</h3><p>${msg[2]}</p></div>`;
    return;
  }
  layoutGrid();
  paintGrid(true);
  // The preview starts on the first channel and then follows focus.
  if (gridGeo && gridGeo.list) { const a = document.activeElement && document.activeElement.closest && document.activeElement.closest('.lt-page .tile'); channelPreview(a ? a.dataset.key : gridList[0].key); }
}
// Live TV on a TV: the channel that has focus is described at the right: what is on, how long is left, what it is about, what is next.
function channelPreview(key) {
  const box = $('#ltPreview');
  const c = key && S.byKey.get(key);
  if (!box || !c) return;
  box.dataset.key = key;
  const g = epgFor(c) || epgFor(c); // listings already in memory land inside the first call
  const cur = g && g.cur, next = g && g.next && g.next !== cur ? g.next : null;
  const now = Date.now();
  const pct = cur ? Math.min(100, Math.max(0, ((now - cur.start) / (cur.end - cur.start)) * 100)) : 0;
  const where = typeof groupLabel === 'function' && c.group ? groupLabel(c.group) : '';
  box.innerHTML = `<div class="ltp-art">${cardHTML(c)}</div>
    <div class="ltp-meta">${cur ? `<span class="live-pill">Live</span><span>${clock(cur.start)} – ${clock(cur.end)}</span><span class="w-dot"></span><span>${leftText(cur.end - now)}</span>` : `<span>${esc(where)}</span>`}</div>
    <h2 class="ltp-title">${esc(cur ? cur.title : cleanName(c.name))}</h2>
    ${cur ? `<div class="sp-prog"><i style="width:${pct.toFixed(1)}%"></i></div>` : ''}
    ${cur && cur.desc ? `<p class="ltp-desc">${esc(cur.desc)}</p>` : ''}
    ${next ? `<p class="ltp-next">Next: ${esc(next.title)} at ${clock(next.start)}</p>` : ''}`;
}
document.addEventListener('focusin', (e) => { const t = e.target.closest && e.target.closest('.lt-page .tile'); if (t) channelPreview(t.dataset.key); });

function layoutGrid() {
  const g = $('#vgrid');
  if (!g) return;
  const w = g.clientWidth;
  // On a TV, Live TV's channels are a list: one channel a line, so ten fit on a screen and each says what is on.
  const asList = document.body.classList.contains('tv') && !!g.closest('.lt-page');
  g.classList.toggle('as-list', asList);
  if (asList) { gridGeo = { cols: 1, tw: w, rowH: 58, gap: 4, list: true }; g.style.height = gridList.length * 62 + 'px'; return; }
  const gap = 22, minW = w > 1400 ? 250 : 220;
  const cols = Math.max(2, Math.floor((w + gap) / (minW + gap)));
  const tw = (w - gap * (cols - 1)) / cols;
  const rowH = tw * 9 / 16 + 62;
  gridGeo = { cols, tw, rowH, gap };
  g.style.height = Math.ceil(gridList.length / cols) * (rowH + gap) + 'px';
}

let lastGridRange = '';
function paintGrid(force) {
  const g = $('#vgrid');
  if (!g || !gridGeo || !gridList.length || S.page === 'home') return;
  const { cols, tw, rowH, gap } = gridGeo;
  const top = page.scrollTop - g.offsetTop;
  const r0 = Math.max(0, Math.floor(top / (rowH + gap)) - 2);
  const r1 = Math.ceil((top + page.clientHeight) / (rowH + gap)) + 2;
  const a = r0 * cols, b = Math.min(gridList.length, r1 * cols);
  const key = a + ':' + b;
  if (!force && key === lastGridRange) return;
  lastGridRange = key;
  const focusKey = document.activeElement?.closest?.('.tile')?.dataset.key;
  let html = '';
  for (let i = a; i < b; i++) {
    const c = gridList[i];
    const x = (i % cols) * (tw + gap), y = Math.floor(i / cols) * (rowH + gap);
    html += tileHTML(c, { badge: S.page === 'fav' && i < 9 ? i + 1 : null, idx: i }).replace('<button class="tile', `<button style="width:${tw}px;transform:translate(${x}px,${y}px)" class="tile`);
  }
  g.innerHTML = html;
  if (focusKey) $(`.tile[data-key="${CSS.escape(focusKey)}"]`, g)?.focus({ preventScroll: true });
  // What's on now, for the tiles on screen only (older requests for tiles scrolled away are dropped).
  const vis = gridList.slice(a, b);
  const keep = new Set(vis.map((c) => c.key));
  guide.queue = guide.queue.filter((c) => keep.has(c.key));
  vis.forEach(queueEPG);
}

/* =========================================================
   EPG (Xtream short EPG)
   ========================================================= */
const epgCache = new Map();
const epgPending = new Map();
// Guide text arrives with HTML entities left in it (&#039;, &amp;): turn them back into characters once, where it comes in.
const ENT = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ' };
function unent(s) {
  s = String(s ?? '');
  for (let pass = 0; pass < 2 && s.indexOf('&') >= 0; pass++) {
    const out = s.replace(/&(#x[0-9a-f]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);/gi, (m, c) => {
      c = c.toLowerCase();
      if (c[0] !== '#') return ENT[c];
      const n = c[1] === 'x' ? parseInt(c.slice(2), 16) : parseInt(c.slice(1), 10);
      return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : m;
    });
    if (out === s) break;
    s = out;
  }
  return s;
}
const b64 = (s) => { try { return new TextDecoder().decode(Uint8Array.from(atob(s || ''), (ch) => ch.charCodeAt(0))); } catch { return s || ''; } };
const tsOf = (stamp, str) => (Number(stamp) ? Number(stamp) * 1000 : Date.parse(String(str || '').replace(' ', 'T')) || 0);

function epgFor(c) {
  if (!c) return null;
  const d = epgCache.get(c.key);
  if (!d || d.expires < Date.now()) loadEPG(c);
  if (!d) return null;
  const now = Date.now();
  const cur = d.items.find((e) => e.start <= now && e.end > now);
  const next = d.items.find((e) => e.start >= (cur ? cur.end - 1000 : now));
  return cur || next ? { cur, next } : null;
}
const epgNow = (c) => { const d = epgCache.get(c.key); if (!d) return null; const n = Date.now(); return d.items.find((e) => e.start <= n && e.end > n) || null; };

// Listings come from, in order: the provider's full XMLTV file once it's loaded, then its per-channel API.
let xmltv = { urls: [], state: 'idle', progs: null, ids: null, names: null };
const epgKey = (n) => norm(cleanName(String(n || ''))).replace(/\b(hd|fhd|uhd|sd|4k|tv|channel)\b/g, '').replace(/[^a-z0-9]+/g, '');
function xmltvIdFor(c) {
  if (xmltv.state !== 'ready') return null;
  let id = c.epgId && xmltv.progs[c.epgId] ? c.epgId : xmltv.ids.get(String(c.epgId || '').toLowerCase());
  if (!id) id = xmltv.names.get(epgKey(c.name));
  return id || null;
}
function xmltvItems(c) {
  const id = xmltvIdFor(c);
  const list = id && xmltv.progs[id];
  if (!list) return null;
  return list.map(([start, end, title, desc]) => ({ title, desc, start, end }));
}
function ensureXMLTV() {
  if (xmltv.state !== 'idle' || !xmltv.urls.length) return xmltv.state === 'loading';
  xmltv.state = 'loading';
  const mine = xmltv;
  (async () => {
    for (const u of mine.urls) {
      try {
        const r = await fetch('/api/epg?url=' + encodeURIComponent(u));
        if (!r.ok) continue;
        const d = await r.json();
        if (!d || !d.count) continue;
        for (const list of Object.values(d.progs)) for (const p of list) { if (p[2]) p[2] = unent(p[2]); if (p[3]) p[3] = unent(p[3]); }
        mine.progs = d.progs;
        mine.ids = new Map(Object.keys(d.progs).map((k) => [k.toLowerCase(), k]));
        mine.names = new Map();
        for (const [id, names] of Object.entries(d.names || {})) for (const n of names) { const k = epgKey(n); if (k && !mine.names.has(k)) mine.names.set(k, id); }
        for (const id of Object.keys(d.progs)) { const k = epgKey(id.replace(/\.[a-z]{2,3}$/i, '')); if (k && !mine.names.has(k)) mine.names.set(k, id); }
        mine.state = 'ready';
        break;
      } catch {}
    }
    if (mine.state !== 'ready') mine.state = 'failed';
    if (mine !== xmltv) return;
    // Re-ask for every channel the per-channel API left empty.
    if (mine.state === 'ready') epgCache.clear();
    if (S.page === 'guide') renderGuide();
    else if (S.page === 'home') { if ($('#spot')) refreshSports(); else renderHome(true); }
    else if (S.page === 'channels') renderGridPage();
    if (S.current && !S.current.vod) { epgFor(S.current); }
  })();
  return true;
}
function setEPG(c, items) {
  items = items.filter((e) => e.end > Date.now() - 3600e3 && e.title && !EPG_NONE.test(e.title)).sort((a, b) => a.start - b.start || b.end - a.end);
  // Providers often merge two feeds for one channel. Keep one programme per slot: the one with the fuller listing.
  const score = (e) => (e.desc ? 1000 : 0) + e.title.length;
  const kept = [];
  for (const e of items) {
    const last = kept[kept.length - 1];
    if (last && e.start < last.end - 60e3) { if (e.start - last.start < 5 * 60e3 && score(e) > score(last) && (kept.length < 2 || e.start >= kept[kept.length - 2].end - 60e3)) kept[kept.length - 1] = e; continue; }
    kept.push(e);
  }
  items = kept;
  epgCache.set(c.key, { items, expires: Date.now() + (items.length ? 10 * 60e3 : 3 * 60e3) });
  if (S.current && S.current.key === c.key) { renderHero(); renderWatchInfo(); }
  else if (S.page === 'home' && featured() === c) renderHero();
  const now = epgNow(c);
  if (typeof bbRefresh === 'function') bbRefresh('c:' + c.key);
  { const pv = $('#ltPreview'); if (pv && pv.dataset.key === c.key) channelPreview(c.key); }
  if (now) $$(`.tile[data-key="${CSS.escape(c.key)}"]`).forEach((t) => {
    const s = $('.cap small', t);
    if (s) { s.innerHTML = nowLine(now); s.classList.add('now'); }
    const card = $('.card', t);
    const pct = Math.min(100, Math.max(0, ((Date.now() - now.start) / (now.end - now.start)) * 100)).toFixed(1);
    if (card && !$('.prog', card)) card.insertAdjacentHTML('beforeend', `<span class="prog"><i style="width:${pct}%"></i></span>`);
  });
  if (S.page === 'guide') paintGuideRow(c);
}
function loadEPG(c) {
  const src = activeSource();
  if (!src || !c || c.vod) return Promise.resolve();
  if (epgPending.has(c.key)) return epgPending.get(c.key);
  const p = (async () => {
    let items = xmltvItems(c) || [];
    const future = () => items.filter((e) => e.end > Date.now()).length;
    if (!future() && src.type === 'xtream' && c.streamId != null) {
      const map = (r) => (r && Array.isArray(r.epg_listings) ? r.epg_listings : []).map((e) => ({ title: unent(b64(e.title)), desc: unent(b64(e.description)), start: tsOf(e.start_timestamp, e.start), end: tsOf(e.stop_timestamp, e.end) }));
      try { items = map(await fetchJSON(xUrl(src, { action: 'get_short_epg', stream_id: c.streamId, limit: 14 }))); } catch {}
      if (future() < 2) {
        try { const more = map(await fetchJSON(xUrl(src, { action: 'get_simple_data_table', stream_id: c.streamId }))); if (more.filter((e) => e.end > Date.now()).length > future()) items = more; } catch {}
      }
    }
    epgPending.delete(c.key);
    if (!future()) items = xmltvItems(c) || items; // the guide file may have finished loading meanwhile
    // Nothing from the API: the provider's full guide file usually has it. It refills this row when loaded.
    if (!future() && ensureXMLTV()) return;
    setEPG(c, items);
  })();
  epgPending.set(c.key, p);
  return p;
}
setInterval(() => { if (S.current) { epgFor(S.current); renderWatchProgress(); if (S.page === 'home') renderHeroProgress(); } }, 30e3);
function renderHeroProgress() {
  const e = S.current && epgFor(S.current);
  const bar = $('#hero .hero-progress .bar i');
  if (bar && e && e.cur) bar.style.width = Math.min(100, ((Date.now() - e.cur.start) / (e.cur.end - e.cur.start)) * 100) + '%';
}

/* =========================================================
   Screen modes: hero / watch / mini / off
   ========================================================= */
const scr = $('#screen');
const video = $('#video');

function browseMode() {
  if (S.page === 'home') {
    const hero = $('#hero');
    const threshold = hero ? hero.offsetHeight * 0.55 : 400;
    if (page.scrollTop < threshold && !(S.current && S.current.vod) && !$('#spot')) return 'hero';
  }
  return S.current ? 'mini' : 'off';
}
function syncMode() { if (S.mode !== 'watch') setMode(browseMode()); }

function setMode(m) {
  if (m === 'mini' || m === 'off') layoutMini();
  if (S.mode === m) return;
  S.mode = m;
  scr.dataset.mode = m;
  document.body.dataset.mode = m;
  if (m === 'watch') { pokeChrome(); renderWatchInfo(); renderStrip(); }
  else { if (typeof closeEpsPanel === 'function') closeEpsPanel(); if (typeof closeSubsPanel === 'function') closeSubsPanel(); scr.classList.remove('ui-on', 'hide-cursor'); if (document.fullscreenElement) document.exitFullscreen().catch(() => {}); }
  syncTopbar();
}

function layoutMini() {
  const W = innerWidth, H = innerHeight;
  const w = Math.min(400, Math.max(280, W * 0.24));
  const s = w / W;
  const margin = 24;
  const x = W - margin - W * s, y = H - margin - H * s;
  scr.style.setProperty('--ms', s);
  scr.style.setProperty('--mx', x + 'px');
  scr.style.setProperty('--my', y + 'px');
  const ui = $('#miniUi');
  Object.assign(ui.style, { left: x + 'px', top: y + 'px', width: W * s + 'px', height: H * s + 'px' });
}

function enterWatch(ch) {
  if (ch && (!S.current || S.current.key !== ch.key)) tune(ch);
  if (!S.current) { const f = featured(); if (f) tune(f); else return; }
  setMode('watch');
}

let chromeTimer;
function pokeChrome() {
  if (S.mode !== 'watch') return;
  scr.classList.add('ui-on');
  scr.classList.remove('hide-cursor');
  clearTimeout(chromeTimer);
  chromeTimer = setTimeout(() => {
    if (typeof epsPanelOpen === 'function' && epsPanelOpen()) return pokeChrome();
    if (typeof subsPanelOpen === 'function' && subsPanelOpen()) return pokeChrome();
    if (scr.querySelector('.watch-ui :hover') && scr.querySelector('.w-bottom:hover, .w-top:hover, .w-transport:hover')) return pokeChrome();
    scr.classList.remove('ui-on');
    if (playerState === 'playing') scr.classList.add('hide-cursor');
  }, 3200);
}

let stripFocus = -1;
function renderStrip() {
  if (S.mode !== 'watch' || (S.current && S.current.vod)) return;
  const track = $('#stripTrack');
  const list = S.zapList.length ? S.zapList : S.current ? groupList(S.current.group) : [];
  const ci = S.current ? list.findIndex((c) => c.key === S.current.key) : -1;
  if (stripFocus < 0 || stripFocus >= list.length) stripFocus = Math.max(0, ci);
  // Render a window around the focused tile for big lists.
  const a = Math.max(0, stripFocus - 30), b = Math.min(list.length, stripFocus + 31);
  track.innerHTML = list.slice(a, b).map((c, j) => tileHTML(c, { small: true, idx: a + j })).join('');
  $$('.stile', track).forEach((t) => t.classList.toggle('focus', Number(t.dataset.i) === stripFocus));
  const f = $('.stile.focus', track);
  if (f) { track.style.scrollBehavior = 'auto'; track.scrollLeft = f.offsetLeft - track.clientWidth / 2 + f.offsetWidth / 2; track.style.scrollBehavior = ''; }
}
function moveStrip(d) {
  const list = S.zapList;
  if (!list.length) return;
  stripFocus = Math.max(0, Math.min(list.length - 1, stripFocus + d));
  const track = $('#stripTrack');
  const el = $(`.stile[data-i="${stripFocus}"]`, track);
  if (!el) return renderStrip();
  $$('.stile.focus', track).forEach((t) => t.classList.remove('focus'));
  el.classList.add('focus');
  track.scrollTo({ left: el.offsetLeft - track.clientWidth / 2 + el.offsetWidth / 2, behavior: 'smooth' });
}

function renderWatchInfo() {
  const c = S.current;
  scr.classList.toggle('vod', !!(c && c.vod));
  if (c && c.vod) return renderVodInfo(c);
  const box = $('#wInfo');
  if (!c) { box.innerHTML = ''; return; }
  const epg = epgFor(c);
  const now = epg && epg.cur, next = epg && epg.next;
  const chain = logoChain(c);
  const pct = now ? Math.min(100, ((Date.now() - now.start) / (now.end - now.start)) * 100) : 0;
  const name = cleanName(c.name);
  const left = now ? Math.max(1, Math.round((now.end - Date.now()) / 60000)) : 0;
  box.innerHTML = `
    <div class="w-head">
    <div class="w-logo" data-name="${esc(c.name)}">${chain[0] ? `<img src="${esc(imgUrl(chain[0]))}" data-src="${esc(chain[0])}" data-chain="${esc(chain.slice(1).join('|'))}" alt="" class="${tints.get(chain[0])?.d ? 'inv' : ''}" style="${tints.get(chain[0])?.d ? 'filter:brightness(0) invert(1)' : ''}">` : ''}</div>
    <div class="w-text">
      <div class="w-meta"><span class="live-pill">Live</span>${now ? `<span class="w-ch">${esc(name)}</span>` : ''}${playerState === 'playing' ? techTags() : ''}</div>
      <div class="w-title">${esc(now ? now.title : name)}</div>
      ${next ? `<div class="w-sub">Up next at ${clock(next.start)}<span class="w-dot"></span>${esc(next.title)}</div>` : !now ? `<div class="w-sub">${esc(c.group)}</div>` : ''}
    </div>
    </div>
    ${now ? `<div class="w-progress"><span class="bar"><i style="width:${pct}%"></i></span><div class="w-times"><span>${clock(now.start)}</span><span>${left >= 60 ? fmtRuntime(left) : left + ' min'} left</span><span>${clock(now.end)}</span></div></div>` : ''}`;
  const fav = favSet.has(c.key);
  const wf = $('#wFav');
  wf.innerHTML = starIcon(fav);
  wf.classList.toggle('on', fav);
  $('#miniLabel').innerHTML = `<span class="live-pill">Live</span><span class="ml-text"><b>${esc(cleanName(c.name))}</b>${now ? `<small>${esc(now.title)}</small>` : ''}</span>`;
  let mp = $('#miniProg');
  if (!mp) { mp = document.createElement('span'); mp.id = 'miniProg'; mp.className = 'mini-prog'; mp.innerHTML = '<i></i>'; $('#miniUi').appendChild(mp); }
  mp.hidden = !now;
  mp.firstChild.style.width = pct + '%';
}
function renderWatchProgress() { if (S.mode === 'watch' || S.mode === 'mini') renderWatchInfo(); }

/* =========================================================
   Playback engine
   ========================================================= */
let engine = null;
let playToken = 0;
let playerState = 'idle';
let zapTimer = null;
let lastError = '';

function setPlayerState(s, msg) {
  playerState = s;
  scr.dataset.state = s;
  if (s === 'loading' && S.current) $('#loadingName').textContent = S.current.name;
  if (s === 'error') {
    lastError = msg || '';
    $('#errTitle').textContent = `Couldn't play ${S.current ? S.current.name : 'this channel'}`;
    $('#errMsg').textContent = msg || '';
  }
  if (s !== 'playing') scr.classList.remove('is-buffering');
  syncPlayBtn();
  if (S.page === 'home') renderHero();
  if (S.mode === 'watch') renderWatchInfo();
}

// Playback report: when a stream or film ends, how smoothly it played (never what it was) goes to the
// Mac's log, .cache/playback.log, so lag on another device can be diagnosed from real numbers.
let pb = null;
video.addEventListener('playing', () => {
  if (!pb) pb = { t0: performance.now(), stalls: 0, stallMs: 0, ws: 0 };
  else if (pb.ws) { pb.stallMs += performance.now() - pb.ws; pb.ws = 0; }
});
video.addEventListener('waiting', () => { if (pb && !pb.ws) { pb.stalls++; pb.ws = performance.now(); } });
function reportPlayback() {
  const p = pb; pb = null;
  if (!p || !S.current) return;
  const secs = (performance.now() - p.t0) / 1000;
  if (secs < 5) return;
  if (p.ws) p.stallMs += performance.now() - p.ws;
  const q = video.getVideoPlaybackQuality ? video.getVideoPlaybackQuality() : {};
  const c = navigator.connection;
  const body = JSON.stringify({
    kind: S.current.vod ? 'film' : 'live', engine: engine && engine.type, ext: S.current.ext || '',
    size: `${video.videoWidth}x${video.videoHeight}`, secs: Math.round(secs), stalls: p.stalls, stallSecs: Math.round(p.stallMs / 100) / 10,
    dropped: q.droppedVideoFrames || 0, frames: q.totalVideoFrames || 0,
    mbps: engine && engine.est ? Math.round(engine.est() / 1e5) / 10 : null, net: c ? `${c.effectiveType || ''} ${c.downlink || ''}Mbps` : null,
  });
  try { navigator.sendBeacon('/api/diag', new Blob([body], { type: 'application/json' })); } catch {}
}
addEventListener('pagehide', reportPlayback);
function teardown() {
  reportPlayback();
  if (engine) { try { engine.destroy(); } catch {} engine = null; }
  video.removeAttribute('src');
  try { video.load(); } catch {}
}

function urlKind(url) {
  const p = String(url).split(/[?#]/)[0].toLowerCase();
  if (p.endsWith('.m3u8') || p.endsWith('.m3u')) return 'hls';
  if (p.endsWith('.ts')) return 'ts';
  if (/\.(mp4|webm|mkv)$/.test(p)) return 'native';
  return 'unknown';
}
function attemptsFor(ch) {
  if (ch.vod) return vodAttempts(ch);
  const src = activeSource();
  if (src && src.type === 'xtream' && ch.streamId != null) {
    const allowed = S.account && S.account.formats && S.account.formats.length ? S.account.formats : ['m3u8', 'ts'];
    let order = S.prefs.format === 'ts' ? ['ts', 'm3u8'] : ['m3u8', 'ts'];
    order = order.filter((f) => allowed.includes(f));
    if (!order.length) order = ['ts'];
    return order.map((f) => ({ url: liveUrl(src, ch.streamId, f), type: f === 'ts' ? 'ts' : 'hls' }));
  }
  const k = urlKind(ch.url);
  if (k === 'hls') return [{ url: ch.url, type: 'hls' }];
  if (k === 'ts') return [{ url: ch.url, type: 'ts' }];
  if (k === 'native') return [{ url: ch.url, type: 'native' }];
  return [{ url: ch.url, type: 'ts' }, { url: ch.url, type: 'hls' }];
}
function httpMsg(code) {
  if (code === 401 || code === 403) return `Your provider refused this channel (${code}). Another device is probably using your connection.`;
  if (code === 404) return 'Your provider no longer has this channel (404).';
  if (code === 458 || code === 429) return `Your account is at its connection limit (${code}). Stop playback on other devices and retry.`;
  if (code >= 500) return `Your provider has nothing on this channel right now (${code}). Event channels go quiet between games.`;
  return `Your provider answered ${code} for this channel.`;
}
// Providers often stall a stream instead of refusing it when the account's screens are all in use.
// On accounts with few screens, say that in plain words.
function screenLimitMsg(err) {
  const max = Number(S.account && S.account.maxConnections);
  if (!max || max > 2 || !/Timed out|refused|connection limit|Access denied/i.test(err)) return err;
  return max === 1
    ? 'Your account plays on one screen at a time. If someone else is watching, stop it there and press Retry.'
    : `Your account plays on ${max} screens at a time. If they're all in use, stop one and press Retry.`;
}
function hlsErr(d) {
  const code = d.response && d.response.code;
  if (code === 401 || code === 403) return `Access denied by server (${code}). Your account may be at its connection limit.`;
  if (code === 404) return 'Stream not found on server (404)';
  if (code) return httpMsg(code);
  return d.details || 'Playback error';
}
function startEngine(a, onFail) {
  if (window.nativeEngine) return nativeEngine(a, onFail);
  if (airplayWanted()) return airplayEngine(a, onFail);
  const url = streamProxy(a.url);
  let type = a.type;
  if (type === 'hls' && !(window.Hls && Hls.isSupported())) type = 'native';
  if (type === 'hls') {
    const h = new Hls({ enableWorker: true, lowLatencyMode: false, backBufferLength: 30, maxBufferLength: 30, liveSyncDurationCount: 3, manifestLoadingMaxRetry: 1, levelLoadingMaxRetry: 2, fragLoadingMaxRetry: 3 });
    let recoveries = 0;
    h.on(Hls.Events.ERROR, (_, d) => {
      if (!d.fatal) return;
      if (playerState === 'playing' && recoveries < 3) {
        recoveries++;
        if (d.type === Hls.ErrorTypes.MEDIA_ERROR) return h.recoverMediaError();
        if (d.type === Hls.ErrorTypes.NETWORK_ERROR) return h.startLoad();
      }
      onFail(hlsErr(d));
    });
    h.loadSource(url);
    h.attachMedia(video);
    h.on(Hls.Events.AUDIO_TRACKS_UPDATED, () => video.dispatchEvent(new Event('lumen-tracks')));
    return { type: 'HLS', hls: h, destroy: () => h.destroy(), est: () => h.bandwidthEstimate || 0 };
  }
  if (type === 'ts') {
    if (!window.mpegts || !mpegts.getFeatureList().mseLivePlayback) {
      setTimeout(() => onFail('MPEG-TS playback is not supported in this browser'), 0);
      return { type: 'TS', destroy() {} };
    }
    const p = mpegts.createPlayer({ type: 'mpegts', isLive: true, url }, { enableWorker: true, lazyLoad: false, autoCleanupSourceBuffer: true, liveBufferLatencyChasing: true, liveBufferLatencyMaxLatency: 8, liveBufferLatencyMinRemain: 2 });
    p.on(mpegts.Events.ERROR, (type, detail, info) => {
      const code = info && info.code;
      onFail(code ? httpMsg(code) : `${detail || type}${info && info.msg ? ': ' + info.msg : ''}`);
    });
    p.attachMediaElement(video);
    p.load();
    return { type: 'TS', destroy: () => { try { p.pause(); p.unload(); p.detachMediaElement(); } catch {} p.destroy(); } };
  }
  video.src = url;
  const onErr = () => onFail(a.vod ? 'Your browser can’t decode this file. It’s probably HEVC video or AC-3/DTS audio. Copy the link and open it in VLC for now.' : 'The browser could not decode this stream');
  video.addEventListener('error', onErr, { once: true });
  return { type: 'Direct', destroy: () => video.removeEventListener('error', onErr) };
}
function tryAttempt(a, token) {
  return new Promise((resolve) => {
    let done = false;
    const finish = (r) => { if (done) return; done = true; clearTimeout(timer); video.removeEventListener('playing', onPlaying); resolve(r); };
    const onPlaying = () => finish({ ok: true });
    video.addEventListener('playing', onPlaying);
    const timer = setTimeout(() => finish({ ok: false, error: 'Timed out waiting for the stream to start' }), 15000);
    engine = startEngine(a, (msg) => {
      if (!done) finish({ ok: false, error: msg });
      else if (token === playToken) { teardown(); setPlayerState('error', msg); }
    });
  });
}
async function play(ch) {
  const token = ++playToken;
  clearTimeout(zapTimer);
  teardown();
  S.engineType = null;
  setPlayerState('loading');
  document.body.classList.remove('needs-unmute');
  let lastErr = 'Unknown error';
  for (const a of attemptsFor(ch)) {
    if (token !== playToken) return;
    const res = await tryAttempt(a, token);
    if (token !== playToken) return;
    S.lastUrl = a.url;
    if (res.ok) {
      S.engineType = engine && engine.type;
      setPlayerState('playing');
      updateMediaSession(ch);
      return;
    }
    lastErr = res.error;
    teardown();
  }
  if (!ch.vod) {
    for (const v of channelVariants(ch).slice(0, 4)) {
      for (const a of attemptsFor(v)) {
        if (token !== playToken) return;
        const res = await tryAttempt(a, token);
        if (token !== playToken) return;
        S.lastUrl = a.url;
        if (res.ok) {
          S.engineType = engine && engine.type;
          setPlayerState('playing');
          updateMediaSession(ch);
          return;
        }
        lastErr = res.error;
        teardown();
      }
    }
  }
  setPlayerState('error', screenLimitMsg(lastErr));
}

video.addEventListener('canplay', () => {
  if (playerState !== 'loading' || !video.paused) return;
  video.play().catch((err) => {
    if (err && err.name === 'NotAllowedError') {
      video.muted = true;
      document.body.classList.add('needs-unmute');
      video.play().catch(() => {});
    }
  });
});
video.addEventListener('waiting', () => scr.classList.add('is-buffering'));
video.addEventListener('playing', () => { scr.classList.remove('is-buffering'); syncPlayBtn(); });
video.addEventListener('pause', syncPlayBtn);
video.addEventListener('resize', () => { if (S.page === 'home') renderHero(); renderWatchInfo(); });
video.addEventListener('volumechange', syncVolume);

/* =========================================================
   Tuning
   ========================================================= */
function tune(ch, { list, debounce = false } = {}) {
  if (!ch) return;
  if (S.current && S.current.vod) { saveProgress(true); S.current = null; scr.classList.remove('vod'); }
  if (list && list.length) S.zapList = list;
  else if (!S.zapList.some((c) => c.key === ch.key)) S.zapList = groupList(ch.group);
  stripFocus = S.zapList.findIndex((c) => c.key === ch.key);
  const same = S.current && S.current.key === ch.key;
  if (!same) {
    if (S.current) S.previous = S.current;
    S.current = ch;
    store.set('last', ch.key);
    showOSD(ch);
  }
  markPlaying();
  if (S.page === 'home') renderHero();
  renderWatchInfo();
  renderStrip();
  syncMode();
  epgFor(ch);
  if (same && (playerState === 'playing' || (playerState === 'loading' && !debounce))) return;
  clearTimeout(zapTimer);
  if (debounce) {
    playToken++;
    teardown();
    setPlayerState('loading');
    zapTimer = setTimeout(() => play(ch), 320);
  } else play(ch);
}

function zap(d) {
  if (S.current && S.current.vod && S.mode === 'watch') return;
  const list = S.zapList.length ? S.zapList : visibleChannels();
  if (!list.length) return;
  let i = S.current ? list.findIndex((c) => c.key === S.current.key) : -1;
  i = i < 0 ? (d > 0 ? 0 : list.length - 1) : (i + d + list.length) % list.length;
  tune(list[i], { list, debounce: true });
  pokeChrome();
}
function lastChannel() {
  if (S.previous && S.byKey.has(S.previous.key)) tune(S.previous);
  else toast('No previous channel yet');
}
function stop() {
  if (S.current && S.current.vod) saveProgress(true);
  scr.classList.remove('vod');
  playToken++;
  teardown();
  S.current = null;
  setPlayerState('idle');
  markPlaying();
  syncMode();
  renderHero();
}

function toggleFav(ch = S.current) {
  if (!ch) return;
  const on = favSet.has(ch.key);
  S.favorites = on ? S.favorites.filter((k) => k !== ch.key) : [...S.favorites, ch.key];
  favSet = new Set(S.favorites);
  store.set('favorites', S.favorites);
  toast(on ? `Removed ${ch.name} from favorites` : `Added ${ch.name} to favorites`, on ? '' : 'star');
  if (S.page === 'home') {
    // Only the Favorites row and this channel's star change: redraw those and leave the rest of Home
    // (the hero, its trailer, every other row and where you are in it) exactly as it is.
    const i = homeRows.findIndex((r) => r.id === 'fav');
    const list = favList();
    const track = i >= 0 ? $(`[data-track="${i}"]`, view) : null;
    if (track && list.length) {
      homeRows[i].list = list;
      track.innerHTML = '';
      fillTrack(track, 24);
      const n = $('.count', track.closest('.row'));
      if (n) n.textContent = fmt(list.length);
      $$('.tile', view).forEach((t) => {
        if (t.dataset.key !== ch.key || t.closest('[data-id="fav"]')) return;
        const card = $('.card', t), dot = card && $('.fav-dot', card);
        if (!on && card && !dot && !$('.badge', card)) card.insertAdjacentHTML('beforeend', `<span class="fav-dot">${I('star', 'fill')}</span>`);
        else if (on && dot) dot.remove();
      });
    } else renderHome(true); // the row appears with the first favorite and goes with the last
  }
  else if (S.page === 'fav') computeGrid();
  else paintGrid(true);
  renderWatchInfo();
}

function toggleHidden(name, quiet) {
  const set = baseHidden();
  set.has(name) ? set.delete(name) : set.add(name);
  S.hidden[S.activeId] = [...set];
  store.set('hidden', S.hidden);
  if (!quiet) toast(set.has(name) ? `Hid “${name}”. Restore it in Settings.` : `“${name}” is back`);
}

/* =========================================================
   Controls
   ========================================================= */
function syncPlayBtn() { $('#wPlay').innerHTML = I(video.paused && playerState === 'playing' ? 'play' : 'pause'); }
function syncVolume() {
  const v = video.muted ? 0 : video.volume;
  const r = $('#wVol');
  r.value = v;
  r.style.setProperty('--p', v * 100 + '%');
  $('#wMute').innerHTML = I(v === 0 ? 'mute' : 'volume');
  const hm = $('#hero [data-act="mute"]');
  if (hm) hm.innerHTML = I(v === 0 ? 'mute' : 'volume');
  if (!video.muted) document.body.classList.remove('needs-unmute');
  S.prefs.volume = video.volume;
  S.prefs.muted = video.muted;
  store.set('prefs', S.prefs);
}
function togglePlay() {
  if (playerState !== 'playing') return;
  if (video.paused) {
    try { if (video.seekable.length) video.currentTime = video.seekable.end(video.seekable.length - 1) - 2; } catch {}
    video.play().catch(() => {});
  } else video.pause();
}
function toggleMute() { video.muted = !video.muted; if (!video.muted && video.volume === 0) video.volume = 0.5; }
function toggleFullscreen() {
  if (document.fullscreenElement) return document.exitFullscreen().catch(() => {});
  if (S.mode !== 'watch') enterWatch();
  document.documentElement.requestFullscreen().catch(() => {});
}
/* ---------- AirPlay (Safari on Mac, iPhone and iPad) ----------
   AirPlay hands the video's URL to the Apple TV, which fetches the stream itself. It can't reach this
   laptop's 127.0.0.1 proxy, and it can't take a picture assembled in JavaScript (hls.js, mpegts.js).
   So while AirPlay is on, Lumen plays the provider's own URL in the plain <video> element: HLS for live
   channels, the file itself for films and episodes. Back on the laptop, playback returns to the proxy. */
const AP = { ok: !window.LumenNative && !!window.WebKitPlaybackTargetAvailabilityEvent && typeof video.webkitShowPlaybackTargetPicker === 'function', once: false };
const airplayOn = () => AP.ok && !!video.webkitCurrentPlaybackTargetIsWireless;
function airplayWanted() { if (AP.once) { AP.once = false; return true; } return airplayOn(); }
function airplayable(a) {
  const p = String(a.url).split(/[?#]/)[0].toLowerCase();
  return a.type === 'hls' || /\.(mp4|m4v|mov|m3u8)$/.test(p);
}
function airplayEngine(a, onFail) {
  if (!airplayable(a)) {
    const ext = (String(a.url).split(/[?#]/)[0].match(/\.(\w+)$/) || [])[1];
    setTimeout(() => onFail(`AirPlay needs an HLS or MP4 stream${ext ? `, and this one is .${ext}` : ''}. Turn AirPlay off to watch it here.`), 0);
    return { type: 'AirPlay', destroy() {} };
  }
  video.src = a.url;
  const onErr = () => onFail('The Apple TV could not play this stream');
  video.addEventListener('error', onErr, { once: true });
  return { type: 'AirPlay', destroy: () => video.removeEventListener('error', onErr) };
}
// Same title again from the same point, so the switch between the laptop and the TV is seamless-ish.
function replayHere() {
  const c = S.current;
  if (!c) return;
  if (c.vod && video.currentTime > 5) pendingSeek = video.currentTime;
  play(c);
}
function airplay() {
  if (!AP.ok) return toast('AirPlay works in Safari. In Chrome, use Screen Mirroring from Control Center.');
  if (!S.current) return;
  // Start the AirPlay-friendly source now, inside the click, so Safari offers the picker for it.
  if (!engine || engine.type !== 'AirPlay') { AP.once = true; replayHere(); }
  try { video.webkitShowPlaybackTargetPicker(); } catch { toast('AirPlay is not available'); }
}
if (AP.ok) {
  video.setAttribute('x-webkit-airplay', 'allow');
  video.addEventListener('webkitplaybacktargetavailabilitychanged', (e) => { const b = $('#wAir'); if (b) b.hidden = e.availability !== 'available'; });
  video.addEventListener('webkitcurrentplaybacktargetiswirelesschanged', () => {
    const on = airplayOn();
    $('#wAir')?.classList.toggle('on', on);
    document.body.classList.toggle('airplaying', on);
    if (!S.current) return;
    if (on) toast('Playing on AirPlay', 'ok');
    // Picked from somewhere else (Control Center), or turned off: move the stream to where it now plays.
    if (on !== (engine && engine.type === 'AirPlay')) replayHere();
  });
}
async function togglePip() {
  try {
    if (document.pictureInPictureElement) await document.exitPictureInPicture();
    else if (playerState === 'playing') await video.requestPictureInPicture();
  } catch { toast('Picture in picture is not available'); }
}

let osdTimer;
function showOSD(ch) {
  // Full screen already shows the channel in its info banner; the OSD is for the mini player and the home screen.
  if (S.mode === 'watch') return;
  const el = $('#osd');
  const now = epgNow(ch);
  el.innerHTML = `${cardHTML(ch)}<span class="osd-text" data-name="${esc(ch.name)}"><b>${esc(cleanName(ch.name))}</b><small>${now ? esc(now.title) : `Channel ${ch.num}`}</small></span>`;
  el.querySelector('.card').parentElement.dataset.name = ch.name;
  el.classList.add('show');
  clearTimeout(osdTimer);
  osdTimer = setTimeout(() => el.classList.remove('show'), 2400);
}

function updateMediaSession(ch) {
  if (!('mediaSession' in navigator)) return;
  try { navigator.mediaSession.metadata = new MediaMetadata({ title: ch.name, artist: ch.group, album: 'Lumen' }); } catch {}
}
if ('mediaSession' in navigator) {
  try {
    navigator.mediaSession.setActionHandler('nexttrack', () => zap(1));
    navigator.mediaSession.setActionHandler('previoustrack', () => zap(-1));
  } catch {}
}

/* =========================================================
   Modals
   ========================================================= */
let modal = null;
function openModal(html, { dismissable = true, onClose } = {}) {
  closeModal(true);
  const root = $('#modalRoot');
  root.innerHTML = `<div class="backdrop"></div>${html}`;
  root.classList.add('open');
  modal = { dismissable, onClose, el: root.lastElementChild };
  document.body.classList.add('modal-open');
  root.querySelector('.backdrop').addEventListener('click', () => dismissable && closeModal());
  $$('[data-close]', root).forEach((b) => b.addEventListener('click', () => closeModal()));
  return modal.el;
}
function closeModal(silent) {
  if (!modal) return;
  const m = modal;
  modal = null;
  $('#modalRoot').classList.remove('open');
  $('#modalRoot').innerHTML = '';
  document.body.classList.remove('modal-open');
  if (!silent && m.onClose) m.onClose();
}

/* ---------- Add source ---------- */
function openAddSource(first = false) {
  const el = openModal(`
    <div class="modal connect">
      ${first ? '' : `<button class="modal-close" data-close type="button">${I('x')}</button>`}
      <div class="modal-head">
        ${first ? `<div class="modal-hero"><span class="mark"><svg viewBox="0 0 64 64" aria-hidden="true"><rect x="6.78" y="17.30" width="0.45" height="29.40" rx="0.23" style="--i:0" class="h"/><rect x="6.43" y="20.95" width="1.15" height="21.25" rx="0.57" style="--i:0" class="b"/><rect x="10.35" y="11.07" width="0.45" height="41.85" rx="0.23" style="--i:1" class="h"/><rect x="10.13" y="15.57" width="0.88" height="3.58" rx="0.44" style="--i:1" class="t"/><rect x="10.13" y="22.56" width="0.88" height="25.87" rx="0.44" style="--i:1" class="b"/><rect x="13.92" y="7.25" width="0.45" height="49.50" rx="0.23" style="--i:2" class="h"/><rect x="13.30" y="11.75" width="1.68" height="9.02" rx="0.84" style="--i:2" class="t"/><rect x="13.30" y="24.16" width="1.68" height="28.09" rx="0.84" style="--i:2" class="b"/><rect x="17.49" y="4.59" width="0.45" height="54.82" rx="0.23" style="--i:3" class="h"/><rect x="17.11" y="9.09" width="1.20" height="13.28" rx="0.60" style="--i:3" class="t"/><rect x="17.11" y="25.77" width="1.20" height="29.14" rx="0.60" style="--i:3" class="b"/><rect x="21.06" y="2.72" width="0.45" height="58.57" rx="0.23" style="--i:4" class="h"/><rect x="20.18" y="7.22" width="2.21" height="16.76" rx="1.10" style="--i:4" class="t"/><rect x="20.18" y="27.38" width="2.21" height="29.40" rx="1.10" style="--i:4" class="b"/><rect x="24.63" y="1.46" width="0.45" height="61.08" rx="0.23" style="--i:5" class="h"/><rect x="24.09" y="5.96" width="1.53" height="19.62" rx="0.77" style="--i:5" class="t"/><rect x="24.09" y="28.99" width="1.53" height="29.05" rx="0.77" style="--i:5" class="b"/><rect x="28.20" y="0.74" width="0.45" height="62.53" rx="0.23" style="--i:6" class="h"/><rect x="27.06" y="5.24" width="2.74" height="21.96" rx="1.20" style="--i:6" class="t"/><rect x="27.06" y="30.59" width="2.74" height="28.17" rx="1.20" style="--i:6" class="b"/><rect x="31.77" y="0.50" width="0.45" height="63.00" rx="0.23" style="--i:7" class="h"/><rect x="31.07" y="5.00" width="1.86" height="23.80" rx="0.93" style="--i:7" class="t"/><rect x="31.07" y="32.20" width="1.86" height="26.80" rx="0.93" style="--i:7" class="b"/><rect x="35.35" y="0.74" width="0.45" height="62.53" rx="0.23" style="--i:8" class="h"/><rect x="34.20" y="5.24" width="2.74" height="25.17" rx="1.20" style="--i:8" class="t"/><rect x="34.20" y="33.81" width="2.74" height="24.96" rx="1.20" style="--i:8" class="b"/><rect x="38.92" y="1.46" width="0.45" height="61.08" rx="0.23" style="--i:9" class="h"/><rect x="38.38" y="5.96" width="1.53" height="26.05" rx="0.77" style="--i:9" class="t"/><rect x="38.38" y="35.41" width="1.53" height="22.62" rx="0.77" style="--i:9" class="b"/><rect x="42.49" y="2.72" width="0.45" height="58.57" rx="0.23" style="--i:10" class="h"/><rect x="41.61" y="7.22" width="2.21" height="26.40" rx="1.10" style="--i:10" class="t"/><rect x="41.61" y="37.02" width="2.21" height="19.76" rx="1.10" style="--i:10" class="b"/><rect x="46.06" y="4.59" width="0.45" height="54.82" rx="0.23" style="--i:11" class="h"/><rect x="45.68" y="9.09" width="1.20" height="26.14" rx="0.60" style="--i:11" class="t"/><rect x="45.68" y="38.63" width="1.20" height="16.28" rx="0.60" style="--i:11" class="b"/><rect x="49.63" y="7.25" width="0.45" height="49.50" rx="0.23" style="--i:12" class="h"/><rect x="49.02" y="11.75" width="1.68" height="25.09" rx="0.84" style="--i:12" class="t"/><rect x="49.02" y="40.24" width="1.68" height="12.02" rx="0.84" style="--i:12" class="b"/><rect x="53.20" y="11.07" width="0.45" height="41.85" rx="0.23" style="--i:13" class="h"/><rect x="52.99" y="15.57" width="0.88" height="22.87" rx="0.44" style="--i:13" class="t"/><rect x="52.99" y="41.84" width="0.88" height="6.58" rx="0.44" style="--i:13" class="b"/><rect x="56.77" y="17.30" width="0.45" height="29.40" rx="0.23" style="--i:14" class="h"/><rect x="56.43" y="21.80" width="1.15" height="18.25" rx="0.57" style="--i:14" class="t"/></svg></span><span class="wordmark">Lumen</span></div>` : ''}
        <h3>${first ? 'Sign in to your TV service' : 'Add a TV service'}</h3>
        <p>Use the login your TV provider sent you. Most providers give a server address, a username and a password.</p>
      </div>
      <div style="height:18px"></div>
      <div class="seg" role="tablist">
        <button type="button" data-tab="xtream" class="on">Username &amp; password</button>
        <button type="button" data-tab="m3u">Playlist link</button>
        <button type="button" data-tab="file">File</button>
      </div>
      <form id="addForm" autocomplete="off">
        <div class="modal-body">
          <div data-pane="xtream">
            <div class="row2">
              <label class="field"><span>Username</span><input name="username" enterkeyhint="next" spellcheck="false" autocapitalize="none" autocorrect="off" autocomplete="off"></label>
              <label class="field"><span>Password</span><input name="password" type="password" enterkeyhint="next"></label>
            </div>
            <label class="field"><span>Server address</span><input name="server" placeholder="line.provider.com:8080" spellcheck="false" autocapitalize="none" autocorrect="off" autocomplete="off" inputmode="url" enterkeyhint="go"></label>
            <p class="hint">Your provider may call it DNS, Host, Portal or URL. If they sent one long link instead, paste it here and the rest fills in.</p>
          </div>
          <div data-pane="m3u" hidden>
            <label class="field"><span>Link</span><input name="url" placeholder="http://…/get.php?username=…&password=…" spellcheck="false" autocapitalize="none" autocorrect="off" autocomplete="off" inputmode="url" enterkeyhint="go"></label>
            <p class="hint">Paste the full link your provider sent you. It usually has m3u in it.</p>
          </div>
          <div data-pane="file" hidden>
            <label class="drop" id="drop">
              <input type="file" name="file" accept=".m3u,.m3u8,text/plain,audio/x-mpegurl,application/x-mpegurl" hidden>
              ${I('upload')}<b id="dropLabel">Drop an .m3u file here</b><span>or click to browse</span>
            </label>
          </div>
          <label class="field cn-name"><span>Name<em>optional</em></span><input name="name" placeholder="My provider"></label>
          <div class="form-error" id="formError" hidden></div>
          <div class="note">${I('lock')}<span>Saved on this device and sent only to your provider.</span></div>
        </div>
        <div class="modal-foot">
          <button type="button" class="link" id="demoBtn">Try with demo channels</button>
          <div class="grow"></div>
          ${first ? '' : '<button type="button" class="btn sm line" data-close>Cancel</button>'}
          <button class="btn sm light" type="submit" id="connectBtn"><span>Connect</span></button>
        </div>
      </form>
    </div>`, { dismissable: !first });

  let tab = 'xtream', fileText = null, fileName = '';
  const form = $('#addForm', el);
  const showTab = (t) => {
    tab = t;
    $$('[data-tab]', el).forEach((b) => b.classList.toggle('on', b.dataset.tab === t));
    $$('[data-pane]', el).forEach((p) => (p.hidden = p.dataset.pane !== t));
    const f = $(`[data-pane="${t}"] input`, el);
    if (f && t !== 'file') f.focus();
  };
  $$('[data-tab]', el).forEach((b) => b.addEventListener('click', () => showTab(b.dataset.tab)));
  setTimeout(() => form.username.focus(), 60);
  // A full get.php link pasted as the server address: split it into server, username and password.
  // Enter (or the keyboard's Next/Go key) walks username → password → server, and connects once all are filled.
  // Without this, Enter on a TV keyboard either submits half-filled or does nothing.
  form.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter' || e.target.tagName !== 'INPUT') return;
    const order = tab === 'xtream' ? [form.username, form.password, form.server] : tab === 'm3u' ? [form.url] : [];
    const i = order.indexOf(e.target);
    if (i < 0) return;
    e.preventDefault();
    e.stopPropagation();
    // Go to the next empty field; once everything is filled in, connect.
    const next = order.slice(i + 1).find((f) => !f.value.trim());
    if (!next) {
      // Move to Connect so the on-screen keyboard closes and any error is visible.
      const btn = form.querySelector('#connectBtn');
      if (btn) btn.focus(); else e.target.blur();
      return form.requestSubmit();
    }
    next.dataset.kb = '1'; // on a TV, keep the keyboard up for the next field
    next.focus();
  });
  form.server.addEventListener('input', () => {
    const v = form.server.value.trim();
    const x = xtreamFromUrl(/^https?:\/\//i.test(v) ? v : 'http://' + v);
    if (!x) return;
    form.server.value = x.server; form.username.value = x.username; form.password.value = x.password;
  });

  const readFile = async (f) => {
    if (!f) return;
    fileText = await f.text(); fileName = f.name;
    $('#dropLabel', el).textContent = f.name;
    if (!form.name.value) form.name.value = f.name.replace(/\.(m3u8?|txt)$/i, '');
  };
  form.file.addEventListener('change', () => readFile(form.file.files[0]));
  const drop = $('#drop', el);
  drop.addEventListener('dragover', (e) => { e.preventDefault(); drop.classList.add('drag'); });
  drop.addEventListener('dragleave', () => drop.classList.remove('drag'));
  drop.addEventListener('drop', (e) => { e.preventDefault(); drop.classList.remove('drag'); readFile(e.dataTransfer.files[0]); });

  const setErr = (m) => { const b = $('#formError', el); b.hidden = !m; b.innerHTML = m ? `${I('alert')}<span>${esc(m)}</span>` : ''; };
  const busy = (b) => { const btn = $('#connectBtn', el); btn.disabled = b; btn.querySelector('span').textContent = b ? 'Connecting…' : 'Connect'; };
  $('#demoBtn', el).addEventListener('click', () => connect({ id: uid(), type: 'm3u', name: 'Demo channels', url: '/demo.m3u' }));

  // Many providers hand out https:// links on ports that only speak plain http (8080, 80, 25461…).
  // If the TLS handshake fails, try the same address over http before giving up.
  const TLS_ERR = /TLS|SSL|handshake|wrong version number|EPROTO|packet header/i;
  const toHttp = (s) => {
    const c = { ...s };
    for (const k of ['server', 'url']) if (/^https:/i.test(c[k] || '')) c[k] = c[k].replace(/^https:/i, 'http:');
    return c;
  };
  async function tryLoad(s) {
    try { return [s, await loadSource(s)]; } catch (e) {
      const h = toHttp(s);
      if (!TLS_ERR.test(e.message || '') || (h.server === s.server && h.url === s.url)) throw e;
      return [h, await loadSource(h)];
    }
  }

  async function connect(src, fallback) {
    setErr(''); busy(true);
    try {
      let res;
      try { [src, res] = await tryLoad(src); } catch (e) {
        if (!fallback) throw e;
        [src, res] = await tryLoad(fallback);
      }
      S.sources = [...S.sources.filter((s) => s.id !== src.id), src];
      if (!store.set('sources', S.sources) && src.text) {
        delete src.text; store.set('sources', S.sources);
        toast('Playlist file too large to remember. Re-add it next time.', 'error');
      }
      closeModal(true);
      toast(`Connected · ${fmt(res.channels.length)} channels`, 'ok');
      S.page = 'home';
      activate(src, res);
    } catch (e) {
      const m = e.message || String(e);
      setErr(TLS_ERR.test(m) ? "Couldn't reach the server securely. Check the address your provider gave you."
        : /resolve host|ENOTFOUND|getaddrinfo|No address associated/i.test(m) ? "Couldn't find a server at that address. Check it for typos."
        : /ECONNREFUSED|Connection refused|failed to connect|timed out|ETIMEDOUT/i.test(m) ? "The server didn't answer. Check the address and the number after the colon (like :8080)."
        : m);
    }
    finally { busy(false); }
  }

  form.addEventListener('submit', (e) => {
    e.preventDefault();
    const name = form.name.value.trim();
    try {
      if (tab === 'xtream') {
        const server = normServer(form.server.value);
        const username = form.username.value.trim(), password = form.password.value;
        if (!username || !password) return setErr('Enter your username and password');
        connect({ id: uid(), type: 'xtream', name: name || new URL(server).hostname, server, username, password });
      } else if (tab === 'm3u') {
        let url = form.url.value.trim();
        if (!url) return setErr('Paste your playlist URL');
        if (!/^https?:\/\//i.test(url)) url = 'http://' + url;
        const m3u = { id: uid(), type: 'm3u', name: name || new URL(url).hostname, url };
        const x = xtreamFromUrl(url);
        if (x) connect({ id: m3u.id, type: 'xtream', name: m3u.name, ...x }, m3u); else connect(m3u);
      } else {
        if (!fileText) return setErr('Choose an .m3u file first');
        connect({ id: uid(), type: 'm3u', name: name || fileName || 'Playlist', text: fileText });
      }
    } catch (err) { setErr(err.message); }
  });
}

/* ---------- Settings ---------- */
function openSettings() {
  const acct = S.account, src = activeSource();
  const exp = acct && acct.expires ? new Date(acct.expires) : null;
  const days = exp ? Math.ceil((exp - Date.now()) / 864e5) : null;
  let dirty = false;
  const el = openModal(`
    <div class="modal wide settings">
      <button class="modal-close" data-close type="button" aria-label="Close">${I('x')}</button>
      <div class="modal-head"><h3>Settings</h3></div>
      <div class="set-body">
        <section class="set-group">
          <h4>Source</h4>
          <div class="set-card">
            ${S.sources.map((s) => {
              const on = s.id === S.activeId;
              const st = on && acct && acct.status ? String(acct.status) : '';
              return `<div class="set-row">
                <span class="set-ico">${I(s.type === 'xtream' ? 'server' : s.url ? 'link' : 'file')}</span>
                <span class="set-text"><b>${esc(s.name)}</b><small>${s.type === 'xtream' ? 'Xtream Codes' : s.url ? (s.url.startsWith('/') ? 'Built-in demo playlist' : 'M3U playlist') : 'M3U file'}</small></span>
                ${on ? `<span class="set-status${st && !/active/i.test(st) ? ' bad' : ''}">${esc(st ? st[0].toUpperCase() + st.slice(1) : 'In use')}</span>` : `<button class="set-link" data-use="${s.id}" type="button">Use</button><button class="set-icon-btn" data-del="${s.id}" type="button" aria-label="Remove ${esc(s.name)}">${I('trash')}</button>`}
              </div>`;
            }).join('') || '<div class="set-row"><span class="set-text"><b>No sources yet</b></span></div>'}
            ${acct ? `<div class="set-row"><span class="set-text"><b>Subscription</b></span><span class="set-val">${exp ? `Until ${esc(exp.toLocaleDateString([], { day: 'numeric', month: 'long', year: 'numeric' }))}${days != null ? ` · ${days} day${days === 1 ? '' : 's'} left` : ''}` : 'No end date'}</span></div>
            <div class="set-row"><span class="set-text"><b>Screens</b></span><span class="set-val">${esc(acct.active ?? '?')} of ${esc(acct.maxConnections ?? '?')} in use</span></div>` : ''}
            ${src ? `<button class="set-row act" data-refresh type="button"><span class="set-text"><b>Refresh channels and films</b></span>${I('refresh')}</button>` : ''}
            <button class="set-row act" id="addSrc" type="button"><span class="set-text"><b>Add another source</b></span>${I('plus')}</button>
            ${src ? `<button class="set-row act danger" data-del="${src.id}" type="button"><span class="set-text"><b>Remove ${esc(src.name)}</b></span></button>` : ''}
          </div>
        </section>
        ${src && src.type === 'xtream' ? `
        <section class="set-group">
          <h4>Playback</h4>
          <div class="set-card">
            <div class="set-row"><span class="set-text"><b>Stream format</b><small>Lumen tries this first and switches if it fails.</small></span>
              <div class="seg inline"><button type="button" data-fmt="hls" class="${S.prefs.format !== 'ts' ? 'on' : ''}">HLS</button><button type="button" data-fmt="ts" class="${S.prefs.format === 'ts' ? 'on' : ''}">MPEG-TS</button></div></div>
          </div>
        </section>` : ''}
        ${tmdbSettingsHTML()}
        ${S.groups.length ? `
        <section class="set-group">
          <h4>Make it yours</h4>
          <div class="set-card">
            <button class="set-row act" type="button" data-act="customize" data-tab="categories"><span class="set-text"><b>Categories</b><small>${hiddenSet().size ? `${fmt(S.groups.length - hiddenSet().size)} of ${fmt(S.groups.length)} shown` : `All ${fmt(S.groups.length)} shown`}</small></span>${I('chevRight')}</button>
            <button class="set-row act" type="button" data-act="customize" data-tab="home"><span class="set-text"><b>Home</b><small>Live sports, rows and their order</small></span>${I('chevRight')}</button>
            <button class="set-row act" type="button" data-act="customize" data-tab="teams"><span class="set-text"><b>My teams</b><small>${myTeams().length ? esc(myTeams().join(', ')) : 'Follow teams and get a heads-up when they play'}</small></span>${I('chevRight')}</button>
          </div>
        </section>` : ''}
        <section class="set-group">
          <h4>Credits</h4>
          <div class="set-card">
            <div class="set-row"><span class="set-text"><b>TMDB</b><small>This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.</small></span><img class="set-logo" src="img/tmdb.svg" alt="TMDB logo"></div>
            <div class="set-row"><span class="set-text"><b>Logos, crests and lists</b><small>Channel logos from iptv-org, team crests from TheSportsDB, award winners from Wikidata, subtitles from OpenSubtitles.</small></span></div>
          </div>
        </section>
        <section class="set-group">
          <div class="set-card">
            <button class="set-row act danger" id="resetAll" type="button"><span class="set-text"><b>Reset Lumen</b><small>Removes sources, profiles, playlists and history from this device.</small></span></button>
          </div>
        </section>
      </div>
    </div>`, { onClose: () => { if (dirty) renderView(); } });
  const gt = $('#gToggle', el);
  if (gt) gt.addEventListener('click', () => { const w = $('#gWrap', el); w.hidden = !w.hidden; gt.setAttribute('aria-expanded', String(!w.hidden)); gt.classList.toggle('open', !w.hidden); if (!w.hidden) $('#gSearch', el).focus({ preventScroll: true }); });

  const paintGroups = () => {
    const list = $('#gList', el);
    if (!list) return;
    const q = norm($('#gSearch', el).value);
    const hidden = hiddenSet();
    list.innerHTML = S.groups.filter((g) => !q || norm(g.name).includes(q)).map((g) => `<button class="gitem" type="button" data-g="${esc(g.name)}" role="switch" aria-checked="${!hidden.has(g.name)}"><span>${esc(g.name)}</span><small>${fmt(g.count)}</small><i class="switch${hidden.has(g.name) ? '' : ' on'}"></i></button>`).join('') || '<div class="gitem"><span class="muted">No matching groups</span></div>';
    $('#gShown', el).textContent = hidden.size ? `${fmt(S.groups.length - hidden.size)} of ${fmt(S.groups.length)} shown` : `All ${fmt(S.groups.length)} shown`;
  };
  if ($('#gList', el)) {
    paintGroups();
    $('#gSearch', el).addEventListener('input', paintGroups);
    $('#gList', el).addEventListener('click', (e) => { const it = e.target.closest('[data-g]'); if (!it) return; toggleHidden(it.dataset.g, true); dirty = true; paintGroups(); });
  }
  $('#addSrc', el).addEventListener('click', () => openAddSource());
  $$('[data-use]', el).forEach((b) => b.addEventListener('click', () => { closeModal(true); S.page = 'home'; activate(S.sources.find((s) => s.id === b.dataset.use)); }));
  const rf = $('[data-refresh]', el);
  if (rf) rf.addEventListener('click', () => { closeModal(true); epgCache.clear(); activate(src); });
  $$('[data-del]', el).forEach((b) => b.addEventListener('click', () => {
    const s = S.sources.find((x) => x.id === b.dataset.del);
    if (!s || !confirm(`Remove “${s.name}”?`)) return;
    S.sources = S.sources.filter((x) => x.id !== s.id);
    store.set('sources', S.sources);
    if (s.id === S.activeId) {
      closeModal(true);
      const next = S.sources[0];
      if (next) activate(next);
      else { teardown(); S.activeId = null; store.set('active', null); S.channels = []; S.groups = []; S.byKey = new Map(); S.current = null; S.account = null; setPlayerState('idle'); renderTopbar(); renderView(); syncMode(); openAddSource(true); }
    } else openSettings();
  }));
  $$('[data-fmt]', el).forEach((b) => b.addEventListener('click', () => { S.prefs.format = b.dataset.fmt; store.set('prefs', S.prefs); $$('[data-fmt]', el).forEach((x) => x.classList.toggle('on', x === b)); }));
  bindTmdbSettings(el);
  $('#resetAll', el).addEventListener('click', () => {
    if (!confirm('Reset Lumen? This removes every source, profile, playlist and all history.')) return;
    clearTimeout(saveTimer);
    Object.keys(localStorage).filter((k) => k.startsWith('lumen:') || k.startsWith('zap:')).forEach((k) => localStorage.removeItem(k));
    fetch('/api/state', { method: 'PUT', headers: { 'content-type': 'application/json' }, body: 'null' }).finally(() => location.reload());
  });
}

/* ---------- Shortcuts ---------- */
function openShortcuts() {
  const k = (...keys) => keys.map((x) => `<kbd class="kbd">${x}</kbd>`).join('');
  const rows = [
    ['Search everything', k(MOD, 'K')], ['Move around', k('←', '↑', '↓', '→')],
    ['Watch / open', k('↵')], ['Back', k('esc')],
    ['Change channel (watching)', k('↑', '↓')], ['Change channel (anywhere)', k('J', 'K')], ['Add to playlist', k('L')], ['Switch profile', k('⇧', 'P')], ['TV guide', k('G', 'T')], ['Films / Series', k('G', 'M') + ' ' + k('G', 'S')], ['Seek a film', k('←', '→')], ['Subtitles', k('C')], ['Subtitle timing', k('[', ']')],
    ['Browse strip (watching)', k('←', '→')], ['Last channel', k('⌫')],
    ['Favorite', k('S')], ['Jump to favorite', k('1') + '–' + k('9')],
    ['Fullscreen', k('F')], ['Picture in picture', k('P')], ['Episodes (series)', k('E')],
    ['Mute', k('M')], ['Pause / resume', k('Space')],
    ['Go Home / Channels', k('G', 'H') + k('G', 'C')], ['Go Favorites', k('G', 'F')],
    ['Filter page', k('/')], ['Settings', k(',')],
  ];
  openModal(`<div class="modal wide"><button class="modal-close" data-close type="button">${I('x')}</button><div class="modal-head"><h3>Keyboard shortcuts</h3><p>Lumen is built to be driven from the keyboard, like a TV remote.</p></div><div class="sc-grid">${rows.map(([a, b]) => `<div class="sc"><span>${a}</span><span>${b}</span></div>`).join('')}</div></div>`);
}

/* ---------- Command palette ---------- */
function openPalette() {
  const el = openModal(`
    <div class="palette">
      <div class="pal-input">${I('search')}<input id="palInput" placeholder="Teams, channels, films, series" autocomplete="off" spellcheck="false"><kbd class="kbd">esc</kbd></div>
      <div class="pal-results" id="palResults"></div>
      <div class="pal-foot"><span><kbd class="kbd">↑</kbd><kbd class="kbd">↓</kbd> navigate</span><span><kbd class="kbd">↵</kbd> watch</span><span><kbd class="kbd">${MOD}</kbd><kbd class="kbd">↵</kbd> favorite or My List</span></div>
    </div>`);
  const input = $('#palInput', el), results = $('#palResults', el);
  let items = [], sel = 0;
  const commands = [
    { label: 'Go to Home', icon: 'tv', run: () => goPage('home') },
    { label: 'Go to Channels', icon: 'grid', run: () => goPage('channels', { chip: null }) },
    { label: 'Go to Favorites', icon: 'star', run: () => goPage('fav') },
    { label: 'Toggle favorite on current channel', icon: 'star', run: () => toggleFav(), when: () => !!S.current },
    { label: 'Fullscreen', icon: 'maximize', run: toggleFullscreen },
    { label: 'Add source', icon: 'plus', run: () => openAddSource() },
    { label: 'Refresh channels', icon: 'refresh', run: () => { const s = activeSource(); if (s) activate(s); }, when: () => !!activeSource() },
    { label: 'Settings', icon: 'settings', run: openSettings },
    { label: 'Keyboard shortcuts', icon: 'keyboard', run: openShortcuts },
  ].filter((c) => !c.when || c.when());
  // Whole word first: "ars" finds Arsenal before Tyson Fury vs. Arslanbek, and never "Mars" over both.
  const score = (lc, q, toks) => {
    if (lc === q) return 2000;
    if (lc.startsWith(q)) return 1500 - lc.length * 0.5;
    const re = new RegExp(`(^|[^\\p{L}0-9])${reEsc(q)}`, 'u');
    const w = lc.search(re);
    if (w >= 0) return 1100 - w * 2 - lc.length * 0.5;
    if (toks.length > 1 && toks.every((t) => new RegExp(`(^|[^\\p{L}0-9])${reEsc(t)}`, 'u').test(lc))) return 700 - lc.length * 0.5;
    const i = lc.indexOf(q);
    if (i >= 0 && q.length >= 4) return 400 - i - lc.length * 0.5;
    return -1;
  };
  const mark = (name, q) => {
    const i = q ? norm(name).indexOf(q) : -1;
    if (i < 0) return esc(name);
    return esc(name.slice(0, i)) + '<mark>' + esc(name.slice(i, i + q.length)) + '</mark>' + esc(name.slice(i + q.length));
  };
  const sd = () => (typeof sportsData === 'function' ? sportsData() : null);
  // What's on now on every channel you show, read once per search.
  let onNow = null;
  const nowList = () => {
    if (onNow) return onNow;
    onNow = [];
    if (!xmltv.progs) return onNow;
    const now = Date.now();
    for (const c of collapseVariants(searchableChannels())) {
      if (c.vod) continue;
      const id = xmltvIdFor(c);
      const p = id && (xmltv.progs[id] || []).find((x) => x[0] <= now && x[1] > now);
      if (p) onNow.push({ ch: c, title: p[2], lc: norm(p[2]), end: p[1] });
    }
    return onNow;
  };
  function build() {
    const q = norm(input.value.trim());
    const toks = q.split(/\s+/).filter(Boolean);
    items = [];
    const d = sd();
    const now = Date.now();
    if (!q) {
      const live = d ? d.live.filter((m) => m.home).slice(0, 5) : [];
      if (live.length) items.push({ section: 'Live sport now' }, ...live.map((m) => ({ match: m })));
      const favs = favList().slice(0, 6);
      if (favs.length) items.push({ section: 'Favorites' }, ...favs.map((c) => ({ ch: c })));
      const trend = (typeof SPOT !== 'undefined' && SPOT.items ? SPOT.items : []).slice(0, 6);
      if (trend.length) items.push({ section: 'Popular this week' }, ...trend.map((it) => ({ media: it })));
    } else {
      const blocks = [];
      // Matches: by team (any spelling) or competition.
      if (d && q.length >= 2) {
        const hits = [];
        for (const m of d.all) {
          if (m.end <= now) continue;
          const names = m.home ? [m.home, m.away] : [m.event];
          let best = -1;
          for (const n of names) best = Math.max(best, score(nameKey(n), q, toks));
          if (m.home && q.length >= 3 && names.some((n) => teamId(n).startsWith(clubKey(q)) && clubKey(q).length >= 3)) best = Math.max(best, 1300);
          if (best < 0 && m.comp) { const c = score(norm(m.comp), q, toks); if (c >= 700) best = c - 300; }
          if (best >= 0) hits.push([best + (m.start <= now ? 200 : 0) - (m.start - now) / 36e5, m]);
        }
        hits.sort((a, b) => b[0] - a[0]);
        if (hits.length) blocks.push([hits[0][0] + 100, [{ section: 'Matches' }, ...hits.slice(0, 6).map(([, m]) => ({ match: m }))]]);
      }
      // Programmes on now.
      if (q.length >= 3) {
        const progs = [];
        for (const p of nowList()) { const sc = score(p.lc, q, toks); if (sc >= 700) progs.push([sc, p]); }
        progs.sort((a, b) => b[0] - a[0]);
        const seen = new Set();
        const uniq = progs.filter(([, p]) => !seen.has(p.lc) && seen.add(p.lc));
        if (uniq.length) blocks.push([uniq[0][0] - 150, [{ section: 'On now' }, ...uniq.slice(0, 5).map(([, p]) => ({ prog: p }))]]);
      }
      // Channels you show, one per name.
      const chs = [];
      for (const c of collapseVariants(searchableChannels())) { const sc = Math.max(score(c._clc ||= norm(cleanName(c.name)), q, toks), score(c.lc, q, toks) - 300); if (sc >= 0) chs.push([sc + (favSet.has(c.key) ? 150 : 0), c]); }
      chs.sort((a, b) => b[0] - a[0]);
      if (chs.length) blocks.push([chs[0][0], [{ section: 'Channels' }, ...chs.slice(0, 30).map(([, c]) => ({ ch: c }))]]);
      // Films and series: one entry per title, the copy with artwork.
      for (const kind of ['movie', 'series']) {
        const L = typeof M !== 'undefined' && M[kind];
        if (!L || !L.items || !L.items.length) continue;
        const best = new Map();
        const pop = (it) => (it._t && it._t.votes ? Math.min(120, Math.log10(it._t.votes + 1) * 35) : 0) + (it._t && it._t.poster || it.poster ? 20 : 0);
        const byTag = q.length >= 3 && typeof tagText === 'function';
        for (const it of L.items) {
          let sc = score(it._lc ||= norm(it.name), q, toks);
          if (sc < 0 && byTag && toks.every((t) => tagText(it).includes(t))) sc = 60;
          if (sc < 0) continue;
          sc += pop(it);
          const k = titleKey(it.name, it.year);
          const cur = best.get(k);
          if (!cur || sc > cur[0]) best.set(k, [sc, it]);
        }
        const hits = [...best.values()].sort((a, b) => b[0] - a[0]);
        if (hits.length) blocks.push([hits[0][0], [{ section: kind === 'movie' ? 'Films' : 'Series' }, ...hits.slice(0, 20).map(([, it]) => ({ media: it }))]]);
      }
      blocks.sort((a, b) => b[0] - a[0]).forEach(([, b]) => items.push(...b));
      const hidden = hiddenSet();
      const kids = !adultSearch();
      const grps = S.groups.filter((g) => (!hidden.has(g.name) || (!kids && ADULT_RE.test(g.name) && !baseHidden().has(g.name))) && score(norm(g.name), q, toks) >= 700).slice(0, 4);
      if (grps.length) items.push({ section: 'Categories' }, ...grps.map((g) => ({ group: g })));
      const cmds = q.length >= 3 ? commands.filter((c) => toks.every((t) => norm(c.label).includes(t))) : [];
      if (cmds.length) items.push({ section: 'Actions' }, ...cmds.map((c) => ({ cmd: c })));
    }
    sel = items.findIndex((x) => !x.section);
    paint(q);
  }
  function paint(q = norm(input.value.trim())) {
    if (!items.some((x) => !x.section)) { results.innerHTML = `<div class="pal-empty">${!S.channels.length ? 'Add a source to search channels' : q ? (typeof M !== 'undefined' && (M.movie.state === 'loading' || M.series.state === 'loading') ? `Still loading films and series. Nothing yet for “${esc(input.value.trim())}”.` : `Nothing for “${esc(input.value.trim())}”. Try a team, a channel or a title.`) : 'Search channels, films, series and matches'}</div>`; return; }
    const now = Date.now();
    // On a TV each section is a row of tiles (tv.css lays them out); a desktop keeps the list.
    const tvRows = document.body.classList.contains('tv');
    let open = false;
    results.innerHTML = items.map((x, i) => {
      if (x.section) { const head = `${open ? '</div></div>' : ''}${tvRows ? '<div class="pal-sec">' : ''}<div class="pal-section">${esc(x.section)}</div>${tvRows ? '<div class="pal-row">' : ''}`; open = tvRows; return head; }
      const cls = `pal-item${i === sel ? ' sel' : ''}`;
      const enter = `<span class="pi-enter">${I('enter')}</span>`;
      if (x.match) {
        const m = x.match, on = m.start <= now;
        const label = m.home ? `${mark(m.home, q)} <i>v</i> ${mark(m.away, q)}` : mark(m.event, q);
        return `<div class="${cls} match" data-i="${i}">${m.home ? `<span class="pi-crests">${crestHTML(m.home, 'sm')}${crestHTML(m.away, 'sm')}</span>` : `<span class="pi-ico">${I('tv')}</span>`}<span class="pi-label">${label}</span><span class="pi-sub">${on ? '<b class="pi-live">Live</b>' : esc(whenText(m.start))} · ${esc([m.comp, cleanName(m.ch.name)].filter(Boolean).join(' · '))}</span>${enter}</div>`;
      }
      if (x.prog) return `<div class="${cls}" data-i="${i}">${cardHTML(x.prog.ch)}<span class="pi-label">${mark(x.prog.title, q)}</span><span class="pi-sub"><b class="pi-live">On now</b> · ${esc(cleanName(x.prog.ch.name))}</span>${enter}</div>`;
      if (x.ch) return `<div class="${cls}" data-i="${i}" data-name="${esc(x.ch.name)}">${cardHTML(x.ch)}<span class="pi-label">${mark(cleanName(x.ch.name), q)}</span>${favSet.has(x.ch.key) ? `<span class="pi-star">${I('star', 'fill')}</span>` : ''}<span class="pi-sub">${esc(typeof groupLabel === 'function' ? groupLabel(x.ch.group) : x.ch.group)}</span>${enter}</div>`;
      if (x.media) { const p = typeof posterFor === 'function' && posterFor(x.media, tvRows ? 'w342' : 'w92'); const t = x.media._t; return `<div class="${cls} media" data-i="${i}"><span class="pthumb" style="--h:${hue(x.media.name)}">${p ? `<img src="${esc(p)}" alt="" loading="lazy" onload="this.classList.add('ok')" onerror="this.remove()">` : ''}<span class="p-word">${esc(x.media.name)}</span></span><span class="pi-label">${mark(x.media.name, q)}</span>${mlist().includes(x.media.key) ? `<span class="pi-star">${I('check')}</span>` : ''}<span class="pi-sub">${esc([x.media.kind === 'movie' ? 'Film' : 'Series', x.media.year, typeof scoreOf === 'function' && scoreOf(t) ? `★ ${scoreOf(t).toFixed(1)}` : ''].filter(Boolean).join(' · '))}</span>${enter}</div>`; }
      if (x.group) return `<div class="${cls}" data-i="${i}"><span class="pi-ico">${I('grid')}</span><span class="pi-label">${mark(typeof groupLabel === 'function' ? groupLabel(x.group.name) : x.group.name, q)}</span><span class="pi-sub">${fmt(x.group.count)} channels</span>${enter}</div>`;
      return `<div class="${cls}" data-i="${i}"><span class="pi-ico">${I(x.cmd.icon)}</span><span class="pi-label">${esc(x.cmd.label)}</span>${enter}</div>`;
    }).join('') + (open ? '</div></div>' : '');
    const s = results.querySelector('.sel');
    if (s) {
      if (!tvRows) s.scrollIntoView({ block: 'nearest' });
      else {
        // The lit tile's row comes into view whole, heading included; along the row the tile keeps to the left edge.
        const sec = s.closest('.pal-sec'), row = s.closest('.pal-row');
        if (sec) sec.scrollIntoView({ block: 'nearest' });
        if (row) row.scrollLeft = Math.max(0, s.offsetLeft - row.offsetLeft - (parseFloat(getComputedStyle(row).paddingLeft) || 0));
      }
    }
    if (typeof requestCrests === 'function' && items.some((x) => x.match)) requestCrests(100);
  }
  function run(i, favOnly) {
    const x = items[i];
    if (!x || x.section) return;
    if (x.ch && favOnly) { toggleFav(x.ch); paint(); return; }
    if (x.media && favOnly) { toggleMList(x.media); paint(); return; }
    closeModal(true);
    if (x.media) return openDetail(x.media);
    if (x.match) return watchMatch(x.match.ch.key, x.match.start <= Date.now(), whenText(x.match.start));
    if (x.prog) { tune(x.prog.ch, { list: groupList(x.prog.ch.group) }); setMode('watch'); return; }
    if (x.ch) { tune(x.ch, { list: groupList(x.ch.group) }); setMode('watch'); }
    else if (x.group) goPage('channels', { chip: x.group.name });
    else x.cmd.run();
  }
  const move = (d) => {
    if (!items.length) return;
    let i = sel;
    do { i = (i + d + items.length) % items.length; } while (items[i].section && i !== sel);
    sel = i; paint();
  };
  // TV rows: where a section starts and ends around an item, and the step to the row above or below.
  const span = (i) => { let a = i, b = i; while (a > 0 && !items[a - 1].section) a--; while (b < items.length - 1 && !items[b + 1].section) b++; return [a, b]; };
  const along = (d) => { if (sel < 0 || !items[sel]) return; const [a, b] = span(sel); const i = sel + d; if (i >= a && i <= b) { sel = i; paint(); } };
  const across = (d) => {
    if (sel < 0 || !items[sel]) return;
    const [a, b] = span(sel);
    const to = d > 0 ? b + 2 : a - 2; // past this row's heading, into the next row
    if (to < 0 || to >= items.length || items[to].section) return;
    const [na, nb] = span(to);
    sel = Math.min(nb, na + (sel - a));
    paint();
  };
  const tvKeys = () => document.body.classList.contains('tv');
  input.addEventListener('input', build);
  input.addEventListener('keydown', (e) => {
    if (tvKeys() && (e.key === 'ArrowLeft' || e.key === 'ArrowRight')) { e.preventDefault(); along(e.key === 'ArrowRight' ? 1 : -1); }
    else if (tvKeys() && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) { e.preventDefault(); across(e.key === 'ArrowDown' ? 1 : -1); }
    else if (e.key === 'ArrowDown') { e.preventDefault(); move(1); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); move(-1); }
    else if (e.key === 'Enter') { e.preventDefault(); run(sel, e.metaKey || e.ctrlKey); }
    else if (e.key === 'Escape') { e.preventDefault(); closeModal(); }
  });
  results.addEventListener('mousemove', (e) => {
    const it = e.target.closest('[data-i]');
    if (it && Number(it.dataset.i) !== sel) { sel = Number(it.dataset.i); $$('.pal-item', results).forEach((n) => n.classList.toggle('sel', Number(n.dataset.i) === sel)); }
  });
  results.addEventListener('click', (e) => { const it = e.target.closest('[data-i]'); if (it) run(Number(it.dataset.i)); });
  build();
  input.focus();
  // Films and series load on first search so they're always findable here.
  if (typeof loadLibrary === 'function') for (const k of ['movie', 'series']) if (M[k].state !== 'ready') Promise.resolve(loadLibrary(k)).then(() => { if (document.body.contains(input) && input.value.trim()) build(); });
}

/* =========================================================
   Toasts
   ========================================================= */
function toast(msg, kind = '') {
  const el = document.createElement('div');
  el.className = `toast ${kind}`;
  el.innerHTML = `${kind === 'star' ? I('star', 'fill') : I(kind === 'error' ? 'alert' : 'check')}<span>${esc(msg)}</span>`;
  const box = $('#toasts');
  box.appendChild(el);
  while (box.children.length > 3) box.firstChild.remove();
  setTimeout(() => { el.classList.add('out'); setTimeout(() => el.remove(), 300); }, kind === 'error' ? 4200 : 2200);
}

/* =========================================================
   Spatial keyboard navigation (browse views)
   ========================================================= */
// The nearest ancestor that really scrolls on an axis (a row, the category rail, a long list), below the page itself.
function scrollerOf(el, axis) {
  for (let p = el.parentElement; p && p !== page && p !== document.body; p = p.parentElement) {
    if (axis === 'x' ? p.scrollWidth <= p.clientWidth + 1 : p.scrollHeight <= p.clientHeight + 1) continue;
    const o = getComputedStyle(p)[axis === 'x' ? 'overflowX' : 'overflowY'];
    if (o === 'auto' || o === 'scroll') return p;
  }
  return null;
}
// How far the row and the page will have moved once the scrolls a focus move asked for are done ({ x, y } in px,
// null when it cannot be told). The lit ring uses it to go straight to where the tile will end up.
let focusShift = null;
const scrollGoal = (el, axis, to) => { const max = axis === 'x' ? el.scrollWidth - el.clientWidth : el.scrollHeight - el.clientHeight; const cur = axis === 'x' ? el.scrollLeft : el.scrollTop; const next = Math.max(0, Math.min(max, to)); el.scrollTo(axis === 'x' ? { left: next, behavior: 'smooth' } : { top: next, behavior: 'smooth' }); return next - cur; };
function focusTile(el) {
  if (!el) return false;
  focusShift = { x: 0, y: 0 };
  el.focus({ preventScroll: true });
  // The hero's buttons: show the whole hero, from the top.
  if (el.closest('.sf-hero')) { if (page.scrollTop) page.scrollTo({ top: 0, behavior: 'smooth' }); return true; }
  if (el.closest('.g-scroll')) { focusShift = null; el.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'smooth' }); return true; }
  const er = el.getBoundingClientRect();
  // Sideways: rows, sports rows, playlist chips. Measured on screen, so a wrapper around the tile (the Top 10 numerals) changes nothing.
  const sx = scrollerOf(el, 'x');
  if (sx) {
    const sr = sx.getBoundingClientRect();
    const pad = parseFloat(getComputedStyle(sx).paddingLeft) || 0;
    if (document.body.classList.contains('tv')) {
      // On a TV the focused tile holds one place, the row's left edge, and the row slides under it.
      // A Top 10 tile is anchored by its numeral, which sits to the left of the poster.
      const off = (el.closest('.t10') || el).getBoundingClientRect().left - sr.left - pad;
      if (Math.abs(off) > 12) focusShift.x = scrollGoal(sx, 'x', sx.scrollLeft + off);
    } else if (er.left < sr.left + 40 || er.right > sr.right - 40) {
      const l = sx.scrollLeft + er.left - sr.left - pad;
      sx.scrollTo({ left: Math.max(0, l - sx.clientWidth * 0.3), behavior: 'smooth' });
    }
  }
  // Lists that scroll by themselves: the category rail.
  const sy = scrollerOf(el, 'y');
  if (sy) {
    const sr = sy.getBoundingClientRect();
    if (er.top < sr.top + 8 || er.bottom > sr.bottom - 8) sy.scrollTo({ top: Math.max(0, sy.scrollTop + er.top - sr.top - sy.clientHeight * 0.35), behavior: 'smooth' });
  }
  // Under a billboard (TV: Home, Films, Series) the focused row sits right below it and the next row peeks.
  const under = typeof bbRowOf === 'function' && bbRowOf(el);
  if (under) {
    const want = bbHeight() + 14, top = under.getBoundingClientRect().top;
    if (Math.abs(top - want) > 2) focusShift.y = scrollGoal(page, 'y', page.scrollTop + top - want);
    return true;
  }
  const r = (sy || el.closest('.row') || el).getBoundingClientRect();
  if (r.top < 90 || r.bottom > innerHeight - 20) focusShift.y = scrollGoal(page, 'y', page.scrollTop + r.top - innerHeight * 0.4);
  return true;
}

function navHome(dir) {
  const cur = document.activeElement && document.activeElement.closest && document.activeElement.closest('.tile');
  const rows = $$('.row', view);
  if (!cur) {
    if (dir === 'down' || dir === 'right') {
      const first = rows[0] && $('.track', rows[0]);
      if (first && !first.children.length) fillTrack(first, 24);
      return focusTile(first && first.firstElementChild);
    }
    return false;
  }
  const track = cur.closest('.track');
  if (dir === 'left') return focusTile(cur.previousElementSibling);
  if (dir === 'right') {
    if (!cur.nextElementSibling) fillTrack(track, 24);
    return focusTile(cur.nextElementSibling);
  }
  const ri = rows.indexOf(cur.closest('.row'));
  const target = rows[ri + (dir === 'down' ? 1 : -1)];
  if (!target) {
    if (dir === 'up') { $('#hero [data-act="hero-watch"]')?.focus(); page.scrollTo({ top: 0, behavior: 'smooth' }); return true; }
    return false;
  }
  const tt = $('.track', target);
  if (!tt.children.length) fillTrack(tt, 24);
  const x = cur.getBoundingClientRect().left;
  let best = null, bd = Infinity;
  for (const t of tt.children) { const d = Math.abs(t.getBoundingClientRect().left - x); if (d < bd) { bd = d; best = t; } }
  return focusTile(best);
}

function navGrid(dir) {
  if (!gridGeo || !gridList.length) return false;
  const cur = document.activeElement && document.activeElement.closest && document.activeElement.closest('.tile');
  let i = cur ? Number(cur.dataset.i) : -1;
  const { cols } = gridGeo;
  if (i < 0) i = 0;
  else if (dir === 'left') i = Math.max(0, i - 1);
  else if (dir === 'right') i = Math.min(gridList.length - 1, i + 1);
  else if (dir === 'up') { if (i - cols < 0) { $('#filter')?.focus(); return true; } i -= cols; }
  else if (dir === 'down') i = Math.min(gridList.length - 1, i + cols);
  const y = Math.floor(i / cols) * (gridGeo.rowH + gridGeo.gap);
  const g = $('#vgrid');
  const absTop = g.getBoundingClientRect().top + y;
  if (absTop < 100 || absTop + gridGeo.rowH > innerHeight - 20) page.scrollTop += absTop - innerHeight * 0.4;
  paintGrid(true);
  const el = $(`.tile[data-i="${i}"]`, g);
  if (el) el.focus({ preventScroll: true });
  return true;
}

/* =========================================================
   Events
   ========================================================= */
function bind() {
  $$('[data-icon]').forEach((n) => (n.innerHTML = I(n.dataset.icon)));
  $('#modKey').textContent = isMac ? '⌘K' : 'Ctrl K';

  // nav
  $('#topbar').addEventListener('click', (e) => {
    const p = e.target.closest('[data-page]');
    // Live TV opens on your favorites when you have some, on every channel otherwise.
    if (p) { e.preventDefault(); goPage(p.dataset.page, p.dataset.page === 'channels' ? { chip: favList().length ? '@fav' : null } : {}); }
  });
  // The Channels / Guide switch in the Live TV header.
  view.addEventListener('click', (e) => {
    const p = e.target.closest('.seg [data-page]');
    if (p) { e.preventDefault(); goPage(p.dataset.page); }
  });
  $('#searchBtn').addEventListener('click', openPalette);
  $('#avatarBtn').addEventListener('click', openAccountMenu);
  document.addEventListener('contextmenu', (e) => {
    const tile = e.target.closest('.tile, .stile');
    const ch = tile && S.byKey.get(tile.dataset.key);
    if (!ch) return;
    e.preventDefault();
    openChannelMenu(ch, e.clientX, e.clientY);
  });
  document.addEventListener('pointerdown', (e) => { if (menuEl && !menuEl.contains(e.target) && !e.target.closest('[data-more], [data-act="hero-list"], [data-act="add-list"], [data-act="subs"], [data-act="d-pl"], #avatarBtn')) closeMenu(); }, true);
  page.addEventListener('scroll', closeMenu, { passive: true });
  addEventListener('resize', closeMenu);

  // global click delegation
  document.addEventListener('click', (e) => {
    const act = e.target.closest('[data-act]');
    if (act) {
      const a = act.dataset.act;
      if (a === 'add-source') return openAddSource(!S.sources.length);
      if (a === 'reload') { const s = activeSource(); if (s) activate(s); return; }
      if (a === 'retry') return S.current && play(S.current);
      if (a === 'copy-url') { const u = S.lastUrl || (S.current && S.current.url); if (u) navigator.clipboard.writeText(u).then(() => toast('Stream URL copied. Try it in VLC.', 'ok'), () => toast('Could not copy', 'error')); return; }
      if (a === 'hero-watch') { const f = featured(); return enterWatch(f); }
      if (a === 'hero-fav') return toggleFav(featured());
      if (a === 'hero-list') { const r = act.getBoundingClientRect(); return menuToggle(act, () => openChannelMenu(featured(), r.left, r.bottom + 8)); }
      if (a === 'add-list') { const r = act.getBoundingClientRect(); return S.current && menuToggle(act, () => openChannelMenu(S.current, r.right, r.bottom + 8, { align: 'right' })); }
      if (a === 'pl-new') return newPlaylist(null, true);
      if (a === 'pl-rename') return renamePlaylist(S.plId);
      if (a === 'pl-delete') return deletePlaylist(S.plId);
      if (a === 'guide-now') return guideNow();
      if (a === 'mute') return toggleMute();
      if (a === 'back') return setMode(browseMode());
      if (a === 'fav') return toggleFav();
      if (a === 'pip') return togglePip();
      if (a === 'airplay') return airplay();
      if (a === 'fullscreen') return toggleFullscreen();
      if (a === 'play') return togglePlay();
      if (a === 'prev') return zap(-1);
      if (a === 'next') return zap(1);
      if (a === 'watch') return enterWatch();
      if (a === 'stop') return stop();
    }
    const see = e.target.closest('[data-see]');
    if (see) return homeRows[Number(see.dataset.see)]?.see();
    const hide = e.target.closest('[data-hide]');
    if (hide) { removeHomeRow(hide.dataset.hide); return renderHome(true); }
    const sc = e.target.closest('[data-scroll]');
    if (sc) {
      const track = sc.parentElement.querySelector('.track');
      if (Number(sc.dataset.scroll) > 0) fillTrack(track, 24);
      track.scrollBy({ left: Number(sc.dataset.scroll) * track.clientWidth * 0.85, behavior: 'smooth' });
      return;
    }
    const more = e.target.closest('[data-more]');
    if (more) {
      const t = more.closest('.tile'); const ch = t && S.byKey.get(t.dataset.key);
      if (ch) { const r = more.getBoundingClientRect(); menuToggle(more, () => openChannelMenu(ch, r.right, r.bottom + 6, { align: 'right' })); }
      return;
    }
    const plc = e.target.closest('[data-plchip]');
    if (plc) return plc.dataset.plchip ? goPage('playlist', { pl: plc.dataset.plchip }) : goPage('fav');
    const gchip = e.target.closest('[data-gchip]');
    if (gchip) { guide.group = gchip.dataset.gchip || null; return renderGuide(); }
    const prog = e.target.closest('[data-gch]');
    if (prog) { const ch = S.byKey.get(prog.dataset.gch); if (ch) { tune(ch, { list: guideList() }); setMode('watch'); } return; }
    const chip = e.target.closest('[data-chip]');
    if (chip) return goPage('channels', { chip: chip.dataset.chip || null });
    const tile = e.target.closest('.tile, .stile');
    if (tile) {
      const ch = S.byKey.get(tile.dataset.key);
      if (!ch) return;
      if (tile.classList.contains('stile')) { tune(ch); pokeChrome(); return; }
      const trackEl = tile.closest('[data-track]');
      const list = trackEl ? homeRows[Number(trackEl.dataset.track)]?.list : S.page !== 'home' ? gridList : null;
      tune(ch, { list });
      setMode('watch');
    }
  });

  // track scrolling: lazy-append + arrows
  view.addEventListener('scroll', (e) => {
    const t = e.target;
    if (!t.classList || !t.classList.contains('track')) return;
    if (t.scrollLeft + t.clientWidth > t.scrollWidth - 600) fillTrack(t, 24);
    updateArrows(t);
  }, true);

  // hover EPG on tiles (Xtream)
  let hoverTimer;
  view.addEventListener('mouseover', (e) => {
    const tile = e.target.closest('.tile');
    clearTimeout(hoverTimer);
    if (!tile) return;
    hoverTimer = setTimeout(() => { const ch = S.byKey.get(tile.dataset.key); if (ch) loadEPG(ch); }, 350);
  });

  // filter input on grid pages
  view.addEventListener('input', (e) => {
    if (e.target.id !== 'filter') return;
    S.filter = e.target.value;
    computeGrid();
  });

  // page scroll: topbar, hero/mini switch, grid virtualization
  let raf = 0;
  page.addEventListener('scroll', () => {
    if (raf) return;
    raf = requestAnimationFrame(() => {
      raf = 0;
      syncTopbar();
      syncMode();
      if (S.page !== 'home') paintGrid();
    });
  }, { passive: true });

  window.addEventListener('resize', () => {
    layoutMini();
    renderTopbar();
    if (S.page !== 'home') { layoutGrid(); paintGrid(true); }
  });

  // watch chrome
  scr.addEventListener('mousemove', pokeChrome);
  video.addEventListener('click', () => { if (S.mode === 'watch') togglePlay(); });
  video.addEventListener('dblclick', () => { if (S.mode === 'watch') toggleFullscreen(); });
  $('#wVol').addEventListener('input', (e) => { video.volume = Number(e.target.value); video.muted = video.volume === 0; });
  $('#unmute').addEventListener('click', () => { video.muted = false; if (video.volume === 0) video.volume = 0.6; });
  document.addEventListener('fullscreenchange', () => { if (!document.fullscreenElement && S.mode === 'watch') pokeChrome(); });

  video.volume = S.prefs.volume ?? 0.9;
  video.muted = !!S.prefs.muted;
  syncVolume();

  // keyboard
  let chord = null, chordTimer;
  document.addEventListener('keydown', (e) => {
    const mod = e.metaKey || e.ctrlKey;
    const k = e.key;
    if (mod && k.toLowerCase() === 'k') { e.preventDefault(); modal && $('.palette') ? closeModal() : openPalette(); return; }
    if (modal) { if (k === 'Escape' && modal.dismissable) { e.preventDefault(); closeModal(); } return; }
    if (menuEl) {
      if (k === 'Escape') { e.preventDefault(); closeMenu(); }
      else if (k === 'ArrowDown' || k === 'ArrowUp') {
        e.preventDefault();
        const items = $$('.menu-item', menuEl); const i = items.indexOf(document.activeElement);
        items[(i + (k === 'ArrowDown' ? 1 : -1) + items.length) % items.length]?.focus();
      }
      return;
    }
    if (detailItem && k === 'Escape' && S.mode !== 'watch') { e.preventDefault(); closeDetail(); return; }
    if (document.body.classList.contains('picking')) { if (k === 'Escape' && started && curProfile()) { e.preventDefault(); hidePicker(); } return; }
    const t = e.target;
    const typing = t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable;
    if (typing) {
      if (k === 'Escape') { if (t.value) { t.value = ''; t.dispatchEvent(new Event('input', { bubbles: true })); } else t.blur(); }
      else if (k === 'ArrowDown' && t.id === 'filter') { e.preventDefault(); t.blur(); navGrid('down'); }
      else if (k === 'Enter' && t.id === 'filter' && gridList[0]) { e.preventDefault(); tune(gridList[0], { list: gridList }); setMode('watch'); }
      return;
    }
    if (mod || e.altKey) return;

    if (chord === 'g') {
      chord = null;
      const m = { h: 'home', c: 'channels', f: 'fav', t: 'guide', m: 'films', s: 'series' }[k.toLowerCase()];
      if (m) { e.preventDefault(); goPage(m, m === 'channels' ? { chip: null } : {}); }
      return;
    }

    const watching = S.mode === 'watch';
    if (watching && typeof epsPanelOpen === 'function' && epsPanelOpen() && epsKey(e)) return;
    if (watching && typeof subsPanelOpen === 'function' && subsPanelOpen() && subsKey(e)) return;
    const arrows = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right' };
    if (arrows[k]) {
      e.preventDefault();
      if (watching && S.current && S.current.vod) {
        if (k === 'ArrowLeft' || k === 'ArrowRight') seekBy(k === 'ArrowLeft' ? -10 : 10);
        else { video.volume = Math.max(0, Math.min(1, video.volume + (k === 'ArrowUp' ? 0.05 : -0.05))); video.muted = false; pokeChrome(); }
        return;
      }
      if (watching) {
        if (k === 'ArrowUp') zap(-1);
        else if (k === 'ArrowDown') zap(1);
        else { pokeChrome(); moveStrip(k === 'ArrowLeft' ? -1 : 1); }
        return;
      }
      if (S.page === 'home') navHome(arrows[k]); else navGrid(arrows[k]);
      return;
    }
    switch (k) {
      case 'Enter':
        if (watching) {
          // A player button reached with the keyboard or the remote presses itself.
          if (t.tagName === 'BUTTON' && t.closest('#screen') && (document.body.classList.contains('tv') || t.matches(':focus-visible'))) { pokeChrome(); break; }
          const ch = S.zapList[stripFocus];
          if (ch && (!S.current || ch.key !== S.current.key)) { tune(ch); pokeChrome(); }
          e.preventDefault();
        }
        break; // in browse views Enter clicks the focused button natively
      case 'Escape': case 'b': case 'B':
        if (watching) { e.preventDefault(); if (document.fullscreenElement) document.exitFullscreen(); setMode(browseMode()); }
        break;
      case 'j': case 'J': zap(1); break;
      case 'k': case 'K': zap(-1); break;
      case 'Backspace': e.preventDefault(); lastChannel(); break;
      case 's': case 'S': toggleFav(); break;
      case 'l': case 'L': {
        const t = document.activeElement?.closest?.('.tile') || $('.tile.kfocus');
        const ch = watching ? S.current : t ? S.byKey.get(t.dataset.key) : S.current;
        if (ch) { const r = (watching ? $('#wList') : t || $('#avatarBtn')).getBoundingClientRect(); openChannelMenu(ch, r.right, r.bottom + 8, { align: 'right' }); }
        break;
      }
      case 'e': case 'E': if (watching && S.current && S.current.kind === 'episode') toggleEpsPanel(); break;
      case 'f': case 'F': toggleFullscreen(); break;
      case 'P': if (e.shiftKey) { showPicker(); break; } togglePip(); break;
      case 'p': togglePip(); break;
      case 'm': case 'M': toggleMute(); break;
      case ' ': e.preventDefault(); togglePlay(); break;
      case '/': if (S.page !== 'home') { e.preventDefault(); $('#filter, #gfilter, #mFilter')?.focus(); } else { e.preventDefault(); openPalette(); } break;
      case '?': openShortcuts(); break;
      case ',': openSettings(); break;
      case 'g': case 'G': chord = 'g'; clearTimeout(chordTimer); chordTimer = setTimeout(() => (chord = null), 900); break;
      default:
        if (/^[1-9]$/.test(k)) {
          const favs = favList();
          const ch = favs[Number(k) - 1];
          if (ch) tune(ch, { list: favs }); else toast(`No favorite #${k} yet`);
        }
    }
  });
}

/* =========================================================
   Boot
   ========================================================= */
// lumen.config.json: { "playlist": "http://host:port/get.php?username=…&password=…&type=m3u_plus" }
// or { "server": "http://host:port", "username": "…", "password": "…" }. It always wins over the saved source.
async function applyConfig() {
  let cfg = null;
  try { cfg = await (await fetch('/api/config', { cache: 'no-store' })).json(); } catch {}
  if (!cfg) return;
  if (cfg.error) { toast(cfg.error, 'error'); return; }
  if (cfg.tmdbKey) DB.house.tmdbKey = String(cfg.tmdbKey).trim();
  let src = null;
  const name = cfg.name || 'My provider';
  try {
    if (cfg.server && cfg.username && cfg.password) src = { type: 'xtream', name, server: normServer(cfg.server), username: String(cfg.username), password: String(cfg.password) };
    else if (cfg.playlist) {
      let url = String(cfg.playlist).trim();
      if (!/^https?:\/\//i.test(url)) url = 'http://' + url;
      const x = xtreamFromUrl(url);
      src = x ? { type: 'xtream', name, ...x } : { type: 'm3u', name, url };
    }
  } catch (e) { toast('lumen.config.json: ' + e.message, 'error'); return; }
  if (!src) return;
  src.id = 'config';
  const h = DB.house;
  h.sources = [src, ...(h.sources || []).filter((s) => s.id !== 'config')];
  h.active = 'config';
  saveDB(true);
}
// The script files after this one define things the first screen draws with (homePrefs in categories.js, the sports rows
// in sports.js). They run before DOMContentLoaded; a fast answer from the server could otherwise reach renderHome ahead of them.
const scriptsReady = new Promise((res) => (document.readyState === 'complete' ? res() : document.addEventListener('DOMContentLoaded', res, { once: true })));
async function boot() {
  setTimeout(() => document.getElementById('splash')?.remove(), 1900);
  bind();
  layoutMini();
  const { db, fresh } = await loadDB();
  DB = db;
  await applyConfig();
  await scriptsReady;
  // Lumen's cover picks (media.js): wait briefly so the first rows draw with them, but never hold the launch for a slow file.
  if (typeof curatedReady !== 'undefined') await Promise.race([curatedReady, new Promise((res) => setTimeout(res, 1200))]);
  if (fresh) saveDB(true).then(() => Object.keys(localStorage).filter((k) => k.startsWith('zap:') && k !== 'zap:tints').forEach((k) => localStorage.removeItem(k)));
  const only = DB.profiles.length === 1 && !DB.profiles[0].pin ? DB.profiles[0] : null;
  if (only) enterProfile(only.id);
  else showPicker();
  requestAnimationFrame(renderTopbar);
  document.fonts && document.fonts.ready.then(renderTopbar);
}
boot();


/* =========================================================
   Profiles
   ========================================================= */
const HUES = [28, 352, 312, 262, 214, 186, 148, 48];
const initial = (n) => (String(n || '').trim()[0] || '?').toUpperCase();
const avatarHTML = (p, cls = '') => `<span class="pav ${cls}" style="--h:${p.hue}">${esc(initial(p.name))}</span>`;
const MARK_SVG = `<svg viewBox="0 0 64 64" aria-hidden="true"><rect x="6.78" y="17.30" width="0.45" height="29.40" rx="0.23" style="--i:0" class="h"/><rect x="6.43" y="20.95" width="1.15" height="21.25" rx="0.57" style="--i:0" class="b"/><rect x="10.35" y="11.07" width="0.45" height="41.85" rx="0.23" style="--i:1" class="h"/><rect x="10.13" y="15.57" width="0.88" height="3.58" rx="0.44" style="--i:1" class="t"/><rect x="10.13" y="22.56" width="0.88" height="25.87" rx="0.44" style="--i:1" class="b"/><rect x="13.92" y="7.25" width="0.45" height="49.50" rx="0.23" style="--i:2" class="h"/><rect x="13.30" y="11.75" width="1.68" height="9.02" rx="0.84" style="--i:2" class="t"/><rect x="13.30" y="24.16" width="1.68" height="28.09" rx="0.84" style="--i:2" class="b"/><rect x="17.49" y="4.59" width="0.45" height="54.82" rx="0.23" style="--i:3" class="h"/><rect x="17.11" y="9.09" width="1.20" height="13.28" rx="0.60" style="--i:3" class="t"/><rect x="17.11" y="25.77" width="1.20" height="29.14" rx="0.60" style="--i:3" class="b"/><rect x="21.06" y="2.72" width="0.45" height="58.57" rx="0.23" style="--i:4" class="h"/><rect x="20.18" y="7.22" width="2.21" height="16.76" rx="1.10" style="--i:4" class="t"/><rect x="20.18" y="27.38" width="2.21" height="29.40" rx="1.10" style="--i:4" class="b"/><rect x="24.63" y="1.46" width="0.45" height="61.08" rx="0.23" style="--i:5" class="h"/><rect x="24.09" y="5.96" width="1.53" height="19.62" rx="0.77" style="--i:5" class="t"/><rect x="24.09" y="28.99" width="1.53" height="29.05" rx="0.77" style="--i:5" class="b"/><rect x="28.20" y="0.74" width="0.45" height="62.53" rx="0.23" style="--i:6" class="h"/><rect x="27.06" y="5.24" width="2.74" height="21.96" rx="1.20" style="--i:6" class="t"/><rect x="27.06" y="30.59" width="2.74" height="28.17" rx="1.20" style="--i:6" class="b"/><rect x="31.77" y="0.50" width="0.45" height="63.00" rx="0.23" style="--i:7" class="h"/><rect x="31.07" y="5.00" width="1.86" height="23.80" rx="0.93" style="--i:7" class="t"/><rect x="31.07" y="32.20" width="1.86" height="26.80" rx="0.93" style="--i:7" class="b"/><rect x="35.35" y="0.74" width="0.45" height="62.53" rx="0.23" style="--i:8" class="h"/><rect x="34.20" y="5.24" width="2.74" height="25.17" rx="1.20" style="--i:8" class="t"/><rect x="34.20" y="33.81" width="2.74" height="24.96" rx="1.20" style="--i:8" class="b"/><rect x="38.92" y="1.46" width="0.45" height="61.08" rx="0.23" style="--i:9" class="h"/><rect x="38.38" y="5.96" width="1.53" height="26.05" rx="0.77" style="--i:9" class="t"/><rect x="38.38" y="35.41" width="1.53" height="22.62" rx="0.77" style="--i:9" class="b"/><rect x="42.49" y="2.72" width="0.45" height="58.57" rx="0.23" style="--i:10" class="h"/><rect x="41.61" y="7.22" width="2.21" height="26.40" rx="1.10" style="--i:10" class="t"/><rect x="41.61" y="37.02" width="2.21" height="19.76" rx="1.10" style="--i:10" class="b"/><rect x="46.06" y="4.59" width="0.45" height="54.82" rx="0.23" style="--i:11" class="h"/><rect x="45.68" y="9.09" width="1.20" height="26.14" rx="0.60" style="--i:11" class="t"/><rect x="45.68" y="38.63" width="1.20" height="16.28" rx="0.60" style="--i:11" class="b"/><rect x="49.63" y="7.25" width="0.45" height="49.50" rx="0.23" style="--i:12" class="h"/><rect x="49.02" y="11.75" width="1.68" height="25.09" rx="0.84" style="--i:12" class="t"/><rect x="49.02" y="40.24" width="1.68" height="12.02" rx="0.84" style="--i:12" class="b"/><rect x="53.20" y="11.07" width="0.45" height="41.85" rx="0.23" style="--i:13" class="h"/><rect x="52.99" y="15.57" width="0.88" height="22.87" rx="0.44" style="--i:13" class="t"/><rect x="52.99" y="41.84" width="0.88" height="6.58" rx="0.44" style="--i:13" class="b"/><rect x="56.77" y="17.30" width="0.45" height="29.40" rx="0.23" style="--i:14" class="h"/><rect x="56.43" y="21.80" width="1.15" height="18.25" rx="0.57" style="--i:14" class="t"/></svg>`;
let started = false;

function enterProfile(id) {
  const switching = started && PID !== id;
  PID = id;
  LS.set('profile', id);
  DB.data[id] ||= {};
  loadProfileState();
  hidePicker();
  video.volume = S.prefs.volume ?? 0.9;
  if (!started) {
    started = true;
    renderTopbar(); renderView();
    const src = activeSource() || S.sources[0];
    if (src) activate(src); else openAddSource(true);
    return;
  }
  if (switching) {
    stop();
    S.page = 'home'; S.plId = null; S.chip = null; S.chipSet = false;
    renderTopbar(); renderView(); page.scrollTop = 0; syncMode();
    toast(`Switched to ${curProfile().name}`);
  }
}

let pickerSeen = false;
function showPicker(manage = false) {
  closeMenu();
  if (S.mode === 'watch') setMode(browseMode());
  const el = $('#profiles');
  el.innerHTML = `<div class="pf-inner">
    <span class="brand big"><span class="mark">${MARK_SVG}</span><span class="wordmark">Lumen</span></span>
    <h1>${manage ? 'Manage profiles' : 'Who’s watching?'}</h1>
    <div class="pf-grid">
      ${DB.profiles.map((p, i) => `<button class="pf${manage ? ' editing' : ''}${p.id === PID ? ' current' : ''}" type="button" data-pf="${esc(p.id)}" style="--i:${i};--n:${DB.profiles.length + (DB.profiles.length < 8 ? 1 : 0)}">${avatarHTML(p)}${manage ? `<span class="pf-edit">${I('pencil')}</span>` : ''}<b>${esc(p.name)}</b><small>${p.id === PID && started ? 'Watching now' : p.pin ? 'PIN protected' : p.kids ? 'Kids' : 'Profile'}</small></button>`).join('')}
      ${DB.profiles.length < 8 ? `<button class="pf add" type="button" data-pf-add style="--i:${DB.profiles.length};--n:${DB.profiles.length + 1}"><span class="pav">${I('plus')}</span><b>Add profile</b><small>New</small></button>` : ''}
    </div>
    <div class="pf-actions">
      <button class="btn ${manage ? 'light' : 'line'}" type="button" data-pf-manage>${manage ? 'Done' : 'Manage profiles'}</button>
      ${started && curProfile() && !manage ? `<button class="btn line" type="button" data-pf-back>Back to ${esc(curProfile().name)}</button>` : ''}
    </div>
  </div>`;
  el.hidden = false;
  document.body.classList.add('picking');
  // The lamp opens into the avatars: on the first showing after launch they come out of the centre as the splash clears.
  if (!pickerSeen && !manage) { el.classList.add('from-splash'); el.style.setProperty('--d', Math.max(0, Math.round(1150 - performance.now()))); setTimeout(() => el.classList.remove('from-splash'), 2600); }
  pickerSeen = true;
  requestAnimationFrame(() => el.classList.add('open'));
  el.onclick = (e) => {
    const b = e.target.closest('[data-pf]');
    if (b) { const p = DB.profiles.find((x) => x.id === b.dataset.pf); return manage ? manageProfile(p) : pickProfile(p); }
    if (e.target.closest('[data-pf-add]')) return editProfile(null);
    if (e.target.closest('[data-pf-manage]')) return showPicker(!manage);
    if (e.target.closest('[data-pf-back]')) return hidePicker();
  };
  setTimeout(() => $('.pf', el)?.focus(), 60);
}
function hidePicker() {
  const el = $('#profiles');
  if (el.hidden) return;
  el.classList.remove('open');
  document.body.classList.remove('picking');
  setTimeout(() => { if (!el.classList.contains('open')) el.hidden = true; }, 450);
}
const pickerOpen = () => document.body.classList.contains('picking');

async function pickProfile(p) {
  if (!p) return;
  if (await unlocked(p)) enterProfile(p.id);
}
// A locked profile asks for its PIN before it can be edited too: the editor removes PINs and deletes profiles.
async function manageProfile(p) {
  if (p && await unlocked(p)) editProfile(p);
}
const unlocked = async (p) => !p.pin || p.id === PID || askPin(p);

async function pinHash(id, pin) {
  const b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`lumen:${id}:${pin}`));
  return [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('');
}
function askPin(p) {
  return new Promise((resolve) => {
    let done = false;
    const el = openModal(`<div class="modal narrow pin-modal"><button class="modal-close" data-close type="button">${I('x')}</button>
      <div class="modal-head center">${avatarHTML(p, 'lg')}<h3>${esc(p.name)} is locked</h3><p>Enter the four-digit PIN.</p></div>
      <div class="pin-boxes">${'<input inputmode="numeric" maxlength="1" autocomplete="off" aria-label="PIN digit">'.repeat(4)}</div></div>`,
      { onClose: () => { if (!done) resolve(false); } });
    const boxes = $$('.pin-boxes input', el);
    boxes[0].focus();
    boxes.forEach((b, i) => {
      b.addEventListener('input', async () => {
        b.value = b.value.replace(/\D/g, '').slice(-1);
        if (b.value && i < 3) { if (b.dataset.kb) boxes[i + 1].dataset.kb = '1'; boxes[i + 1].focus(); } // on a TV, keep the keyboard up for the next digit
        const pin = boxes.map((x) => x.value).join('');
        if (pin.length < 4) return;
        if ((await pinHash(p.id, pin)) === p.pin) { done = true; closeModal(true); resolve(true); return; }
        el.classList.remove('shake'); void el.offsetWidth; el.classList.add('shake');
        boxes.forEach((x) => (x.value = '')); boxes[0].focus();
      });
      b.addEventListener('keydown', (e) => { if (e.key === 'Backspace' && !b.value && i) boxes[i - 1].focus(); });
    });
  });
}

function editProfile(p) {
  const isNew = !p;
  const draft = { id: p ? p.id : uid(), name: p ? p.name : '', hue: p ? p.hue : HUES[DB.profiles.length % HUES.length], pin: p ? p.pin : null };
  const el = openModal(`<div class="modal"><button class="modal-close" data-close type="button">${I('x')}</button>
    <div class="modal-head"><h3>${isNew ? 'Add a profile' : 'Edit profile'}</h3><p>Each profile keeps its own favorites, playlists and history. Provider logins are shared.</p></div>
    <form id="pfForm" autocomplete="off">
      <div class="modal-body">
        <div class="pf-edit-row">
          <div class="pf-preview">${avatarHTML({ ...draft, name: draft.name || '?' }, 'lg')}</div>
          <div class="grow">
            <label class="field"><span>Name</span><input name="name" maxlength="24" value="${esc(draft.name)}" placeholder="Who’s this for?" required></label>
            <div class="swatches" role="radiogroup" aria-label="Colour">${HUES.map((h) => `<button type="button" class="sw${h === draft.hue ? ' on' : ''}" data-hue="${h}" style="--h:${h}" aria-label="Colour ${h}"></button>`).join('')}</div>
          </div>
        </div>
        <label class="field"><span>PIN<em>${draft.pin ? 'set. Type a new one to change it' : 'optional, 4 digits'}</em></span><input name="pin" inputmode="numeric" maxlength="4" placeholder="${draft.pin ? '••••' : 'No PIN'}"></label>
        ${draft.pin ? `<label class="check"><input type="checkbox" name="clearPin"><span>Remove the PIN</span></label>` : ''}
      </div>
      <div class="modal-foot">
        ${!isNew && DB.profiles.length > 1 ? `<button class="btn sm line danger" type="button" id="pfDel">${I('trash')}Delete profile</button>` : ''}
        <div class="grow"></div>
        <button class="btn sm line" type="button" data-close>Cancel</button>
        <button class="btn sm light" type="submit">${isNew ? 'Add profile' : 'Save'}</button>
      </div>
    </form></div>`);
  const name = $('[name=name]', el);
  const prev = $('.pf-preview', el);
  const paint = () => (prev.innerHTML = avatarHTML({ ...draft, name: name.value || '?' }, 'lg'));
  name.addEventListener('input', paint);
  name.focus();
  $$('.sw', el).forEach((b) => b.addEventListener('click', () => {
    draft.hue = Number(b.dataset.hue);
    $$('.sw', el).forEach((x) => x.classList.toggle('on', x === b));
    paint();
  }));
  $('#pfDel', el)?.addEventListener('click', () => {
    if (!confirm(`Delete ${p.name}? Their favorites, playlists and history are deleted too.`)) return;
    DB.profiles = DB.profiles.filter((x) => x.id !== p.id);
    delete DB.data[p.id];
    if (PID === p.id) { PID = null; stop(); }
    saveDB();
    closeModal(true);
    showPicker(DB.profiles.length > 1);
  });
  $('#pfForm', el).addEventListener('submit', async (e) => {
    e.preventDefault();
    const nm = name.value.trim();
    if (!nm) return name.focus();
    const pin = $('[name=pin]', el).value.trim();
    if (pin && !/^\d{4}$/.test(pin)) { toast('The PIN needs exactly 4 digits', 'error'); return; }
    let hash = draft.pin;
    if ($('[name=clearPin]', el)?.checked) hash = null;
    if (pin) hash = await pinHash(draft.id, pin);
    const rec = { id: draft.id, name: nm, hue: draft.hue, pin: hash };
    if (isNew) { DB.profiles.push(rec); DB.data[rec.id] = { favorites: [], hidden: {}, prefs: {}, playlists: [] }; }
    else Object.assign(p, rec);
    saveDB();
    closeModal(true);
    if (pickerOpen()) showPicker(!isNew && $('#profiles .pf.editing') != null);
    renderTopbar();
    toast(isNew ? `Added ${nm}` : 'Profile saved', 'ok');
  });
}

/* =========================================================
   Menus (account + channel)
   ========================================================= */
let menuEl = null, menuAnchor = null;
function closeMenu() { if (menuEl) { menuEl.remove(); menuEl = null; menuAnchor = null; } }
function menuToggle(anchor, open) { if (menuEl && menuAnchor === anchor) return closeMenu(); open(); menuAnchor = anchor; }
function openMenu(x, y, items, { align = 'left' } = {}) {
  closeMenu();
  const m = document.createElement('div');
  m.className = 'menu';
  m.setAttribute('role', 'menu');
  m.innerHTML = items.map((it, i) => it.sep ? '<div class="menu-sep"></div>'
    : it.head ? `<div class="menu-head">${esc(it.head)}</div>`
    : `<button class="menu-item${it.dim ? ' dim' : ''}" type="button" role="menuitem" data-mi="${i}">${it.html || `${it.icon ? I(it.icon) : ''}<span>${esc(it.label)}</span>`}${it.check != null ? `<span class="menu-check${it.check ? ' on' : ''}">${I('check')}</span>` : ''}${it.kbd ? `<kbd class="kbd">${it.kbd}</kbd>` : ''}</button>`).join('');
  document.body.appendChild(m);
  menuEl = m;
  const w = m.offsetWidth, h = m.offsetHeight;
  const left = Math.max(8, Math.min(innerWidth - w - 8, align === 'right' ? x - w : x));
  const top = y + h > innerHeight - 8 ? Math.max(8, innerHeight - h - 8) : y;
  m.style.left = left + 'px';
  m.style.top = top + 'px';
  m.style.transformOrigin = `${align === 'right' ? 'right' : 'left'} top`;
  m.addEventListener('click', (e) => {
    const b = e.target.closest('[data-mi]');
    if (!b) return;
    const it = items[Number(b.dataset.mi)];
    closeMenu();
    it.act && it.act();
  });
  requestAnimationFrame(() => m.querySelector('.menu-item')?.focus({ preventScroll: true }));
}

function openAccountMenu() {
  const btn = $('#avatarBtn');
  if (menuEl && menuAnchor === btn) return closeMenu();
  const r = btn.getBoundingClientRect();
  const me = curProfile();
  const others = DB.profiles.filter((x) => x.id !== PID);
  openMenu(r.right, r.bottom + 10, [
    ...(me ? [{ html: `${avatarHTML(me, 'md')}<span class="menu-me"><b>${esc(me.name)}</b><small>Edit profile</small></span>`, act: () => editProfile(me) }] : []),
    ...(others.length ? [{ sep: true }] : []),
    ...others.map((x) => ({ html: `${avatarHTML(x, 'sm')}<span>${esc(x.name)}</span>${x.pin ? I('lock', 'tail') : ''}`, act: () => pickProfile(x) })),
    { label: others.length ? 'All profiles' : 'Add a profile', icon: 'users', act: () => showPicker(true) },
    { sep: true },
    ...(S.groups.length ? [{ label: 'Customize', icon: 'grid', act: () => openCustomize('categories') }] : []),
    { label: S.sources.length ? 'Settings' : 'Add a source', icon: 'settings', act: () => (S.sources.length ? openSettings() : openAddSource(true)) },
    ...(document.body.classList.contains('tv') ? [] : [{ label: 'Keyboard shortcuts', icon: 'keyboard', act: openShortcuts }]),
  ], { align: 'right' });
  menuAnchor = btn;
}

function openChannelMenu(ch, x, y, opts) {
  if (!ch) return;
  const fav = favSet.has(ch.key);
  openMenu(x, y, [
    { head: cleanName(ch.name) },
    { label: 'Watch now', icon: 'play', act: () => { tune(ch); setMode('watch'); } },
    { label: fav ? 'Remove from favorites' : 'Add to favorites', icon: 'star', kbd: 'S', act: () => toggleFav(ch) },
    { sep: true },
    { head: 'Add to playlist' },
    ...S.playlists.map((pl) => ({ label: pl.name, icon: 'list', check: pl.keys.includes(ch.key), act: () => togglePlaylist(pl.id, ch) })),
    { label: 'New playlist…', icon: 'plus', dim: true, act: () => newPlaylist(ch) },
  ], opts);
}

/* =========================================================
   Playlists (per profile)
   ========================================================= */
function savePlaylists() { store.set('playlists', S.playlists); }
function afterListChange() {
  if (S.page === 'home') renderHome(true);
  else if (S.page === 'playlist' || S.page === 'fav') renderGridPage();
}
function togglePlaylist(id, ch) {
  const pl = S.playlists.find((p) => p.id === id);
  if (!pl) return;
  const has = pl.keys.includes(ch.key);
  pl.keys = has ? pl.keys.filter((k) => k !== ch.key) : [...pl.keys, ch.key];
  savePlaylists();
  toast(has ? `Removed from ${pl.name}` : `Added to ${pl.name}`, has ? '' : 'ok');
  afterListChange();
}
function promptName({ title, sub = '', value = '', placeholder = '', cta = 'Save' }, cb) {
  const el = openModal(`<div class="modal narrow"><button class="modal-close" data-close type="button">${I('x')}</button>
    <div class="modal-head"><h3>${esc(title)}</h3>${sub ? `<p>${esc(sub)}</p>` : ''}</div>
    <form autocomplete="off"><div class="modal-body"><label class="field"><input name="n" maxlength="40" value="${esc(value)}" placeholder="${esc(placeholder)}" required></label></div>
    <div class="modal-foot"><div class="grow"></div><button class="btn sm line" type="button" data-close>Cancel</button><button class="btn sm light" type="submit">${esc(cta)}</button></div></form></div>`);
  const inp = $('input', el);
  inp.focus(); inp.select();
  $('form', el).addEventListener('submit', (e) => { e.preventDefault(); const v = inp.value.trim(); if (!v) return; closeModal(true); cb(v); });
}
function newPlaylist(ch, open) {
  promptName({ title: 'New playlist', sub: ch ? `Starts with ${cleanName(ch.name)}.` : 'Only you see it.', placeholder: 'Sunday football, Late news…', cta: 'Create' }, (name) => {
    const pl = { id: uid(), name, keys: ch ? [ch.key] : [] };
    S.playlists.push(pl);
    savePlaylists();
    toast(ch ? `Added to ${name}` : `Created ${name}`, 'ok');
    if (open) goPage('playlist', { pl: pl.id }); else afterListChange();
  });
}
function renamePlaylist(id) {
  const pl = S.playlists.find((p) => p.id === id);
  if (!pl) return;
  promptName({ title: 'Rename playlist', value: pl.name }, (name) => { pl.name = name; savePlaylists(); renderGridPage(); });
}
function deletePlaylist(id) {
  const pl = S.playlists.find((p) => p.id === id);
  if (!pl || !confirm(`Delete “${pl.name}”? The channels stay, only the playlist goes.`)) return;
  S.playlists = S.playlists.filter((p) => p.id !== id);
  savePlaylists();
  toast(`Deleted ${pl.name}`);
  goPage('fav');
}


/* =========================================================
   TV guide: a timeline of what's on now and next
   ========================================================= */
const GUIDE_PX = 6;            // pixels per minute
const GUIDE_HOURS = 8;         // how far ahead the timeline reaches
const guide = { group: undefined, q: '', t0: 0, queue: [], active: 0 };
const guideStart = () => { const d = new Date(Date.now() - 30 * 60e3); d.setMinutes(d.getMinutes() < 30 ? 0 : 30, 0, 0); return d.getTime(); };
const gx = (t) => ((t - guide.t0) / 60e3) * GUIDE_PX;

function guideList() {
  if (guide.group === 'fav') return firstPerChannel(favList());
  if (guide.group === '@sports') return liveSportsChannels();
  return guide.group ? collapseVariants(groupList(guide.group)) : collapseVariants(visibleChannels()).slice(0, 400);
}
function guideDefaultGroup() {
  if (favList().length) return 'fav';
  const vis = S.groups.filter((g) => !hiddenSet().has(g.name));
  return (vis.find((g) => /sport|event|ppv|match|futbol|fútbol|football/i.test(g.name)) || vis[0] || {}).name || null;
}
function queueEPG(c) {
  if (epgCache.has(c.key) || epgPending.has(c.key) || guide.queue.includes(c)) return;
  guide.queue.push(c);
  pumpEPG();
}
function pumpEPG() {
  while (guide.active < 4 && guide.queue.length) {
    const c = guide.queue.shift();
    guide.active++;
    loadEPG(c).finally(() => { guide.active--; pumpEPG(); });
  }
}

function renderGuide() {
  const src = activeSource();
  if (guide.group === undefined) guide.group = guideDefaultGroup();
  guide.t0 = guideStart();
  guide.queue = [];
  guide.pv = '';
  const end = guide.t0 + GUIDE_HOURS * 3600e3;
  const width = gx(end);
  railScroll = $('.rail-scroll', view)?.scrollTop ?? railScroll;
  const list = guideList();
  const ticks = [];
  for (let t = guide.t0; t < end; t += 30 * 60e3) ticks.push(`<span class="g-tick" style="left:${gx(t)}px">${clock(t)}</span>`);
  const noEPG = src && src.type !== 'xtream' && !xmltv.urls.length;
  if (src && src.type !== 'xtream') ensureXMLTV();
  view.innerHTML = `
    <section class="grid-page guide-page">
      <header class="gp-head">
        <h1>Live TV</h1><div class="seg" role="tablist" aria-label="View"><button type="button" role="tab" data-page="channels" class="">Channels</button><button type="button" role="tab" data-page="guide" class="on">Guide</button></div>
        <button class="btn sm line" data-act="guide-now" type="button">${I('clock')}Now</button>
        <label class="filter">${I('search')}<input id="gfilter" placeholder="Find a match, show or team" autocomplete="off" spellcheck="false" value="${esc(guide.q)}"><kbd class="kbd">/</kbd></label>
      </header>
      <div class="lt-layout">
      ${railHTML('guide', guide.group === 'fav' ? '@fav' : guide.group || '')}
      <div class="lt-main">
      ${noEPG ? '' : '<div class="g-preview" id="gPreview" aria-live="polite"></div>'}
      ${xmltv.state === 'loading' ? `<div class="g-note">${I('clock')}Loading the full schedule from your provider. This can take a minute the first time.</div>` : ''}
      ${noEPG ? `<div class="empty">${I('calendar')}<h3>No schedule for this source</h3><p>This playlist doesn’t link to a guide file. Xtream Codes logins and playlists with an x-tvg-url include one.</p></div>` : `
      <div class="guide" id="guide">
        <div class="g-scroll" id="gScroll">
          <div class="g-canvas" style="width:calc(${width}px + var(--side))">
            <div class="g-head"><div class="g-corner">Today</div><div class="g-times" style="width:${width}px">${ticks.join('')}<span class="g-nowpill" id="gNowPill"></span></div></div>
            <div class="g-rows">
              ${list.map((c) => `<div class="g-row" data-grow="${esc(c.key)}">
                <button class="g-ch${S.current && S.current.key === c.key ? ' on' : ''}" type="button" data-gch="${esc(c.key)}" data-name="${esc(c.name)}">${cardHTML(c)}<span class="g-name"><b>${esc(cleanName(c.name))}</b></span></button>
                <div class="g-line" style="width:${width}px"><span class="g-loading"></span></div>
              </div>`).join('') || `<div class="empty">${I('tv')}<h3>No channels here</h3></div>`}
            </div>
            <div class="g-now" id="gNow"></div>
          </div>
        </div>
      </div>`}
      </div></div>
    </section>`;
  bindRail(view);
  const gf = $('#gfilter');
  gf.addEventListener('input', () => { guide.q = gf.value; applyGuideFilter(); });
  if (noEPG) return;
  placeNowLine();
  const sc = $('#gScroll');
  sc.scrollLeft = Math.max(0, gx(Date.now()) - 120);
  sc.addEventListener('scroll', guideStickSoon, { passive: true });
  const io = new IntersectionObserver((es) => es.forEach((e) => {
    if (!e.isIntersecting) return;
    io.unobserve(e.target);
    const c = S.byKey.get(e.target.dataset.grow);
    if (!c) return;
    if (epgCache.has(c.key)) paintGuideRow(c); else queueEPG(c);
  }), { root: sc, rootMargin: '400px 0px' });
  $$('.g-row', view).forEach((r) => io.observe(r));
  if (guide.q) applyGuideFilter();
}

function paintGuideRow(c) {
  const row = $(`.g-row[data-grow="${CSS.escape(c.key)}"]`, view);
  if (!row) return;
  const line = $('.g-line', row);
  const d = epgCache.get(c.key);
  const end = guide.t0 + GUIDE_HOURS * 3600e3;
  const items = d ? d.items.filter((e) => e.end > guide.t0 && e.start < end) : [];
  const now = Date.now();
  const q = norm(guide.q);
  line.innerHTML = items.length ? items.map((e) => {
    const l = Math.max(0, gx(e.start)), r = Math.min(gx(end), gx(e.end));
    const live = e.start <= now && e.end > now;
    const hit = q && norm(e.title).includes(q);
    const pct = live ? ((now - e.start) / (e.end - e.start)) * 100 : 0;
    return `<button class="g-prog${live ? ' live' : ''}${e.end <= now ? ' past' : ''}${hit ? ' hit' : ''}" type="button" data-gch="${esc(c.key)}" data-s="${e.start}" style="left:${l}px;width:${Math.max(24, r - l - 6)}px" aria-label="${esc(e.title)}, ${clock(e.start)} to ${clock(e.end)}">
      <span class="g-txt"><b>${esc(e.title)}</b><small>${clock(e.start)} – ${clock(e.end)}</small></span>${live ? `<i class="g-bar"><i style="width:${pct.toFixed(1)}%"></i></i>` : ''}</button>`;
  }).join('') : `<span class="g-empty">No listings</span>`;
  row.dataset.match = q ? (items.some((e) => norm(e.title).includes(q)) || norm(c.name).includes(q) ? '1' : '0') : '';
  guideStickSoon();
  // The preview starts on the first channel with something on now.
  if (!guide.pv) { const n = items.find((e) => e.start <= now && e.end > now); if (n) guidePreview(c.key, n.start); }
  else if (guide.pv.startsWith(c.key + ':')) guidePreview(c.key, guide.pv.slice(c.key.length + 1));
}

// The panel above the guide: whatever the pointer or the remote is on.
function guidePreview(key, start) {
  const box = $('#gPreview');
  const c = S.byKey.get(key);
  const d = epgCache.get(key);
  const e = d && d.items.find((x) => x.start === Number(start));
  if (!box || !c || !e) return;
  guide.pv = key + ':' + e.start;
  const now = Date.now();
  const live = e.start <= now && e.end > now;
  const when = live ? leftText(e.end - now) : e.end <= now ? 'Ended' : `Starts in ${leftText(e.start - now).replace(' left', '')}`;
  const day = new Date(e.start).toDateString() === new Date().toDateString() ? '' : new Date(e.start).toLocaleDateString([], { weekday: 'long' }) + ' ';
  box.innerHTML = `<div class="gpv-art">${cardHTML(c)}</div>
    <div class="gpv-text">
      <div class="gpv-meta">${live ? '<span class="live-pill">Live</span>' : ''}<span class="gpv-ch">${esc(cleanName(c.name))}</span><span class="w-dot"></span><span>${day}${clock(e.start)} – ${clock(e.end)}</span><span class="w-dot"></span><span>${when}</span></div>
      <h2 class="gpv-title">${esc(e.title)}</h2>
      ${e.desc ? `<p class="gpv-desc">${esc(e.desc)}</p>` : ''}
    </div>`;
}
function guidePreviewFrom(el) {
  if (S.page !== 'guide' || !el || !el.closest) return;
  const p = el.closest('.g-prog');
  if (p) return guide.pv !== p.dataset.gch + ':' + p.dataset.s && guidePreview(p.dataset.gch, p.dataset.s);
  const ch = el.closest('.g-ch');
  const n = ch && epgNow(S.byKey.get(ch.dataset.gch));
  if (n) guidePreview(ch.dataset.gch, n.start);
}
document.addEventListener('mouseover', (e) => guidePreviewFrom(e.target));
document.addEventListener('focusin', (e) => guidePreviewFrom(e.target));

let guideFilterTimer;
function applyGuideFilter() {
  clearTimeout(guideFilterTimer);
  guideFilterTimer = setTimeout(() => {
    const q = norm(guide.q);
    const list = guideList();
    if (q) list.forEach(queueEPG);  // searching needs every row's listings
    list.forEach((c) => { if (epgCache.has(c.key)) paintGuideRow(c); });
    $('#guide')?.classList.toggle('filtering', !!q);
  }, 180);
}
function guideStick() {
  const sc = $('#gScroll');
  if (!sc) return;
  const x = sc.scrollLeft + 6;
  const cells = $$('.g-prog', sc);
  const shifts = cells.map((p) => { const l = p.offsetLeft, w = p.offsetWidth; return l < x && l + w > x ? Math.max(0, Math.min(w - 90, x - l)) : 0; });
  cells.forEach((p, i) => { const s = shifts[i] + 'px'; if (p.style.getPropertyValue('--shift') !== s) p.style.setProperty('--shift', s); });
}
let stickRaf = 0;
const guideStickSoon = () => { if (!stickRaf) stickRaf = requestAnimationFrame(() => { stickRaf = 0; guideStick(); }); };
function placeNowLine() {
  const n = $('#gNow');
  if (n) n.style.left = `calc(var(--side) + ${gx(Date.now())}px)`;
  const p = $('#gNowPill');
  if (p) { p.style.left = gx(Date.now()) + 'px'; p.textContent = clock(Date.now()); }
}
function guideNow() {
  const sc = $('#gScroll');
  if (sc) sc.scrollTo({ left: Math.max(0, gx(Date.now()) - 120), behavior: 'smooth' });
}
setInterval(() => { if (S.page === 'guide') { placeNowLine(); guideList().forEach((c) => epgCache.has(c.key) && paintGuideRow(c)); } }, 60e3);
