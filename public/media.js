// Provider category names arrive as "[EN]Thriller&Crime - MultiSub" or "EN | ACTION". Show the human part.
const catLabel = (c) => {
  const raw = String(c || '').replace(/^\s*\|\s*([A-Za-z]{2,3})\s*\|\s*/, (_, l) => l.toUpperCase() + ' | ');
  const lang = ((raw.match(/^\s*\[([A-Z]{2,3})\]/) || raw.match(/^\s*([A-Z]{2,3})\s*[|:\-–]/) || [])[1] || '').toUpperCase();
  let t = raw.replace(/\[[^\]]*\]|\([^)]*\)/g, ' ').replace(/^\s*[A-Z]{2,3}\s*[|:\-–]\s*/, '').replace(/\s*(?:[-–|]\s*(?:multi ?sub|multi|vost\w*|sub\w*|dub\w*)|\s+multi ?sub)\s*$/i, '').replace(/\s*&\s*/g, ' & ').replace(/\s+/g, ' ').trim();
  if (t && t === t.toUpperCase()) t = t.toLowerCase().replace(/(^|\s|&)\S/g, (m) => m.toUpperCase());
  if (!t) return raw;
  return lang && lang !== 'EN' ? `${t} (${lang})` : t;
};
/* =========================================================
   Lumen: films and series
   Library from the Xtream Codes VOD and series APIs, artwork and
   ratings from TMDB, covers picked per profile, resume per profile.
   Shares globals with app.js (classic scripts).
   ========================================================= */

const M = {
  movie: { state: 'idle', cats: [], items: [], byKey: new Map(), src: null },
  series: { state: 'idle', cats: [], items: [], byKey: new Map(), src: null },
};
const KIND = { films: 'movie', series: 'series' };
const PAGE_OF = { movie: 'films', series: 'series' };
let mediaQ = '';

/* ---------- titles ---------- */
function parseTitle(raw, yearHint) {
  let n = String(raw || '').trim();
  n = n.replace(/^\s*(?:\[[^\]]{1,14}\]\s*|\|[^|]{1,14}\|\s*|[A-Z]{2,3}(?:\s*\/\s*[A-Z]{2,3})?\s*[|:\-–•]\s+)+/, '');
  n = n.replace(/\b(4K|UHD|FHD|HD|SD|HEVC|H\.?26[45]|x26[45]|1080p|720p|2160p|MULTI|MULTISUB|SUB|DUB|VOSE|HDR|DV)\b/gi, '');
  let year = Number(yearHint) || null;
  n = n.replace(/[([]\s*((?:19|20)\d{2})\s*[)\]]/, (_, y) => { year = year || +y; return ''; });
  if (!year) n = n.replace(/\s[-–]?\s*((?:19|20)\d{2})\s*$/, (_, y) => { year = +y; return ''; });
  n = n.replace(/\(\s*\)|\[\s*\]/g, '').replace(/\s{2,}/g, ' ').replace(/[\s\-–|:•]+$/, '').trim();
  return { name: n || String(raw || '').trim(), year };
}
const yearOf = (v) => { const m = /((?:19|20)\d{2})/.exec(String(v || '')); return m ? Number(m[1]) : null; };
const fmtLeft = (s) => `${fmtRuntime(Math.max(1, Math.round((s || 0) / 60)))} left`;
const fmtDur = (s) => { s = Math.max(0, Math.round(s || 0)); const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = s % 60; return h ? `${h}:${String(m).padStart(2, '0')}:${String(x).padStart(2, '0')}` : `${m}:${String(x).padStart(2, '0')}`; };
const fmtRuntime = (min) => { min = Math.round(min || 0); if (!min) return ''; const h = Math.floor(min / 60); return h ? (min % 60 ? `${h}h ${min % 60}m` : `${h}h`) : `${min}m`; };

/* ---------- library loading ---------- */
async function loadLibrary(kind) {
  const src = activeSource();
  const L = M[kind];
  if (!src || src.type !== 'xtream') { L.state = 'none'; return L; }
  if (L.src === src.id && (L.state === 'ready' || L.state === 'loading')) return L.promise || L;
  Object.assign(L, { state: 'loading', src: src.id, cats: [], items: [], byKey: new Map() });
  // Each load has a number. An answer that comes back after a newer load has started (the source was changed while a
  // slow provider was still answering) is dropped: it used to land in the new source's library, as its films or as its error.
  const run = (L.run = (L.run || 0) + 1);
  L.promise = (async () => {
    try {
      const [cats, list] = await Promise.all([
        fetchJSON(xUrl(src, { action: kind === 'movie' ? 'get_vod_categories' : 'get_series_categories' })),
        fetchJSON(xUrl(src, { action: kind === 'movie' ? 'get_vod_streams' : 'get_series' })),
      ]);
      const catName = new Map((Array.isArray(cats) ? cats : []).map((c) => [String(c.category_id), String(c.category_name || '').trim()]));
      const items = (Array.isArray(list) ? list : []).map((s) => {
        const id = kind === 'movie' ? s.stream_id : s.series_id;
        const t = parseTitle(s.name, s.year || yearOf(s.releaseDate || s.release_date));
        return {
          kind, vodItem: true, id, key: `${kind === 'movie' ? 'm' : 's'}:${src.id}:${id}`,
          name: t.name, year: t.year, raw: s.name,
          poster: /^https?:/i.test(s.stream_icon || s.cover || '') ? s.stream_icon || s.cover : '',
          backdrop: Array.isArray(s.backdrop_path) ? s.backdrop_path[0] : '',
          plot: s.plot || '', genre: s.genre || '', rating: Number(s.rating) || 0,
          cat: catName.get(String(s.category_id)) || 'Other', added: Number(s.added || s.last_modified) || 0,
          ext: s.container_extension || 'mp4', tmdb: s.tmdb || s.tmdb_id || '',
          cast: s.cast || '', director: s.director || '',
        };
      }).filter((x) => x.id != null);
      if (L.run !== run) return L;
      L.items = items;
      L.byKey = new Map(items.map((x) => [x.key, x]));
      const order = [...catName.values()];
      const counts = new Map();
      for (const x of items) counts.set(x.cat, (counts.get(x.cat) || 0) + 1);
      L.cats = [...counts.keys()].sort((a, b) => (order.indexOf(a) + 1 || 1e6) - (order.indexOf(b) + 1 || 1e6));
      L.state = 'ready';
    } catch (e) {
      if (L.run !== run) return L;
      L.state = 'error';
      L.error = e.message;
    }
    if (S.page === PAGE_OF[kind]) renderMedia(S.page);
    // Home draws Continue watching from this list. On a slow device Home can be up before the list is, so the row
    // is drawn again the moment it arrives (seen on Android TV: a saved film, and no row until the next visit to Home).
    else if (S.page === 'home' && L.state === 'ready' && typeof paintHomeUpNext === 'function') paintHomeUpNext();
    return L;
  })();
  return L.promise;
}

/* ---------- per-profile media state ---------- */
const covers = () => store.get('covers', {});
const mlist = () => store.get('mlist', []);
// Where you got to, per profile and on this device only: { [film or series key]: { t, d, at, kind, ep?, season?, num?, epTitle? } }.
// It feeds Continue watching and Resume; "Remove from Continue watching" in a title's menu forgets one.
const progressAll = () => store.get('progress', {});
// A score needs votes behind it: under 20 a title can read 10.0 on the word of three people. The compact score
// (captions, the billboard, the hero, a title page's header) shows from 20 votes up; About always gives the score with its count.
const SCORE_VOTES = 20;
const scoreOf = (t) => (t && t.vote && (t.votes || 0) >= SCORE_VOTES ? t.vote : 0);
function forgetProgress(item) {
  const all = { ...progressAll() };
  if (!all[item.key]) return;
  delete all[item.key];
  store.set('progress', all);
  toast('Removed from Continue watching');
  if (S.page === 'home') paintHomeUpNext();
  else if (KIND[S.page]) renderView();
}
function setCover(item, value) {
  const c = { ...covers() };
  if (value) c[item.key] = value; else delete c[item.key];
  store.set('covers', c);
}
function toggleMList(item) {
  const l = mlist();
  const on = l.includes(item.key);
  store.set('mlist', on ? l.filter((k) => k !== item.key) : [item.key, ...l]);
  toast(on ? `Removed ${item.name} from My List` : `Added ${item.name} to My List`, on ? '' : 'ok');
  return !on;
}

/* ---------- TMDB ---------- */
const hasTmdb = () => !!(DB.house && DB.house.tmdbKey);
const T = { cache: new Map(), queue: [], active: 0 };
const tmdbImg = (p, size = 'w342') => (p ? imgUrl(`https://image.tmdb.org/t/p/${size}${p}`) : '');
// Four lookups at a time. Opening Home asks for a couple of hundred, and the browser shares its few connections to Lumen with everything else.
const TMDB_MAX = 4;
let tmdbBusy = 0;
const tmdbWait = [];
// prio jumps the queue: the Home hero shouldn't wait behind a row of poster lookups.
async function tmdb(path, params = {}, prio = false) {
  if (tmdbBusy >= TMDB_MAX) await new Promise((r) => (prio ? tmdbWait.unshift(r) : tmdbWait.push(r)));
  tmdbBusy++;
  try {
    const r = await fetch('/api/tmdb?' + new URLSearchParams({ path, ...params }));
    if (!r.ok) throw new Error('TMDB ' + r.status);
    return await r.json();
  } finally {
    tmdbBusy--;
    tmdbWait.shift()?.();
  }
}
function tmdbFor(item, prio = false) {
  if (!hasTmdb() || !item) return Promise.resolve(null);
  if (T.cache.has(item.key)) return T.cache.get(item.key);
  const type = item.kind === 'series' ? 'tv' : 'movie';
  const p = (async () => {
    let d = null;
    const tid = parseInt(item.tmdb, 10);
    if (tid) d = await tmdb(`/${type}/${tid}`, {}, prio).catch(() => null);
    if (!d || !d.id) {
      const q = { query: item.name, include_adult: 'false' };
      const yk = type === 'tv' ? 'first_air_date_year' : 'year';
      let r = item.year ? await tmdb(`/search/${type}`, { ...q, [yk]: item.year }, prio).catch(() => null) : null;
      if (!r || !r.results || !r.results.length) r = await tmdb(`/search/${type}`, q, prio).catch(() => null);
      d = r && r.results && r.results[0];
    }
    if (!d) return null;
    const t = { id: d.id, type, poster: d.poster_path, backdrop: d.backdrop_path, vote: d.vote_average, votes: d.vote_count, overview: d.overview, title: d.title || d.name, date: d.release_date || d.first_air_date };
    item._t = t;
    return t;
  })();
  T.cache.set(item.key, p);
  return p;
}
function queueTmdb(item, done) {
  if (!hasTmdb() || item._t !== undefined) return;
  T.queue.push([item, done]);
  pumpTmdb();
}
function pumpTmdb() {
  while (T.active < 6 && T.queue.length) {
    const [item, done] = T.queue.shift();
    T.active++;
    tmdbFor(item).then((t) => { if (!t) item._t = null; done && done(item); }).catch(() => { item._t = null; }).finally(() => { T.active--; pumpTmdb(); });
  }
}
/* ---------- Lumen's own cover picks ----------
   TMDB's default poster is the one with the most votes, which is usually the studio's one-sheet. covers.json holds a cover
   chosen by eye for the titles that fill the front rows (one strong image, the title, no billing block or review quotes).
   Order: your own pick in Choose a cover, then Lumen's pick, then TMDB's default, then the provider's art.
   Apple TV reads the same list (CuratedCovers.swift, written by tools/covers.mjs). */
let CURATED = {};
const curatedReady = fetch('/covers.json').then((r) => (r.ok ? r.json() : {})).then((d) => { CURATED = (d && d.picks) || {}; }).catch(() => {});
const coverPick = (item) => { const t = item && item._t; const c = t && CURATED[`${t.type}:${t.id}`]; return c ? c.p : ''; };
function posterFor(item, size = 'w342') {
  const c = covers()[item.key];
  if (c === 'provider') return item.poster ? imgUrl(item.poster) : '';
  if (c) return tmdbImg(c, size);
  const pick = coverPick(item);
  if (pick) return tmdbImg(pick, size);
  if (item._t && item._t.poster) return tmdbImg(item._t.poster, size);
  return item.poster ? imgUrl(item.poster) : '';
}
function backdropFor(item) {
  if (item._t && item._t.backdrop) return tmdbImg(item._t.backdrop, 'w1280');
  return item.backdrop ? imgUrl(item.backdrop) : '';
}

/* ---------- tiles ---------- */
function ptileHTML(item, { prog, label } = {}) {
  const src = posterFor(item);
  const pr = prog != null ? prog : progressFor(item);
  return `<button class="ptile" type="button" data-mkey="${esc(item.key)}">
    <span class="poster" style="--h:${hue(item.name)}">${src ? `<img src="${esc(src)}" alt="" loading="lazy" decoding="async" onload="this.classList.add('ok')" onerror="posterErr(this)">` : ''}<span class="p-word">${esc(item.name)}</span>
      ${pr > 0.01 ? `<span class="prog"><i style="width:${(pr * 100).toFixed(1)}%"></i></span>` : ''}
      ${mlist().includes(item.key) ? `<span class="p-mine">${I('check')}</span>` : ''}</span>
    <span class="cap"><b>${esc(item.name)}</b><small>${esc(label || [item.year, scoreOf(item._t) ? '★ ' + scoreOf(item._t).toFixed(1) : ''].filter(Boolean).join(' · ') || catLabel(item.cat))}</small></span>
  </button>`;
}
// A cover that fails falls back to the TMDB poster before giving up on art.
function posterErr(img) {
  const t = img.closest('[data-mkey]');
  const it = t && mediaItem(t.dataset.mkey);
  const alt = it && it._t && it._t.poster ? tmdbImg(it._t.poster, 'w342') : '';
  if (alt && img.getAttribute('src') !== alt && !img.dataset.retried) { img.dataset.retried = 1; img.src = alt; return; }
  img.remove();
}
function upHTML(item, { label, prog } = {}) {
  const t = item._t;
  const bd = t && t.backdrop ? tmdbImg(t.backdrop, 'w780') : (item.backdrop ? imgUrl(item.backdrop) : '');
  const logo = item._logo;
  const pr = prog != null ? prog : progressFor(item);
  return `<button class="utile" type="button" data-up="${esc(item.key)}" aria-label="Resume ${esc(item.name)}">
    <span class="u-art" style="--h:${hue(item.name)}">${bd ? `<img class="u-bd" src="${esc(bd)}" alt="" loading="lazy" decoding="async" onload="this.classList.add('ok')" onerror="this.remove()">` : ''}
      <span class="u-title">${logo ? `<img src="${esc(logo)}" alt="">` : `<b>${esc(item.name)}</b>`}</span>
      <span class="u-play">${I('play')}</span>
      ${pr > 0.01 ? `<span class="prog"><i style="width:${(pr * 100).toFixed(1)}%"></i></span>` : ''}</span>
    <span class="cap"><b><span class="cn">${esc(item.name)}</span></b>${label ? `<small>${esc(label)}</small>` : ''}</span>
  </button>`;
}
// Up Next cards fill in their backdrop and title artwork once TMDB answers.
function paintUpLogos(root) {
  if (!hasTmdb()) return;
  $$('.utile', root).forEach(async (el) => {
    const it = mediaItem(el.dataset.up);
    if (!it) return;
    const t = it._t || (await tmdbFor(it).catch(() => null));
    const art = $('.u-art', el);
    if (t && t.backdrop && art && !$('.u-bd', art)) art.insertAdjacentHTML('afterbegin', `<img class="u-bd" src="${esc(tmdbImg(t.backdrop, 'w780'))}" alt="" decoding="async" onload="this.classList.add('ok')" onerror="this.remove()">`);
    const l = it._logo !== undefined ? it._logo : await titleLogo(it).catch(() => '');
    const box = $('.u-title', el);
    if (l && box && !$('img', box)) box.innerHTML = `<img src="${esc(l)}" alt="">`;
  });
}
document.addEventListener('click', (e) => {
  const u = e.target.closest('[data-up]');
  if (!u) return;
  const it = mediaItem(u.dataset.up);
  if (!it) return;
  e.preventDefault(); e.stopImmediatePropagation();
  if (it.kind === 'movie') playMedia(it); else { detailItem = it; detailPlay(); }
}, true);
function refreshPoster(item) {
  const src = posterFor(item);
  $$(`.ptile[data-mkey="${CSS.escape(item.key)}"]`).forEach((t) => {
    const box = $('.poster', t);
    let img = $('img', box);
    if (!src) return;
    if (!img) { img = document.createElement('img'); img.alt = ''; img.onload = () => img.classList.add('ok'); img.onerror = () => img.remove(); box.prepend(img); }
    if (img.getAttribute('src') !== src) { img.classList.remove('ok'); img.src = src; }
    const small = $('.cap small', t);
    if (small && scoreOf(item._t)) small.textContent = [item.year || yearOf(item._t.date), '★ ' + scoreOf(item._t).toFixed(1)].filter(Boolean).join(' · ');
  });
}
const tileObserver = new IntersectionObserver((es) => es.forEach((e) => {
  if (!e.isIntersecting) return;
  tileObserver.unobserve(e.target);
  const item = mediaItem(e.target.dataset.mkey);
  if (item) queueTmdb(item, refreshPoster);
}), { root: page, rootMargin: '300px' });
function observeTiles(root) { if (hasTmdb()) $$('.ptile', root).forEach((t) => tileObserver.observe(t)); }
const mediaItem = (key) => M.movie.byKey.get(key) || M.series.byKey.get(key) || null;

