/* =========================================================
   Subtitles: tracks inside the stream, your own .srt/.vtt files,
   and OpenSubtitles search for films and episodes.
   Lumen draws every subtitle through one text track it owns, so timing and size work the same for all of them.
   ========================================================= */
window.SUB = window.SUB || {};
const SUB = window.SUB;
Object.assign(SUB, { track: null, cues: [], label: '', key: '', lang: '', fileId: 0, offset: 0, search: null, autoFor: '' });
const SUB_LANGS = [['en', 'English'], ['es', 'Spanish'], ['no', 'Norwegian'], ['fr', 'French'], ['de', 'German'], ['pt-pt', 'Portuguese'], ['pt-br', 'Portuguese (Brazil)'], ['it', 'Italian'], ['nl', 'Dutch'], ['sv', 'Swedish'], ['da', 'Danish'], ['ar', 'Arabic'], ['tr', 'Turkish'], ['pl', 'Polish']];
const subPrefs = () => Object.assign({ lang: 'en', auto: false, size: 'm' }, S.prefs.subs || {});
function setSubPrefs(p) { S.prefs.subs = { ...subPrefs(), ...p }; store.set('prefs', S.prefs); }

fetch('/api/subs/status').then((r) => r.json()).then((d) => { SUB.search = !!d.search; }).catch(() => { SUB.search = false; });

function lumenTrack() {
  if (!SUB.track) { SUB.track = video.addTextTrack('subtitles', 'Lumen', 'und'); SUB.track.mode = 'disabled'; }
  return SUB.track;
}
const streamTracks = () => [...video.textTracks].filter((t) => t !== SUB.track && (t.kind === 'subtitles' || t.kind === 'captions'));

/* ---------- parsing (.srt and .vtt) ---------- */
function parseTime(t) {
  const m = /(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})/.exec(t);
  return m ? (Number(m[1] || 0) * 3600 + Number(m[2]) * 60 + Number(m[3]) + Number(m[4].padEnd(3, '0')) / 1000) : NaN;
}
function parseSubs(text) {
  const blocks = String(text).replace(/^﻿/, '').replace(/\r\n?/g, '\n').split(/\n{2,}/);
  const out = [];
  for (const b of blocks) {
    const lines = b.split('\n');
    const i = lines.findIndex((l) => l.includes('-->'));
    if (i < 0) continue;
    const [a, z] = lines[i].split('-->');
    const s = parseTime(a), e = parseTime(z);
    const t = lines.slice(i + 1).join('\n').replace(/\{\\[^}]*\}/g, '').replace(/<(?!\/?[ibu]>)[^>]+>/g, '').trim();
    if (!isNaN(s) && !isNaN(e) && t) out.push({ s, e, t });
  }
  return out;
}

/* ---------- showing ---------- */
function paintCues() {
  const tr = lumenTrack();
  for (const c of [...(tr.cues || [])]) tr.removeCue(c);
  for (const c of SUB.cues) {
    const s = Math.max(0, c.s + SUB.offset), e = Math.max(s + 0.05, c.e + SUB.offset);
    try { tr.addCue(new VTTCue(s, e, c.t)); } catch {}
  }
}
function showLumenTrack(cues, label) {
  SUB.cues = cues; SUB.label = label; SUB.offset = 0;
  SUB.key = S.current ? S.current.key : '';
  paintCues();
  for (const t of streamTracks()) t.mode = 'disabled';
  lumenTrack().mode = 'showing';
  paintSubsBtn();
  // With the panel open the list itself shows what is on.
  if (!subsPanelOpen()) toast(`Subtitles on: ${label}`, 'ok');
}
function selectStreamTrack(t) {
  for (const x of streamTracks()) x.mode = x === t ? 'showing' : 'disabled';
  lumenTrack().mode = 'disabled';
  paintSubsBtn();
}
function subsOff() {
  for (const x of streamTracks()) x.mode = 'disabled';
  if (SUB.track) SUB.track.mode = 'disabled';
  paintSubsBtn();
}
const lumenOn = () => !!(SUB.track && SUB.track.mode === 'showing' && SUB.cues.length && SUB.key === (S.current && S.current.key));
const subsShowing = () => (SUB.track && SUB.track.mode === 'showing' && SUB.cues.length) || streamTracks().some((t) => t.mode === 'showing');
function paintSubsBtn() {
  const b = document.getElementById('wSubs');
  if (b) b.classList.toggle('on', !!subsShowing());
  scr.dataset.subsize = subPrefs().size;
}
const offsetText = () => (SUB.offset === 0 ? 'In sync' : SUB.offset > 0 ? `${SUB.offset}s later` : `${-SUB.offset}s earlier`);
function nudge(d) {
  if (!SUB.cues.length || SUB.track.mode !== 'showing') return toast('Timing works on subtitles Lumen loaded');
  SUB.offset = Math.round((SUB.offset + d) * 10) / 10;
  paintCues();
  if (!subsPanelOpen()) toast(`Subtitles ${SUB.offset === 0 ? 'in sync' : offsetText()}`);
}

