// A stand-in provider for testing: speaks enough of the Xtream API for Lumen to sign in, browse and play, with no
// real provider involved. Two libraries:
//
//   node tools/fake-provider.mjs --open       Blender's open movies and public-domain classics (open-library.json), with
//                                             a made-up guide. Safe to show anyone: use it for screenshots and demos.
//   node tools/fake-provider.mjs              this week's TMDB trending list, every stream the same public test video.
//                                             Reads TMDB through a running Lumen server (`node server.js`) with a key.
//
// Both take [port] [lumen-server-url] [listen-address]. Then sign in to http://127.0.0.1:8765 with any username and
// password. Nothing here touches a saved login.
import http from 'node:http';
import { readFileSync } from 'node:fs';

const OPEN = process.argv.includes('--open');
const args = process.argv.slice(2).filter((a) => !a.startsWith('--'));
const PORT = Number(args[0]) || 8765;
const LUMEN = (args[1] || 'http://localhost:4747').replace(/\/$/, '');
// The address to listen on. The default serves this computer only; pass 0.0.0.0 to let a TV on the same network sign in.
const HOST = args[2] || '127.0.0.1';
const STREAM = 'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8';

const openLib = OPEN ? JSON.parse(readFileSync(new URL('./open-library.json', import.meta.url), 'utf8')) : null;
// Films are filed the way providers file them, prefixes and all, so what Lumen does to the names shows.
const OPEN_CATS = [['11', 'silent', '|EN| SILENT ERA'], ['12', 'classic', '|EN| CLASSICS'], ['13', 'open', '|EN| OPEN MOVIES']];
const BUNNY = 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';
const OPEN_LIVE = [BUNNY, 'https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8'];
// Made-up channels: what each one shows is picked from its list, a slot at a time, in openGuide().
const OPEN_CHANNELS = [
  ['UK | Cinema', 'UK: Lantern Cinema HD', 'silent'], ['UK | Cinema', 'UK: Lantern Classics FHD', 'classic'], ['UK | Cinema', 'UK: Open Movie Channel HD', 'open'],
  ['UK | General', 'UK: Harbour One HD', 'general'], ['UK | General', 'UK: Harbour Two HD', 'general'],
  ['UK | News', 'UK: Harbour News 24', 'news'], ['UK | Sports', 'UK: Touchline 1 HD', 'sport'], ['UK | Sports', 'UK: Touchline 2 HD', 'sport'],
  ['US | Movies', 'US: Picture Palace HD', 'classic'], ['US | Movies', 'US: Nitrate HD', 'silent'],
  ['ES | Cine', 'ES: Cine Farol HD', 'silent'], ['ES | Cine', 'ES: Cine Puerto HD', 'classic'], ['NO | Film', 'NO: Fjordkino HD', 'open'],
];
const OPEN_SHOWS = {
  general: [['The Allotment', 'Six gardeners, one shed and a late frost.'], ['Harbour Lives', 'The night shift at a small ferry port.'], ['Bake It Again', 'Last week\u2019s failures get a second go.'], ['Tide Tables', 'A slow walk along the coast at low water.'], ['The Repair Hour', 'A broken radio, a cracked teapot and a very old clock.']],
  news: [['Morning Desk', 'The day\u2019s headlines.'], ['World Briefing', 'Reports from our correspondents.'], ['The Long View', 'One story, thirty minutes.'], ['Weather and Tides', 'The outlook for the week.']],
  sport: [['Harbour Town v Northgate United', 'Coastal League.'], ['Matchday Review', 'Goals and talking points.'], ['Eastport Rovers v Lantern Athletic', 'Coastal League.'], ['Touchline Tonight', 'Studio discussion.']],
};
const GROUPS = OPEN ? [...new Set(OPEN_CHANNELS.map((c) => c[0]))] : ['UK | General', 'UK | Sports', 'UK | News', 'ES | General', 'ES | Deportes', 'US | General', 'PT | Desporto', 'DE | Sport'];
const channels = [];
if (OPEN) OPEN_CHANNELS.forEach(([g, name], i) => channels.push({ num: i + 1, name, stream_type: 'live', stream_id: 1000 + i, stream_icon: '', epg_channel_id: `open.${i}`, category_id: String(GROUPS.indexOf(g) + 1) }));
else GROUPS.forEach((g, gi) => { for (let j = 1; j <= 6; j++) channels.push({ num: channels.length + 1, name: `${g.split(' | ')[0]}: Channel ${j}`, stream_type: 'live', stream_id: 1000 + channels.length, stream_icon: '', epg_channel_id: '', category_id: String(gi + 1) }); });

