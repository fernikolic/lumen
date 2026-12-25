'use strict';
/* =========================================================
   Categories: the provider's groups sorted into countries.
   Feeds the Live TV / Guide rail and the Customize sheet.
   ========================================================= */

// [region, flag code, ...aliases]. Aliases are matched as whole words anywhere in a group name.
const REGION_LIST = [
  ['Portugal', 'pt', 'portuguese'], ['Spain', 'es', 'spanish', 'espana'], ['United Kingdom', 'gb', 'great britain', 'england', 'british'],
  ['USA', 'us', 'united states', 'american'], ['Germany', 'de', 'german', 'deutschland'], ['Austria', 'at'], ['Switzerland', 'ch', 'swiss'],
  ['France', 'fr', 'french'], ['Italy', 'it', 'italian', 'italia'], ['Netherlands', 'nl', 'dutch', 'holland'], ['Belgium', 'be'],
  ['Poland', 'pl', 'polish', 'polska'], ['Turkey', 'tr', 'turkish', 'turkiye'], ['Greece', 'gr', 'greek'], ['Cyprus', 'cy'],
  ['Albania', 'al'], ['Bulgaria', 'bg'], ['Romania', 'ro'], ['Hungary', 'hu'], ['Czechia', 'cz', 'czech'], ['Slovakia', 'sk'],
  ['Slovenia', 'si'], ['Croatia', 'hr'], ['Serbia', 'rs'], ['Bosnia', 'ba'], ['Montenegro', 'me'], ['Macedonia', 'mk'],
  ['Kosovo', 'xk'], ['Ukraine', 'ua'], ['Russia', 'ru', 'russian'], ['Armenia', 'am'], ['Azerbaijan', 'az'], ['Georgia', 'ge'],
  ['Sweden', 'se', 'swedish'], ['Norway', 'no', 'norwegian'], ['Denmark', 'dk', 'danish'], ['Finland', 'fi', 'finnish'],
  ['Nordics', '', 'nordic', 'scandinavia'], ['Iceland', 'is'], ['Ireland', 'ie', 'irish'], ['Malta', 'mt'], ['Lithuania', 'lt'],
  ['Latvia', 'lv'], ['Estonia', 'ee'], ['Canada', 'ca', 'canadian'], ['Mexico', 'mx', 'mexican'], ['Brazil', 'br', 'brasil', 'brazilian'],
  ['Argentina', 'ar'], ['Chile', 'cl'], ['Colombia', 'co'], ['Peru', 'pe'], ['Ecuador', 'ec'], ['Venezuela', 've'], ['Uruguay', 'uy'],
  ['Latin America', '', 'latino', 'latam', 'latin'], ['Caribbean', ''], ['Australia', 'au', 'australian'], ['New Zealand', 'nz'],
  ['India', 'in', 'indian'], ['Pakistan', 'pk'], ['Bangladesh', 'bd'], ['Sri Lanka', 'lk'], ['Afghanistan', 'af'], ['Tajikistan', 'tj'],
  ['Iran', 'ir', 'persian'], ['Kurdistan', '', 'kurdish'], ['Iraq', 'iq'], ['Israel', 'il'], ['Lebanon', 'lb'], ['Egypt', 'eg'],
  ['Saudi Arabia', 'sa', 'saudi', 'saudia', 'ksa'], ['UAE', 'ae', 'united arab emirates', 'emirates'], ['Qatar', 'qa'], ['Kuwait', 'kw'],
  ['Oman', 'om'], ['Bahrain', 'bh'], ['Jordan', 'jo'], ['Syria', 'sy'], ['Libya', 'ly'], ['Algeria', 'dz'], ['Morocco', 'ma'], ['Tunisia', 'tn'],
  ['Arabic', '', 'arab', 'arabia', 'mena', 'middle east', '=mbc', '=osn', '=rotana', '=bein entertainment'], ['Africa', '', 'afrique', 'african', 'dstv'], ['Nigeria', 'ng'], ['South Africa', 'za'],
  ['Hong Kong', 'hk'], ['China', 'cn', 'chinese'], ['Japan', 'jp', 'japanese'], ['South Korea', 'kr', 'korea', 'korean'], ['Philippines', 'ph', 'filipino'],
  ['Indonesia', 'id'], ['Malaysia', 'my'], ['Thailand', 'th'], ['Vietnam', 'vn'],
];
const reEsc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const REGION_FLAG = new Map(REGION_LIST.map((r) => [r[0], r[1]]));
// "=brand" aliases place a group in a region but stay in its label ("MBC Group Channels").
const REGION_ALIASES = REGION_LIST.flatMap(([name, , ...alias]) => [name, ...alias].map((a) => ({ a: norm(a.replace(/^=/, '')), name, keep: a.startsWith('=') })))
  .sort((x, y) => y.a.length - x.a.length)
  .map((x) => ({ ...x, re: new RegExp(`(^|[^a-z0-9])${reEsc(x.a)}(?=$|[^a-z0-9])`) }));