/* ---------- loading ---------- */
function loadSubFile(file) {
  if (!file) return;
  if (!/\.(srt|vtt|sub|txt)$/i.test(file.name)) return toast('Use an .srt or .vtt file', 'error');
  file.text().then((t) => {
    const cues = parseSubs(t);
    if (!cues.length) return toast('No subtitles found in that file', 'error');
    SUB.lang = ''; SUB.fileId = 0;
    showLumenTrack(cues, file.name.replace(/\.[^.]+$/, ''));
    paintSubsPanel();
  });
}
function pickSubFile() {
  const inp = document.createElement('input');
  inp.type = 'file'; inp.accept = '.srt,.vtt,.sub,.txt';
  inp.onchange = () => loadSubFile(inp.files[0]);
  inp.click();
}
async function subQuery(c) {
  if (!c || !c.vod) return null;
  if (c.kind === 'episode') {
    const show = mediaItem(c.seriesKey);
    const t = show ? await tmdbFor(show).catch(() => null) : null;
    return { type: 'episode', tmdb: t ? t.id : '', query: c.seriesName || c.name, season: c.season, episode: c.num, title: `${c.seriesName || c.name} S${c.season}:E${c.num}` };
  }
  const item = c.item || mediaItem(c.key);
  const t = item ? await tmdbFor(item).catch(() => null) : null;
  return { type: 'movie', tmdb: t ? t.id : '', query: c.name, year: (item && item.year) || '', title: c.name };
}
// Every file OpenSubtitles has for this title in one language, best first: trusted uploaders, then human-made, then most downloaded.
// Kept per title and language, so going back to the list costs nothing.
const SUB_FOUND = new Map();
const SUB_MAX = 12;
async function searchSubs(c, lang) {
  const k = `${c.key}|${lang}`;
  if (SUB_FOUND.has(k)) return SUB_FOUND.get(k);
  const q = await subQuery(c);
  if (!q) return { error: 'Search works for films and episodes' };
  const p = new URLSearchParams({ lang, type: q.type, tmdb: q.tmdb || '', query: q.query || '', year: q.year || '', season: q.season || '', episode: q.episode || '' });
  const r = await fetch('/api/subs/search?' + p);
  const d = await r.json().catch(() => ({}));
  if (!r.ok) return { error: d.error || `Search failed (${r.status})` };
  const seen = new Set();
  const list = (d.results || []).filter((x) => x.id && !seen.has(x.id) && seen.add(x.id))
    .sort((a, b) => (b.trusted - a.trusted) || (a.ai - b.ai) || (b.downloads - a.downloads)).slice(0, SUB_MAX);
  const res = { list, title: q.title };
  SUB_FOUND.set(k, res);
  return res;
}
async function loadSubId(x, lang) {
  const r = await fetch('/api/subs/file?id=' + encodeURIComponent(x.id));
  if (!r.ok) { const d = await r.json().catch(() => ({})); throw new Error(d.error || `Download failed (${r.status})`); }
  const cues = parseSubs(await r.text());
  if (!cues.length) throw new Error('That subtitle file was empty');
  SUB.lang = lang; SUB.fileId = x.id;
  showLumenTrack(cues, subLangName(lang));
}