// A guide around now: films from the library on the film channels, made-up programmes on the others.
const xml = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const stamp = (t) => new Date(t).toISOString().replace(/[-:T]/g, '').slice(0, 14) + ' +0000';
let guide = null; // worked out once, so the guide file and the per-channel answers agree
function programmes() {
  if (guide) return guide;
  const HOUR = 3600e3, from = Math.floor(Date.now() / HOUR) * HOUR - 5 * HOUR, to = from + 42 * HOUR;
  guide = OPEN_CHANNELS.map(([, , kind], i) => {
    const film = !OPEN_SHOWS[kind];
    const list = film ? openLib.films.filter((f) => f.cat === kind).map((f) => [f.title, `${f.year}.`]) : OPEN_SHOWS[kind];
    const slot = film ? [90, 105, 75] : kind === 'sport' ? [120, 60] : [30, 45, 60];
    const out = [];
    for (let t = from, n = i * 5; t < to; n++) {
      const end = t + slot[n % slot.length] * 60e3, [title, desc] = list[n % list.length];
      out.push({ title, desc, start: t, end });
      t = end;
    }
    return out;
  });
  return guide;
}
function openGuide() {
  let out = '<?xml version="1.0" encoding="UTF-8"?><tv>';
  OPEN_CHANNELS.forEach(([, name], i) => { out += `<channel id="open.${i}"><display-name>${xml(name)}</display-name></channel>`; });
  programmes().forEach((list, i) => list.forEach((p) => { out += `<programme start="${stamp(p.start)}" stop="${stamp(p.end)}" channel="open.${i}"><title>${xml(p.title)}</title><desc>${xml(p.desc)}</desc></programme>`; }));
  return out + '</tv>';
}
// The same programmes for one channel, the way Xtream servers answer: titles in base64, times in seconds.
function shortGuide(streamId, limit) {
  const b64 = (s) => Buffer.from(s, 'utf8').toString('base64');
  const list = OPEN ? programmes()[Number(streamId) - 1000] || [] : [];
  return list.filter((p) => p.end > Date.now()).slice(0, limit).map((p, n) => ({ id: String(n), epg_id: String(n), title: b64(p.title), description: b64(p.desc), start_timestamp: String(p.start / 1000), stop_timestamp: String(p.end / 1000) }));
}

let lib = null;
async function library() {
  if (lib) return lib;
  if (OPEN) {
    const films = openLib.films.map((f, i) => ({ num: i + 1, name: `EN - ${f.title} (${f.year})`, stream_type: 'movie', stream_id: f.tmdb, stream_icon: '', rating: 0, added: String(1797000000 - i * 1000), category_id: OPEN_CATS.find((c) => c[1] === f.cat)[0], container_extension: /\.mp4$/.test(f.stream || '') ? 'mp4' : 'm3u8', tmdb: String(f.tmdb), year: String(f.year) }));
    const series = openLib.series.map((s, i) => ({ num: i + 1, name: `EN - ${s.title} (${s.year})`, series_id: s.tmdb, cover: '', plot: '', cast: '', director: '', genre: '', releaseDate: `${s.year}-01-01`, last_modified: '1796000000', rating: '0', backdrop_path: [], category_id: '20', tmdb: String(s.tmdb) }));
    return (lib = { films, series });
  }
  const films = [], series = [];
  for (const page of [1, 2, 3]) {
    const r = await fetch(`${LUMEN}/api/tmdb?` + new URLSearchParams({ path: '/trending/all/week', page })).then((x) => x.json()).catch(() => null);
    for (const t of (r && r.results) || []) {
      const year = String(t.release_date || t.first_air_date || '').slice(0, 4);
      const added = String(1797000000 - (films.length + series.length) * 1000);
      if (t.media_type === 'movie') films.push({ num: films.length + 1, name: t.title, stream_type: 'movie', stream_id: t.id, stream_icon: '', rating: 0, added, category_id: '10', container_extension: 'm3u8', tmdb: String(t.id), year });
      else if (t.media_type === 'tv') series.push({ num: series.length + 1, name: t.name, series_id: t.id, cover: '', plot: '', cast: '', director: '', genre: '', releaseDate: t.first_air_date || '', last_modified: added, rating: '0', backdrop_path: [], category_id: '20', tmdb: String(t.id) });
    }
  }
  // One film TMDB has never heard of, so a tile with no poster can be looked at.
  films.push({ num: films.length + 1, name: 'Quillon Vale Standin', stream_type: 'movie', stream_id: 999001, stream_icon: '', rating: 0, added: '1796000000', category_id: '10', container_extension: 'm3u8', tmdb: '', year: '2019' });
  if (films.length > 1) lib = { films, series };
  return { films, series };
}

const send = (res, body, type = 'application/json') => { const b = typeof body === 'string' ? body : JSON.stringify(body); res.writeHead(200, { 'content-type': type, 'access-control-allow-origin': '*' }); res.end(b); };

