/* Network logos on row headings.
   "Netflix", "HBO Max", "Disney+ (DE)": show the network's own logo in place of the words.
   Only the provider's film and series categories ask (their headings carry data-netok); "USA" or "Channels" is not a network.
   Wordmarks come from TMDB companies, app icons from TMDB's streaming providers. The channel-logo database is for channels:
   asked for a row title it answers with whichever channel has the nearest name. */
const NETLOGO = { map: store.get('netlogos3', {}), pending: new Map(), providers: null };
const NET_GENERIC = /\b(movies?|films?|series|tv shows?|shows|originals?|collection|vod|4k|uhd|fhd|hd|sd|multi ?sub|new|latest|top|kids|documentar(?:y|ies)|en|english)\b/gi;
function netName(label) {
  let n = catLabel(label).replace(/\s*\([A-Z]{2,3}\)\s*$/, '');
  n = n.replace(NET_GENERIC, ' ').replace(/[|:\-–]+/g, ' ').replace(/\s{2,}/g, ' ').trim();
  if (NET_NOT.test(n)) return '';
  return n.length >= 2 && n.length <= 28 && !/^\d+$/.test(n) ? n : '';
}
// Genres and moods are not networks, even when a company happens to share the name.
const NET_NOT = /^(action|adventure|animation|anime|comedy|crime|drama|horror|thriller|romance|romantic|family|fantasy|sci[- ]?fi|science fiction|documentar(?:y|ies)|western|war|music(?:al)?|mystery|history|historical|sports?|bollywood|classics?|christmas|holiday|kids|children|teen|stand[- ]?up|biography|reality|talk|news|erotic|adult|religious|faith|asian|korean|turkish|arabic|indian|latino|french|german|spanish|italian|other|recently added|continue watching|my list|trending.*|new.*|top.*|popular|cinema|box office|award.*|oscar.*|thriller & crime|family & fantasy|war & military|.*&.*)$/i;
const netKey = (n) => norm(n).replace(/\+/g, 'plus').replace(/[^a-z0-9]/g, '');
const NET_ALIAS = { amazonprime: 'amazonprimevideo', prime: 'amazonprimevideo', primevideo: 'amazonprimevideo', amazon: 'amazonprimevideo', appletv: 'appletvplus', disney: 'disneyplus', paramount: 'paramountplus', hbomax: 'max' };
async function netProviders() {
  if (NETLOGO.providers) return NETLOGO.providers;
  const out = new Map();
  for (const t of ['movie', 'tv']) {
    const r = await tmdb(`/watch/providers/${t}`, { watch_region: 'US' }).catch(() => null);
    for (const p of (r && r.results) || []) if (p.logo_path) { const k = netKey(p.provider_name); if (!out.has(k)) out.set(k, p.logo_path); }
  }
  return (NETLOGO.providers = out);
}
async function findNetLogo(name) {
  const k = netKey(name);
  const alias = NET_ALIAS[k];
  if (hasTmdb()) {
    const r = await tmdb('/search/company', { query: name }).catch(() => null);
    const hit = ((r && r.results) || []).find((c) => c.logo_path && (netKey(c.name) === k || (alias && netKey(c.name) === alias)));
    if (hit) return { src: tmdbImg(hit.logo_path, 'w300'), kind: 'mark' };
    const prov = await netProviders();
    const p = prov.get(k) || (alias && prov.get(alias));
    if (p) return { src: tmdbImg(p, 'w92'), kind: 'icon' };
  }
  return null;
}
function netLogo(name) {
  const k = netKey(name);
  if (k in NETLOGO.map) return Promise.resolve(NETLOGO.map[k]);
  if (NETLOGO.pending.has(k)) return NETLOGO.pending.get(k);
  const p = findNetLogo(name).catch(() => null).then((v) => {
    NETLOGO.map[k] = v;
    store.set('netlogos3', NETLOGO.map);
    NETLOGO.pending.delete(k);
    return v;
  });
  NETLOGO.pending.set(k, p);
  return p;
}
// Dark wordmarks vanish on the dark page: ink them white (.net-logo.ink in the stylesheet).
function inkIfDark(img) {
  try {
    const c = document.createElement('canvas');
    c.width = 48; c.height = 16;
    const x = c.getContext('2d');
    x.drawImage(img, 0, 0, 48, 16);
    const d = x.getImageData(0, 0, 48, 16).data;
    let lum = 0, n = 0;
    for (let i = 0; i < d.length; i += 4) if (d[i + 3] > 60) { lum += (0.2126 * d[i] + 0.7152 * d[i + 1] + 0.0722 * d[i + 2]) / 255; n++; }
    if (n && lum / n < 0.28) img.classList.add('ink');
  } catch {}
}
function paintNetLogos(root) {
  $$('.row-head h2[data-netok]:not([data-net])', root || document).forEach((h) => {
    const label = h.textContent.trim();
    h.dataset.net = '';
    const name = netName(label);
    if (!name) return;
    netLogo(name).then((v) => {
      if (!v || !h.isConnected) return;
      const img = new Image();
      img.className = 'net-logo ' + v.kind;
      img.alt = label;
      img.onload = () => {
        if (v.kind === 'mark') inkIfDark(img);
        h.classList.add('has-logo');
        h.dataset.net = name;
        h.title = label;
        const span = document.createElement('span');
        span.className = 'net-name';
        span.textContent = label;
        h.replaceChildren(img, span);
      };
      img.src = v.src;
    });
  });
}
{
  let queued = false;
  const run = () => { queued = false; paintNetLogos(document); };
  new MutationObserver(() => { if (!queued) { queued = true; requestAnimationFrame(run); } }).observe(document.body, { childList: true, subtree: true });
}