/* ---------- progress ---------- */
function progressFor(item) {
  const p = progressAll()[item.key];
  return p && p.d ? Math.min(1, p.t / p.d) : 0;
}
function continueList(kind) {
  const all = progressAll();
  const L = M[kind];
  return Object.entries(all)
    .filter(([k, p]) => p.kind === kind && L.byKey.has(k))
    .sort((a, b) => b[1].at - a[1].at)
    .map(([k, p]) => ({ item: L.byKey.get(k), p }));
}
let lastSave = 0;
function saveProgress(force) {
  const c = S.current;
  if (!c || !c.vod || !video.duration || !isFinite(video.duration)) return;
  if (!force && Date.now() - lastSave < 5000) return;
  lastSave = Date.now();
  const t = video.currentTime, d = video.duration;
  const all = { ...progressAll() };
  const done = t / d > 0.94;
  const entry = { t, d, at: Date.now(), kind: c.kind === 'episode' ? 'series' : 'movie' };
  if (c.kind === 'episode') {
    // The series keeps one resume point: the episode in progress (or the next one when this one is done).
    const next = done ? nextEpisode(c) : null;
    if (done && !next) delete all[c.seriesKey];
    else all[c.seriesKey] = { ...entry, ep: done ? next.epId : c.epId, season: done ? next.season : c.season, num: done ? next.num : c.num, epTitle: done ? next.title : c.title, t: done ? 0 : t, d: done ? next.dur || 1 : d };
    const eps = { ...(store.get('eps', {})) };
    eps[c.key] = { t, d, at: Date.now() };
    store.set('eps', eps);
  } else if (done) delete all[c.key];
  else all[c.key] = entry;
  store.set('progress', all);
}
video.addEventListener('timeupdate', () => { if (S.current && S.current.vod) { saveProgress(); paintSeek(); } });
video.addEventListener('pause', () => saveProgress(true));
video.addEventListener('ended', () => {
  const c = S.current;
  if (!c || !c.vod) return;
  saveProgress(true);
  const next = c.kind === 'episode' ? nextEpisode(c) : null;
  if (next) { toast(`Up next: S${next.season}:E${next.num} ${next.title}`); playMedia(next); }
  else { stop(); setMode(browseMode()); }
});
let pendingSeek = 0;
video.addEventListener('loadedmetadata', () => {
  if (pendingSeek && S.current && S.current.vod) { try { video.currentTime = pendingSeek; } catch {} toast(`Resuming at ${fmtDur(pendingSeek)}`); }
  pendingSeek = 0;
  paintSeek();
});

/* ---------- playback ---------- */
function vodType(ext) {
  ext = String(ext || '').toLowerCase();
  if (ext === 'm3u8') return 'hls';
  if (ext === 'ts') return 'ts';
  return 'native';
}
function movieUrl(src, item) { return `${src.server}/movie/${encodeURIComponent(src.username)}/${encodeURIComponent(src.password)}/${item.id}.${item.ext || 'mp4'}`; }
function episodeUrl(src, ep) { return `${src.server}/series/${encodeURIComponent(src.username)}/${encodeURIComponent(src.password)}/${ep.epId}.${ep.ext || 'mp4'}`; }

function playMedia(entry, { from = 0 } = {}) {
  const src = activeSource();
  if (!src || !entry) return;
  closeDetail();
  closeEpsPanel();
  if (S.current && S.current.vod) saveProgress(true);
  const ch = entry.kind === 'episode' ? entry : {
    vod: true, kind: 'movie', key: entry.key, name: entry.name, group: entry.cat, item: entry,
    url: movieUrl(src, entry), ptype: vodType(entry.ext), poster: posterFor(entry, 'w185'), year: entry.year,
  };
  if (ch.kind === 'episode' && !ch.url) { ch.url = episodeUrl(src, ch); ch.ptype = vodType(ch.ext); }
  const resume = from === 'start' ? 0 : from || (() => { const p = progressAll()[ch.kind === 'episode' ? ch.seriesKey : ch.key]; return p && (ch.kind !== 'episode' || String(p.ep) === String(ch.epId)) && p.t > 20 && p.t / p.d < 0.94 ? p.t : 0; })();
  pendingSeek = resume;
  if (S.current && !S.current.vod) S.previous = S.current;
  S.current = ch;
  markPlaying();
  setMode('watch');
  scr.classList.add('vod');
  play(ch);
}
function vodAttempts(ch) { return [{ url: ch.url, type: ch.ptype || 'native', vod: true }]; }

/* ---------- watch UI for films / episodes ---------- */
function renderVodInfo(c) {
  const box = $('#wInfo');
  const it = c.item || (c.seriesKey && mediaItem(c.seriesKey));
  // Title art when TMDB has it (the series art for an episode), then one quiet line of context.
  const ep = c.kind === 'episode';
  const head = ep ? c.seriesName : c.name;
  const logo = it && it._logo;
  const tags = playerState === 'playing' ? techTags() : '';
  const f = it && it._full;
  let sub;
  if (ep) sub = `<span class="w-ep">S${c.season}:E${c.num}</span>${c.title && !/^episode \d+$/i.test(c.title) ? `<span>${esc(c.title)}</span>` : ''}`;
  else {
    const genre = (f && f.genres && f.genres[0] && f.genres[0].name) || cleanGenres(it && it.genre)[0];
    const cert = f ? certOf(f, false) : '';
    sub = [c.year, genre, f && f.runtime ? fmtRuntime(f.runtime) : ''].filter(Boolean).map((x) => `<span>${esc(x)}</span>`).join('<span class="w-dot"></span>') + (cert ? `<span class="tag">${esc(cert)}</span>` : '');
  }
  box.innerHTML = `
    <div class="w-head">
    <div class="w-text">
      <div class="w-title${logo ? ' has-logo' : ''}">${logo ? `<img src="${esc(logo)}" alt="${esc(head)}">` : esc(head)}</div>
      <div class="w-sub">${sub}${tags}</div>
    </div>
    </div>`;
  // Once TMDB has answered for the art and the details, draw it again (once).
  if (it && hasTmdb() && (it._logo === undefined || (!ep && !it._full)) && !c._infoAsked) {
    c._infoAsked = true;
    Promise.all([titleLogo(it).catch(() => ''), ep ? null : tmdbFull(it).catch(() => null)]).then(() => { if (S.current === c) renderVodInfo(c); });
  }
  $('#miniLabel').innerHTML = `<span class="ml-text"><b>${esc(c.kind === 'episode' ? c.seriesName : c.name)}</b><small>${esc(c.kind === 'episode' ? `S${c.season}:E${c.num} ${c.title}` : String(c.year || ''))}</small></span>`;
  const mp = $('#miniProg');
  if (mp) mp.hidden = true;
  const nx = $('#wNext');
  if (nx) nx.hidden = !(c.kind === 'episode' && nextEpisode(c));
  const eb = $('#wEps');
  if (eb) eb.hidden = c.kind !== 'episode';
  paintSeek();
}
function paintSeek() {
  const c = S.current;
  if (!c || !c.vod) return;
  const d = video.duration, t = video.currentTime;
  const ok = d && isFinite(d);
  $('#wCur').textContent = fmtDur(t);
  $('#wDur').textContent = ok ? '−' + fmtDur(d - t) : '';
  $('#wSeekBar .seek-fill').style.width = ok ? (t / d) * 100 + '%' : '0';
  let buf = 0;
  try { for (let i = 0; i < video.buffered.length; i++) if (video.buffered.start(i) <= t) buf = Math.max(buf, video.buffered.end(i)); } catch {}
  $('#wSeekBar .seek-buf').style.width = ok ? (buf / d) * 100 + '%' : '0';
  // With the remote on it, the scrubber says the time above its knob.
  const bar = $('#wSeekBar');
  if (document.activeElement === bar) { bar.style.setProperty('--hover', ok ? (t / d) * 100 + '%' : '0%'); bar.dataset.tip = fmtDur(t); }
  bar.setAttribute('aria-valuetext', ok ? `${fmtDur(t)} of ${fmtDur(d)}` : fmtDur(t));
}
function seekBy(s) {
  if (!video.duration) return;
  video.currentTime = Math.max(0, Math.min(video.duration - 1, video.currentTime + s));
  paintSeek();
  pokeChrome();
}
(function bindSeek() {
  const bar = $('#wSeekBar');
  const at = (e) => { const r = bar.getBoundingClientRect(); return Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)); };
  let drag = false;
  bar.addEventListener('pointerdown', (e) => { if (!video.duration) return; drag = true; bar.setPointerCapture(e.pointerId); video.currentTime = at(e) * video.duration; paintSeek(); });
  bar.addEventListener('pointermove', (e) => {
    const r = at(e);
    bar.style.setProperty('--hover', r * 100 + '%');
    bar.dataset.tip = video.duration ? fmtDur(r * video.duration) : '';
    if (drag && video.duration) { video.currentTime = r * video.duration; paintSeek(); }
  });
  bar.addEventListener('pointerup', () => { drag = false; saveProgress(true); });
  bar.addEventListener('focus', () => paintSeek());
})();

/* ---------- series episodes ---------- */
const seriesInfo = new Map();
function loadSeriesInfo(item) {
  if (seriesInfo.has(item.key)) return seriesInfo.get(item.key);
  const src = activeSource();
  const p = fetchJSON(xUrl(src, { action: 'get_series_info', series_id: item.id })).then((r) => {
    const info = (r && r.info) || {};
    const eps = (r && r.episodes) || {};
    const seasons = Object.keys(eps).map(Number).filter((n) => !isNaN(n)).sort((a, b) => a - b);
    const bySeason = {};
    for (const sn of seasons) {
      bySeason[sn] = (eps[sn] || eps[String(sn)] || []).map((e, i) => ({
        vod: true, kind: 'episode', key: `e:${src.id}:${e.id}`, epId: e.id, ext: e.container_extension || 'mp4',
        season: sn, num: Number(e.episode_num) || i + 1, title: String(e.title || '').replace(/^.*?S\d+\s*E\d+\s*[-–:]?\s*/i, '') || `Episode ${Number(e.episode_num) || i + 1}`,
        plot: (e.info && e.info.plot) || '', still: (e.info && (e.info.movie_image || e.info.cover_big)) || '',
        dur: Number(e.info && e.info.duration_secs) || 0, durText: (e.info && e.info.duration) || '',
        seriesKey: item.key, seriesName: item.name, name: item.name, group: item.cat, poster: posterFor(item, 'w185'),
      })).sort((a, b) => a.num - b.num);
    }
    return { info, seasons, bySeason };
  });
  seriesInfo.set(item.key, p);
  p.catch(() => seriesInfo.delete(item.key));
  return p;
}
function nextEpisode(ep) {
  const p = seriesInfo.get(ep.seriesKey);
  const d = p && p._v;
  if (!d) return null;
  const list = d.bySeason[ep.season] || [];
  const i = list.findIndex((e) => e.epId === ep.epId);
  if (i >= 0 && i < list.length - 1) return list[i + 1];
  const ns = d.seasons[d.seasons.indexOf(ep.season) + 1];
  return ns != null ? (d.bySeason[ns] || [])[0] || null : null;
}
// Keeps a synchronous handle on resolved series info, so nextEpisode() can answer instantly.
async function seriesData(item) { const p = loadSeriesInfo(item); const v = await p; p._v = v; return v; }

/* ---------- episodes while watching ---------- */
// A drawer on the right of the player: the series' seasons and episodes, with the one playing marked.
// The picture keeps playing underneath until another episode is picked.
let epsSeason = null;
const epsPanel = () => $('#wEpsPanel');
function epsPanelOpen() { const p = epsPanel(); return !!p && !p.hidden; }
function closeEpsPanel() {
  const p = epsPanel();
  if (!p || p.hidden) return false;
  p.hidden = true;
  scr.classList.remove('eps-open');
  $('#wEps')?.classList.remove('on');
  return true;
}
function toggleEpsPanel() { if (!closeEpsPanel()) openEpsPanel(); }
async function openEpsPanel() {
  const c = S.current;
  if (!c || c.kind !== 'episode') return;
  if (typeof closeSubsPanel === 'function') closeSubsPanel();
  const p = epsPanel();
  epsSeason = c.season;
  p.hidden = false;
  scr.classList.add('eps-open');
  $('#wEps')?.classList.add('on');
  pokeChrome();
  const cached = seriesInfo.get(c.seriesKey);
  let data = cached && cached._v;
  if (!data) {
    p.innerHTML = `<div class="we-head"><h2>Episodes</h2></div><div class="we-list">${[0, 1, 2].map(() => '<div class="skel" style="height:84px;border-radius:12px"></div>').join('')}</div>`;
    const it = mediaItem(c.seriesKey);
    data = it ? await seriesData(it).catch(() => null) : null;
    if (S.current !== c || p.hidden) return;
  }
  if (!data || !data.seasons.length) { closeEpsPanel(); return toast('Couldn’t load the episodes for this series', 'error'); }
  paintEpsPanel(data, true);
}
function paintEpsPanel(data, focus) {
  const c = S.current, p = epsPanel();
  if (!c || !p || p.hidden) return;
  if (!data.seasons.includes(epsSeason)) epsSeason = data.seasons[0];
  const list = data.bySeason[epsSeason] || [];
  p.innerHTML = `
    <div class="we-head">
      <h2>${esc(c.seriesName || c.name)}</h2>
      <button class="wbtn" type="button" data-act="eps-close" title="Close (Esc)" aria-label="Close episodes">${I('x')}</button>
    </div>
    ${data.seasons.length > 1 ? `<div class="we-seasons">${data.seasons.map((s) => `<button class="we-season${s === epsSeason ? ' on' : ''}" type="button" data-wseason="${s}">Season ${s}</button>`).join('')}</div>` : ''}
    <div class="we-list">${list.map((e) => {
      const now = e.epId === c.epId;
      return `<button class="we-ep${now ? ' now' : ''}" type="button" data-wep="${esc(e.key)}"${now ? ' aria-current="true"' : ''}>
        <span class="we-still">${e.still ? `<img src="${esc(imgUrl(e.still))}" alt="" loading="lazy" onload="this.classList.add('ok')" onerror="this.remove()">` : ''}<span class="we-num mono">${e.num}</span>${now ? `<span class="we-badge">Playing</span>` : `<span class="ep-play">${I('play')}</span>`}</span>
        <span class="we-text"><b>${esc(e.title)}</b><small>${esc(e.dur ? fmtRuntime(e.dur / 60) : e.durText)}</small>${e.plot ? `<p>${esc(e.plot)}</p>` : ''}</span>
      </button>`;
    }).join('')}</div>`;
  const target = focus === 'season' ? p.querySelector('.we-season.on') : focus ? p.querySelector('.we-ep.now') : null;
  if (target) { target.scrollIntoView({ block: 'center' }); target.focus({ preventScroll: true }); }
}
function epsSeasonStep(dir) {
  const c = S.current, d = c && seriesInfo.get(c.seriesKey)?._v;
  if (!d) return;
  const i = d.seasons.indexOf(epsSeason) + dir;
  if (i < 0 || i >= d.seasons.length) return;
  epsSeason = d.seasons[i];
  paintEpsPanel(d, 'season');
}
// Keyboard inside the drawer: up/down walk the episodes, left/right change season, Enter plays, Esc closes.
function epsKey(e) {
  const k = e.key;
  if (k === 'Escape' || k === 'e' || k === 'E') { e.preventDefault(); closeEpsPanel(); return true; }
  if (k === 'ArrowLeft' || k === 'ArrowRight') { e.preventDefault(); epsSeasonStep(k === 'ArrowLeft' ? -1 : 1); return true; }
  if (k === 'ArrowUp' || k === 'ArrowDown') {
    e.preventDefault();
    const items = $$('.we-ep', epsPanel());
    let i = items.indexOf(document.activeElement);
    if (i < 0) i = items.findIndex((x) => x.classList.contains('now'));
    const n = items[Math.max(0, Math.min(items.length - 1, i + (k === 'ArrowDown' ? 1 : -1)))];
    if (n) { n.focus({ preventScroll: true }); n.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); }
    pokeChrome();
    return true;
  }
  if (k === 'Enter' || k === ' ') { pokeChrome(); return true; } // the focused button clicks itself
  return false;
}