http.createServer(async (req, res) => {
  const u = new URL(req.url, `http://127.0.0.1:${PORT}`);
  // One line per request, with who asked and what for. The login in the query is never printed.
  console.log(new Date().toISOString().slice(11, 19), req.socket.remoteAddress, u.pathname.replace(/^\/(live|movie|series)\/[^/]+\/[^/]+\//, '/$1/…/'), u.searchParams.get('action') || '');
  // Every stream, live or on demand, is a public video: the same test video, or in --open the film itself where there is a copy.
  if (/^\/(live|movie|series)\//.test(u.pathname) || /\.(m3u8|ts|mp4|mkv)$/.test(u.pathname)) {
    const id = Number((/\/(\d+)\.\w+$/.exec(u.pathname) || [])[1]);
    const to = !OPEN ? STREAM : u.pathname.startsWith('/movie/') ? (openLib.films.find((f) => f.tmdb === id) || {}).stream || BUNNY : OPEN_LIVE[id % OPEN_LIVE.length];
    res.writeHead(302, { location: to }); return res.end();
  }
  const logo = OPEN && u.pathname.match(/^\/logo\/(\d+)\.png$/);
  if (logo && OPEN_CHANNELS[logo[1]]) { res.writeHead(200, { 'content-type': 'image/png' }); return res.end(readFileSync(new URL(`./demo-logos/${logo[1]}.png`, import.meta.url))); }
  if (u.pathname === '/xmltv.php') return send(res, OPEN ? openGuide() : '<?xml version="1.0" encoding="UTF-8"?><tv></tv>', 'application/xml');
  if (u.pathname === '/get.php') return send(res, '#EXTM3U\n' + channels.map((c) => `#EXTINF:-1 group-title="${GROUPS[c.category_id - 1]}",${c.name}\n${STREAM}`).join('\n'), 'audio/x-mpegurl');
  if (u.pathname !== '/player_api.php') { res.writeHead(404); return res.end(); }
  const a = u.searchParams.get('action');
  const L = await library();
  if (!a) return send(res, { user_info: { username: 'standin', auth: 1, status: 'Active', exp_date: null, is_trial: '0', active_cons: '0', max_connections: '9', allowed_output_formats: ['m3u8', 'ts'] }, server_info: { url: '127.0.0.1', port: String(PORT), server_protocol: 'http', timezone: 'UTC', timestamp_now: Math.floor(Date.now() / 1000) } });
  if (a === 'get_live_categories') return send(res, GROUPS.map((g, i) => ({ category_id: String(i + 1), category_name: g, parent_id: 0 })));
  if (a === 'get_live_streams') return send(res, OPEN ? channels.map((c, i) => ({ ...c, stream_icon: `http://${req.headers.host}/logo/${i}.png` })) : channels);
  if (a === 'get_vod_categories') return send(res, OPEN ? OPEN_CATS.map(([id, , name]) => ({ category_id: id, category_name: name, parent_id: 0 })) : [{ category_id: '10', category_name: 'Films', parent_id: 0 }]);
  if (a === 'get_vod_streams') return send(res, L.films);
  if (a === 'get_series_categories') return send(res, [{ category_id: '20', category_name: OPEN ? '|EN| CLASSIC TV' : 'Series', parent_id: 0 }]);
  if (a === 'get_series') return send(res, L.series);
  if (a === 'get_vod_info') { const id = u.searchParams.get('vod_id'); const f = L.films.find((x) => String(x.stream_id) === id) || {}; return send(res, { info: { name: f.name || '', tmdb_id: f.tmdb || '', ...(OPEN ? {} : { duration_secs: 600, duration: '00:10:00' }) }, movie_data: { stream_id: Number(id), name: f.name || '', container_extension: f.container_extension || 'm3u8' } }); }
  if (a === 'get_series_info') {
    const id = u.searchParams.get('series_id'); const s = L.series.find((x) => String(x.series_id) === id) || {};
    const ep = (n) => ({ id: `${id}0${n}`, episode_num: n, title: `Episode ${n}`, container_extension: 'm3u8', season: 1, info: { duration_secs: 600, duration: '00:10:00', plot: '' } });
    return send(res, { seasons: [{ season_number: 1, name: 'Season 1', episode_count: 3 }], info: { name: s.name || '', tmdb: s.tmdb || '' }, episodes: { 1: [ep(1), ep(2), ep(3)] } });
  }
  if (a === 'get_short_epg' || a === 'get_simple_data_table') return send(res, { epg_listings: shortGuide(u.searchParams.get('stream_id'), Number(u.searchParams.get('limit')) || 100) });
  return send(res, []);
}).listen(PORT, HOST, () => console.log(`fake provider on http://${HOST}:${PORT} (${OPEN ? 'open library' : `TMDB through ${LUMEN}`})`));