// Two-letter codes only count as a prefix: "US | NBA", "UK Sports", "DE: Sky".
const REGION_CODES = new Map(REGION_LIST.filter((r) => r[1]).map((r) => [r[1], r[0]]).concat([['uk', 'United Kingdom'], ['usa', 'USA'], ['ar', 'Arabic']]));
const flagOf = (region) => { const c = REGION_FLAG.get(region); return c ? String.fromCodePoint(...c.toUpperCase().split('').map((ch) => 127397 + ch.charCodeAt(0))) : ''; };

const BUCKETS = ['International sports', 'Streaming services', 'More', 'Adults'];
function regionOf(group) {
  const n = norm(group);
  let region = null, cut = '';
  const code = n.match(/^([a-z]{2,3})\s*(?:[|:]\s*|\s+)/);
  if (code && REGION_CODES.has(code[1]) && !REGION_ALIASES.some((x) => n.startsWith(x.a + ' ') && x.a.length > 3)) { region = REGION_CODES.get(code[1]); cut = code[0]; }
  if (!region) {
    let best = null;
    for (const x of REGION_ALIASES) { const m = x.re.exec(n); if (m && (!best || m.index < best.i)) best = { i: m.index, x }; }
    if (best) { region = best.x.name; cut = best.x.keep ? '' : best.x.a; }
  }
  let label = group;
  if (region && cut) {
    let idx = group.toLowerCase().indexOf(cut.trim());
    if (idx < 0) idx = n.indexOf(cut.trim());
    if (idx >= 0) label = group.slice(0, idx) + ' ' + group.slice(idx + cut.trim().length);
  }
  label = label.replace(/\(\s+/g, '(').replace(/\s+\)/g, ')').replace(/^[\s|:\-–•·]+|[\s|:\-–•·]+$/g, '').replace(/\s{2,}/g, ' ').trim();
  if (!region) region = /adult|xxx|18\+/i.test(group) ? 'Adults' : SPORT_GROUP_RE.test(group) ? 'International sports' : /stream|online|platform|\+$/i.test(group) ? 'Streaming services' : 'More';
  return { region, label: label || 'Channels' };
}
const SPORT_GROUP_RE = /sport|event|ppv|league|dazn|ufc|boxing|tennis|nfl|nba|mlb|milb|nhl|mls|wnba|football|futbol|bein|tsn|ssc|motosport|dart|racing|golf|eleven|espn|matchroom|alkass|thmanayh|game pass|isle of man|poker/i;

let CAT = { src: null, regions: [], byGroup: new Map() };
function catalog() {
  if (CAT.src === S.groups) return CAT;
  const map = new Map();
  const byGroup = new Map();
  for (const g of S.groups) {
    const { region, label } = regionOf(g.name);
    let r = map.get(region);
    if (!r) map.set(region, (r = { name: region, flag: flagOf(region), groups: [] }));
    const item = { name: g.name, label, count: g.count, region };
    r.groups.push(item);
    byGroup.set(g.name, item);
  }
  const regions = [...map.values()].sort((a, b) => BUCKETS.indexOf(a.name) - BUCKETS.indexOf(b.name));
  CAT = { src: S.groups, regions, byGroup };
  return CAT;
}
// A category's title: its country and its own name ("Spain · Sports"). One with no country (the catch-all "More") is its own name alone.
const groupLabel = (g) => { const it = catalog().byGroup.get(g); return it ? (it.label === 'Channels' || it.label === it.region ? it.region : it.region === 'More' ? it.label : `${it.region} · ${it.label}`) : g; };

/* ---------- My countries ---------- */
// Picking countries hides every other country's groups. Sports, streaming and the rest stay.
const COUNTRY_NAMES = new Set(REGION_LIST.map((r) => r[0]));
const myCountries = () => store.get('countries', []) || [];
let CH = { key: null, set: new Set() };
function countryHidden() {
  const mine = myCountries();
  if (!mine.length || !S.groups.length) return CH.set = new Set();
  const key = mine.join('|');
  if (CH.key === key && CH.src === S.groups) return CH.set;
  const want = new Set(mine);
  const set = new Set();
  for (const r of catalog().regions) if (COUNTRY_NAMES.has(r.name) && !want.has(r.name)) for (const g of r.groups) set.add(g.name);
  CH = { key, src: S.groups, set };
  return set;
}
function countryRegions() {
  return catalog().regions.filter((r) => COUNTRY_NAMES.has(r.name))
    .map((r) => ({ ...r, n: r.groups.reduce((a, g) => a + g.count, 0) }))
    .sort((a, b) => b.n - a.n);
}