/* ---------- pages ---------- */
function renderMedia(pg) {
  const kind = KIND[pg];
  const L = M[kind];
  const src = activeSource();
  const title = pg === 'films' ? 'Films' : 'Series';
  if (!src || src.type !== 'xtream') {
    view.innerHTML = `<section class="empty" style="min-height:100vh">${I('tv')}<h3>${title} need an Xtream Codes login</h3><p>M3U playlists only carry live channels. Add your provider’s Xtream login in Settings to see its ${title.toLowerCase()}.</p><button class="btn light" data-act="add-source">${I('plus')}Add source</button></section>`;
    return;
  }
  if (L.src !== src.id || L.state === 'idle') { loadLibrary(kind); }
  if (L.state === 'loading' || L.state === 'idle') {
    view.innerHTML = `<section class="m-hero sf-hero skel"></section>
      <section class="rows m-rows">${[0, 1].map(() => `<div class="row"><div class="row-head"><div class="skel" style="width:160px;height:18px"></div></div><div class="track ptrack">${Array.from({ length: 10 }, () => `<div><div class="skel" style="aspect-ratio:2/3"></div></div>`).join('')}</div></div>`).join('')}</section>`;
    return;
  }
  if (L.state === 'error') {
    view.innerHTML = `<section class="empty" style="min-height:100vh">${I('alert')}<h3>Couldn't load ${title.toLowerCase()}</h3><p>${esc(plainError(L.error || ''))}</p><button class="btn light" data-act="m-reload">${I('refresh')}Try again</button></section>`;
    return;
  }
  if (!L.items.length) {
    view.innerHTML = `<section class="empty" style="min-height:100vh">${I('tv')}<h3>No ${title.toLowerCase()} on this account</h3><p>Your provider didn’t return any. Some subscriptions only include live TV.</p></section>`;
    return;
  }

  const { rows, all, cont, mine, recent } = buildMediaRows(kind);
  mediaRows = rows;
  mediaAll = all;
  mediaShelf = null;

  const feat = (cont[0] && cont[0].item) || mine[0] || recent[0] || L.items[0];
  view.innerHTML = `
    <div class="m-sub" id="mSub"><div class="m-sub-bar">
      <h1>${esc(title)}</h1>
      <div class="m-genres" id="mGenres">
        <button class="m-genres-btn" type="button" data-act="genres" aria-haspopup="true" aria-expanded="false">Browse${I('chevDown')}</button>
        <nav class="shelf-index" id="shelfIndex" aria-label="Browse">${shelfIndexHTML(all)}</nav>
      </div>
      <label class="filter">${I('search')}<input id="mFilter" placeholder="Filter ${title.toLowerCase()}" autocomplete="off" spellcheck="false" value="${esc(mediaQ)}"><kbd class="kbd">/</kbd></label>
    </div></div>
    <section class="m-hero sf-hero" id="mHero"></section>
    <section class="rows m-rows" id="mRows">
      <div id="mResults"></div>
      <div id="mRowList">${rows.map(mRowHTML).join('')}</div>
    </section>`;
  renderMediaHero(feat);
  wireShelfIndex();
  wireMTracks();
  const f = $('#mFilter');
  f.addEventListener('input', () => { mediaQ = f.value; paintMediaSearch(); });
  if (mediaQ) paintMediaSearch();
}
let mediaRows = [];
let mediaAll = [];   // every shelf and category, for Browse and for a shelf opened as a page
let mediaShelf = null; // the id of the shelf that is open as a page
// The page shows this many rows at most. The rest is one press away in Browse.
const MEDIA_ROWS = 14;
// Where a row belongs in Browse.
const SHELF_PLACES = /^sh:(europe|asia|us\d0s|french|italian|japanese|kothrill|kdrama|nordic|ukcrime|berlin|paris|nyc|london|la|rome|tokyo)$/;
const CAT_COLLECTION = /\bcollection$|\bsagas?\b|trilog|^marvel\b|^dc\b/i;
const CAT_PLACE = /korea|portug|ital|turk|brazil|india|nordic|ex-yu|united kingdom|german|spain|spanish|french|france|arab|iran|فارسی|دوبله|\((?:es|it|pt|de|fr|tr)\)$/i;
const CAT_GENRE = /^(action|adventure|animation|anime|comedy|crime|documentar(?:y|ies|ios)?|drama|family|fantasy|horror|kids|music|mystery|romance|sci-?fi|science fiction|thriller|war|western|reality)\b[^()]*$/i;
function rowGroup(r) {
  if (r.id === 'cont' || r.id === 'mine' || r.id === 'new' || r.id === 'collections') return 'yours';
  if (r.id.startsWith('sh:')) return SHELF_PLACES.test(r.id) ? 'places' : 'curated';
  const t = catLabel(r.title);
  return CAT_COLLECTION.test(t) ? 'collections' : CAT_PLACE.test(t) ? 'places' : CAT_GENRE.test(t) ? 'genres' : 'provider';
}
const collName = (t) => catLabel(t).replace(/\s+collection$/i, '');
const HUB = [['curated', 'Curated'], ['genres', 'Genres'], ['collections', 'Collections'], ['places', 'Countries and eras'], ['provider', 'From your provider']];
// The page's rows, in order: yours, the curated shelves, one row of collections, two shelves of places and eras that change
// with the day, three genres, then the provider's own categories until the page is full. A row needs six titles.
function pageRows(all) {
  const of = (g) => all.filter((r) => rowGroup(r) === g);
  const full = (r) => r.list.length >= 6;
  const day = Math.floor(Date.now() / 864e5);
  const places = of('places').filter((r) => r.id.startsWith('sh:') && full(r));
  const two = places.length > 2 ? [places[day % places.length], places[(day + 7) % places.length]].filter((r, i, a) => a.indexOf(r) === i) : places;
  const colls = of('collections').filter((r) => r.list.length > 1);
  const rows = [...all.filter((r) => r.id === 'cont' || r.id === 'mine' || r.id === 'new'), ...of('curated').filter(full)];
  if (colls.length >= 3) rows.push({ id: 'collections', title: 'Collections', list: colls, coll: true });
  rows.push(...two, ...of('genres').filter(full).slice(0, 3), ...of('provider').filter(full));
  return rows.slice(0, MEDIA_ROWS);
}
function buildMediaRows(kind) {
  const L = M[kind];
  const rows = [];
  const cont = continueList(kind);
  if (cont.length) rows.push({ id: 'cont', title: 'Continue watching', list: cont.map((c) => c.item), labels: cont.map((c) => (c.p.ep ? `S${c.p.season}:E${c.p.num} · ${fmtLeft(c.p.d - c.p.t)}` : `${fmtLeft(c.p.d - c.p.t)}`)), progs: cont.map((c) => (c.p.d ? c.p.t / c.p.d : 0)), resume: true });
  const mine = mlist().map((k) => L.byKey.get(k)).filter(Boolean);
  if (mine.length) rows.push({ id: 'mine', title: 'My List', list: mine });
  const recent = L.items.filter((x) => x.added).sort((a, b) => b.added - a.added).slice(0, 40);
  if (recent.length > 4) rows.push({ id: 'new', title: 'Recently added', list: recent });
  // Curated shelves (Oscar winners, Arthouse, Reality…) sit between what's new and the provider's own categories.
  const sh = typeof shelfRows === 'function' ? shelfRows(kind) : { rows: [], skip: new Set() };
  rows.push(...sh.rows);
  for (const c of L.cats) if (!sh.skip.has(c)) rows.push({ id: 'c:' + c, title: c, list: L.items.filter((x) => x.cat === c) });
  return { rows: pageRows(rows), all: rows, cont, mine, recent };
}
const mRowHTML = (r, i) => `
        <div class="row" data-mrow="${i}" data-id="${esc(r.id)}">
          <div class="row-head"><h2${r.id.startsWith('c:') ? ' data-netok' : ''}>${esc(catLabel(r.title))}</h2><span class="count mono">${fmt(r.list.length)}</span></div>
          <div class="track-wrap">
            <button class="arrow l hidden" data-mscroll="-1" type="button" aria-label="Scroll left">${I('chevLeft')}</button>
            <div class="track ptrack" data-mtrack="${i}"></div>
            <button class="arrow r" data-mscroll="1" type="button" aria-label="Scroll right">${I('chevRight')}</button>
          </div>
        </div>`;
const shelfIndexHTML = (all) => HUB.map(([g, name]) => {
  const list = all.filter((r) => rowGroup(r) === g && (g !== 'collections' || r.list.length > 1));
  return list.length ? `<section class="hub-g"><h3>${name}</h3><div class="hub-list">${list.map((r) => `<button type="button" data-shelf="${esc(r.id)}"><span>${esc(g === 'collections' ? collName(r.title) : catLabel(r.title))}</span><small>${fmt(r.list.length)}</small></button>`).join('')}</div></section>` : '';
}).join('');
// A collection as a tile: its best-known film's poster, its name, how many films.
function collHTML(r) {
  const top = [...r.list].sort((a, b) => ((b._t && b._t.votes) || 0) - ((a._t && a._t.votes) || 0))[0];
  const src = top ? posterFor(top) : '';
  return `<button class="ptile ctile" type="button" data-shelf="${esc(r.id)}" data-ckey="${esc(r.id)}" style="--h:${hue(r.title)}">
    <div class="poster">${src ? `<img src="${esc(src)}" alt="" loading="lazy" onload="this.classList.add('ok')">` : ''}</div>
    <div class="cap"><b>${esc(collName(r.title))}</b><small>${fmt(r.list.length)} films</small></div>
  </button>`;
}
// A shelf as a page of its own: its name, then every title in a grid. Back returns to the rows.
function openShelf(id) {
  const r = mediaAll.find((x) => x.id === id);
  const box = $('#mResults');
  if (!r || !box) return;
  genresMenu(false);
  mediaShelf = id;
  view.classList.add('shelf-open');
  const pageName = S.page === 'films' ? 'Films' : 'Series';
  box.innerHTML = `<div class="shelf-head"><button class="btn sm line" type="button" data-act="shelf-back">${I('arrowLeft')}${pageName}</button><h2>${esc(rowGroup(r) === 'collections' ? collName(r.title) : catLabel(r.title))}</h2><span class="count">${fmt(r.list.length)}</span></div>
    <div class="pgrid" id="shelfGrid"></div><div id="shelfMore"></div>`;
  const grid = $('#shelfGrid'), more = $('#shelfMore');
  const fill = () => { const have = grid.children.length; grid.insertAdjacentHTML('beforeend', r.list.slice(have, have + 60).map((x) => ptileHTML(x)).join('')); observeTiles(grid); if (grid.children.length >= r.list.length) io.disconnect(); };
  const io = new IntersectionObserver((es) => { if (es.some((e) => e.isIntersecting)) fill(); }, { root: page, rootMargin: '900px 0px' });
  fill();
  io.observe(more);
  page.scrollTo({ top: 0 });
  const first = grid.firstElementChild;
  if (first) (typeof tvFocus === 'function' && document.body.classList.contains('tv') ? tvFocus(first, null) : first.focus({ preventScroll: true }));
}
function closeShelf() {
  if (!mediaShelf) return false;
  const was = mediaShelf;
  mediaShelf = null;
  view.classList.remove('shelf-open');
  const box = $('#mResults');
  if (box) box.innerHTML = '';
  // Back on the rows, focus goes to the tile that led here (a collection) or to Browse.
  const from = $(`.ctile[data-shelf="${CSS.escape(was)}"]`) || $('.m-genres-btn');
  if (from) (typeof tvFocus === 'function' && document.body.classList.contains('tv') ? tvFocus(from, null) : from.focus());
  return true;
}
document.addEventListener('click', (e) => {
  const t = e.target.closest('.ctile[data-shelf]');
  if (t) { e.preventDefault(); openShelf(t.dataset.shelf); return; }
  if (e.target.closest('[data-act="shelf-back"]')) closeShelf();
});
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && mediaShelf && !$('#mGenres.open') && !document.querySelector('.modal-root.open, #detail.open')) { e.preventDefault(); closeShelf(); } });
function wireMTracks() {
  const io = new IntersectionObserver((es) => es.forEach((e) => { if (e.isIntersecting) { io.unobserve(e.target); fillMTrack(e.target, 30); } }), { root: page, rootMargin: '600px 0px' });
  $$('[data-mtrack]', view).forEach((t) => {
    io.observe(t);
    t.addEventListener('scroll', () => { if (t.scrollLeft + t.clientWidth > t.scrollWidth - 600) fillMTrack(t, 30); updateArrows(t); }, { passive: true });
  });
}
// Curated shelves finish matching after the page is drawn. Slot them in while you're still near the top;
// further down, the rows would jump under you, so they wait for the next visit.
function refreshMediaRows() {
  const kind = KIND[S.page];
  const list = $('#mRowList');
  if (!kind || !list || page.scrollTop > 240 || $('#mGenres.open')) return false;
  if (mediaShelf) return false;
  const { rows, all } = buildMediaRows(kind);
  if (rows.map((r) => r.id).join() === mediaRows.map((r) => r.id).join()) return true;
  mediaRows = rows;
  mediaAll = all;
  list.innerHTML = rows.map(mRowHTML).join('');
  const nav = $('#shelfIndex');
  if (nav) { const fresh = nav.cloneNode(false); fresh.innerHTML = shelfIndexHTML(all); nav.replaceWith(fresh); wireShelfIndex(); }
  wireMTracks();
  if (mediaQ) paintMediaSearch();
  return true;
}
function fillMTrack(track, n) {
  const r = mediaRows[Number(track.dataset.mtrack)];
  if (!r) return;
  const have = track.children.length;
  if (have >= r.list.length) return;
  const html = r.coll ? r.list.slice(have, have + n).map(collHTML).join('')
    : r.list.slice(have, have + n).map((x, j) => (r.resume ? upHTML : ptileHTML)(x, { label: r.labels && r.labels[have + j], prog: r.progs ? r.progs[have + j] : undefined })).join('');
  track.insertAdjacentHTML('beforeend', html);
  if (r.resume) { track.classList.add('utrack'); paintUpLogos(track); }
  observeTiles(track);
  updateArrows(track);
}
// Browse: every shelf and category by group. Picking one opens it as a page.
function wireShelfIndex() {
  const nav = $('#shelfIndex');
  if (!nav) return;
  nav.addEventListener('click', (e) => { const b = e.target.closest('[data-shelf]'); if (b) openShelf(b.dataset.shelf); });
}
function genresMenu(open) {
  const g = $('#mGenres');
  if (!g) return;
  const on = open == null ? !g.classList.contains('open') : open;
  g.classList.toggle('open', on);
  $('.m-genres-btn', g).setAttribute('aria-expanded', on);
  if (on) { const nav = $('#shelfIndex', g); if (nav) nav.scrollTop = 0; $('[data-shelf]', g)?.focus({ preventScroll: true }); }
}
document.addEventListener('click', (e) => {
  if (e.target.closest('[data-act="genres"]')) { genresMenu(); return; }
  if (!e.target.closest('#mGenres')) genresMenu(false);
});
// Esc or Back closes the Browse list and nothing else (no other handler may act on the same press).
document.addEventListener('keydown', (e) => { if ((e.key === 'Escape' || e.key === 'GoBack' || e.key === 'BrowserBack' || e.keyCode === 4) && $('#mGenres.open')) { e.preventDefault(); e.stopImmediatePropagation(); genresMenu(false); $('.m-genres-btn')?.focus(); } }, true);
function paintMediaSearch() {
  const q = norm(mediaQ).trim();
  const box = $('#mResults'), rows = $('#mRowList');
  if (!box) return;
  if (mediaShelf) { if (!q) return; mediaShelf = null; view.classList.remove('shelf-open'); }
  rows.hidden = !!q;
  const ix = $('#shelfIndex'); if (ix) ix.hidden = !!q;
  if (!q) { box.innerHTML = ''; return; }
  const L = M[KIND[S.page]];
  const toks = q.split(/\s+/);
  const byName = L.items.filter((x) => { const n = norm(x.name + ' ' + (x.year || '')); return toks.every((t) => n.includes(t)); });
  const more = q.length >= 3 && typeof shelfSearch === 'function' ? shelfSearch(KIND[S.page], toks, new Set(byName.map((x) => x.key))) : [];
  const hits = [...byName, ...more].slice(0, 240);
  box.innerHTML = hits.length ? `<div class="pgrid">${hits.map((x) => ptileHTML(x)).join('')}</div>` : `<div class="empty">${I('search')}<h3>Nothing matches “${esc(mediaQ)}”</h3></div>`;
  observeTiles(box);
}