// What to call a file in the list. Uploaders name them after the copy of the film they were timed for
// ("Bad.Day.for.the.Cut.2017.WEB-DL.XviD.AC3-FGT"); the part after the year or episode number is what tells
// two files apart, so show that: "WEB-DL XviD AC3-FGT". The Apple TV app applies the same rule (Subs.fileName).
function subFileName(raw) {
  const n = String(raw || '').split(/\r?\n/)[0].trim().replace(/\.(srt|vtt|sub|ass|ssa|txt)$/i, '');
  const tidy = (s) => s.replace(/[._]/g, (ch, i, all) => (ch === '.' && /\d/.test(all[i - 1] || '') && /\d/.test(all[i + 1] || '') ? '.' : ' '))
    .replace(/\bH 26([45])\b/gi, 'H.26$1').replace(/\s+/g, ' ').replace(/^[\s\-)\]]+|[\s\-(\[]+$/g, '');
  const m = /^.*(?:^|[ ._(\[-])(?:(?:19|20)\d{2}|S\d{1,2}[ ._]?E\d{1,3}|\d{1,2}x\d{2,3})(?:$|[ ._)\]-]+)(.*)$/i.exec(n);
  const rest = m ? tidy(m[1]) : '';
  return rest.length >= 3 ? rest : tidy(n);
}
const subLangName = (k) => (SUB_LANGS.find((l) => l[0] === k) || [k, String(k).toUpperCase()])[1];
// One step: pick a language and Lumen fetches the best match for this title and turns it on.
// The other files stay one press away in the panel, for when the first is wrong or out of sync.
async function fetchSubs(lang) {
  const c = S.current;
  if (!c || !c.vod) return false;
  setSubPrefs({ lang });
  const name = subLangName(lang);
  const fail = (msg) => { SP.err = msg; if (!subsPanelOpen()) toast(msg, 'error'); return false; };
  if (SUB.search === false) return fail(typeof TV !== 'undefined' && TV.on ? 'Subtitle search isn’t included in this version' : 'Subtitle search needs an OpenSubtitles API key in lumen.config.json');
  if (!subsPanelOpen()) toast(`Getting ${name} subtitles…`);
  const res = await searchSubs(c, lang).catch((e) => ({ error: e.message }));
  if (S.current !== c) return false;
  if (res.error) return fail(res.error);
  if (!res.list.length) return fail(`No ${name} subtitles for this one yet`);
  for (const x of res.list.slice(0, 3)) {
    if (SP.bad.has(x.id)) continue;
    try { await loadSubId(x, lang); return true; } catch { SP.bad.add(x.id); }
    if (S.current !== c) return false;
  }
  return fail(`Couldn't load ${name} subtitles`);
}

/* ---------- the panel: Audio and subtitles ----------
   A drawer beside the picture, so the subtitles stay in view while you choose. It stays open after every pick.
   Three pages: the main one; the files for one language (try another when the first is wrong or out of sync,
   and set the timing); and the other languages. Back steps out one page, then closes. */
