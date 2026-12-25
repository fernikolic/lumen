/* =========================================================
   Curated shelves for Films and Series.
   Providers file titles by service (Netflix, Hulu, Amazon…), so these gather titles across all of them:
   by genre tag, by award (a Wikidata snapshot in lists/awards.json, see tools/awards.py),
   and by TMDB discover queries. Only titles your provider actually has end up on a shelf.
   Shares globals with app.js and media.js (classic scripts).
   ========================================================= */
const EURO_LANGS = 'fr|de|it|es|sv|da|no|nb|nl|pl|pt|fi|el|cs|hu|ro|is|ca|sr|hr|bg|sk|sl|et|lv|lt|uk';
const EURO_COUNTRIES = 'FR|DE|IT|ES|SE|DK|NO|NL|BE|PL|PT|FI|GR|CZ|HU|RO|IS|AT|CH|IE|RS|HR|BG|SK|SI|EE|LV|LT|UA|LU';
const SHELVES = {
  movie: [
    { id: 'oscars', title: 'Oscar winners', awards: 'oscars' },
    { id: 'festivals', title: 'Cannes, Venice and Berlin winners', awards: 'festivals' },
    // The Criterion Collection, plus everything A24 (41077) and Neon (90733) made, newest first.
    { id: 'arthouse', title: 'Arthouse', awards: 'criterion', discover: { with_companies: '41077|90733', sort_by: 'vote_count.desc' }, pages: 11, byYear: true },
    { id: 'europe', title: 'European cinema', discover: { with_original_language: EURO_LANGS, with_origin_country: EURO_COUNTRIES, 'vote_average.gte': 6.5, sort_by: 'vote_count.desc' }, pages: 10 },
    { id: 'asia', title: 'Asian cinema', discover: { with_original_language: 'ja|ko|zh|cn', 'vote_average.gte': 6.5, sort_by: 'vote_count.desc' }, pages: 10 },
    // Highly rated but not widely voted on, and at least two years old so fan votes on new releases settle.
    // Animation, romance, music and TV films are left out: small fan bases push their ratings up.
    { id: 'gems', title: 'Hidden gems', discover: { 'vote_average.gte': 7.5, 'vote_count.gte': 1000, 'vote_count.lte': 5000, without_genres: '99,10402,10770,16,10749', 'primary_release_date.lte': new Date(Date.now() - 730 * 864e5).toISOString().slice(0, 10), sort_by: 'vote_average.desc' }, pages: 8 },
    // The provider sends no genres for films, so documentaries come from TMDB, best known first.
    { id: 'docs', title: 'Documentaries', discover: { with_genres: '99', 'vote_count.gte': 50, sort_by: 'vote_count.desc' }, pages: 8 },
    // Deeper shelves: decades, national cinemas, and where films are set (TMDB keyword ids).
    { id: 'us70s', title: 'American films of the 70s', discover: { with_origin_country: 'US', 'primary_release_date.gte': '1970-01-01', 'primary_release_date.lte': '1979-12-31', 'vote_count.gte': '150', sort_by: 'vote_count.desc' }, pages: 5 },
    { id: 'us80s', title: 'American films of the 80s', discover: { with_origin_country: 'US', 'primary_release_date.gte': '1980-01-01', 'primary_release_date.lte': '1989-12-31', 'vote_count.gte': '150', sort_by: 'vote_count.desc' }, pages: 5 },
    { id: 'us90s', title: 'American films of the 90s', discover: { with_origin_country: 'US', 'primary_release_date.gte': '1990-01-01', 'primary_release_date.lte': '1999-12-31', 'vote_count.gte': '150', sort_by: 'vote_count.desc' }, pages: 5 },
    { id: 'french', title: 'French masterpieces', discover: { with_original_language: 'fr', 'vote_average.gte': '7.3', 'vote_count.gte': '300', sort_by: 'vote_count.desc' }, pages: 5 },
    { id: 'italian', title: 'Italian classics', discover: { with_original_language: 'it', 'primary_release_date.lte': '1989-12-31', 'vote_average.gte': '7', 'vote_count.gte': '100', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'japanese', title: 'Japanese classics', discover: { with_original_language: 'ja', 'primary_release_date.lte': '1989-12-31', 'vote_average.gte': '7', 'vote_count.gte': '100', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'kothrill', title: 'Korean thrillers', discover: { with_original_language: 'ko', with_genres: '53', 'vote_count.gte': '100', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'nordic', title: 'Nordic noir', discover: { with_original_language: 'sv|da|no|nb|fi|is', with_genres: '80', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'berlin', title: 'Set in Berlin', discover: { with_keywords: '220|385768', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'paris', title: 'Set in Paris', discover: { with_keywords: '90', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'nyc', title: 'Set in New York', discover: { with_keywords: '242', sort_by: 'vote_count.desc' }, pages: 5 },
    { id: 'london', title: 'Set in London', discover: { with_keywords: '212', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'la', title: 'Set in Los Angeles', discover: { with_keywords: '12670', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'rome', title: 'Set in Rome', discover: { with_keywords: '588', sort_by: 'vote_count.desc' }, pages: 3 },
    { id: 'tokyo', title: 'Set in Tokyo', discover: { with_keywords: '12369', sort_by: 'vote_count.desc' }, pages: 3 },
  ],
  series: [
    { id: 'reality', title: 'Reality', genre: /reality/i, cat: /^reality/i },
    { id: 'emmys', title: 'Emmy winners', awards: 'emmys' },
    { id: 'europe', title: 'European series', discover: { with_original_language: EURO_LANGS, with_origin_country: EURO_COUNTRIES, 'vote_average.gte': 6.5, sort_by: 'vote_count.desc' }, pages: 8 },
    { id: 'docs', title: 'Documentary series', genre: /documentary/i },
    { id: 'nordic', title: 'Nordic noir', discover: { with_original_language: 'sv|da|no|nb|fi|is', with_genres: '80', sort_by: 'vote_count.desc' }, pages: 3 },
    { id: 'kdrama', title: 'Korean dramas', discover: { with_original_language: 'ko', with_genres: '18', 'vote_count.gte': '50', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'ukcrime', title: 'British crime', discover: { with_origin_country: 'GB', with_genres: '80', sort_by: 'vote_count.desc' }, pages: 4 },
    { id: 'nyc', title: 'Set in New York', discover: { with_keywords: '242', sort_by: 'vote_count.desc' }, pages: 3 },
    { id: 'london', title: 'Set in London', discover: { with_keywords: '212', sort_by: 'vote_count.desc' }, pages: 3 },
  ],
};
const SHELF_MIN = 8;
const SHELF_V = 3;
const SHELF_TTL = 3 * 864e5;
const shelfCache = { movie: undefined, series: undefined };
const shelfJobs = {};
const shelfFailed = {};

let awardsP = null, awardsNow = null;
const shelfAwards = () => (awardsP ||= fetch('/lists/awards.json').then((r) => (r.ok ? r.json() : {})).catch(() => ({})).then((d) => (awardsNow = d)));
shelfAwards();

// Every page of a TMDB discover query, four at a time, in TMDB's order.
async function discoverAll(type, params, pages) {
  const out = new Array(pages).fill(null);
  let next = 0, last = pages;
  const worker = async () => {
    while (next < last) {
      const i = next++;
      const r = await tmdb(`/discover/${type}`, { ...params, page: i + 1 }).catch(() => null);
      out[i] = (r && r.results) || [];
      if (r && r.total_pages && r.total_pages < last) last = r.total_pages;
    }
  };
  await Promise.all([worker(), worker(), worker(), worker()]);
  return out.flat().filter(Boolean);
}

// By TMDB id first; by title and year only when there's a real title to compare.
function shelfMatch(t, type) {
  const hit = libIndex().byTmdb.get(`${type}:${parseInt(t.id, 10)}`);
  if (hit) return (hit.kind === 'series') === (type === 'tv') ? hit : null;
  return titleKey(t.title || t.name).length >= 3 ? libMatch(t, type) : null;
}
// The same title filed twice (in Netflix and in Reality Shows, say) shows once.
const dupKey = (x) => { const k = titleKey(x.name); return k.length >= 3 ? k : x.key; };

async function buildCurated(kind) {
  await loadLibrary(kind);
  const type = kind === 'series' ? 'tv' : 'movie';
  const awards = await shelfAwards();
  const ids = {};
  for (const sh of SHELVES[kind]) {
    if (sh.genre) continue;
    const cands = [];
    if (sh.discover && hasTmdb()) for (const t of await discoverAll(type, sh.discover, sh.pages)) cands.push({ t, y: yearOf(t.release_date || t.first_air_date) || 0 });
    for (const [id, y, title] of (sh.awards && awards[sh.awards]) || []) {
      const date = y ? `${y}-06-01` : '';
      cands.push({ t: type === 'tv' ? { id, name: title, first_air_date: date } : { id, title, release_date: date }, y });
    }
    if (sh.byYear) cands.sort((a, b) => b.y - a.y);
    const keys = [], seen = new Set();
    for (const c of cands) {
      const it = shelfMatch(c.t, type);
      if (!it || seen.has(dupKey(it))) continue;
      seen.add(dupKey(it));
      keys.push(it.key);
    }
    ids[sh.id] = keys;
  }
  return { ids, aw: awards.updated || '' };
}

// Matched shelves for this source, from memory or this device's storage; rebuilt every few days in the background.
function curatedFor(kind) {
  const src = activeSource();
  if (!src || src.type !== 'xtream') return null;
  let c = shelfCache[kind];
  if (c === undefined) { try { c = JSON.parse(localStorage.getItem('lumen.shelves.' + kind) || 'null'); } catch { c = null; } shelfCache[kind] = c; }
  const mine = c && c.v === SHELF_V && c.src === src.id;
  // A new awards snapshot means a rebuild, whatever the age.
  const fresh = mine && Date.now() - c.at < SHELF_TTL && (!awardsNow || (awardsNow.updated || '') === (c.aw || ''));
  if (!fresh && !shelfJobs[kind] && M[kind].state === 'ready' && Date.now() - (shelfFailed[kind] || 0) > 10 * 60e3) {
    shelfJobs[kind] = buildCurated(kind).then(({ ids, aw }) => {
      const val = { v: SHELF_V, src: src.id, at: Date.now(), aw, ids };
      shelfCache[kind] = val;
      try { localStorage.setItem('lumen.shelves.' + kind, JSON.stringify(val)); } catch {}
      if (S.page === PAGE_OF[kind]) refreshMediaRows();
    }, () => { shelfFailed[kind] = Date.now(); }).finally(() => { shelfJobs[kind] = null; });
  }
  return mine ? c.ids : null;
}

// The shelves to show, in order, plus provider categories they replace (Reality Shows folds into Reality).
function shelfRows(kind) {
  const L = M[kind];
  const rows = [], skip = new Set();
  if (!L || !L.items.length) return { rows, skip };
  const ids = curatedFor(kind) || {};
  for (const sh of SHELVES[kind] || []) {
    let list;
    if (sh.genre) {
      const seen = new Set();
      list = L.items.filter((x) => sh.genre.test(x.genre) || (sh.cat && sh.cat.test(catLabel(x.cat))))
        // Newest first, with titles in other scripts after the rest.
        .sort((a, b) => (dupKey(a) === a.key) - (dupKey(b) === b.key) || (b.added || 0) - (a.added || 0))
        .filter((x) => !seen.has(dupKey(x)) && seen.add(dupKey(x)));
    } else list = (ids[sh.id] || []).map((k) => L.byKey.get(k)).filter(Boolean);
    if (list.length < SHELF_MIN) continue;
    rows.push({ id: 'sh:' + sh.id, title: sh.title, list });
    if (sh.cat) L.cats.forEach((c) => { if (sh.cat.test(catLabel(c))) skip.add(c); });
  }
  return { rows, skip };
}

// Search beyond titles: a genre ("reality", "documentary"), a provider category ("netflix") or a shelf ("oscar").
const tagText = (it) => it._tg || (it._tg = norm(`${it.genre || ''} ${catLabel(it.cat)}`));
function shelfSearch(kind, toks, have) {
  const out = [];
  const take = (x) => { if (!have.has(x.key)) { have.add(x.key); out.push(x); } };
  for (const r of shelfRows(kind).rows) {
    const tn = norm(r.title);
    if (toks.every((t) => tn.includes(t) || tn.includes(t.replace(/e?s$/, '')))) r.list.forEach(take);
  }
  for (const x of M[kind].items) if (toks.every((t) => tagText(x).includes(t))) take(x);
  return out;
}

// Match shelves soon after launch, so they're ready the first time you open Films or Series.
let warmTries = 0;
setTimeout(function warmShelves() {
  const s = activeSource();
  if (++warmTries > 40) return;
  if (!s || s.type !== 'xtream') return;
  const st = ['movie', 'series'].map((k) => M[k].state);
  if (st.some((x) => x === 'error' || x === 'none')) return;
  if (st.some((x) => x !== 'ready')) return setTimeout(warmShelves, 4000);
  curatedFor('movie');
  curatedFor('series');
}, 9000);