async function renderMediaHero(item) {
  const hero = $('#mHero');
  if (!hero || !item) return;
  hero.classList.add('sf-hero');
  const paint = () => {
    if (!$('#mHero')) return;
    const t = item._t;
    const bd = backdropFor(item);
    const plot = (t && t.overview) || item.plot;
    const p = progressAll()[item.key];
    const inList = mlist().includes(item.key);
    const logo = item._logo;
    hero.classList.remove('skel');
    hero.innerHTML = `
      <div class="sf-media">${bd ? `<img class="sf-bd" src="${esc(bd)}" alt="" onload="this.classList.add('ok')">` : `<div class="sf-bd fallback ok" style="--h:${hue(item.name)}"></div>`}</div>
      <div class="sf-shade"></div>
      <div class="sf-body">
        <div class="sf-kicker">${p ? 'Continue watching' : inList ? 'From My List' : 'Featured'}</div>
        <h1 class="sf-title${logo ? ' has-logo' : ''}">${logo ? `<img src="${esc(logo)}" alt="${esc(item.name)}">` : esc(item.name)}</h1>
        <div class="sf-meta">${spotMetaHTML(item)}</div>
        ${plot ? `<p class="sf-plot">${esc(plot)}</p>` : ''}
        <div class="sf-actions">
          <button class="btn light" data-act="m-play" data-k="${esc(item.key)}" type="button">${I('play')}${p ? 'Resume' : 'Play'}</button>
          <button class="btn glass" data-act="m-info" data-k="${esc(item.key)}" type="button">More info</button>
          <button class="btn glass round-btn${inList ? ' on' : ''}" data-act="spot-list" data-k="${esc(item.key)}" type="button" title="${inList ? 'Remove from My List' : 'Add to My List'}">${I(inList ? 'check' : 'plus')}</button>
        </div>
      </div>`;
  };
  paint();
  if (hasTmdb() && item._t === undefined) { await tmdbFor(item).catch(() => null); }
  if (hasTmdb()) { await Promise.race([Promise.all([titleLogo(item).catch(() => ''), tmdbFull(item).catch(() => null)]), new Promise((r) => setTimeout(r, 2500))]); }
  paint();
}