// Every channel of a country: its categories that are switched on, in the rail's order.
function regionList(name) {
  const hidden = hiddenSet();
  const r = catalog().regions.find((x) => x.name === name);
  return r ? r.groups.filter((g) => !hidden.has(g.name)).flatMap((g) => groupList(g.name)) : [];
}

/* ---------- The rail (Live TV and Guide) ---------- */
const railOpen = new Set(LS.get('railOpen', []));
let railScroll = 0;
// sel: '' all, '@fav', '@sports', '@reg:<country>' for a whole country, or a group name.
function railHTML(mode, sel) {
  const hidden = hiddenSet();
  const regs = catalog().regions.map((r) => ({ ...r, groups: r.groups.filter((g) => !hidden.has(g.name)) })).filter((r) => r.groups.length);
  const selReg = sel.startsWith('@reg:') ? sel.slice(5) : catalog().byGroup.get(sel)?.region;
  const favN = favList().length;
  const sportN = typeof liveSportsChannels === 'function' ? liveSportsChannels().length : 0;
  const item = (cat, html, n, cls = '') => `<button class="rail-item${cls}${sel === cat ? ' on' : ''}" type="button" data-cat="${esc(cat)}">${html}${n != null ? `<small>${fmt(n)}</small>` : ''}</button>`;
  const total = mode === 'guide' ? null : visibleChannels().length;
  return `<aside class="rail" data-mode="${mode}" aria-label="Categories">
    <label class="rail-find">${I('search')}<input data-railq placeholder="Find a category" autocomplete="off" spellcheck="false"></label>
    <div class="rail-scroll">
      <div class="rail-top">
        ${item('', `${I('grid')}<span>All channels</span>`, total)}
        ${favN ? item('@fav', `${I('star')}<span>Favorites</span>`, favN) : ''}
        ${sportN ? item('@sports', `<i class="live-dot"></i><span>Live sports</span>`, sportN) : ''}
      </div>
      <div class="rail-sec">Countries and categories</div>
      ${regs.map((r) => {
        const sum = r.groups.reduce((a, g) => a + g.count, 0);
        const flag = `<span class="flag">${r.flag || I('tv')}</span>`;
        if (r.groups.length === 1) {
          const g = r.groups[0];
          const lbl = g.label === 'Channels' || g.label === r.name ? r.name : `${r.name} · ${g.label}`;
          return `<div class="rg solo" data-rg="${esc(r.name)}">${item(g.name, `${flag}<span>${esc(lbl)}</span>`, g.count, ' rg-head')}</div>`;
        }
        const open = railOpen.has(r.name) || r.name === selReg;
        return `<div class="rg${open ? ' open' : ''}" data-rg="${esc(r.name)}">
          <button class="rg-head${sel === '@reg:' + r.name ? ' on' : ''}" type="button" data-rgt="${esc(r.name)}" aria-expanded="${open}">${flag}<span>${esc(r.name)}</span><small>${fmt(sum)}</small>${I('chevDown')}</button>
          <div class="rg-list">${r.groups.map((g) => item(g.name, `<span>${esc(g.label)}</span>`, g.count, ' sub')).join('')}</div>
        </div>`;
      }).join('')}
      <div class="rail-empty" hidden>No matching categories</div>
    </div>
    <button class="rail-edit${myCountries().length ? '' : ' cta'}" type="button" data-act="customize" data-tab="categories">${myCountries().length
      ? `<span class="rail-flags">${myCountries().slice(0, 4).map((c) => `<span class="flag">${flagOf(c) || I('tv')}</span>`).join('')}</span><span>My countries</span><small>Change</small>`
      : `${I('globe')}<span>Choose your countries</span><small>Hide the rest</small>`}</button>
  </aside>`;
}
function bindRail(root) {
  const rail = $('.rail', root);
  if (!rail) return;
  const sc = $('.rail-scroll', rail);
  sc.scrollTop = railScroll;
  sc.addEventListener('scroll', () => { railScroll = sc.scrollTop; }, { passive: true });
  const on = $('.rail-item.on', rail);
  if (on && (on.offsetTop < sc.scrollTop || on.offsetTop > sc.scrollTop + sc.clientHeight - 40)) sc.scrollTop = on.offsetTop - sc.clientHeight / 3;
  const q = $('[data-railq]', rail);
  q.addEventListener('input', () => {
    const t = norm(q.value.trim());
    rail.classList.toggle('q', !!t);
    let any = false;
    $$('.rg', rail).forEach((rg) => {
      const rn = norm(rg.dataset.rg);
      let hit = 0;
      $$('[data-cat]', rg).forEach((b) => { const ok = !t || rn.includes(t) || norm(b.dataset.cat).includes(t) || norm(b.textContent).includes(t); b.hidden = !ok; hit += ok; });
      rg.hidden = !hit;
      any ||= !!hit;
    });
    $('.rail-empty', rail).hidden = any || !t;
  });
}
function selectCat(mode, cat) {
  if (mode === 'guide') {
    guide.group = cat === '@fav' ? 'fav' : cat || null;
    railScroll = $('.rail-scroll')?.scrollTop || railScroll;
    return renderGuide();
  }
  if (S.page !== 'channels') return goPage('channels', { chip: cat || null });
  // Same page: swap the grid only, so the rail keeps its place.
  S.chip = cat || null;
  S.chipSet = true;
  S.filter = '';
  const f = $('#filter'); if (f) f.value = '';
  $$('.rail [data-cat]').forEach((b) => b.classList.toggle('on', b.dataset.cat === (cat || '')));
  $$('.rail [data-rgt]').forEach((b) => b.classList.toggle('on', '@reg:' + b.dataset.rgt === cat));
  const crumb = $('#ltCrumb'); if (crumb) crumb.innerHTML = crumbHTML();
  page.scrollTop = 0;
  computeGrid();
}
function crumbHTML() {
  if (!S.chip) return 'All channels';
  if (S.chip === '@fav') return `${I('star')}Favorites`;
  if (S.chip === '@sports') return '<i class="live-dot"></i>Live sports now';
  if (S.chip.startsWith('@reg:')) { const n = S.chip.slice(5), fl = flagOf(n); return `${fl ? `<span class="flag">${fl}</span>` : ''}${esc(n)}`; }
  const it = catalog().byGroup.get(S.chip);
  if (!it) return esc(S.chip);
  const fl = flagOf(it.region);
  return `${fl ? `<span class="flag">${fl}</span>` : ''}${esc(it.region)}${it.label !== 'Channels' && it.label !== it.region ? `<span class="crumb-sep">${I('chevRight')}</span>${esc(it.label)}` : ''}`;
}
document.addEventListener('click', (e) => {
  const t = e.target.closest('[data-rgt]');
  if (t) {
    const rg = t.closest('.rg');
    // On Live TV a country is a place to go: the first click opens it and shows every channel it has;
    // clicking it again folds its categories away. In the guide the heading only opens and closes.
    const rail = t.closest('.rail');
    const asPlace = rail && rail.dataset.mode === 'channels' && S.chip !== '@reg:' + rg.dataset.rg;
    const open = asPlace ? true : !rg.classList.contains('open');
    rg.classList.toggle('open', open);
    t.setAttribute('aria-expanded', String(open));
    open ? railOpen.add(rg.dataset.rg) : railOpen.delete(rg.dataset.rg);
    LS.set('railOpen', [...railOpen]);
    if (asPlace) selectCat('channels', '@reg:' + rg.dataset.rg);
    return;
  }
  const c = e.target.closest('.rail [data-cat]');
  if (c) { e.stopPropagation(); return selectCat(c.closest('.rail').dataset.mode, c.dataset.cat); }
  const cz = e.target.closest('[data-act="customize"]');
  if (cz) { e.stopPropagation(); return openCustomize(cz.dataset.tab || 'categories'); }
}, true);