const SP = { view: 'main', lang: '', busy: 0, loading: false, err: '', bad: new Set() };
const subsPanel = () => document.getElementById('wSubsPanel');
function subsPanelOpen() { const p = subsPanel(); return !!p && !p.hidden; }
function closeSubsPanel() {
  const p = subsPanel();
  if (!p || p.hidden) return false;
  p.hidden = true;
  scr.classList.remove('subs-open');
  return true;
}
function openSubsPanel() {
  const p = subsPanel();
  if (!p || !S.current) return;
  if (typeof closeEpsPanel === 'function') closeEpsPanel();
  if (typeof closeMenu === 'function') closeMenu();
  SP.view = 'main'; SP.err = '';
  p.hidden = false;
  scr.classList.add('subs-open');
  pokeChrome();
  paintSubsPanel('current');
}
// Back: a list steps back to the main page (onto the row it came from); the main page closes.
function subsPanelBack() {
  if (!subsPanelOpen()) return false;
  if (SP.view === 'main') { closeSubsPanel(); return true; }
  const from = SP.view === 'files' && subPrefs().lang === SP.lang ? `[data-sp="lang"]` : '[data-sp="langs"]';
  SP.view = 'main'; SP.err = '';
  paintSubsPanel(from);
  return true;
}
function subsFocus(el) {
  if (!el) return;
  if (typeof TV !== 'undefined' && TV.on && typeof tvFocus === 'function') return tvFocus(el, subsPanel());
  el.focus({ preventScroll: true });
  el.scrollIntoView({ block: 'nearest' });
}
// The button a repaint should land on again: the same action with the same file, language, track or step.
function subsKeep(el) {
  if (!el || !el.dataset || !el.dataset.sp) return '';
  const d = el.dataset;
  return `[data-sp="${d.sp}"]` + ['id', 'lang', 'i', 'd', 'size'].map((k) => (d[k] !== undefined ? `[data-${k}="${d[k]}"]` : '')).join('');
}
// focus: a selector to land on, 'current' for the row that is on, or false to repaint in place (focus stays where it was).
function paintSubsPanel(focus) {
  const p = subsPanel(), c = S.current;
  if (!p || p.hidden || !c) return;
  const keep = focus === false && p.contains(document.activeElement) ? subsKeep(document.activeElement) || '.wbtn' : '';
  const prefs = subPrefs(), isVod = !!c.vod, on = lumenOn();
  const tv = document.body.classList.contains('tv');
  const row = (attrs, label, { small = '', check = false, end = '' } = {}) =>
    `<button class="ws-row${check ? ' on' : ''}" type="button" ${attrs}${check ? ' aria-current="true"' : ''}><span class="ws-check">${check ? I('check') : ''}</span><span class="ws-text"><b>${esc(label)}</b>${small ? `<small>${esc(small)}</small>` : ''}</span>${end}</button>`;
  const head = (title, back) => `<div class="we-head">${back ? `<button class="wbtn" type="button" data-sp="back" title="Back" aria-label="Back">${I('arrowLeft')}</button>` : ''}<h2>${esc(title)}</h2><button class="wbtn" type="button" data-sp="close" title="Close (Esc)" aria-label="Close">${I('x')}</button></div>`;
  const sec = (t) => `<div class="ws-sec">${esc(t)}</div>`;
  const chev = `<span class="ws-end">${I('chevRight')}</span>`;
  const timing = on ? `${sec('Timing')}<div class="ws-step"><button class="ws-btn" type="button" data-sp="nudge" data-d="-0.5" aria-label="Show subtitles earlier">${I('chevLeft')}<span>Earlier</span></button><span class="ws-off" aria-live="polite">${esc(offsetText())}</span><button class="ws-btn" type="button" data-sp="nudge" data-d="0.5" aria-label="Show subtitles later"><span>Later</span>${I('chevRight')}</button></div>` : '';
  let html;
  if (SP.view === 'files') {
    const res = SUB_FOUND.get(`${c.key}|${SP.lang}`);
    const name = subLangName(SP.lang);
    let body;
    if (SP.err) body = `<p class="ws-note">${esc(SP.err)}</p>${row('data-sp="retry"', 'Try again')}`;
    else if (!res) body = `<p class="ws-note">Getting ${esc(name)} subtitles…</p>${[0, 1, 2].map(() => '<div class="skel ws-skel"></div>').join('')}`;
    else body = `${sec(res.list.length === 1 ? '1 file' : `${res.list.length} files`)}${res.list.map((x, i) => {
      const bits = [x.downloads ? `${fmt(x.downloads)} downloads` : '', x.trusted ? 'Trusted uploader' : '', x.hi ? 'For hard of hearing' : '', x.forced ? 'Foreign parts only' : '', x.ai ? 'Machine translated' : ''].filter(Boolean);
      const state = SP.busy === x.id ? 'Loading…' : SP.bad.has(x.id) ? 'Couldn’t load this one' : bits.join(' · ');
      return row(`data-sp="file" data-id="${esc(x.id)}"`, subFileName(x.name) || `${name} ${i + 1}`, { small: state, check: on && SUB.lang === SP.lang && SUB.fileId === x.id });
    }).join('')}<p class="ws-note">Wrong words or out of step? Try the next file.</p>${on && SUB.lang === SP.lang ? timing : ''}`;
    html = `${head(`${name} subtitles`, true)}<div class="ws-body">${body}</div>`;
  } else if (SP.view === 'langs') {
    html = `${head('More languages', true)}<div class="ws-body">${SUB_LANGS.filter(([k]) => k !== prefs.lang).map(([k, n]) => row(`data-sp="pick" data-lang="${k}"`, n, { end: chev })).join('')}</div>`;
  } else {
    const auds = typeof audioTracks === 'function' ? audioTracks() : [];
    const tracks = streamTracks();
    const res = SUB_FOUND.get(`${c.key}|${prefs.lang}`);
    const mine = on && SUB.lang === prefs.lang;
    const idx = mine && res ? res.list.findIndex((x) => x.id === SUB.fileId) : -1;
    const langSmall = mine ? (idx >= 0 ? `On · file ${idx + 1} of ${res.list.length}` : 'On') : 'Choose a file';
    html = `${head('Audio and subtitles', false)}<div class="ws-body">
      ${auds.length > 1 ? sec('Audio') + auds.map((t, i) => row(`data-sp="audio" data-i="${i}"`, t.label, { check: !!t.on })).join('') : ''}
      ${sec('Subtitles')}
      ${row('data-sp="off"', 'Off', { check: !subsShowing() })}
      ${tracks.map((t, i) => row(`data-sp="stream" data-i="${i}"`, t.label || (t.language ? subLangName(t.language) : `Track ${i + 1}`), { small: 'In this video', check: t.mode === 'showing' })).join('')}
      ${on && !SUB.lang ? row('data-sp="own"', SUB.label, { small: 'Your file', check: true }) : ''}
      ${isVod ? row(`data-sp="lang" data-lang="${esc(prefs.lang)}"`, subLangName(prefs.lang), { small: langSmall, check: mine, end: chev }) + row('data-sp="langs"', 'More languages', { end: chev }) : ''}
      ${timing}
      ${sec('Size')}<div class="ws-seg" role="group" aria-label="Subtitle size">${[['s', 'Small'], ['m', 'Medium'], ['l', 'Large']].map(([k, n]) => `<button class="ws-btn${prefs.size === k ? ' on' : ''}" type="button" data-sp="size" data-size="${k}"${prefs.size === k ? ' aria-pressed="true"' : ''}>${n}</button>`).join('')}</div>
      ${isVod ? row('data-sp="auto"', 'Turn on for everything', { small: prefs.auto ? `${subLangName(prefs.lang)} subtitles start by themselves` : 'Only when you ask', end: `<span class="switch${prefs.auto ? ' on' : ''}" aria-hidden="true"><i></i></span>` }) : ''}
      ${tv ? '' : row('data-sp="load"', 'Load a file…', { small: '.srt or .vtt from this computer' })}
    </div>`;
  }
  p.innerHTML = html;
  if (focus === false && !keep) return;
  const el = keep ? p.querySelector(keep) : typeof focus === 'string' && focus !== 'current' ? p.querySelector(focus) : null;
  subsFocus(el || p.querySelector('.ws-row.on') || p.querySelector('.ws-row, .ws-btn') || p.querySelector('.wbtn'));
}
// The files page for one language: find them, and if nothing from that language is on yet, turn on the best one.
async function openSubFiles(lang) {
  const c = S.current;
  if (!c) return;
  setSubPrefs({ lang });
  SP.view = 'files'; SP.lang = lang; SP.err = '';
  paintSubsPanel();
  const here = () => S.current === c && subsPanelOpen() && SP.view === 'files' && SP.lang === lang;
  if (lumenOn() && SUB.lang === lang && SUB_FOUND.has(`${c.key}|${lang}`)) return paintSubsPanel('current');
  SP.loading = true;
  await fetchSubs(lang);
  SP.loading = false;
  if (here()) paintSubsPanel('current');
}
async function useSubFile(id) {
  const c = S.current, lang = SP.lang;
  const res = c && SUB_FOUND.get(`${c.key}|${lang}`);
  const x = res && res.list.find((f) => String(f.id) === String(id));
  if (!x || SP.busy) return;
  const sel = `[data-sp="file"][data-id="${x.id}"]`;
  SP.busy = x.id; SP.bad.delete(x.id);
  paintSubsPanel(sel);
  try { await loadSubId(x, lang); } catch { SP.bad.add(x.id); }
  SP.busy = 0;
  if (S.current === c && subsPanelOpen()) paintSubsPanel(sel);
}
function subsPanelAct(b) {
  const a = b.dataset.sp, self = (extra = '') => `[data-sp="${a}"]${extra}`;
  pokeChrome();
  if (a === 'close') { closeSubsPanel(); return document.getElementById('wSubs')?.focus({ preventScroll: true }); }
  if (a === 'back') return subsPanelBack();
  if (a === 'off') { subsOff(); return paintSubsPanel(self()); }
  if (a === 'audio') { const t = audioTracks()[Number(b.dataset.i)]; if (t) setAudioTrack(t); return setTimeout(() => paintSubsPanel(self(`[data-i="${b.dataset.i}"]`)), 60); }
  if (a === 'stream') { const t = streamTracks()[Number(b.dataset.i)]; if (t) selectStreamTrack(t); return paintSubsPanel(self(`[data-i="${b.dataset.i}"]`)); }
  if (a === 'own') { for (const t of streamTracks()) t.mode = 'disabled'; lumenTrack().mode = 'showing'; paintSubsBtn(); return paintSubsPanel(self()); }
  if (a === 'lang' || a === 'pick') return openSubFiles(b.dataset.lang);
  if (a === 'langs') { SP.view = 'langs'; return paintSubsPanel(); }
  if (a === 'file') return useSubFile(b.dataset.id);
  if (a === 'retry') { const c = S.current; if (c) SUB_FOUND.delete(`${c.key}|${SP.lang}`); return openSubFiles(SP.lang); }
  if (a === 'nudge') { nudge(Number(b.dataset.d)); return paintSubsPanel(self(`[data-d="${b.dataset.d}"]`)); }
  if (a === 'size') { setSubPrefs({ size: b.dataset.size }); paintSubsBtn(); return paintSubsPanel(self(`[data-size="${b.dataset.size}"]`)); }
  if (a === 'auto') { setSubPrefs({ auto: !subPrefs().auto }); return paintSubsPanel(self()); }
  if (a === 'load') return pickSubFile();
}
// Keyboard on a computer: Up and Down walk the rows, Left and Right move along a line of buttons (timing, size) or step back, Esc steps out.
function subsKey(e) {
  const k = e.key, p = subsPanel();
  if (k === 'Escape') { e.preventDefault(); e.stopImmediatePropagation(); subsPanelBack(); if (!subsPanelOpen()) document.getElementById('wSubs')?.focus({ preventScroll: true }); return true; }
  if (k === 'Enter' || k === ' ') { pokeChrome(); return true; } // the focused row presses itself
  if (!['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'].includes(k)) return false;
  e.preventDefault();
  const cur = document.activeElement;
  const line = cur && cur.closest && cur.closest('.ws-step, .ws-seg');
  if (k === 'ArrowLeft' || k === 'ArrowRight') {
    if (line) { const b = [...line.querySelectorAll('button')]; const n = b[b.indexOf(cur) + (k === 'ArrowLeft' ? -1 : 1)]; if (n) n.focus({ preventScroll: true }); }
    else if (k === 'ArrowLeft' && SP.view !== 'main') subsPanelBack();
    else if (k === 'ArrowRight' && cur && cur.matches && cur.matches('[data-sp="lang"], [data-sp="langs"], [data-sp="pick"]')) cur.click();
    return true;
  }
  // One stop per line: a row, or the button you were last on in a line of buttons.
  const stops = [...p.querySelectorAll('.ws-row, .ws-step, .ws-seg, .we-head')];
  const at = stops.findIndex((s) => s === cur || s.contains(cur));
  const next = stops[Math.max(0, Math.min(stops.length - 1, (at < 0 ? 0 : at) + (k === 'ArrowDown' ? 1 : -1)))];
  if (next) subsFocus(next.matches('.ws-row') ? next : next.querySelector('.on') || next.querySelector('button'));
  return true;
}