/* ---------- detail ---------- */
let detailItem = null;
function closeDetail() {
  const d = $('#detail');
  if (!d) return;
  d.classList.remove('open');
  detailItem = null;
  document.body.classList.remove('in-detail');
  setTimeout(() => { if (!d.classList.contains('open')) d.remove(); }, 400);
}
async function openDetail(item) {
  if (!item) return;
  closeMenu();
  // On a TV the live channel would keep playing behind the film page with no way to close it.
  if (typeof TV !== 'undefined' && TV.on && S.current && !S.current.vod) stop();
  let d = $('#detail');
  if (!d) { d = document.createElement('div'); d.id = 'detail'; d.className = 'detail'; document.body.appendChild(d); }
  detailItem = item;
  document.body.classList.add('in-detail');
  if (item._logo === undefined && hasTmdb()) titleLogo(item).then((l) => { const h = $('#detail .m-title'); if (l && h && detailItem === item && !h.querySelector('img')) { h.classList.add('has-logo'); h.innerHTML = `<img src="${esc(l)}" alt="${esc(item.name)}">`; } }).catch(() => {});
  paintDetail(item, null);
  requestAnimationFrame(() => d.classList.add('open'));
  d.scrollTop = 0;
  const src = activeSource();
  const [t, extra] = await Promise.all([
    tmdbFor(item).catch(() => null),
    item.kind === 'series' ? seriesData(item).catch(() => null) : fetchJSON(xUrl(src, { action: 'get_vod_info', vod_id: item.id })).catch(() => null),
  ]);
  if (detailItem !== item) return;
  if (item.kind === 'movie' && extra && extra.movie_data && extra.movie_data.container_extension) item.ext = extra.movie_data.container_extension;
  if (extra && extra.info && !item.tmdb) item.tmdb = extra.info.tmdb_id || extra.info.tmdb || '';
  if (!t && item.tmdb && hasTmdb()) { T.cache.delete(item.key); delete item._t; await tmdbFor(item).catch(() => null); }
  paintDetail(item, extra);
  const again = () => { if (detailItem === item) paintDetail(item, $('#detail')._extra); };
  if (item._t && item._credits === undefined) loadCredits(item).then(again);
  if (item._t && hasTmdb() && !item._full) tmdbFull(item).then(again).catch(() => {});
  if (item._t && item._more === undefined) loadMore(item).then((l) => { if (l.length) again(); });
  findTrailer(item, extra).then((k) => { if (k && detailItem === item && !$('[data-act="d-trailer"]', $('#detail'))) paintDetail(item, extra); });
}
// Trailer: the provider's YouTube id when it has one, otherwise TMDB's official trailer.
async function findTrailer(item, extra) {
  if (item._trailer !== undefined) return item._trailer;
  const own = String((extra && extra.info && extra.info.youtube_trailer) || '').trim();
  if (/^[\w-]{11}$/.test(own)) return (item._trailer = own);
  const t = item._t || (await tmdbFor(item).catch(() => null));
  if (!t) return (item._trailer = '');
  const r = await tmdb(`/${t.type}/${t.id}/videos`, { include_video_language: 'en,null' }).catch(() => null);
  const vids = ((r && r.results) || []).filter((v) => v.site === 'YouTube' && /^[\w-]{11}$/.test(v.key));
  const rank = (v) => (v.type === 'Trailer' ? 100 : v.type === 'Teaser' ? 50 : 0) + (v.official ? 20 : 0) + (v.iso_639_1 === 'en' ? 10 : 0) + (v.size >= 1080 ? 5 : 0);
  vids.sort((a, b) => rank(b) - rank(a));
  return (item._trailer = vids[0] ? vids[0].key : '');
}
let trailerMute = null;
function playTrailer(key) {
  closeTrailer();
  const el = document.createElement('div');
  el.id = 'trailer';
  el.className = 'trailer';
  el.innerHTML = `<div class="tr-frame"><iframe src="https://www.youtube-nocookie.com/embed/${encodeURIComponent(key)}?autoplay=1&rel=0&modestbranding=1&playsinline=1&iv_load_policy=3&color=white" title="Trailer" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></div>
    <button class="tr-close" type="button" data-act="tr-close" title="Close (Esc)">${I('x')}</button>`;
  document.body.appendChild(el);
  if (!video.paused && !video.muted) { trailerMute = true; video.muted = true; }
  document.body.classList.add('in-person');
  requestAnimationFrame(() => el.classList.add('open'));
  el.addEventListener('click', (e) => { if (e.target === el) closeTrailer(); });
}
function closeTrailer() {
  const el = $('#trailer');
  if (!el) return false;
  el.remove();
  if (!$('#person.open')) document.body.classList.remove('in-person');
  if (trailerMute) { video.muted = false; trailerMute = null; }
  return true;
}
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && $('#trailer')) { e.preventDefault(); e.stopImmediatePropagation(); closeTrailer(); } }, true);
// Everything TMDB knows about a title in one request: details, age rating and credits.
async function tmdbFull(item) {
  if (item._full) return item._full;
  const t = item._t || (await tmdbFor(item).catch(() => null));
  if (!t) return null;
  const tv = t.type === 'tv';
  const r = await tmdb(`/${t.type}/${t.id}`, { append_to_response: tv ? 'content_ratings,aggregate_credits' : 'release_dates,credits' }).catch(() => null);
  if (!r) return null;
  item._full = r;
  if (!item._credits) item._credits = creditsFrom(tv ? r.aggregate_credits : r.credits, t.type);
  return r;
}
const REGIONS = ['US', 'GB', 'ES', 'DE', 'NO', 'FR'];
function certOf(f, tv) {
  if (!f) return '';
  const list = tv ? (f.content_ratings && f.content_ratings.results) || [] : (f.release_dates && f.release_dates.results) || [];
  const val = (x) => (tv ? x.rating : ((x.release_dates || []).map((d) => d.certification).find(Boolean) || ''));
  for (const c of REGIONS) { const x = list.find((a) => a.iso_3166_1 === c); if (x && val(x)) return val(x); }
  return '';
}
const langName = (code) => { try { return new Intl.DisplayNames(['en'], { type: 'language' }).of(code); } catch { return code; } };
const fmtDate = (d) => { const x = new Date(d); return isNaN(x) ? '' : x.toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' }); };
const cleanGenres = (g) => String(g || '').split(/\s*[,/|]\s*/).map((x) => x.trim()).filter(Boolean);
// What is known about a title, as label and value pairs, for the page's About section.
function factRows(item) {
  const f = item._full, t = item._t, tv = item.kind === 'series';
  const c = item._credits;
  const nameBtn = (n, id) => `<button class="name-link" type="button" data-person="${esc(n)}"${id ? ` data-pid="${id}"` : ''}>${esc(n)}</button>`;
  const rows = [];
  const vote = (f && f.vote_average) || (t && t.vote) || 0, votes = (f && f.vote_count) || (t && t.votes) || 0;
  if (vote) rows.push(['Rating', `<span class="pf-rating">★ ${vote.toFixed(1)}</span><span class="pf-sub">${fmt(votes)} votes on TMDB</span>`]);
  else if (item.rating) rows.push(['Rating', `<span class="pf-rating">★ ${item.rating.toFixed(1)}</span><span class="pf-sub">from your provider</span>`]);
  if (tv) {
    if (f && f.first_air_date) {
      const a = yearOf(f.first_air_date), b = yearOf(f.last_air_date);
      const st = { Ended: 'Ended', Canceled: 'Cancelled', 'Returning Series': 'Still running', 'In Production': 'In production' }[f.status] || f.status || '';
      rows.push(['Aired', `${a}${b && b !== a ? `–${b}` : f.status === 'Returning Series' ? '–' : ''}${st ? `<span class="pf-sub">${esc(st)}</span>` : ''}`]);
    } else if (item.year) rows.push(['Aired', String(item.year)]);
    if (f && f.number_of_seasons) {
      const rt = (f.episode_run_time && f.episode_run_time[0]) || (f.last_episode_to_air && f.last_episode_to_air.runtime) || 0;
      rows.push(['Seasons', `${f.number_of_seasons} season${f.number_of_seasons === 1 ? '' : 's'}, ${fmt(f.number_of_episodes)} episodes${rt ? `<span class="pf-sub">About ${fmtRuntime(rt)} each</span>` : ''}`]);
    }
  } else {
    const date = (f && f.release_date) || (t && t.date);
    if (date) rows.push(['Released', esc(fmtDate(date))]);
    else if (item.year) rows.push(['Released', String(item.year)]);
    if (f && f.runtime) rows.push(['Runtime', fmtRuntime(f.runtime)]);
  }
  const genres = f && f.genres && f.genres.length ? f.genres.map((g) => g.name) : cleanGenres(item.genre);
  if (genres.length) rows.push(['Genres', esc(genres.join(', '))]);
  if (tv && f && f.created_by && f.created_by.length) rows.push([f.created_by.length > 1 ? 'Created by' : 'Creator', f.created_by.map((p) => nameBtn(p.name, p.id)).join('')]);
  const dirs = c && c.crew ? c.crew.filter((x) => x.job === 'Director') : [];
  if (!tv && dirs.length) rows.push([dirs.length > 1 ? 'Directors' : 'Director', dirs.map((p) => nameBtn(p.name, p.id)).join('')]);
  const writers = c && c.crew ? c.crew.filter((x) => x.job === 'Writer') : [];
  if (!tv && writers.length) rows.push([writers.length > 1 ? 'Writers' : 'Writer', writers.map((p) => nameBtn(p.name, p.id)).join('')]);
  if (!c && !tv && item.director) rows.push(['Director', splitNames(item.director).map((n) => nameBtn(n)).join('')]);
  const net = f && f.networks && f.networks[0];
  if (tv && net) rows.push(['Network', net.logo_path ? `<img class="pf-logo" src="${esc(tmdbImg(net.logo_path, 'w154'))}" alt="${esc(net.name)}" title="${esc(net.name)}" onload="window.inkIfLight && inkIfLight(this)">` : esc(net.name)]);
  else if (!tv && f && f.production_companies && f.production_companies.length) rows.push(['Studio', esc(f.production_companies.slice(0, 2).map((x) => x.name).join(', '))]);
  if (f && f.original_language) rows.push(['Language', esc(langName(f.original_language))]);
  if (f && f.production_countries && f.production_countries.length) rows.push(['Country', esc(f.production_countries.map((x) => x.name.replace('United States of America', 'United States').replace('United Kingdom of Great Britain and Northern Ireland', 'United Kingdom')).slice(0, 3).join(', '))]);
  rows.push(['Shelf', esc(catLabel(item.cat))]);
  return rows;
}
// More like this: TMDB's recommendations for the title, kept to what is in your library.
async function loadMore(item) {
  if (item._more !== undefined) return item._more;
  item._more = [];
  const t = item._t;
  if (!t || !hasTmdb()) return item._more;
  const seen = new Set([item.key]);
  for (const kind of ['recommendations', 'similar']) {
    const r = await tmdb(`/${t.type}/${t.id}/${kind}`, {}, true).catch(() => null);
    for (const x of (r && r.results) || []) {
      const hit = typeof shelfMatch === 'function' ? shelfMatch(x, t.type) : null;
      if (hit && !seen.has(hit.key)) { seen.add(hit.key); item._more.push(hit); }
    }
    if (item._more.length >= 6) break;
  }
  // Fewer than four says nothing about a title: leave the row out.
  if (item._more.length < 4) item._more = [];
  item._more = item._more.slice(0, 20);
  return item._more;
}
function paintDetail(item, extra) {
  const d = $('#detail');
  if (!d) return;
  const info = (extra && extra.info) || {};
  const t = item._t;
  const bd = backdropFor(item) || (Array.isArray(info.backdrop_path) && info.backdrop_path[0] ? imgUrl(info.backdrop_path[0]) : '');
  const plot = (t && t.overview) || info.plot || info.description || item.plot;
  const runtime = item.kind === 'movie' ? fmtRuntime((Number(info.duration_secs) || 0) / 60 || parseInt(info.episode_run_time || info.runtime || 0, 10)) : '';
  const genre = info.genre || item.genre;
  const cast = info.cast || info.actors;
  const director = info.director;
  const trailer = item._trailer || (/^[\w-]{11}$/.test(String(info.youtube_trailer || '').trim()) ? String(info.youtube_trailer).trim() : '');
  const p = progressAll()[item.key];
  const inList = mlist().includes(item.key);
  const seasons = extra && extra.seasons;
  const sel = seasons && seasons.length ? (seasons.includes(Number(d.dataset.sel)) ? Number(d.dataset.sel) : p && p.season && seasons.includes(p.season) ? p.season : seasons[0]) : null;
  const epProg = store.get('eps', {}); // how far each episode got, for the bar on its row
  const playLabel = p ? (p.ep ? `Resume S${p.season}:E${p.num}` : `Resume · ${fmtDur(p.d - p.t)} left`) : item.kind === 'series' ? 'Play S1:E1' : 'Play';
  d.dataset.sel = sel ?? '';
  // The page is drawn again as credits, the trailer and episodes arrive. Only the first drawing of a title animates in,
  // and whatever had focus (an episode, a season, a button) gets it back.
  d.classList.toggle('again', d._painted === item.key);
  d._painted = item.key;
  const had = d.contains(document.activeElement) ? document.activeElement.dataset : null;
  const hadSel = had && (had.ep ? `[data-ep="${CSS.escape(had.ep)}"]` : had.season ? `[data-season="${CSS.escape(had.season)}"]` : had.act ? `[data-act="${CSS.escape(had.act)}"]` : '');
  if (hadSel) setTimeout(() => { const el = d.querySelector(hadSel); if (el && !d.contains(document.activeElement)) el.focus({ preventScroll: true }); }, 0);
  const tv = item.kind === 'series';
  const full = item._full;
  const cert = full ? certOf(full, tv) : '';
  const genres = (full && full.genres && full.genres.length ? full.genres.map((g) => g.name) : cleanGenres(genre)).slice(0, 2);
  const year = item.year || (t && yearOf(t.date)) || '';
  const vote = t ? scoreOf(t) : item.rating ? item.rating : 0;
  const bits = [year, seasons && seasons.length ? `${seasons.length} season${seasons.length === 1 ? '' : 's'}` : runtime, genres.join(', ')].filter(Boolean);
  const people = item._credits && item._credits.cast && item._credits.cast.length ? item._credits.cast
    : splitNames(cast).slice(0, 12).map((n) => ({ name: n }));
  const more = item._more || [];
  const facts = factRows(item);
  const tagline = full && full.tagline;
  d.innerHTML = `
    <div class="d-bg">${bd ? `<img src="${esc(bd)}" alt="" onload="this.classList.add('ok')">` : ''}</div>
    <div class="d-scrim"></div>
    <button class="d-close" type="button" data-act="d-close" title="Back (Esc)">${I('arrowLeft')}</button>
    <section class="dh">
      <div class="dh-main">
        <div class="dh-kicker"><span>${tv ? 'Series' : 'Film'}</span>${cert ? `<span class="sf-cert">${esc(cert)}</span>` : ''}</div>
        <h1 class="m-title${item._logo ? ' has-logo' : ''}">${item._logo ? `<img src="${esc(item._logo)}" alt="${esc(item.name)}">` : esc(item.name)}</h1>
        <div class="dh-meta">${bits.map((x) => `<span>${esc(x)}</span>`).join('')}${vote ? `<span class="dh-vote">${I('star')}${vote.toFixed(1)}</span>` : ''}</div>
        ${plot ? `<p class="d-plot">${esc(plot)}</p>` : extra ? '' : '<div class="skel" style="height:60px;max-width:560px;margin-top:18px"></div>'}
        <div class="hero-actions">
          <button class="btn light" data-act="d-play" type="button">${I('play')}${playLabel}</button>
          ${trailer ? `<button class="btn glass" data-act="d-trailer" data-yt="${esc(trailer)}" type="button">${I('film')}Trailer</button>` : ''}
          <button class="btn glass${inList ? ' on' : ''}" data-act="d-list" type="button">${I(inList ? 'check' : 'plus')}My List</button>
          <button class="btn glass" data-act="d-more" type="button" title="Playlists, cover and more">${I('more')}More</button>
        </div>
        ${!hasTmdb() ? `<button class="link dh-key" data-act="open-settings" type="button">Add a TMDB key for ratings and covers</button>` : ''}
      </div>
    </section>
    ${seasons && seasons.length ? `
    <section class="dsec d-eps">
      <div class="dsec-head"><h2>Episodes</h2><div class="chips">${seasons.map((s) => `<button class="chip${s === sel ? ' on' : ''}" type="button" data-season="${s}">Season ${s}<span class="n">${(extra.bySeason[s] || []).length}</span></button>`).join('')}</div></div>
      <div class="drow">${(extra.bySeason[sel] || []).map((e) => {
        const stillFb = bd || posterFor(item, 'w500') || '';
        const ep = epProg[e.key];
        const pr = ep && ep.d ? Math.min(1, ep.t / ep.d) : 0;
        return `<button class="ecard" type="button" data-ep="${esc(e.key)}">
          <span class="ecard-still${e.still ? '' : ' no-still'}" data-n="${esc(e.num)}">${e.still || stillFb ? `<img src="${esc(e.still ? imgUrl(e.still) : stillFb)}" data-fb="${esc(e.still ? stillFb : '')}" alt="" loading="lazy" onload="this.classList.add('ok')" onerror="if(this.dataset.fb){this.src=this.dataset.fb;this.dataset.fb='';this.parentNode.classList.add('no-still')}else this.remove()">` : ''}${pr ? `<i class="ecard-bar"><b style="width:${(pr * 100).toFixed(1)}%"></b></i>` : ''}</span>
          <span class="ecard-text"><b>${esc(e.num)}. ${esc(e.title)}</b><small>${esc(e.dur ? fmtRuntime(e.dur / 60) : e.durText || '')}</small>${e.plot ? `<p>${esc(e.plot)}</p>` : ''}</span>
        </button>`;
      }).join('')}</div>
    </section>` : tv && !extra ? '<section class="dsec d-eps"><div class="dsec-head"><h2>Episodes</h2></div><div class="drow"><div class="skel" style="width:300px;height:170px"></div><div class="skel" style="width:300px;height:170px"></div></div></section>' : ''}
    ${people.length ? `
    <section class="dsec">
      <div class="dsec-head"><h2>Cast</h2></div>
      <div class="drow cast-track">${people.map((x) => `<button class="face" type="button" data-person="${esc(x.name)}"${x.id ? ` data-pid="${x.id}"` : ''}>
        <span class="face-img" style="--h:${hue(x.name)}">${x.photo ? `<img src="${esc(tmdbImg(x.photo, 'w185'))}" alt="" loading="lazy" onload="this.classList.add('ok')" onerror="this.remove()">` : `<i>${esc(initials(x.name))}</i>`}</span>
        <b>${esc(x.name)}</b>${x.role ? `<small>${esc(x.role)}</small>` : ''}</button>`).join('')}</div>
    </section>` : ''}
    ${more.length ? `
    <section class="dsec d-more">
      <div class="dsec-head"><h2>More like this</h2></div>
      <div class="drow">${more.map((x) => ptileHTML(x)).join('')}</div>
    </section>` : ''}
    <section class="dsec d-about">
      <div class="dsec-head"><h2>About</h2></div>
      ${tagline ? `<p class="d-tagline">${esc(tagline)}</p>` : ''}
      <dl class="dfacts">${facts.map(([k, v]) => `<div><dt>${esc(k)}</dt><dd>${v}</dd></div>`).join('')}</dl>
    </section>`;
  if (more.length) observeTiles(d);
  d._extra = extra;
}
async function detailPlay(startOver) {
  const item = detailItem;
  if (!item) return;
  if (item.kind === 'movie') return playMedia(item, startOver ? { from: 'start' } : undefined);
  const data = await seriesData(item).catch(() => null);
  if (!data || !data.seasons.length) return toast('This series has no episodes on your provider', 'error');
  const p = progressAll()[item.key];
  let ep = null;
  if (p && p.ep) for (const s of data.seasons) { ep = (data.bySeason[s] || []).find((e) => String(e.epId) === String(p.ep)); if (ep) break; }
  if (startOver) return playMedia(data.bySeason[data.seasons[0]][0], { from: 'start' });
  playMedia(ep || data.bySeason[data.seasons[0]][0]);
}

/* ---------- cover picker ---------- */
async function openCoverPicker(item) {
  const el = openModal(`<div class="modal wide covers-modal"><button class="modal-close" data-close type="button">${I('x')}</button>
    <div class="modal-head"><h3>Choose a cover</h3><p>Only ${esc(curProfile() ? curProfile().name : 'you')} sees this choice. Covers come from TMDB, the same pool Letterboxd uses.</p></div>
    <div class="cover-grid" id="coverGrid"><div class="skel" style="aspect-ratio:2/3"></div><div class="skel" style="aspect-ratio:2/3"></div><div class="skel" style="aspect-ratio:2/3"></div><div class="skel" style="aspect-ratio:2/3"></div></div></div>`);
  const grid = $('#coverGrid', el);
  const cur = covers()[item.key] || '';
  const opts = [];
  if (item.poster) opts.push({ v: 'provider', src: imgUrl(item.poster), label: 'From your provider' });
  if (!hasTmdb()) {
    grid.innerHTML = opts.map(optHTML).join('') + `<div class="cover-note">Add a free TMDB key in Settings to pick from every alternative cover.</div>`;
  } else {
    const t = await tmdbFor(item).catch(() => null);
    if (t) {
      const r = await tmdb(`/${t.type}/${t.id}/images`, { include_image_language: 'en,null,es,fr,de,it,ja,ko,pt,no,sv,da,pl,nl,ru,zh' }).catch(() => null);
      const posters = (r && r.posters ? r.posters : []).sort((a, b) => (b.vote_count - a.vote_count) || (b.vote_average - a.vote_average));
      // With a cover of Lumen's own for this title, that one is what "no choice made" shows; TMDB's default stays on offer.
      const pick = coverPick(item);
      if (pick) {
        if (t.poster && t.poster !== pick) opts.unshift({ v: t.poster, src: tmdbImg(t.poster, 'w342'), label: 'TMDB default' });
        opts.unshift({ v: '', src: tmdbImg(pick, 'w342'), label: 'Lumen’s pick' });
      } else if (t.poster) opts.unshift({ v: '', src: tmdbImg(t.poster, 'w342'), label: 'Default' });
      for (const p of posters) if (p.file_path !== t.poster && p.file_path !== pick) opts.push({ v: p.file_path, src: tmdbImg(p.file_path, 'w342'), label: p.iso_639_1 ? p.iso_639_1.toUpperCase() : 'No text' });
    }
    if (!el.isConnected) return;
    grid.innerHTML = opts.length ? opts.map(optHTML).join('') : `<div class="cover-note">TMDB has no covers for this title. It may be listed under a different name.</div>`;
  }
  function optHTML(o) { return `<button class="cover-opt${(o.v || '') === cur || (!cur && o.v === '') ? ' on' : ''}" type="button" data-cover="${esc(o.v)}"><img src="${esc(o.src)}" alt="" loading="lazy" onload="this.classList.add('ok')"><small>${esc(o.label)}</small></button>`; }
  grid.addEventListener('click', (e) => {
    const b = e.target.closest('[data-cover]');
    if (!b) return;
    setCover(item, b.dataset.cover);
    closeModal(true);
    toast('Cover updated', 'ok');
    refreshPoster(item);
    if (detailItem === item) paintDetail(item, $('#detail')._extra);
  });
}

/* ---------- settings: TMDB key ---------- */
function tmdbSettingsHTML() {
  const subsOk = window.SUB && SUB.search;
  return `<section class="set-group">
    <h4>Films and series</h4>
    <div class="set-card">
      <div class="set-row"><span class="set-text"><b>TMDB</b><small>Posters, title art, ratings and plots</small></span>
        <span class="set-status${hasTmdb() ? '' : ' off'}" id="tmdbState">${hasTmdb() ? 'Connected' : 'Not connected'}</span>
        <button class="set-link" id="tmdbEdit" type="button">${hasTmdb() ? 'Change' : 'Add key'}</button></div>
      <div class="set-row set-edit" id="tmdbForm" hidden>
        <input class="set-search" id="tmdbKey" type="password" placeholder="TMDB API key or read access token" autocomplete="off" spellcheck="false" value="${esc(DB.house.tmdbKey || '')}">
        <button class="btn sm light" id="tmdbSave" type="button">Save</button>
      </div>
      <div class="set-note" id="tmdbStatus" hidden></div>
      <div class="set-row"><span class="set-text"><b>Subtitles</b><small>${subsOk ? 'Pick a language from the CC button while watching' : typeof TV !== 'undefined' && TV.on ? 'Subtitle search isn’t included in this version' : 'Needs a free OpenSubtitles key in lumen.config.json'}</small></span>
        <span class="set-status${subsOk ? '' : ' off'}">${subsOk ? 'Ready' : 'Off'}</span></div>
    </div>
  </section>`;
}
function bindTmdbSettings(el) {
  const btn = $('#tmdbSave', el);
  if (!btn) return;
  const ed = $('#tmdbEdit', el);
  if (ed) ed.addEventListener('click', () => { const f = $('#tmdbForm', el); f.hidden = !f.hidden; if (!f.hidden) $('#tmdbKey', el).focus(); });
  btn.addEventListener('click', async () => {
    const key = $('#tmdbKey', el).value.trim();
    const st = $('#tmdbStatus', el);
    st.hidden = false;
    if (!key) { store.set('tmdbKey', ''); st.textContent = 'Removed.'; return; }
    st.textContent = 'Checking…';
    const r = await fetch('/api/tmdb?' + new URLSearchParams({ path: '/configuration', key })).catch(() => null);
    if (!r || !r.ok) { st.textContent = r && r.status === 401 ? 'TMDB rejected that key.' : 'Could not reach TMDB.'; return; }
    store.set('tmdbKey', key);
    await saveDB(true);
    T.cache.clear();
    for (const L of Object.values(M)) for (const x of L.items) delete x._t;
    st.textContent = 'Connected. Posters and ratings load as you browse.';
    const ts = $('#tmdbState', el); if (ts) { ts.textContent = 'Connected'; ts.classList.remove('off'); }
    $('#tmdbForm', el).hidden = true;
    toast('TMDB connected', 'ok');
  });
}

/* ---------- events ---------- */
document.addEventListener('click', (e) => {
  const tile = e.target.closest('.ptile');
  if (tile) {
    const item = mediaItem(tile.dataset.mkey);
    if (!item) return;
    const row = tile.closest('[data-mtrack]');
    const r = row && mediaRows[Number(row.dataset.mtrack)];
    if (r && r.resume) { if (item.kind === 'movie') return playMedia(item); detailItem = item; return detailPlay(); }
    return openDetail(item);
  }
  const wep = e.target.closest('[data-wep]');
  if (wep) {
    const c = S.current, d = c && seriesInfo.get(c.seriesKey)?._v;
    const x = d && (d.bySeason[epsSeason] || []).find((y) => y.key === wep.dataset.wep);
    if (!x) return;
    if (x.epId === c.epId) { closeEpsPanel(); return; }
    return playMedia(x);
  }
  const ws = e.target.closest('[data-wseason]');
  if (ws) { const c = S.current, d = c && seriesInfo.get(c.seriesKey)?._v; if (d) { epsSeason = Number(ws.dataset.wseason); paintEpsPanel(d); } return; }
  const ep = e.target.closest('[data-ep]');
  if (ep) { const d = $('#detail')._extra; for (const s of d.seasons) { const x = (d.bySeason[s] || []).find((y) => y.key === ep.dataset.ep); if (x) return playMedia(x); } return; }
  const season = e.target.closest('[data-season]');
  if (season) { const d = $('#detail'); d.dataset.sel = season.dataset.season; return paintDetail(detailItem, d._extra); }
  const ms = e.target.closest('[data-mscroll]');
  if (ms) {
    const track = ms.parentElement.querySelector('.track');
    if (Number(ms.dataset.mscroll) > 0) fillMTrack(track, 30);
    track.scrollBy({ left: Number(ms.dataset.mscroll) * track.clientWidth * 0.85, behavior: 'smooth' });
    return;
  }
  const act = e.target.closest('[data-act]');
  if (!act) return;
  const a = act.dataset.act;
  if (a === 'm-play') { const it = mediaItem(act.dataset.k); if (it) { detailItem = it; if (it.kind === 'movie') playMedia(it); else detailPlay(); } }
  else if (a === 'm-info') openDetail(mediaItem(act.dataset.k));
  else if (a === 'm-reload') { const k = KIND[S.page]; M[k].state = 'idle'; renderMedia(S.page); }
  else if (a === 'd-close') closeDetail();
  else if (a === 'd-play') detailPlay();
  else if (a === 'd-list') { if (detailItem) { toggleMList(detailItem); paintDetail(detailItem, $('#detail')._extra); } }
  else if (a === 'd-cover') { if (detailItem) openCoverPicker(detailItem); }
  else if (a === 'd-trailer') playTrailer(act.dataset.yt);
  else if (a === 'tr-close') closeTrailer();
  else if (a === 'd-more') { if (detailItem) { const r = act.getBoundingClientRect(); menuToggle(act, () => openMediaMenu(detailItem, r.left, r.bottom + 8, { detail: true })); } }
  else if (a === 'd-pl') { if (detailItem) { const r = act.getBoundingClientRect(); menuToggle(act, () => openMediaMenu(detailItem, r.left, r.bottom + 8, { playlistsOnly: true })); } }
  else if (a === 'open-settings') openSettings();
  else if (a === 'back10') seekBy(-10);
  else if (a === 'fwd10') seekBy(10);
  else if (a === 'episodes') toggleEpsPanel();
  else if (a === 'eps-close') closeEpsPanel();
  else if (a === 'next-ep') { const n = S.current && nextEpisode(S.current); if (n) playMedia(n); }
});


/* ---------- playlists hold films and series too ---------- */
function mediaByKey(k) { return (M.movie.byKey && M.movie.byKey.get(k)) || (M.series.byKey && M.series.byKey.get(k)) || null; }
const isMediaKey = (k) => /^[ms]:/.test(k);
function openMediaMenu(item, x, y, opts = {}) {
  if (!item) return;
  const inList = mlist().includes(item.key);
  const refresh = () => { if (detailItem && detailItem.key === item.key) paintDetail(detailItem, $('#detail')._extra); };
  openMenu(x, y, [
    { head: item.name },
    ...(opts.playlistsOnly ? [] : opts.detail ? [
      ...(progressAll()[item.key] || item.kind === 'series' ? [{ label: 'Play from the start', icon: 'play', act: () => { detailItem = item; if (item.kind === 'movie') playMedia(item, { from: 'start' }); else detailPlay(true); } }] : []),
      { label: 'Change cover', icon: 'grid', act: () => openCoverPicker(item) },
    ] : [
      // Starting over: a film with a saved place, and a series always, begin at the beginning from here (Play and Resume elsewhere pick up where you were).
      { label: item.kind === 'movie' && !progressAll()[item.key] ? 'Play' : 'Play from the start', icon: 'play', act: () => { detailItem = item; if (item.kind === 'movie') playMedia(item, { from: 'start' }); else detailPlay(true); } },
      { label: 'More info', icon: 'alert', act: () => openDetail(item) },
    ]),
    ...(opts.detail ? [] : [{ label: inList ? 'Remove from My List' : 'Add to My List', icon: inList ? 'check' : 'plus', act: () => { toggleMList(item); refresh(); if (S.page === 'fav') renderListMedia(null); } }]),
    ...(progressAll()[item.key] ? [{ label: 'Remove from Continue watching', icon: 'x', act: () => { forgetProgress(item); refresh(); } }] : []),
    { sep: true },
    { head: 'Add to playlist' },
    ...S.playlists.map((pl) => ({ label: pl.name, icon: 'list', check: pl.keys.includes(item.key), act: () => togglePlaylist(pl.id, item) })),
    { label: 'New playlist…', icon: 'plus', dim: true, act: () => newPlaylist(item) },
  ], opts);
}
function listMediaKeys(pl) { return pl ? pl.keys.filter(isMediaKey) : (S.page === 'fav' ? mlist() : []); }
function listMediaCount(pl) { return listMediaKeys(pl).length; }
function renderListMedia(pl) {
  const old = $('#listMedia'); if (old) old.remove();
  if (S.page !== 'fav' && S.page !== 'playlist') return;
  const keys = listMediaKeys(pl);
  if (!keys.length) return;
  const need = [...new Set(keys.map((k) => (k[0] === 'm' ? 'movie' : 'series')))].filter((k) => M[k].state !== 'ready');
  need.forEach((k) => Promise.resolve(loadLibrary(k)).then(() => { if (S.page === 'fav' || S.page === 'playlist') renderListMedia(S.page === 'playlist' ? S.playlists.find((p) => p.id === S.plId) : null); }));
  const items = keys.map(mediaByKey).filter(Boolean);
  const sec = document.createElement('section');
  sec.id = 'listMedia';
  sec.className = 'list-media';
  sec.innerHTML = `<div class="row-head"><h2>Films and series</h2><span class="count mono">${fmt(keys.length)}</span></div>
    <div class="pgrid">${items.length ? items.map((it) => ptileHTML(it)).join('') : Array.from({ length: Math.min(keys.length, 8) }, () => '<div class="skel" style="aspect-ratio:2/3;border-radius:12px"></div>').join('')}</div>
    ${listMediaCount(pl) && gridSource().length ? `<div class="row-head"><h2>Channels</h2></div>` : ''}`;
  const g = $('#vgrid');
  if (g) g.before(sec);
  const gc = $('#gridCount'); if (gc && !S.filter) gc.textContent = fmt(gridSource().length + keys.length);
  if (typeof observeTiles === 'function') observeTiles(sec);
}
document.addEventListener('contextmenu', (e) => {
  const tile = e.target.closest('.ptile');
  const item = tile && mediaItem(tile.dataset.mkey);
  if (!item) return;
  e.preventDefault();
  openMediaMenu(item, e.clientX, e.clientY);
});
document.addEventListener('keydown', (e) => {
  if ((e.key === 'l' || e.key === 'L') && !e.metaKey && !e.ctrlKey && !/INPUT|TEXTAREA/.test(document.activeElement.tagName)) {
    const tile = document.activeElement.closest && document.activeElement.closest('.ptile');
    const item = tile ? mediaItem(tile.dataset.mkey) : (detailItem && $('#detail.on, #detail.open') ? detailItem : null);
    if (!item) return;
    e.preventDefault(); e.stopImmediatePropagation();
    const r = (tile || document.querySelector('[data-act="d-pl"]') || document.body).getBoundingClientRect();
    openMediaMenu(item, r.left + 12, r.bottom + 8, { playlistsOnly: !tile });
  }
}, true);

// Warm both libraries shortly after launch so search finds films and series straight away.
setTimeout(function warm() { const s = activeSource(); if (!s || S.loading) return setTimeout(warm, 3000); if (s.type === 'xtream') { loadLibrary('movie'); loadLibrary('series'); } }, 5000);


/* ---------- Home spotlight: what's worth watching tonight ---------- */
// 1. This week's TMDB trending titles that are in your library. 2. Recently added titles rated 7+.
// Rotates through five, every 9 seconds, and holds still while you're looking at it.
const SPOT = { items: null, at: 0, i: 0, timer: 0, loading: null };
const spotlightOn = () => { const s = activeSource(); return !!(s && s.type === 'xtream'); };
const titleKey = (n, y) => norm(String(n || '')).replace(/[^a-z0-9]+/g, '') + (y ? ':' + y : '');
// Library lookup by TMDB id and by normalised title(+year). Rebuilt when the library changes.
let LIBX = null;
function libIndex() {
  const lib = [...(M.movie.items || []), ...(M.series.items || [])];
  if (LIBX && LIBX.n === lib.length && LIBX.first === lib[0]) return LIBX;
  const byTmdb = new Map(), byTitle = new Map();
  for (const it of lib) {
    const want = (old) => !old || (it.added || 0) > (old.added || 0);
    if (it.tmdb) { const k = (it.kind === 'series' ? 'tv:' : 'movie:') + parseInt(it.tmdb, 10); if (want(byTmdb.get(k))) byTmdb.set(k, it); }
    for (const k of [titleKey(it.name, it.year), titleKey(it.name)]) if (want(byTitle.get(k))) byTitle.set(k, it);
  }
  return (LIBX = { lib, byTmdb, byTitle, n: lib.length, first: lib[0] });
}
function libMatch(t, type) {
  const { byTmdb, byTitle } = libIndex();
  const name = t.title || t.name, year = yearOf(t.release_date || t.first_air_date);
  let it = byTmdb.get(`${type}:${t.id}`) || byTitle.get(titleKey(name, year));
  if (!it) { const x = byTitle.get(titleKey(name)); if (x && (!year || !x.year || Math.abs(x.year - year) <= 1)) it = x; }
  return it && (it.kind === 'series') === (type === 'tv') ? it : null;
}
async function buildSpotlight() {
  await Promise.all([loadLibrary('movie'), loadLibrary('series')]);
  const { lib, byTmdb, byTitle } = libIndex();
  if (!lib.length) return [];
  const picks = [], seen = new Set();
  const add = (it) => { if (it && !seen.has(it.key) && !seen.has(titleKey(it.name))) { seen.add(it.key); seen.add(titleKey(it.name)); picks.push(it); } };
  if (hasTmdb()) {
    const pages = await Promise.all([1, 2].map((pg) => tmdb('/trending/all/week', { page: pg }, true).catch(() => null)));
    for (const r of pages) {
      for (const t of (r && r.results) || []) {
        if (t.media_type !== 'movie' && t.media_type !== 'tv') continue;
        const year = yearOf(t.release_date || t.first_air_date);
        const it = byTmdb.get(`${t.media_type}:${t.id}`) || byTitle.get(titleKey(t.title || t.name, year)) || byTitle.get(titleKey(t.title || t.name));
        if (!it || (it.kind === 'series') !== (t.media_type === 'tv')) continue;
        if (!it._t) it._t = { id: t.id, type: t.media_type, poster: t.poster_path, backdrop: t.backdrop_path, vote: t.vote_average, votes: t.vote_count, overview: t.overview, title: t.title || t.name, date: t.release_date || t.first_air_date };
        it._trend = true;
        add(it);
      }
    }
  }
  // Not enough trending matches: newest additions that critics and audiences rate well.
  if (picks.length < 12) {
    const fresh = lib.filter((x) => x.added).sort((a, b) => b.added - a.added).slice(0, 80);
    // Look them up in parallel batches instead of one after another.
    const look = (it) => (it._t || !hasTmdb() ? Promise.resolve(it._t || null) : tmdbFor(it, true).catch(() => null));
    for (let i = 0; i < fresh.length && picks.length < 20; i += 12) await Promise.all(fresh.slice(i, i + 12).map(look));
    for (const it of fresh) {
      if (picks.length >= 20) break;
      const t = it._t || null;
      if ((t && t.vote >= 7 && t.votes >= 150 && t.backdrop) || (!hasTmdb() && it.rating >= 7 && it.backdrop)) add(it);
    }
  }
  return picks;
}
// The picks (with their TMDB details and title artwork) are remembered on this device, so reopening Home
// paints the hero as soon as the library list arrives. They're rebuilt in the background every 6 hours.
const SPOT_FRESH = 6 * 3600e3;
function spotSave(items) {
  const s = activeSource();
  if (!s || !items.length) return;
  LS.set('spot', { src: s.id, at: SPOT.at || Date.now(), items: items.slice(0, 20).map((it) => ({ key: it.key, t: it._t || null, logo: it._logo, trend: !!it._trend })) });
}
function spotRestore() {
  const s = activeSource(), c = LS.get('spot', null);
  if (!s || !c || c.src !== s.id || !Array.isArray(c.items) || Date.now() - c.at > 7 * 864e5) return null;
  const items = c.items.map((x) => {
    const it = M[x.key.startsWith('s:') ? 'series' : 'movie'].byKey.get(x.key);
    if (!it) return null;
    if (!it._t && x.t) it._t = x.t;
    if (it._logo === undefined && x.logo !== undefined && x.logo !== null) it._logo = x.logo;
    it._trend = x.trend;
    return it;
  }).filter(Boolean);
  return items.length ? { items, at: c.at } : null;
}
function spotRebuild() {
  return (SPOT.loading ||= buildSpotlight().then((x) => {
    SPOT.loading = null;
    if (x.length || !SPOT.items) { SPOT.items = x; SPOT.at = Date.now(); spotSave(x); }
    return SPOT.items;
  }, () => { SPOT.loading = null; return SPOT.items || []; }));
}
async function spotlightItems() {
  if (!SPOT.items) {
    await Promise.all([loadLibrary('movie'), loadLibrary('series')]);
    const c = spotRestore();
    if (c) { SPOT.items = c.items; SPOT.at = c.at; }
  }
  // An empty list is one that failed to build (the library had not arrived, or its first load failed): build it again.
  if (!SPOT.items || !SPOT.items.length) return spotRebuild();
  if (Date.now() - SPOT.at > SPOT_FRESH) spotRebuild();
  return SPOT.items;
}
// The title's own artwork (the logo from the poster), when TMDB has one.
async function titleLogo(item) {
  if (item._logo !== undefined) return item._logo;
  const t = item._t || (await tmdbFor(item, true).catch(() => null));
  if (!t) return (item._logo = '');
  const r = await tmdb(`/${t.type}/${t.id}/images`, { include_image_language: 'en,null' }, true).catch(() => null);
  const logos = ((r && r.logos) || []).filter((l) => l.iso_639_1 === 'en' || !l.iso_639_1)
    .sort((x, y) => (y.iso_639_1 === 'en') - (x.iso_639_1 === 'en') || (y.vote_average - x.vote_average) || (y.width - x.width));
  const l = logos.find((x) => /\.png$/i.test(x.file_path)) || logos[0];
  return (item._logo = l ? tmdbImg(l.file_path, 'w500') : '');
}
const SPOT_MS = 9000;
async function renderSpotlight() {
  const hero = $('#spot');
  if (!hero) return;
  if (!SPOT.items) { hero.classList.add('skel'); hero.innerHTML = ''; }
  const items = await spotlightItems();
  if (!$('#spot')) return;
  if (!items.length) { hero.remove(); $('#rows')?.classList.add('no-hero'); return; }
  const good = (x) => x._t && x._t.backdrop && (x._t.vote >= 6.5 || x._t.votes < 40);
  const films = [...items.filter(good), ...items.filter((x) => !good(x))].slice(0, 5);
  // Matches on now lead the carousel.
  const top = [...(typeof sportSlides === 'function' ? sportSlides() : []), ...films];
  SPOT.films = films;
  SPOT.top = top;
  SPOT.i = SPOT.i % top.length;
  // Title artwork for the first slides before the first paint, so the logo never pops in.
  await Promise.race([Promise.all(films.slice(0, 2).map((x) => titleLogo(x).catch(() => ''))), new Promise((r) => setTimeout(r, 1500))]);
  Promise.all(films.map((x) => titleLogo(x).catch(() => ''))).then(() => spotSave(SPOT.items || films));
  if (!$('#spot')) return;
  paintSpot(top);
  paintHomeUpNext();
  const row = $('#spotRow');
  const trend = items.filter((x) => x._trend);
  if (row && trend.length >= 10) {
    row.classList.add('m-rows', 'home-shelf');
    row.innerHTML = `<div class="row" data-id="top10"><div class="row-head"><h2>Top 10 in your library this week</h2></div>
      <div class="track-wrap"><div class="track ptrack t10-track">${trend.slice(0, 10).map((x, i) => `<div class="t10${i > 8 ? ' t10-two' : ''}"><span class="t10-n" aria-hidden="true" data-n="${i + 1}">${i + 1}</span>${ptileHTML(x)}</div>`).join('')}</div></div></div>`;
    observeTiles(row);
  } else if (row && items.length > 5) {
    row.classList.add('m-rows', 'home-shelf');
    row.innerHTML = `<div class="row"><div class="row-head"><h2>New and highly rated</h2></div>
      <div class="track-wrap"><div class="track ptrack">${items.map((x) => ptileHTML(x)).join('')}</div></div></div>`;
    observeTiles(row);
  }
  paintMediaRows(items);
  clearInterval(SPOT.timer);
  SPOT.timer = setInterval(spotTick, 250);
}
// Rows of films and series under the Top 10, from what the library and TMDB already know.
function paintMediaRows(items) {
  const box = $('#mediaRows');
  if (!box) return;
  const used = new Set(items.filter((x) => x._trend).slice(0, 10).map((x) => x.key));
  const rows = [];
  const take = (list, n = 20) => { const out = []; for (const x of list) { if (used.has(x.key) || out.length >= n) continue; out.push(x); } out.forEach((x) => used.add(x.key)); return out; };
  const art = (x) => x._t ? !!(x._t.poster || x._t.backdrop) : !!(x.poster || x.cover);
  // The Top 10 row (shown once ten titles trend) already holds the first ten: the Trending rows carry on after them.
  const top10 = items.filter((x) => x._trend).length >= 10 ? new Set(used) : new Set();
  const trendF = items.filter((x) => x._trend && x.kind === 'movie' && !top10.has(x.key)), trendS = items.filter((x) => x._trend && x.kind === 'series' && !top10.has(x.key));
  rows.push(['Trending films', trendF]);
  rows.push(['Trending series', trendS]);
  [...trendF, ...trendS].forEach((x) => used.add(x.key));
  // Two curated shelves from Films, a different pair each day, each starting at a different place in its list.
  const day = Math.floor(Date.now() / 864e5);
  const shelves = (typeof shelfRows === 'function' ? shelfRows('movie').rows : []).filter((r) => r.list.length >= 12);
  const shelfAt = (n) => {
    if (!shelves.length || (n && shelves.length < 2)) return null;
    const r = shelves[(day + n * 7) % shelves.length];
    if (n && r === shelves[day % shelves.length]) return null;
    const from = (day * 5) % r.list.length;
    return [r.title, take([...r.list.slice(from), ...r.list.slice(0, from)].filter(art)), r.id];
  };
  const shelfA = shelfAt(0), shelfB = shelfAt(1);
  const lib = [...(M.movie.items || []), ...(M.series.items || [])];
  const rated = lib.filter((x) => x._t && x._t.vote && art(x));
  const yr = new Date().getFullYear();
  if (shelfA) rows.push(shelfA);
  rows.push(['New and highly rated', take(rated.filter((x) => x._t.vote >= 7 && x._t.votes >= 100 && (x.year || 0) >= yr - 1).sort((a, b) => (b.added || 0) - (a.added || 0)))]);
  if (shelfB) rows.push(shelfB);
  rows.push(['Recently added', take(lib.filter((x) => x.added && art(x) && (!x._t || x._t.vote >= 6)).sort((a, b) => b.added - a.added))]);
  rows.push(['Critically acclaimed', take(rated.filter((x) => x._t.vote >= 7.8 && x._t.votes >= 1500).sort((a, b) => b._t.vote - a._t.vote))]);
  // A row needs six titles to be worth a line of the screen, and Home carries five of these at most (HOME_MEDIA_ROWS).
  const html = rows.filter(([, l]) => l.length >= 6).slice(0, HOME_MEDIA_ROWS).map(([t, l, id]) => `<div class="row"${id ? ` data-id="${esc(id)}"` : ''}><div class="row-head"><h2>${esc(t)}</h2></div>
    <div class="track-wrap"><div class="track ptrack">${l.map((x) => ptileHTML(x)).join('')}</div></div></div>`).join('');
  box.className = html ? 'm-rows home-shelf' : '';
  box.innerHTML = html;
  observeTiles(box);
}
// Home "Continue watching": films and series together, most recent first, as Up Next cards.
function paintHomeUpNext() {
  const box = $('#upRow');
  if (!box) return;
  const list = [...continueList('movie'), ...continueList('series')].sort((a, b) => b.p.at - a.p.at).slice(0, 20);
  if (!list.length) { box.innerHTML = ''; return; }
  box.classList.add('m-rows', 'home-shelf');
  box.innerHTML = `<div class="row" data-id="cont"><div class="row-head"><h2>Continue watching</h2></div>
    <div class="track-wrap"><div class="track ptrack utrack">${list.map((c) => upHTML(c.item, { label: c.p.ep ? `S${c.p.season}:E${c.p.num} · ${fmtLeft(c.p.d - c.p.t)}` : `${fmtLeft(c.p.d - c.p.t)}`, prog: c.p.d ? c.p.t / c.p.d : 0 })).join('')}</div></div></div>`;
  paintUpLogos(box);
}
function spotPaused() {
  const h = $('#spot');
  return !h || S.mode === 'watch' || detailItem || $('#trailer') || $('#person.open') || document.body.classList.contains('picking') || page.scrollTop > h.offsetHeight * 0.6 || document.hidden;
}
function spotTick() {
  const h = $('#spot');
  if (!h) { clearInterval(SPOT.timer); spotStopVideo(); return; }
  const paused = spotPaused();
  if (SPOT.frame) {
    if (paused && !SPOT.vPaused) { ytSend('pauseVideo'); SPOT.vPaused = true; }
    else if (!paused && SPOT.vPaused) { ytSend('playVideo'); SPOT.vPaused = false; }
  }
  const held = paused || (!SPOT.playing && (h.matches(':hover') || h.contains(document.activeElement)));
  h.classList.toggle('held', !!held);
  if (held || SPOT.playing) return;
  SPOT.elapsed = (SPOT.elapsed || 0) + 250;
  if (SPOT.elapsed >= SPOT_MS + (SPOT.waitVideo ? 6000 : 0)) spotGo(SPOT.i + 1);
}
function spotGo(i) {
  if (!SPOT.top) return;
  SPOT.i = (i + SPOT.top.length) % SPOT.top.length;
  paintSpot(SPOT.top);
}
function paintSpot(top) {
  const hero = $('#spot');
  if (!hero) return;
  spotStopVideo();
  SPOT.elapsed = 0;
  const item = top[SPOT.i];
  if (item.sport) {
    hero.classList.remove('skel', 'playing');
    SPOT.waitVideo = false;
    hero.innerHTML = sportSlideHTML(item) + spotArrowsHTML() + spotDotsHTML(top);
    requestCrests(0);
    return;
  }
  const t = item._t;
  const bd = backdropFor(item);
  const plot = (t && t.overview) || item.plot;
  const p = progressAll()[item.key];
  const inList = mlist().includes(item.key);
  const old = $('.sf-bd.ok', hero);
  const logo = item._logo;
  hero.classList.remove('skel', 'playing');
  hero.innerHTML = `
    <div class="sf-media">
      ${old ? old.outerHTML.replace('class="sf-bd', 'class="sf-bd prev') : ''}
      ${bd ? `<img class="sf-bd" src="${esc(bd)}" alt="" onload="this.classList.add('ok')">` : `<div class="sf-bd fallback ok" style="--h:${hue(item.name)}"></div>`}
      <div class="sf-video"></div>
    </div>
    <div class="sf-shade"></div>
    <div class="sf-body" data-k="${esc(item.key)}">
      <div class="sf-kicker">${item._trend ? `<span class="sf-rank">${SPOT.i + 1}</span>Trending in your library` : 'New in your library'}</div>
      <h1 class="sf-title${logo ? ' has-logo' : ''}">${logo ? `<img src="${esc(logo)}" alt="${esc(item.name)}">` : esc(item.name)}</h1>
      <div class="sf-meta">${spotMetaHTML(item)}</div>
      ${plot ? `<p class="sf-plot">${esc(plot)}</p>` : ''}
      <div class="sf-actions">
        <button class="btn light" data-act="m-play" data-k="${esc(item.key)}" type="button">${I('play')}${p ? 'Resume' : 'Play'}</button>
        <button class="btn glass" data-act="spot-more" data-k="${esc(item.key)}" type="button">More info</button>
        <button class="btn glass round-btn${inList ? ' on' : ''}" data-act="spot-list" data-k="${esc(item.key)}" type="button" title="${inList ? 'Remove from My List' : 'Add to My List'}">${I(inList ? 'check' : 'plus')}</button>
      </div>
    </div>
    <button class="sf-sound" data-act="spot-sound" type="button" title="${SPOT.sound ? 'Mute' : 'Sound on'}" hidden>${I(SPOT.sound ? 'volume' : 'mute')}</button>
    ${spotArrowsHTML()}${spotDotsHTML(top)}`;
  const prev = $('.sf-bd.prev', hero);
  if (prev) setTimeout(() => prev.remove(), 1000);
  if (!logo && item._logo === undefined) titleLogo(item).then((l) => { const h = $('#spot .sf-title'); if (l && h && SPOT.top[SPOT.i] === item) { h.classList.add('has-logo'); h.innerHTML = `<img src="${esc(l)}" alt="${esc(item.name)}">`; } });
  if (!item._full) tmdbFull(item).then(() => { const m = $('#spot .sf-meta'); if (m && SPOT.top && SPOT.top[SPOT.i] === item) m.innerHTML = spotMetaHTML(item); }).catch(() => {});
  spotVideo(item);
}
const spotArrowsHTML = () => `<button class="sf-arrow l" data-act="spot-prev" type="button" aria-label="Previous">${I('chevLeft')}</button>
    <button class="sf-arrow r" data-act="spot-next" type="button" aria-label="Next">${I('chevRight')}</button>`;
const spotDotsHTML = (top) => `<div class="sf-dots" role="tablist">${top.map((x, i) => `<button class="sfq${i === SPOT.i ? ' on' : ''}${x.sport ? ' sport' : ''}" data-spot="${i}" type="button" role="tab" aria-label="${esc(x.name)}" title="${esc(x.name)}"><i class="sfq-bar"><b></b></i></button>`).join('')}</div>`;
function spotMetaHTML(item) {
  const t = item._t || {};
  const f = item._full;
  const tv = item.kind === 'series';
  const bits = [];
  const genres = f && f.genres ? f.genres.map((g) => g.name) : cleanGenres(item.genre);
  if (genres.length) bits.push(esc(genres.slice(0, 2).join(', ')));
  const year = item.year || (t.date ? yearOf(t.date) : '');
  if (year) bits.push(esc(year));
  if (f) {
    if (tv && f.number_of_seasons) bits.push(`${f.number_of_seasons} season${f.number_of_seasons === 1 ? '' : 's'}`);
    else if (!tv && f.runtime) bits.push(fmtRuntime(f.runtime));
  } else bits.push(tv ? 'Series' : 'Film');
  const cert = f ? certOf(f, tv) : '';
  const vote = scoreOf(t) ? `<span class="sf-vote">${I('star')}${scoreOf(t).toFixed(1)}</span>` : '';
  return bits.map((b) => `<span>${b}</span>`).join('') + (cert ? `<span class="sf-cert">${esc(cert)}</span>` : '') + vote;
}

/* The hero's moving picture: the trailer, muted, cropped to fill the frame. */
function spotVideo(item) {
  clearTimeout(SPOT.vidTimer);
  SPOT.waitVideo = false;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  SPOT.waitVideo = true;
  SPOT.vidTimer = setTimeout(async () => {
    const k = await findTrailer(item, null).catch(() => '');
    const box = $('#spot .sf-video');
    if (!k || !box || !SPOT.top || SPOT.top[SPOT.i] !== item) { SPOT.waitVideo = false; return; }
    const q = new URLSearchParams({ start: 12, autoplay: 1, mute: 1, controls: 0, cc_load_policy: 0, modestbranding: 1, playsinline: 1, rel: 0, iv_load_policy: 3, disablekb: 1, fs: 0, enablejsapi: 1, origin: location.origin });
    box.innerHTML = `<iframe src="https://www.youtube-nocookie.com/embed/${encodeURIComponent(k)}?${q}" allow="autoplay; encrypted-media" tabindex="-1" title="" aria-hidden="true"></iframe>`;
    const f = $('iframe', box);
    SPOT.frame = f; SPOT.vPaused = false;
    f.addEventListener('load', () => { ytSend('listening'); setTimeout(() => ytSend('listening'), 800); });
    setTimeout(() => { if (SPOT.frame === f && !SPOT.playing) SPOT.waitVideo = false; }, 6000);
  }, 2000);
}
function spotStopVideo() {
  clearTimeout(SPOT.vidTimer);
  SPOT.frame = null; SPOT.playing = false; SPOT.waitVideo = false;
  clearTimeout(SPOT.heldTimer); $('#spot')?.classList.remove('held');
  const box = $('#spot .sf-video');
  if (box) box.innerHTML = '';
}
function ytSend(func, args = []) {
  const f = SPOT.frame;
  if (!f || !f.contentWindow) return;
  const msg = func === 'listening' ? { event: 'listening', id: 'spot', channel: 'widget' } : { event: 'command', func, args, id: 'spot', channel: 'widget' };
  f.contentWindow.postMessage(JSON.stringify(msg), '*');
}
addEventListener('message', (e) => {
  if (!SPOT.frame || e.source !== SPOT.frame.contentWindow) return;
  let d;
  try { d = typeof e.data === 'string' ? JSON.parse(e.data) : e.data; } catch { return; }
  const info = (d && d.info) || {};
  const h = $('#spot');
  if (!h) return;
  if (info.duration) SPOT.dur = info.duration;
  if (info.playerState === 1 && !SPOT.playing) {
    SPOT.playing = true; SPOT.waitVideo = false;
    // In an Android WebView the embedded player shows its own pause button for the first seconds of play. The still
    // stays over the picture until that has gone, then the trailer fades in as it does everywhere else.
    const frame = SPOT.frame;
    const reveal = () => { if (SPOT.frame === frame && SPOT.playing) $('#spot')?.classList.add('playing'); };
    if (window.LumenNative) setTimeout(reveal, 3200); else reveal();
    $('.sf-sound', h).hidden = false;
    ytSend(SPOT.sound ? 'unMute' : 'mute');
    // Some devices turn on auto-captions for every video; the hero is a moving picture, so no text on it.
    ytSend('unloadModule', ['captions']); ytSend('unloadModule', ['cc']);
    $('.sfq.on', h)?.classList.add('live');
  }
  if (typeof info.currentTime === 'number' && SPOT.dur) { const b = $('.sfq.on .sfq-bar b', h); if (b) b.style.width = `${Math.min(100, (info.currentTime / SPOT.dur) * 100)}%`; }
  // While the trailer buffers or is paused its player draws a spinner or a pause mark in the middle of the picture.
  // The still covers it, and comes off a beat after the film moves again (the player flashes a play mark as it resumes).
  if (info.playerState === 2 || info.playerState === 3) { clearTimeout(SPOT.heldTimer); h.classList.add('held'); }
  else if (info.playerState === 1 && h.classList.contains('held')) { clearTimeout(SPOT.heldTimer); SPOT.heldTimer = setTimeout(() => $('#spot')?.classList.remove('held'), 700); }
  if (info.playerState === 0) {
    // The trailer finished: the still comes back, then the next title.
    SPOT.playing = false;
    h.classList.remove('playing');
    setTimeout(() => { if ($('#spot') && !SPOT.playing) spotGo(SPOT.i + 1); }, 1400);
  }
});
document.addEventListener('click', async (e) => {
  const dot = e.target.closest('[data-spot]');
  if (dot && SPOT.top) { spotGo(Number(dot.dataset.spot)); return; }
  const act = e.target.closest('[data-act^="spot-"]');
  if (!act) return;
  const a = act.dataset.act;
  if (a === 'spot-prev' || a === 'spot-next') { spotGo(SPOT.i + (a === 'spot-next' ? 1 : -1)); return; }
  if (a === 'spot-sound') {
    SPOT.sound = !SPOT.sound;
    ytSend(SPOT.sound ? 'unMute' : 'mute');
    if (SPOT.sound) ytSend('setVolume', [70]);
    act.innerHTML = I(SPOT.sound ? 'volume' : 'mute');
    act.title = SPOT.sound ? 'Mute' : 'Sound on';
    return;
  }
  const it = mediaItem(act.dataset.k);
  if (!it) return;
  if (a === 'spot-more') { spotStopVideo(); $('#spot')?.classList.remove('playing'); openDetail(it); }
  else if (a === 'spot-list') { toggleMList(it); const on = mlist().includes(it.key); act.classList.toggle('on', on); act.innerHTML = I(on ? 'check' : 'plus'); }
  else if (a === 'spot-trailer') { const k = await findTrailer(it, null).catch(() => ''); if (k) playTrailer(k); else toast(`No trailer found for ${it.name}`); }
});


/* ---------- People: cast and crew you can follow ---------- */
// Detail pages list the cast with faces (TMDB) or the provider's names. Any name opens the person:
// who they are, and every film and series of theirs that is in your library.
async function loadCredits(item) {
  const t = item._t || (await tmdbFor(item).catch(() => null));
  if (!t) return (item._credits = null);
  if (item._full) return (item._credits = creditsFrom(t.type === 'tv' ? item._full.aggregate_credits : item._full.credits, t.type));
  const r = await tmdb(`/${t.type}/${t.id}/${t.type === 'tv' ? 'aggregate_credits' : 'credits'}`).catch(() => null);
  if (!r) return (item._credits = null);
  return (item._credits = creditsFrom(r, t.type));
}
function creditsFrom(r, type) {
  if (!r) return null;
  const t = { type };
  const cast = (r.cast || []).slice(0, 18).map((c) => ({ id: c.id, name: c.name, photo: c.profile_path, role: c.character || (c.roles && c.roles[0] && c.roles[0].character) || '' }));
  const jobs = t.type === 'tv' ? ['Executive Producer'] : ['Director', 'Screenplay', 'Writer', 'Novel'];
  const crew = [];
  for (const c of r.crew || []) {
    const job = c.job || (c.jobs && c.jobs[0] && c.jobs[0].job);
    if (!jobs.includes(job) || crew.some((x) => x.id === c.id)) continue;
    crew.push({ id: c.id, name: c.name, job: job === 'Screenplay' || job === 'Novel' ? 'Writer' : job });
  }
  crew.sort((a, b) => jobs.indexOf(a.job) - jobs.indexOf(b.job));
  return { cast, crew: crew.slice(0, t.type === 'tv' ? 3 : 5) };
}
const splitNames = (v) => String(v || '').split(/\s*,\s*/).map((x) => x.trim()).filter((x) => x && x.length < 60);
function creditsHTML(item, cast, director) {
  const c = item._credits;
  const nameBtn = (n, id) => `<button class="name-link" type="button" data-person="${esc(n)}"${id ? ` data-pid="${id}"` : ''}>${esc(n)}</button>`;
  if (c && (c.cast.length || c.crew.length)) {
    const groups = {};
    for (const x of c.crew) (groups[x.job] ||= []).push(x);
    return `${Object.keys(groups).length ? `<dl class="d-credits">${Object.entries(groups).map(([job, xs]) => `<dt>${esc(job === 'Director' && xs.length > 1 ? 'Directors' : job === 'Writer' && xs.length > 1 ? 'Writers' : job === 'Executive Producer' ? 'Created by' : job)}</dt><dd>${xs.map((x) => nameBtn(x.name, x.id)).join('')}</dd>`).join('')}</dl>` : ''}
      ${c.cast.length ? `<div class="cast"><h3>Cast</h3><div class="cast-track">${c.cast.map((x) => `<button class="face" type="button" data-person="${esc(x.name)}" data-pid="${x.id}">
        <span class="face-img" style="--h:${hue(x.name)}">${x.photo ? `<img src="${esc(tmdbImg(x.photo, 'w185'))}" alt="" loading="lazy" onload="this.classList.add('ok')" onerror="this.remove()">` : `<i>${esc(initials(x.name))}</i>`}</span>
        <b>${esc(x.name)}</b>${x.role ? `<small>${esc(x.role)}</small>` : ''}</button>`).join('')}</div></div>` : ''}`;
  }
  const stars = splitNames(cast).slice(0, 8), dirs = splitNames(director).slice(0, 3);
  if (!stars.length && !dirs.length) return item._t && item._credits === undefined ? '<div class="skel" style="height:110px;max-width:640px;margin-top:30px"></div>' : '';
  return `<dl class="d-credits">${dirs.length ? `<dt>Director</dt><dd>${dirs.map((n) => nameBtn(n)).join('')}</dd>` : ''}${stars.length ? `<dt>Starring</dt><dd>${stars.map((n) => nameBtn(n)).join('')}</dd>` : ''}</dl>`;
}
const initials = (n) => String(n).split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join('').toUpperCase();

let personReq = 0;
async function openPerson(name, pid) {
  closeMenu();
  const req = ++personReq;
  let el = $('#person');
  if (!el) { el = document.createElement('div'); el.id = 'person'; el.className = 'person-view'; document.body.appendChild(el); }
  el.innerHTML = personShell(name, null);
  requestAnimationFrame(() => el.classList.add('open'));
  el.scrollTop = 0;
  await Promise.all([loadLibrary('movie'), loadLibrary('series')]);
  let p = null, credits = null;
  if (hasTmdb()) {
    let id = parseInt(pid, 10);
    if (!id) { const r = await tmdb('/search/person', { query: name, include_adult: 'false' }).catch(() => null); id = r && r.results && r.results[0] && r.results[0].id; }
    if (id) [p, credits] = await Promise.all([tmdb(`/person/${id}`).catch(() => null), tmdb(`/person/${id}/combined_credits`).catch(() => null)]);
  }
  if (req !== personReq || !el.isConnected) return;
  // Match every credit against the library; one tile per title, roles merged.
  const found = new Map();
  const add = (it, role, date, pop, dept) => {
    const f = found.get(it.key) || { it, roles: [], date: date || '', pop: 0, dept };
    if (role && !f.roles.includes(role)) f.roles.push(role);
    f.pop = Math.max(f.pop, pop || 0);
    if (dept === 'acting') f.dept = 'acting';
    found.set(it.key, f);
  };
  if (credits) {
    for (const c of credits.cast || []) { if (c.media_type !== 'movie' && c.media_type !== 'tv') continue; const it = libMatch(c, c.media_type); if (it) add(it, c.character ? 'as ' + c.character.split('/')[0].trim() : '', c.release_date || c.first_air_date, c.popularity, 'acting'); }
    for (const c of credits.crew || []) { if (c.media_type !== 'movie' && c.media_type !== 'tv') continue; const it = libMatch(c, c.media_type); if (it) add(it, c.job, c.release_date || c.first_air_date, c.popularity, 'crew'); }
  } else {
    const n = norm(name);
    for (const it of libIndex().lib) {
      if (it.cast && norm(it.cast).includes(n)) add(it, '', String(it.year || ''), 0, 'acting');
      else if (it.director && norm(it.director).includes(n)) add(it, 'Director', String(it.year || ''), 0, 'crew');
    }
  }
  const actor = !p || p.known_for_department === 'Acting';
  const rank = (f) => (actor ? (f.dept === 'acting' ? 0 : 1) : (f.dept === 'acting' ? 1 : 0));
  const list = [...found.values()].sort((a, b) => rank(a) - rank(b) || String(b.date).localeCompare(String(a.date)) || b.pop - a.pop);
  el.innerHTML = personShell(p ? p.name : name, p, list, credits);
  observeTiles(el);
}
function personShell(name, p, list, credits) {
  const loading = !list;
  const dept = p && p.known_for_department;
  const born = p && p.birthday ? `Born ${new Date(p.birthday).toLocaleDateString(undefined, { year: 'numeric', month: 'long', day: 'numeric' })}${p.place_of_birth ? ', ' + p.place_of_birth.split(',').slice(-2).join(',').trim() : ''}` : '';
  const died = p && p.deathday ? ` · Died ${yearOf(p.deathday)}` : '';
  const total = credits ? new Set([...(credits.cast || []), ...(credits.crew || [])].filter((c) => c.media_type === 'movie' || c.media_type === 'tv').map((c) => c.media_type + c.id)).size : 0;
  const films = list ? list.filter((f) => f.it.kind === 'movie') : [], shows = list ? list.filter((f) => f.it.kind === 'series') : [];
  const grid = (xs) => `<div class="pv-grid">${xs.map((f) => ptileHTML(f.it, { label: [f.it.year, f.roles.slice(0, 2).join(', ')].filter(Boolean).join(' · ') })).join('')}</div>`;
  return `
    <button class="d-close" type="button" data-act="pv-close" title="Back (Esc)">${I('arrowLeft')}</button>
    <header class="pv-head">
      <span class="pv-photo face-img" style="--h:${hue(name)}">${p && p.profile_path ? `<img src="${esc(tmdbImg(p.profile_path, 'h632'))}" alt="" onload="this.classList.add('ok')">` : loading && hasTmdb() ? '' : `<i>${esc(initials(name))}</i>`}</span>
      <div class="pv-text">
        <div class="hero-meta">${dept ? `<span class="tag">${esc(dept === 'Acting' ? 'Actor' : dept === 'Directing' ? 'Director' : dept === 'Writing' ? 'Writer' : dept)}</span>` : ''}${born ? `<span>${esc(born + died)}</span>` : ''}</div>
        <h1 class="m-title">${esc(name)}</h1>
        ${p && p.biography ? `<p class="pv-bio">${esc(p.biography.split(/\n+/)[0])}</p>` : loading && hasTmdb() ? '<div class="skel" style="height:64px;max-width:560px;margin-top:16px"></div>' : ''}
        ${list ? `<p class="pv-count">${list.length ? `${fmt(list.length)} title${list.length === 1 ? '' : 's'} in your library${total ? ` of ${fmt(total)} credits` : ''}` : `Nothing with ${esc(name)} in your library yet${total ? `, out of ${fmt(total)} credits` : ''}.`}</p>` : ''}
      </div>
    </header>
    ${loading ? `<div class="pv-sec"><div class="pv-grid">${'<div class="skel" style="aspect-ratio:2/3"></div>'.repeat(6)}</div></div>` : ''}
    ${films.length ? `<section class="pv-sec"><h2>Films</h2>${grid(films)}</section>` : ''}
    ${shows.length ? `<section class="pv-sec"><h2>Series</h2>${grid(shows)}</section>` : ''}
    ${!hasTmdb() && list ? `<p class="pv-note">Matched on your provider's cast lists. <button class="link" data-act="open-settings" type="button">Add a TMDB key</button> for photos and complete filmographies.</p>` : ''}`;
}
function closePerson() {
  const el = $('#person');
  if (!el) return false;
  personReq++;
  document.body.classList.remove('in-person');
  el.classList.remove('open');
  setTimeout(() => el.remove(), 260);
  return true;
}
document.addEventListener('click', (e) => {
  const n = e.target.closest('[data-person]');
  if (n) { e.preventDefault(); return openPerson(n.dataset.person, n.dataset.pid); }
  if (e.target.closest('[data-act="pv-close"]')) return closePerson();
}, true);
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && $('#person.open') && !$('#trailer') && !(typeof modal !== 'undefined' && modal) && !(typeof menuEl !== 'undefined' && menuEl)) { e.preventDefault(); e.stopImmediatePropagation(); closePerson(); } }, true);