/* ---------- Home preferences ---------- */
const HOME_DEFAULTS = { heroSports: true, sportsRow: true, teamsRow: true, favs: true, lists: true, rows: null };
const homePrefs = () => Object.assign({}, HOME_DEFAULTS, store.get('home', {}));
function setHomePrefs(patch) { store.set('home', Object.assign(homePrefs(), patch)); }
// The category rows on Home: every shown category, or only the ones picked.
function homeGroups() {
  const hidden = hiddenSet();
  const p = homePrefs();
  const vis = S.groups.filter((g) => !hidden.has(g.name)).map((g) => g.name);
  if (!Array.isArray(p.rows)) return autoHomeGroups(vis);
  const set = new Set(vis);
  return p.rows.filter((g) => set.has(g));
}
// Where this device is, from its timezone, then its language. Used only until countries are picked.
const TZ_COUNTRY = { Madrid: 'Spain', Barcelona: 'Spain', Lisbon: 'Portugal', Oslo: 'Norway', Stockholm: 'Sweden', Copenhagen: 'Denmark', Helsinki: 'Finland', Berlin: 'Germany', Vienna: 'Austria', Zurich: 'Switzerland', Paris: 'France', Rome: 'Italy', Amsterdam: 'Netherlands', Brussels: 'Belgium', Warsaw: 'Poland', London: 'United Kingdom', Dublin: 'Ireland', Athens: 'Greece', Istanbul: 'Turkey', Bucharest: 'Romania', Budapest: 'Hungary', Prague: 'Czechia', Zagreb: 'Croatia', Belgrade: 'Serbia', Vancouver: 'Canada', Toronto: 'Canada', Edmonton: 'Canada', Montreal: 'Canada', Winnipeg: 'Canada', Halifax: 'Canada', Mexico_City: 'Mexico', Sao_Paulo: 'Brazil', Buenos_Aires: 'Argentina', Sydney: 'Australia', Melbourne: 'Australia', Auckland: 'New Zealand', Kolkata: 'India', Dubai: 'UAE', Riyadh: 'Saudi Arabia', Cairo: 'Egypt' };
const LANG_COUNTRY = { pt: 'Portugal', es: 'Spain', nb: 'Norway', nn: 'Norway', no: 'Norway', sv: 'Sweden', da: 'Denmark', fi: 'Finland', de: 'Germany', fr: 'France', it: 'Italy', pl: 'Poland', nl: 'Netherlands', tr: 'Turkey', el: 'Greece', ar: 'Arabic' };
function homeCountries() {
  const mine = myCountries();
  if (mine.length) return mine;
  const out = [];
  try { const city = Intl.DateTimeFormat().resolvedOptions().timeZone.split('/').pop(); if (TZ_COUNTRY[city]) out.push(TZ_COUNTRY[city]); } catch {}
  const lang = (navigator.language || '').toLowerCase();
  if (LANG_COUNTRY[lang.slice(0, 2)]) out.push(LANG_COUNTRY[lang.slice(0, 2)]);
  if (/-gb$/.test(lang)) out.push('United Kingdom');
  out.push('United Kingdom', 'USA');
  return [...new Set(out)];
}
// Picked for you: the categories holding your favorites, then your countries' everyday channels and sport.
// Event and pay-per-view placeholders are mostly empty, so they sit at the back. At most three per country,
// eight in all; the rest are a click away in Live TV.
function autoHomeGroups(vis) {
  const favBy = new Map();
  for (const c of favList()) favBy.set(c.group, (favBy.get(c.group) || 0) + 1);
  const pref = homeCountries();
  const cat = catalog();
  const sizes = new Map(S.groups.map((g) => [g.name, g.count]));
  const score = (g) => {
    const it = cat.byGroup.get(g);
    if (!it || it.region === 'Adults' || /adult|xxx|18\+|backup|test|vip/i.test(g)) return -1;
    const rank = pref.indexOf(it.region);
    return (favBy.get(g) || 0) * 100 + (rank >= 0 ? 60 - rank * 10 : 0) + (SPORT_GROUP_RE.test(g) ? 8 : 0)
      + Math.log2((sizes.get(g) || 1) + 1) * 3 - (/event|ppv|pay ?per|flo\b|milb|max\b|24\/7|replay|vod|radio/i.test(g) ? 40 : 0) - (it.region === 'More' ? 20 : 0);
  };
  const per = new Map();
  const out = [];
  for (const [sc, g] of vis.map((g) => [score(g), g]).filter(([sc]) => sc >= 0).sort((a, b) => b[0] - a[0])) {
    const r = cat.byGroup.get(g).region;
    if ((per.get(r) || 0) >= 3 && !favBy.get(g)) continue;
    per.set(r, (per.get(r) || 0) + 1);
    out.push(g);
    if (out.length >= 8) break;
  }
  // A small or unusual playlist can score nothing: no country matched and a handful of channels per category. Home is
  // never left empty for that. It takes the categories as they are, biggest first, adult ones left out.
  if (!out.length) return vis.filter((g) => { const it = cat.byGroup.get(g); return it && it.region !== 'Adults' && !/adult|xxx|18\+/i.test(g); }).sort((a, b) => (sizes.get(b) || 0) - (sizes.get(a) || 0)).slice(0, 8);
  return out;
}
function removeHomeRow(g) {
  const cur = homeGroups();
  setHomePrefs({ rows: cur.filter((x) => x !== g) });
  toast(`Removed “${groupLabel(g)}” from Home. It's still in Live TV.`);
}