/* ---------- wiring ---------- */
document.addEventListener('click', (e) => {
  if (e.target.closest('[data-act="subs"]')) { if (!closeSubsPanel()) openSubsPanel(); return; }
  const b = e.target.closest('#wSubsPanel [data-sp]');
  if (b) subsPanelAct(b);
});
document.addEventListener('keydown', (e) => {
  if (S.mode !== 'watch' || e.metaKey || e.ctrlKey || e.altKey || /INPUT|TEXTAREA/.test(document.activeElement.tagName) || document.querySelector('.modal')) return;
  if (e.key === 'c' || e.key === 'C') {
    e.preventDefault(); e.stopImmediatePropagation();
    if (subsShowing()) { subsOff(); toast('Subtitles off'); }
    else if (SUB.cues.length && SUB.key === (S.current && S.current.key)) { lumenTrack().mode = 'showing'; paintSubsBtn(); toast(`Subtitles on: ${SUB.label}`); }
    else if (streamTracks()[0]) { selectStreamTrack(streamTracks()[0]); toast('Subtitles on'); }
    else if (S.current && S.current.vod) fetchSubs(subPrefs().lang);
    else toast('This channel has no subtitles. Drop an .srt file on the picture to add one.');
    paintSubsPanel(false);
  } else if ((e.key === '[' || e.key === ']') && SUB.cues.length) { e.preventDefault(); nudge(e.key === '[' ? -0.5 : 0.5); paintSubsPanel(false); }
}, true);
// Drop an .srt or .vtt on the picture.
scr.addEventListener('dragover', (e) => { if (S.mode === 'watch' && [...(e.dataTransfer.items || [])].some((i) => i.kind === 'file')) { e.preventDefault(); scr.classList.add('drop'); } });
scr.addEventListener('dragleave', () => scr.classList.remove('drop'));
scr.addEventListener('drop', (e) => { if (S.mode !== 'watch') return; e.preventDefault(); scr.classList.remove('drop'); loadSubFile(e.dataTransfer.files[0]); });

// New title: clear the last one's subtitles, then turn them on automatically if the profile asked for that.
video.addEventListener('loadedmetadata', async () => {
  const c = S.current;
  if (!c) return;
  if (SUB.key && SUB.key !== c.key) {
    SUB.cues = []; SUB.key = ''; SUB.lang = ''; SUB.fileId = 0; SP.bad.clear();
    if (SUB.track) { for (const x of [...(SUB.track.cues || [])]) SUB.track.removeCue(x); SUB.track.mode = 'disabled'; }
    if (subsPanelOpen()) { SP.view = 'main'; paintSubsPanel(false); }
  }
  paintSubsBtn();
  const p = subPrefs();
  if (!c.vod || !p.auto || !SUB.search || SUB.autoFor === c.key) return;
  SUB.autoFor = c.key;
  const res = await searchSubs(c, p.lang).catch(() => null);
  if (!res || !res.list || !res.list.length || S.current !== c) return;
  loadSubId(res.list[0], p.lang).catch(() => {});
});
video.textTracks.addEventListener('addtrack', () => { paintSubsBtn(); paintSubsPanel(false); });
paintSubsBtn();