/* ---------- A poster opens its title's page ---------- */
document.addEventListener('click', (e) => {
  const tile = e.target.closest('.ptile');
  if (!tile || tile.classList.contains('ctile')) return;
  const row = tile.closest('[data-mtrack]');
  const r = row && mediaRows[Number(row.dataset.mtrack)];
  if (r && r.resume) return;
  const item = mediaItem(tile.dataset.mkey);
  if (!item) return;
  e.preventDefault(); e.stopImmediatePropagation();
  fxGrow(tile);
  openDetail(item);
}, true);
// The poster you choose grows into its page: a copy of its picture swells from the tile and fades as the page comes in.
function fxGrow(tile) {
  const img = tile.querySelector('.poster img');
  if (!img || !img.currentSrc || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const r = img.getBoundingClientRect();
  if (r.width < 20 || r.bottom < 0 || r.top > innerHeight) return;
  const g = document.createElement('img');
  g.className = 'fx-grow';
  g.alt = '';
  g.src = img.currentSrc;
  g.style.cssText = `left:${r.left}px;top:${r.top}px;width:${r.width}px;height:${r.height}px`;
  document.body.appendChild(g);
  requestAnimationFrame(() => requestAnimationFrame(() => g.classList.add('go')));
  setTimeout(() => g.remove(), 480);
}
// A title's own colour, for the wash behind the rows: the average of its small poster, hue kept, saturation held to 60%,
// lightness set to 32%. "h, s%, l%" for hsla(). A title with no readable poster gets the hue of its name.
function posterTint(item) {
  if (item._tint) return Promise.resolve(item._tint);
  const fallback = `${hue(item.name)}, 45%, 32%`;
  const src = posterFor(item, 'w92');
  if (!src) return Promise.resolve((item._tint = fallback));
  return new Promise((done) => {
    const im = new Image();
    im.crossOrigin = 'anonymous';
    im.onerror = () => done((item._tint = fallback));
    im.onload = () => {
      try {
        const c = document.createElement('canvas');
        c.width = 16; c.height = 24;
        const x = c.getContext('2d');
        x.drawImage(im, 0, 0, 16, 24);
        const d = x.getImageData(0, 0, 16, 24).data;
        let r = 0, g = 0, b = 0;
        for (let i = 0; i < d.length; i += 4) { r += d[i]; g += d[i + 1]; b += d[i + 2]; }
        const n = d.length / 4;
        r /= n * 255; g /= n * 255; b /= n * 255;
        const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2, dl = mx - mn;
        let h = 0;
        if (dl) h = mx === r ? ((g - b) / dl) % 6 : mx === g ? (b - r) / dl + 2 : (r - g) / dl + 4;
        const s = dl ? dl / (1 - Math.abs(2 * l - 1)) : 0;
        done((item._tint = `${Math.round(((h * 60) + 360) % 360)}, ${Math.round(Math.min(60, s * 100))}%, 32%`));
      } catch { done((item._tint = fallback)); }
    };
    im.src = src;
  });
}

/* Pointer-follow tilt and sheen on artwork (desktop only; the TV uses focus scale). */
(() => {
  let raf = 0, last = null, lastEv = null;
  const reset = (el) => { if (el) { el.style.removeProperty('--rx'); el.style.removeProperty('--ry'); el.style.removeProperty('--mx'); el.style.removeProperty('--my'); } };
  document.addEventListener('pointermove', (e) => {
    if (e.pointerType !== 'mouse' || document.body.classList.contains('tv')) return;
    lastEv = e;
    if (raf) return;
    raf = requestAnimationFrame(() => {
      raf = 0;
      const art = lastEv.target.closest && lastEv.target.closest('.ptile .poster, .utile .u-art');
      if (art !== last) { reset(last); last = art; }
      if (!art) return;
      const r = art.getBoundingClientRect();
      const x = (lastEv.clientX - r.left) / r.width, y = (lastEv.clientY - r.top) / r.height;
      art.style.setProperty('--mx', `${(x * 100).toFixed(1)}%`);
      art.style.setProperty('--my', `${(y * 100).toFixed(1)}%`);
      art.style.setProperty('--ry', `${((x - 0.5) * 7).toFixed(2)}deg`);
      art.style.setProperty('--rx', `${((0.5 - y) * 7).toFixed(2)}deg`);
    });
  }, { passive: true });
  document.addEventListener('pointerleave', () => { reset(last); last = null; });
})();