/* ---------- Customize sheet ---------- */
function openCustomize(tab = 'categories') {
  closeMenu();
  let dirty = false;
  const el = openModal(`
    <div class="modal settings cz" role="dialog" aria-label="Customize">
      <button class="modal-close" data-close type="button" aria-label="Close">${I('x')}</button>
      <div class="modal-head"><h3>Customize</h3><p>Only for ${esc(curProfile()?.name || 'this profile')}. Other profiles keep their own.</p></div>
      <div class="seg cz-tabs" role="tablist">
        <button type="button" role="tab" data-cztab="categories">Categories</button>
        <button type="button" role="tab" data-cztab="home">Home</button>
        <button type="button" role="tab" data-cztab="teams">My teams</button>
      </div>
      <div class="cz-body" id="czBody"></div>
    </div>`, { onClose: () => { if (dirty) { renderView(); if (typeof refreshSports === 'function') refreshSports(); } } });
  const body = $('#czBody', el);
  const open = new Set();
  let q = '';
  const show = (t) => {
    tab = t;
    $$('[data-cztab]', el).forEach((b) => b.classList.toggle('on', b.dataset.cztab === t));
    if (t === 'categories') paintCats(true);
    else if (t === 'home') paintHome();
    else paintTeams();
  };

  function paintCats(full) {
    const hidden = hiddenSet();
    const t = norm(q);
    const mine = new Set(myCountries());
    const away = countryHidden();
    const regs = catalog().regions.filter((r) => !r.groups.every((g) => away.has(g.name))).map((r) => ({ ...r, groups: r.groups.filter((g) => !t || norm(r.name).includes(t) || norm(g.name).includes(t)) })).filter((r) => r.groups.length);
    const shownN = S.groups.length - hidden.size;
    const list = regs.map((r) => {
      const all = catalog().regions.find((x) => x.name === r.name).groups;
      const on = all.filter((g) => !hidden.has(g.name)).length;
      const st = on === 0 ? '' : on === all.length ? ' on' : ' part';
      const isOpen = open.has(r.name) || (t && r.groups.length < 12);
      return `<div class="czr${isOpen ? ' open' : ''}" data-czr="${esc(r.name)}">
        <div class="czr-head">
          <button class="czr-tog" type="button" data-czopen="${esc(r.name)}" aria-expanded="${isOpen}">${I('chevRight')}<span class="flag">${r.flag || I('tv')}</span><b>${esc(r.name)}</b><small>${all.length === 1 ? fmt(all[0].count) + ' channels' : `${on} of ${all.length} shown`}</small></button>
          <button class="czr-sw" type="button" role="switch" aria-checked="${on > 0}" aria-label="Show ${esc(r.name)}" data-czreg="${esc(r.name)}"><i class="switch${st}"></i></button>
        </div>
        ${all.length > 1 ? `<div class="czr-groups">${r.groups.map((g) => `<button class="gitem" type="button" role="switch" aria-checked="${!hidden.has(g.name)}" data-czg="${esc(g.name)}"><span>${esc(g.label)}</span><small>${fmt(g.count)}</small><i class="switch${hidden.has(g.name) ? '' : ' on'}"></i></button>`).join('')}</div>` : ''}
      </div>`;
    }).join('') || '<div class="cz-empty">Nothing matches.</div>';
    if (full) {
      body.innerHTML = `
        <section class="cz-countries">
          <div class="cz-sec-h"><div><h4>Your countries</h4><p id="czCnote"></p></div><button class="cz-link" type="button" data-czcclear>Show every country</button></div>
          <div class="cz-cgrid" id="czCgrid"></div>
        </section>
        <div class="cz-sec-h"><div><h4>Fine-tune categories</h4><p>Switch off single categories you never watch.</p></div></div>
        <div class="cz-tools">
          <label class="filter cz-find">${I('search')}<input id="czQ" placeholder="Find a country or category" autocomplete="off" spellcheck="false" value="${esc(q)}"></label>
          <button class="btn sm line" type="button" data-czall="0">Hide all</button>
          <button class="btn sm line" type="button" data-czall="1">Show all</button>
        </div>
        <p class="cz-note" id="czNote"></p>
        <div class="cz-list" id="czList"></div>`;
      $('#czQ', body).addEventListener('input', (e) => { q = e.target.value; paintCats(false); });
    }
    $('#czNote', body).innerHTML = `${fmt(shownN)} of ${fmt(S.groups.length)} categories shown. Hidden ones leave Home, Live TV, the guide and live sports.`;
    $('#czCnote', body).textContent = mine.size ? `${mine.size} picked. Channels from every other country are hidden. Sports, streaming and the rest stay.` : 'Pick the countries you watch and Lumen hides channels from all the others.';
    $('[data-czcclear]', body).hidden = !mine.size;
    $('#czCgrid', body).innerHTML = countryRegions().map((r) => `<button class="cz-c${mine.has(r.name) ? ' on' : ''}" type="button" role="checkbox" aria-checked="${mine.has(r.name)}" data-czc="${esc(r.name)}"><span class="flag">${r.flag || I('globe')}</span><b>${esc(r.name)}</b><small>${fmt(r.n)}</small><i class="tick">${I('check')}</i></button>`).join('');
    $('#czList', body).innerHTML = list;
  }
  function setHidden(names, hide) {
    const set = baseHidden();
    for (const n of names) hide ? set.add(n) : set.delete(n);
    S.hidden[S.activeId] = [...set];
    store.set('hidden', S.hidden);
    dirty = true;
  }

  function paintHome() {
    const p = homePrefs();
    const sw = (k, title, sub) => `<button class="set-row act cz-sw" type="button" role="switch" aria-checked="${!!p[k]}" data-czhome="${k}"><span class="set-text"><b>${title}</b>${sub ? `<small>${sub}</small>` : ''}</span><i class="switch${p[k] ? ' on' : ''}"></i></button>`;
    const pick = Array.isArray(p.rows);
    const chosen = new Set(homeGroups());
    const hidden = hiddenSet();
    const regs = catalog().regions.map((r) => ({ ...r, groups: r.groups.filter((g) => !hidden.has(g.name)) })).filter((r) => r.groups.length);
    body.innerHTML = `
      <div class="set-card">
        ${sw('heroSports', 'Live sports in the hero', 'Matches on now, from your provider’s guide')}
        ${sw('teamsRow', 'My teams', 'Next and live matches for the teams you follow')}
        ${sw('sportsRow', 'Live sports row', 'Every match on now, in the categories you show')}
        ${sw('favs', 'Favorites', '')}
        ${sw('lists', 'Playlists', '')}
      </div>
      <h5 class="cz-h">Category rows</h5>
      <div class="seg inline cz-mode"><button type="button" data-czrows="all" class="${pick ? '' : 'on'}">Picked for you</button><button type="button" data-czrows="pick" class="${pick ? 'on' : ''}">Only the ones I pick</button></div>
      ${pick ? `<p class="cz-note">${chosen.size ? `${chosen.size} row${chosen.size === 1 ? '' : 's'} on Home.` : 'No category rows on Home yet. Tick the ones you want.'}</p>
      <div class="cz-list cz-picks">${regs.map((r) => `<div class="czp"><div class="czp-h"><span class="flag">${r.flag || I('tv')}</span>${esc(r.name)}</div>${r.groups.map((g) => `<button class="gitem" type="button" role="checkbox" aria-checked="${chosen.has(g.name)}" data-czpick="${esc(g.name)}"><span>${esc(g.label === 'Channels' || g.label === r.name ? r.name : g.label)}</span><small>${fmt(g.count)}</small><i class="tick${chosen.has(g.name) ? ' on' : ''}">${I('check')}</i></button>`).join('')}</div>`).join('')}</div>`
      : `<p class="cz-note">Home shows ${chosen.size} categories picked from your favorites and countries: ${esc([...chosen].map(groupLabel).join(', '))}. Every category is still in Live TV.</p>`}`;
  }

  function paintTeams() {
    const teams = myTeams();
    const alerts = store.get('teamAlerts', true) !== false;
    const full = typeof teamSuggestions === 'function' ? teamSuggestions(true) : [];
    const sug = full.filter((e) => !teams.some((t) => sameTeam(t, e.t))).slice(0, 12);
    const up = typeof teamMatches === 'function' ? teamMatches().slice(0, 6) : [];
    const ready = typeof sportsReady === 'function' && sportsReady();
    const nextText = (e) => (e.live ? 'Playing now' : e.next < Infinity ? whenText(e.next) : '') + (e.comp ? ` · ${e.comp}` : '');
    body.innerHTML = `
      <div class="tsearch">
        <label class="filter cz-find">${I('search')}<input id="teamIn" placeholder="Search for a team, like Benfica or Arsenal" autocomplete="off" spellcheck="false"></label>
        <div class="tsearch-list" id="teamList" hidden></div>
      </div>
      ${teams.length ? `<h5 class="cz-h">Following</h5><div class="tchips">${teams.map((t) => `<span class="tchip">${crestHTML(t, 'sm')}${esc(t)}<button type="button" data-teamdel="${esc(t)}" aria-label="Stop following ${esc(t)}">${I('x')}</button></span>`).join('')}</div>`
        : '<p class="cz-note">Follow teams to see their matches first on Home and get a heads-up before kick-off. Lumen finds them in your provider’s guide, in any language it lists them.</p>'}
      ${sug.length ? `<h5 class="cz-h">Playing this week</h5><div class="tgrid">${sug.map((e) => `<button type="button" class="tcard" data-teamadd="${esc(e.t)}">${crestHTML(e.t)}<b>${esc(e.t)}</b><small>${esc(nextText(e))}</small><span class="tcard-add">${I('plus')}</span></button>`).join('')}</div>` : ready ? '' : '<p class="cz-note">Reading your provider’s guide for matches…</p>'}
      <div class="set-card cz-alerts">
        <button class="set-row act cz-sw" type="button" role="switch" aria-checked="${alerts}" data-czalerts><span class="set-text"><b>Tell me when my teams play</b><small>A heads-up 10 minutes before kick-off, and when a match is live${'Notification' in window ? ', also as a system notification' : ''}.</small></span><i class="switch${alerts ? ' on' : ''}"></i></button>
      </div>
      ${up.length ? `<h5 class="cz-h">Coming up</h5><div class="cz-up">${up.map((m) => `<div class="cz-up-row"><span class="mono">${esc(m.start <= Date.now() ? 'Live' : whenText(m.start))}</span><b>${esc(matchTitle(m))}</b><small>${esc(cleanName(m.ch.name))}</small></div>`).join('')}</div>` : ''}`;
    const inp = $('#teamIn', body), list = $('#teamList', body);
    const find = () => {
      const q = nameKey(inp.value);
      if (!q) { list.hidden = true; return; }
      const qid = clubKey(q);
      const hits = full.filter((e) => [...e.names.keys()].some((n) => nameKey(n).includes(q) || (qid.length >= 3 && teamId(n).startsWith(qid))))
        .sort((a, b) => (nameKey(a.t).startsWith(q) ? 0 : 1) - (nameKey(b.t).startsWith(q) ? 0 : 1)).slice(0, 7);
      const exact = hits.some((e) => nameKey(e.t) === q);
      list.innerHTML = hits.map((e) => `<button type="button" class="ts-row" data-teamadd="${esc(e.t)}">${crestHTML(e.t, 'sm')}<span><b>${esc(e.t)}</b><small>${esc(nextText(e))}</small></span>${teams.some((t) => sameTeam(t, e.t)) ? `<em>Following</em>` : I('plus')}</button>`).join('')
        + (exact ? '' : `<button type="button" class="ts-row ts-free" data-teamadd="${esc(inp.value.trim())}"><span class="ts-plus">${I('plus')}</span><span><b>Follow “${esc(inp.value.trim())}”</b><small>${hits.length ? 'Not in the list above' : 'No matches in the guide this week. Lumen will watch for it.'}</small></span></button>`);
      list.hidden = false;
      requestCrests(200);
    };
    inp.addEventListener('input', find);
    inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); const first = $('[data-teamadd]', list); if (first && !list.hidden) addTeam(first.dataset.teamadd); } });
    requestCrests(0);
  }
  function addTeam(name) {
    const teams = myTeams();
    name = teamName(name);
    if (!teams.some((t) => sameTeam(t, name))) store.set('teams', [...teams, name]);
    dirty = true;
    askNotify();
    paintTeams();
    $('#teamIn', body)?.focus();
  }

  el.addEventListener('click', (e) => {
    const tb = e.target.closest('[data-cztab]'); if (tb) return show(tb.dataset.cztab);
    const op = e.target.closest('[data-czopen]');
    if (op) { const n = op.dataset.czopen; open.has(n) ? open.delete(n) : open.add(n); op.closest('.czr').classList.toggle('open', open.has(n)); op.setAttribute('aria-expanded', String(open.has(n))); return; }
    const rs = e.target.closest('[data-czreg]');
    if (rs) { const r = catalog().regions.find((x) => x.name === rs.dataset.czreg); const hidden = hiddenSet(); const anyOn = r.groups.some((g) => !hidden.has(g.name)); setHidden(r.groups.map((g) => g.name), anyOn); return paintCats(false); }
    const cc = e.target.closest('[data-czc]');
    if (cc) { const n = cc.dataset.czc; const cur = myCountries(); store.set('countries', cur.includes(n) ? cur.filter((x) => x !== n) : [...cur, n]); dirty = true; return paintCats(false); }
    if (e.target.closest('[data-czcclear]')) { store.set('countries', []); dirty = true; return paintCats(false); }
    const g = e.target.closest('[data-czg]'); if (g) { setHidden([g.dataset.czg], !hiddenSet().has(g.dataset.czg)); return paintCats(false); }
    const all = e.target.closest('[data-czall]');
    if (all) {
      const t = norm(q);
      const names = S.groups.filter((x) => !t || norm(x.name).includes(t) || norm(catalog().byGroup.get(x.name)?.region || '').includes(t)).map((x) => x.name);
      setHidden(names, all.dataset.czall === '0');
      return paintCats(false);
    }
    const hm = e.target.closest('[data-czhome]'); if (hm) { const k = hm.dataset.czhome; setHomePrefs({ [k]: !homePrefs()[k] }); dirty = true; return paintHome(); }
    const rm = e.target.closest('[data-czrows]');
    if (rm) { setHomePrefs({ rows: rm.dataset.czrows === 'pick' ? (Array.isArray(homePrefs().rows) ? homePrefs().rows : []) : null }); dirty = true; return paintHome(); }
    const pk = e.target.closest('[data-czpick]');
    if (pk) { const cur = homeGroups(); const n = pk.dataset.czpick; setHomePrefs({ rows: cur.includes(n) ? cur.filter((x) => x !== n) : [...cur, n] }); dirty = true; const top = $('.cz-picks', body)?.scrollTop; paintHome(); if (top) $('.cz-picks', body).scrollTop = top; return; }
    const ta = e.target.closest('[data-teamadd]'); if (ta) return addTeam(ta.dataset.teamadd);
    const td = e.target.closest('[data-teamdel]'); if (td) { store.set('teams', myTeams().filter((t) => t !== td.dataset.teamdel)); dirty = true; return paintTeams(); }
    const al = e.target.closest('[data-czalerts]');
    if (al) { const on = store.get('teamAlerts', true) === false; store.set('teamAlerts', on); if (on) askNotify(); return paintTeams(); }
  });
  show(tab);
}
const myTeams = () => store.get('teams', []);
function askNotify() {
  try { if ('Notification' in window && Notification.permission === 'default' && myTeams().length) Notification.requestPermission(); } catch {}
}
