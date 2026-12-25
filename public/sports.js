'use strict';
/* =========================================================
   Live sports and favorite teams.
   Matches come from two places, and only channels in categories you haven't hidden count:
   1. The provider's full guide file (XMLTV): every programme on a sports channel that names a fixture, in its
      title ("Benfica x Porto", "Arsenal v Chelsea", "Getafe - Atlético", "Dallas Mavericks at Philadelphia 76ers")
      or, when the title is only the competition ("Live NHL Ice Hockey"), at the start of its description.
   2. Event channels. Most sports channels have no guide at all: the provider writes tonight's fixture into the
      channel's own name ("Paramount+ 03 : Arsenal vs PSG @ 3:00 PM ET"). Those names are read too, and refreshed.
   ========================================================= */
const SPORT_CH_RE = /sport|dazn|espn|eleven|bein|eurosport|arena|tsn|ssc|setanta|laliga|la liga|bundesliga|serie a|ligue ?1|premier|nba|nfl|nhl|mlb|ufc|tennis|golf|\bf1\b|motor|racing|polsat ?sport|ziggo|viaplay|movistar|benfica|btv|canal 11|v ?sport|supersport|deportes|tudn|tyc|bt ?sport|tnt ?sports|futbol|football|calcio|\bliga\b|sky ?sport|match!/i;
const isSportCh = (c) => SPORT_GROUP_RE.test(c.group) || SPORT_CH_RE.test(c.name);
// Not the match itself.
const NOT_MATCH = /\b(replay|repeti[cç][aã]o|reprise|resumo|resumen|rescaldo|highlights?|melhores momentos|magazine|preview|antevis[aã]o|pr[eé][- ]?jogo|pre[- ]?match|post[- ]?match|p[oó]s[- ]?jogo|best of|cl[aá]ssicos?|classics?|review|noticias|not[ií]cias|news|est[uú]dio|studio|countdown|zusammenfassung|wiederholung|r[eé]sum[eé]|rediff|differita|sintesi|skr[oó]t|powt[oó]rka|en diferido|diferido|gols? da rodada|podsumowanie|magazyn|przed meczem|po meczu|goals?|análise|analysis|draw|sorteio)\b|\(r\)|\brep\b|\b\d{1,2}[./]\d{1,2}[./](19|20)\d{2}\b/i;
// Shows around a game, and old games sold as programmes: never the game itself.
const NOT_GAME = /\b(post[- ]?game|pre[- ]?game|talk|podcast|show|tonight|retro|greatest|years|archives?|official film|specials?|coming soon|through the night|rewind|flashback|programmes?|programming|teleshopping)\b|^this is\b/i;
// A venue at the end of a US listing: "(Xfinity Mobile Arena, Philadelphia, Pennsylvania, USA)".
const VENUE_TAIL = /\s*\((?:[^()]*,[^()]*|[^()]*\b(?:arena|stadium|stadion|center|centre|field|park|dome|garden|coliseum|speedway|raceway)\b[^()]*)\)\s*$/i;
// "Golf at Augusta", "Live at the Apollo": not a visiting team.
const AT_BAD = /^(live|golf|racing|darts|cricket|snooker|rugby|boxing|cycling|athletics|tennis|football|soccer|basketball|hockey|baseball|wrestling|night|day|morning)$/i;
const LIVE_TAG = /\b(direto|ao vivo|en vivo|en directo|directo|en direct|in diretta|diretta|canl[ıi]|na żywo|uživo|live)\b|\((d|l)\)/i;
// A part of a title that is only the live tag ("LIVE: Nogomet: 2. Bundesliga: ..."). It is never the competition.
const LIVE_ONLY = /^(direto|ao vivo|en vivo|en directo|directo|en direct|in diretta|diretta|canl[ıi]|na żywo|uživo|live)$/i;
const SIDE_BAD = /^(final|finals|semi-?finals?|quarter-?finals?|round|day|dia|jornada|race|corrida|qualifying|qualifica[cç][aã]o|treinos?|practice|live|direto|en vivo|ao vivo|play-?offs?|group|grupo|game|games|jogos?|match|mecz|partido|spiel|\d+)\b/i;
const GENERIC = /^(futebol|football|soccer|fútbol|futbol|piłka nożna|mecz|jogos?|games?|partido|spiel|match|sport|desporto|deportes|calcio|tenis|tennis|basquetebol|basketball|koszykówka|nogomet|košarka|kosarka|rukomet|odbojka|fudbal|fussball|fußball|voetbal|fotball|fotboll|labdarúgás|ποδόσφαιρο|futebol ao vivo)$/i;
const sideOk = (s) => s.length >= 2 && s.length <= 42 && !SIDE_BAD.test(s) && /\p{L}/u.test(s) && s.split(/\s+/).length <= 6;
const tidySide = (s) => s.replace(/^[\s\-–—|:.,]+/, '').replace(/\s*\b(direto|ao vivo|en vivo|live)\b\s*$/i, '').replace(/[\s.,;:]+$/, '').trim();

// The fixture a guide writes at the start of a description when its title is only the competition:
// "Boston Bruins v St Louis Blues (Face-off 12.00am). Coverage of…", "Los Angeles Chargers face the San Francisco 49ers to…",
// "…, Catalans Dragons and Hull KR do battle." Highlights and old games say so, and are left out.
const DESC_OLD = /\b(highlights?|look back|revisit|re-?live|classic|best of|replay|archive|documentary|episode|recap|rerun|encore|from (?:the )?(?:19|20)\d{2})\b/i;
const DESC_VS = /^(?:live[:.,]?\s+)?(?:the\s+)?(.{2,42}?)\s+(?:vs?\.?)\s+(?:the\s+)?(.{2,42}?)(?=\s*(?:[(.,;:]|\s[-–]\s|$)|\s+(?:in|at|from|as|live|on)\b)/;
const DESC_VERB = /^(?:the\s+)?(.{2,42}?)\s+(face|host|take on|entertain|welcome|visit|travel to)\s+(?:the\s+)?(.{2,42}?)(?=\s+(?:to|in|at|as|for|on|with|after|looking)\b|[.,;(]|$)/;
const DESC_AND = /(?:^|,\s+)(?:the\s+)?([A-Z][^,.]{1,40}?)\s+and\s+(?:the\s+)?([A-Z][^,.]{1,40}?)\s+(?:go head-to-head|do battle|clash|face off|lock horns|collide|square off)\b/;
// A side in running text is a run of name words: "Wellington Phoenix cross the Tasman to" opens with "Wellington Phoenix",
// "Live coverage as Liverpool" ends with "Liverpool".
const SIDE_JOIN = /^(de|da|do|dos|del|della|di|la|le|el|al|of|the|and|und|y|e|van|der|den|ten|st|&)$/i;
const nameWord = (w) => /^[A-Z0-9\u00C0-\u00DE(#]/.test(w);
function properSide(s, fromEnd) {
  const words = tidySide(s).split(/\s+/);
  if (fromEnd) words.reverse();
  const out = [];
  for (const w of words) { if (nameWord(w) || (out.length && SIDE_JOIN.test(w))) out.push(w); else break; }
  while (out.length && SIDE_JOIN.test(out[out.length - 1])) out.pop();
  if (fromEnd) out.reverse();
  return out.join(' ');
}
function descMatch(desc) {
  const d = String(desc || '').trim().slice(0, 220);
  if (!d || DESC_OLD.test(d)) return null;
  const pair = (a, b) => (a && b && sideOk(a) && sideOk(b) ? [a, b] : null);
  let m = DESC_VS.exec(d);
  let r = m && pair(properSide(m[1], true), properSide(m[2]));
  if (r) return r;
  m = DESC_VERB.exec(d);
  r = m && pair(properSide(m[1]), properSide(m[3]));
  if (r) return /visit|travel/.test(m[2]) ? [r[1], r[0]] : r;
  m = DESC_AND.exec(d);
  return (m && pair(properSide(m[1], true), properSide(m[2]))) || null;
}

function parseMatch(raw, desc) {
  const title = String(raw || '').trim();
  if (!title || NOT_MATCH.test(title) || NOT_GAME.test(title)) return null;
  const live = LIVE_TAG.test(title);
  const clean = title.replace(/\s*║\s*/g, ' - ').replace(VENUE_TAIL, '').replace(/\s*\((?:direto|live|en vivo|ao vivo|d|l|hd|uhd|4k)\)\s*/gi, ' ').replace(/\s{2,}/g, ' ').trim();
  const segs = clean.split(/\s+[-–—|]\s+|:\s+/).map((s) => s.trim()).filter(Boolean);
  const comp = (skip) => { const rest = segs.filter((_, j) => j !== skip).filter((s) => !GENERIC.test(s) && !LIVE_ONLY.test(s) && !/^\d{2,4}([/-]\d{2,4})?$/.test(s)); return (rest[0] || '').replace(/\s+\d{2,4}[/-]\d{2,4}$/, '').trim(); };
  for (let i = segs.length - 1; i >= 0; i--) {
    const m = segs[i].match(/^(.+?)\s+(?:vs\.?|v\.?|x|×|@)\s+(.+)$/i);
    if (m && sideOk(m[1]) && sideOk(m[2])) return { home: tidySide(m[1]), away: tidySide(m[2]), comp: comp(i), live };
  }
  // US listings name the visitors first: "Dallas Mavericks at Philadelphia 76ers".
  for (let i = segs.length - 1; i >= 0; i--) {
    const m = segs[i].match(/^([A-Z0-9].*?)\s+at\s+([A-Z0-9].+)$/);
    if (m && sideOk(m[1]) && sideOk(m[2]) && !AT_BAD.test(m[1].trim()) && !/^the\b/i.test(m[2])) return { home: tidySide(m[2]), away: tidySide(m[1]), comp: comp(i), live };
  }
  // "Piłka nożna: Liga hiszpańska - mecz: Getafe CF - Atletico Madryt"
  const parts = clean.split(/:\s+/);
  if (parts.length > 1) {
    const p = parts[parts.length - 1].split(/\s+[-–]\s+/);
    if (p.length === 2 && sideOk(p[0]) && sideOk(p[1])) {
      const head = parts.slice(0, -1).join(' - ').split(/\s+[-–]\s+/).filter((s) => !GENERIC.test(s.trim()) && !LIVE_ONLY.test(s.trim()));
      return { home: tidySide(p[0]), away: tidySide(p[1]), comp: (head[0] || '').trim(), live };
    }
  }
  // "Live NHL Ice Hockey", with "Boston Bruins v St Louis Blues (Face-off 12.00am)." under it.
  const dm = descMatch(desc);
  if (dm) return { home: dm[0], away: dm[1], comp: clean.replace(LIVE_TAG, '').replace(/^[\s:–-]+|[\s:–-]+$/g, '').replace(/\s{2,}/g, ' ').trim(), live };
  // A live event that isn't one team against another: a race, a final, a fight night.
  if (live) return { event: clean.replace(LIVE_TAG, '').replace(/\s+[-–]\s*$/, '').replace(/\s{2,}/g, ' ').trim(), comp: '', live };
  return null;
}
/* ---------- Event channels ----------
   "Paramount+ 03 : Arsenal vs PSG @ 3:00 PM ET", "PPV 01: UFC 310 Main Card 10:00pm", "TSN+ 05 : NHL: Leafs @ Bruins | 7:00 PM".
   The part before the colon is the slot; an empty slot ("Paramount+ 03 :", "NHL 1: [ Live Events ]") has nothing on. */
const SLOT_RE = /^(.{2,40}?\d{1,3}\s*(?:hd|fhd|uhd|4k)?)\s*[:|]\s*(.+)$/i;
const SLOT_EMPTY = /^(?:\[.*\]|(?:match|event|live|ppv|game|channel|feed|stream|backup|home|away|raw)\s*\d*|no (?:event|game|match).*|offline|n\/?a|tba|tbd|-+)$/i;
const TZ = { et: 'America/New_York', est: 'America/New_York', edt: 'America/New_York', ct: 'America/Chicago', cst: 'America/Chicago', cdt: 'America/Chicago', mt: 'America/Denver', pt: 'America/Los_Angeles', pst: 'America/Los_Angeles', pdt: 'America/Los_Angeles', gmt: 'Europe/London', bst: 'Europe/London', uk: 'Europe/London', utc: 'UTC', cet: 'Europe/Paris', cest: 'Europe/Paris' };
// When a slot gives no zone: US and Canadian services print Eastern time, British ones London time, the rest the viewer's own.
const zoneGuess = (s) => (/(^|\W)(us|usa|ca)(\W|$)|paramount|\bmax\b|espn|peacock|\bflo\b|nba|nhl|nfl|mlb|milb|tsn|ppv/i.test(s) ? TZ.et : /(^|\W)uk(\W|$)|sky|tnt|premier sports/i.test(s) ? TZ.uk : '');
// "h:mm today" in a time zone, as a timestamp.
function zonedToday(h, min, zone, now) {
  if (!zone) return new Date(now).setHours(h, min, 0, 0);
  let there;
  try { there = new Date(new Date(now).toLocaleString('en-US', { timeZone: zone })); } catch { return new Date(now).setHours(h, min, 0, 0); }
  if (isNaN(there)) return new Date(now).setHours(h, min, 0, 0);
  const t = new Date(there); t.setHours(h, min, 0, 0);
  return t.getTime() + (now - there.getTime());
}
// The kick-off time written in a slot, and the text without it. A bare number ("UFC 310") is not a time: it needs minutes or am/pm.
function nameTime(text, guess, now) {
  const re = /(\d{1,2})(?:[:h](\d{2})|\.(\d{2})(?=\s*[ap]m))?(?:\s*(am|pm)(?![a-z]))?(?:\s*\(?(et|est|edt|ct|cst|cdt|mt|pt|pst|pdt|gmt|bst|uk|utc|cet|cest)\b\)?)?/ig;
  let m;
  while ((m = re.exec(text))) {
    const mins = m[2] !== undefined ? m[2] : m[3];
    if (mins === undefined && !m[4]) continue;
    if (/[\d:.\/-]/.test(text[m.index - 1] || '')) continue; // the tail of a date or a longer number
    let h = Number(m[1]);
    const min = Number(mins || 0);
    if (h > 23 || min > 59) continue;
    if (m[4]) { const pm = /pm/i.test(m[4]); if (h === 12) h = pm ? 12 : 0; else if (pm) h += 12; }
    const start = zonedToday(h, min, m[5] ? TZ[m[5].toLowerCase()] : guess, now);
    return { start, rest: text.slice(0, m.index) + ' ' + text.slice(m.index + m[0].length) };
  }
  return { start: 0, rest: text };
}
const SLOT_DATE = /\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}[\/.]\d{1,2}(?:[\/.]\d{2,4})?\b|\b(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*\b\.?|\b\d{1,2}(?:st|nd|rd|th)?\s+(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b|\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+\d{1,2}(?:st|nd|rd|th)?\b/gi;
function nameFixture(ch, now) {
  const s = SLOT_RE.exec(String(ch.name || ''));
  if (!s) return null;
  const text = s[2].trim();
  if (text.length < 5 || SLOT_EMPTY.test(text)) return null;
  const t = nameTime(text, zoneGuess(ch.group + ' ' + s[1]), now);
  const rest = t.rest.replace(SLOT_DATE, ' ').replace(/[@|(\[]\s*[)\]]?\s*$/, '').replace(/^[\s@|:–-]+|[\s@|:–-]+$/g, '').replace(/\s*[|]\s*/g, ' - ').replace(/\s{2,}/g, ' ').trim();
  if (rest.length < 4 || !/[A-Za-z\u00C0-\u024F]{3}/.test(rest) || SLOT_EMPTY.test(rest)) return null;
  let m = parseMatch(rest);
  if (m && m.event) m = null;
  // Without a time only a fixture between two sides is trusted; a timed slot can be any event (a fight night, a race).
  if (!m) { if (!t.start || NOT_MATCH.test(rest) || NOT_GAME.test(rest)) return null; m = { event: rest, comp: '', live: false }; }
  if (t.start) { m.start = t.start; m.end = t.start + 3 * 3600e3; }
  else { m.start = now - 60e3; m.end = now + 3 * 3600e3; m.untimed = true; }
  m.slot = true;
  return m;
}
// Event names change through the day: fetch the list again every half hour and keep the names current.
async function refreshEventNames() {
  const src = typeof activeSource === 'function' ? activeSource() : null;
  if (!src || src.type !== 'xtream' || S.mode === 'watch') return;
  let list = null;
  try { list = await fetchJSON(xUrl(src, { action: 'get_live_streams' })); } catch { return; }
  if (!Array.isArray(list) || activeSource() !== src) return;
  const names = new Map(list.map((x) => [`${src.id}:${x.stream_id}`, String(x.name || '').trim()]));
  let changed = 0;
  for (const c of S.channels) {
    const n = names.get(c.key);
    if (n && n !== c.name) { c.name = n; c.lc = norm(n); c._clc = undefined; changed++; }
  }
  if (changed) { SPORTS.key = ''; refreshSports(); }
}
setInterval(refreshEventNames, 30 * 60e3);

// "SL Benfica", "Sl Benfica" and "Benfica" are one club.
const clubKey = (t) => norm(t).replace(/\b(fc|cf|sc|ac|acf|afc|bc|sl|scu|cd|ud|sv|ssc|ss|as|rc|ca|cp|fk|sk|nk|bk|if|ik|club|clube|de|da|do|calcio|1907|04)\b/g, ' ').replace(/[^\p{L}0-9]+/gu, '');
/* ---------- One name per team ---------- */
// Guides list the same club in several languages: "Real Madryt", "Real Madrid", "Barca", "SLB".
const TEAM_NAMES = {
  'barca': 'Barcelona', 'fc barcelona': 'Barcelona', 'slb': 'Benfica', 'sl benfica': 'Benfica', 'sport lisboa e benfica': 'Benfica',
  'real madryt': 'Real Madrid', 'atletico madryt': 'Atlético Madrid', 'atletico de madrid': 'Atlético Madrid', 'atletico madrid': 'Atlético Madrid',
  'inter mediolan': 'Inter', 'inter milan': 'Inter', 'internazionale': 'Inter', 'juventus turyn': 'Juventus', 'juventus fc': 'Juventus',
  'bayern monachium': 'Bayern Munich', 'bayern munchen': 'Bayern Munich', 'bayern munique': 'Bayern Munich', 'fc bayern': 'Bayern Munich',
  'olympique marsylia': 'Marseille', 'olympique de marseille': 'Marseille', 'olympique marseille': 'Marseille', 'olympique lyon': 'Lyon', 'olympique lyonnais': 'Lyon',
  'paris saint-germain': 'PSG', 'paris saint germain': 'PSG', 'paris sg': 'PSG', 'psg': 'PSG',
  'szachtar donieck': 'Shakhtar Donetsk', 'shakhtar donetsk': 'Shakhtar Donetsk', 'dynamo kijow': 'Dynamo Kyiv', 'dinamo kiev': 'Dynamo Kyiv',
  'kairat almaty': 'Kairat Almaty', 'hamburgo sv': 'Hamburger SV', 'hamburger sv': 'Hamburger SV', 'hsv': 'Hamburger SV',
  'sewilla': 'Sevilla', 'fc sewilla': 'Sevilla', 'sevilla fc': 'Sevilla', 'walencja': 'Valencia', 'valencia cf': 'Valencia', 'neapol': 'Napoli', 'ssc napoli': 'Napoli', 'ssc neapol': 'Napoli',
  'as roma': 'Roma', 'lazio rzym': 'Lazio', 'ss lazio': 'Lazio', 'ac milan': 'AC Milan', 'milan': 'AC Milan',
  'sporting': 'Sporting CP', 'sporting lizbona': 'Sporting CP', 'sporting clube de portugal': 'Sporting CP', 'fc porto': 'Porto', 'sc braga': 'Braga', 'sporting braga': 'Braga',
  'manchester utd': 'Manchester United', 'man utd': 'Manchester United', 'man united': 'Manchester United', 'man city': 'Manchester City', 'spurs': 'Tottenham',
  'tottenham hotspur': 'Tottenham', 'wolves': 'Wolverhampton', 'newcastle utd': 'Newcastle United', 'west ham utd': 'West Ham United',
  'afc ajax': 'Ajax', 'ajax amsterdam': 'Ajax', 'afc ajax amsterdam': 'Ajax', 'psv eindhoven': 'PSV', 'feyenoord rotterdam': 'Feyenoord',
  'crvena zvezda': 'Red Star Belgrade', 'czerwona gwiazda belgrad': 'Red Star Belgrade', 'galatasaray sk': 'Galatasaray', 'fenerbahce sk': 'Fenerbahçe',
  // National teams
  'polska': 'Poland', 'francja': 'France', 'niemcy': 'Germany', 'hiszpania': 'Spain', 'wlochy': 'Italy', 'anglia': 'England', 'portugalia': 'Portugal',
  'holandia': 'Netherlands', 'belgia': 'Belgium', 'chorwacja': 'Croatia', 'brazylia': 'Brazil', 'argentyna': 'Argentina', 'szwecja': 'Sweden', 'norwegia': 'Norway',
  'dania': 'Denmark', 'czechy': 'Czechia', 'ukraina': 'Ukraine', 'serbia': 'Serbia', 'szkocja': 'Scotland', 'walia': 'Wales', 'turcja': 'Turkey', 'grecja': 'Greece',
  'alemanha': 'Germany', 'espanha': 'Spain', 'franca': 'France', 'italia': 'Italy', 'inglaterra': 'England', 'holanda': 'Netherlands', 'belgica': 'Belgium', 'brasil': 'Brazil',
  'suecia': 'Sweden', 'noruega': 'Norway', 'dinamarca': 'Denmark', 'escocia': 'Scotland', 'croacia': 'Croatia', 'alemania': 'Germany', 'espana': 'Spain', 'francia': 'France',
};
// Word swaps for names not in the list: "Lech Poznań" stays, "X Madryt" becomes "X Madrid".
const TEAM_WORDS = [[/\bmadryt\b/gi, 'Madrid'], [/\bmarsylia\b/gi, 'Marseille'], [/\bmonachium\b/gi, 'Munich'], [/\bmediolan\b/gi, 'Milan'], [/\bturyn\b/gi, 'Turin'],
  [/\bneapol\b/gi, 'Napoli'], [/\bsewilla\b/gi, 'Sevilla'], [/\bwalencja\b/gi, 'Valencia'], [/\blizbona\b/gi, 'Lisbon'], [/\bdonieck\b/gi, 'Donetsk'], [/\bszachtar\b/gi, 'Shakhtar'],
  [/\bałmaty\b/gi, 'Almaty'], [/\bkij[oó]w\b/gi, 'Kyiv'], [/\bhamburgo\b/gi, 'Hamburg'], [/\bmarsella\b/gi, 'Marseille'], [/\bmilão\b/gi, 'Milan'], [/\bmunique\b/gi, 'Munich'], [/\bbrema\b/gi, 'Bremen'], [/\bkolonia\b/gi, 'Köln'], [/\bmoguncja\b/gi, 'Mainz'], [/\bglasgow rangers\b/gi, 'Rangers']];
const nameKey = (t) => norm(t).replace(/ł/g, 'l').replace(/ø/g, 'o').replace(/æ/g, 'ae').replace(/ß/g, 'ss').replace(/[^\p{L}0-9 &.'-]+/gu, ' ').replace(/\s+/g, ' ').trim();
const TEAM_CACHE = new Map();
function teamName(t) {
  const raw = String(t || '').trim();
  if (TEAM_CACHE.has(raw)) return TEAM_CACHE.get(raw);
  let out = TEAM_NAMES[nameKey(raw)];
  if (!out) {
    out = raw;
    for (const [re, w] of TEAM_WORDS) out = out.replace(re, w);
    out = TEAM_NAMES[nameKey(out)] || out;
    // Tidy shouting and lower case from the guide: "BENFICA", "sl benfica".
    if (out === out.toUpperCase() && out.length > 4 || out === out.toLowerCase()) out = out.toLowerCase().replace(/(^|[\s(\-/])(\p{L})/gu, (m, a, b) => a + b.toUpperCase());
  }
  TEAM_CACHE.set(raw, out);
  return out;
}
// The identity used to compare teams: "Sporting" and "Sporting CP", "Ajax" and "AFC Ajax Amsterdam" are one.
const teamId = (t) => clubKey(nameKey(teamName(t))).replace(/[łl]/g, 'l') || nameKey(t);
const sameTeam = (a, b) => { const x = teamId(a), y = teamId(b); return x === y || (x.length >= 4 && y.length >= 4 && (x.startsWith(y) || y.startsWith(x))); };
const INDIVIDUAL = /tenis|tennis|wta|atp|itf|snooker|dart|golf|ufc|mma|boks|boxing|boxe|f1|formula|moto ?gp|motogp|nascar|indycar|szachy|chess|badminton|squash|sk[oó]ki|biathlon|ski|cycling|kolarstwo|ciclismo|athletics|lekkoatletyka|judo|wrestling|wwe|aew/i;
const matchTitle = (m) => (m.home ? `${m.home} v ${m.away}` : m.event);
const teamInitials = (t) => { const w = String(t).replace(/\b(fc|cf|sc|ac|sl|cd|ud|sv|afc|ssc|as|rc|real|club|clube|de|da|do|the)\b/gi, ' ').trim().split(/\s+/).filter(Boolean); return (w.length > 1 ? w[0][0] + w[1][0] : (w[0] || t).slice(0, 3)).toUpperCase(); };
function whenText(t) {
  const d = new Date(t), now = new Date();
  const day = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 864e5);
  const time = clock(t);
  if (day === 0) return t - Date.now() < 3600e3 && t > Date.now() ? `In ${Math.max(1, Math.round((t - Date.now()) / 60000))} min` : `Today ${time}`;
  if (day === 1) return `Tomorrow ${time}`;
  return `${d.toLocaleDateString([], { weekday: 'short' })} ${time}`;
}

/* ---------- The index ---------- */
const SPORTS = { key: '', at: 0, all: [], live: [], sug: null };
const teamRes = (teams) => teams.map((t) => ({ t, re: new RegExp(`(^|[^\\p{L}0-9])${reEsc(norm(t))}($|[^\\p{L}0-9])`, 'u') }));
const sportsReady = () => xmltv.state === 'ready';
function sportsData() {
  if (!activeSource()) return null;
  if (xmltv.state === 'idle') ensureXMLTV();
  if (xmltv.state !== 'ready') return null;
  const hidden = hiddenSet();
  const teams = myTeams();
  const key = [xmltv.progs === SPORTS.progs, S.channels.length, [...hidden].join('|'), teams.join('|'), favSet.size].join('#');
  if (SPORTS.key === key && Date.now() - SPORTS.at < 60e3) return SPORTS;
  const now = Date.now();
  // One channel per guide entry: the best version you haven't hidden.
  const byId = new Map();
  for (const c of S.channels) {
    if (c.vod || hidden.has(c.group) || !isSportCh(c)) continue;
    const id = xmltvIdFor(c);
    if (!id) continue;
    const cur = byId.get(id);
    const score = (x) => (favSet.has(x.key) ? 10 : 0) + variantScore(x.name) - (/\((b|backup)\)/i.test(x.name) ? 3 : 0);
    if (!cur || score(c) > score(cur)) byId.set(id, c);
  }
  const res = teamRes(teams);
  const slot = new Set(); // one match per channel per time slot (providers merge two feeds)
  const cands = [];
  for (const [id, ch] of byId) {
    for (const p of xmltv.progs[id] || []) {
      const [start, end, title, desc] = p;
      if (end <= now || start > now + 7 * 864e5) continue;
      const m = parseMatch(title, desc);
      if (!m) continue;
      if (m.event && !(start <= now)) continue; // events only while they're on
      const sk = ch.key + '@' + Math.round(start / 600e3);
      if (slot.has(sk)) continue;
      slot.add(sk);
      m.start = start; m.end = end; m.ch = ch; m.title = title;
      if (m.home) { m.home = teamName(m.home); m.away = teamName(m.away); }
      m.key = m.home ? teamId(m.home) + '|' + teamId(m.away) : norm(m.event) + '|' + ch.key;
      m.solo = m.home ? INDIVIDUAL.test(m.comp + ' ' + ch.name + ' ' + ch.group) || /\//.test(m.home + m.away) : false;
      const n = norm(title);
      m.mine = m.home ? teams.filter((t) => sameTeam(t, m.home) || sameTeam(t, m.away)) : res.filter((r) => r.re.test(n)).map((r) => r.t);
      cands.push(m);
    }
  }
  // Event channels: no guide, the fixture is in the channel's name.
  for (const ch of S.channels) {
    if (ch.vod || hidden.has(ch.group) || !isSportCh(ch) || xmltvIdFor(ch)) continue;
    const m = nameFixture(ch, now);
    if (!m || m.end <= now) continue;
    m.ch = ch; m.title = ch.name;
    if (m.home) { m.home = teamName(m.home); m.away = teamName(m.away); }
    m.key = m.home ? teamId(m.home) + '|' + teamId(m.away) : norm(m.event) + '|' + ch.key;
    m.solo = m.home ? INDIVIDUAL.test(m.comp + ' ' + ch.name + ' ' + ch.group) || /\//.test(m.home + m.away) : false;
    const n = norm(ch.name);
    m.mine = m.home ? teams.filter((t) => sameTeam(t, m.home) || sameTeam(t, m.away)) : res.filter((r) => r.re.test(n)).map((r) => r.t);
    cands.push(m);
  }
  // One entry per match. Later airings within 30 hours are re-runs; a listing flagged live wins,
  // then a favorite channel, then the earliest.
  const pref = (m) => (m.live ? 0 : 2) + (favSet.has(m.ch.key) ? 0 : 1);
  cands.sort((a, b) => pref(a) - pref(b) || a.start - b.start);
  const seen = new Map();
  const all = [];
  for (const m of cands) {
    const dupe = (seen.get(m.key) || []).find((x) => Math.abs(x.start - m.start) < 30 * 3600e3);
    if (dupe) { if (Math.abs(dupe.start - m.start) < 15 * 60e3) (dupe.alts ||= []).push(m.ch); continue; }
    seen.set(m.key, [...(seen.get(m.key) || []), m]);
    all.push(m);
  }
  all.sort((a, b) => a.start - b.start);
  // Your teams first, then games between two sides, then listings the guide marks as live, then your favorite channels.
  const rank = (m) => (m.mine.length ? 0 : 16) + (m.home ? 0 : 8) + (m.untimed ? 4 : 0) + (m.live ? 0 : 2) + (favSet.has(m.ch.key) ? 0 : 1);
  const live = all.filter((m) => m.start <= now && m.end > now).sort((a, b) => rank(a) - rank(b) || b.start - a.start);
  Object.assign(SPORTS, { key, at: now, progs: xmltv.progs, all, live, sug: null });
  return SPORTS;
}
// For the rail and the guide.
const liveSportsChannels = () => { const d = sportsData(); return d ? firstPerChannel(d.live.map((m) => m.ch)) : []; };
const teamMatches = () => { const d = sportsData(); const now = Date.now(); return d ? d.all.filter((m) => m.mine.length && m.home && m.end > now) : []; };
function teamLiveChannel() { const d = sportsData(); const m = d && d.live.find((x) => x.mine.length); return m ? m.ch : null; }
// Team names seen in the guide this week, most frequent first.
function teamSuggestions(all) {
  const d = sportsData();
  if (!d) return [];
  if (!all && d.sug) return d.sug;
  // One entry per team, named the way most listings name it; team sports only, live and soon first.
  const by = new Map();
  const now = Date.now();
  for (const m of d.all) {
    if (!m.home || m.solo) continue;
    for (const t of [m.home, m.away]) {
      const id = teamId(t);
      if (!id || id.length < 2) continue;
      let e = by.get(id);
      if (!e) e = [...by.values()].find((x) => sameTeam(x.first, t));
      if (!e) by.set(id, (e = { id, first: t, names: new Map(), c: 0, next: Infinity, live: false, comp: '' }));
      e.names.set(t, (e.names.get(t) || 0) + 1);
      e.c++;
      if (m.start < e.next) { e.next = m.start; e.comp = m.comp; e.m = m; }
      if (m.start <= now && m.end > now) e.live = true;
    }
  }
  const list = [...by.values()].map((e) => ({ ...e, t: [...e.names].sort((a, b) => b[1] - a[1] || a[0].length - b[0].length)[0][0] }));
  const score = (e) => e.c * 2 + (e.live ? 6 : 0) + (e.next - now < 864e5 ? 3 : 0);
  list.sort((a, b) => score(b) - score(a));
  d.sugFull = list;
  d.sug = list.map((e) => e.t);
  return all ? list : d.sug;
}

/* ---------- Painting ---------- */
const pctOf = (m) => Math.min(100, Math.max(0, ((Date.now() - m.start) / (m.end - m.start)) * 100));
function chLogo(c, cls = '') {
  const chain = logoChain(c);
  return chain[0] ? `<img class="${cls}" src="${esc(imgUrl(chain[0]))}" alt="" loading="lazy" onerror="this.remove()">` : '';
}
const teamBadge = (t) => `<i class="tbadge" style="--h:${hue(norm(t))}">${esc(teamInitials(t))}</i>`;

/* ---------- Team crests ---------- */
// Looked up by the local server (TheSportsDB), a few a minute, cached for good. Initials until then.
const BADGE = new Map();
let badgeTimer = null, badgeRetry = 0;
function crestHTML(t, cls = '') {
  const u = BADGE.get(norm(t));
  return `<span class="crest ${cls}" data-crest="${esc(t)}" style="--h:${hue(norm(t))}">${u ? `<img src="${esc(imgUrl(u + '/small'))}" alt="" onerror="this.remove()">` : `<i>${esc(teamInitials(t))}</i>`}</span>`;
}
function requestCrests(delay = 60) {
  clearTimeout(badgeTimer);
  badgeTimer = setTimeout(async () => {
    const names = [...new Set($$('[data-crest]').map((el) => el.dataset.crest).filter((n) => !BADGE.has(norm(n))))];
    if (!names.length) return;
    let r = null;
    try { r = await (await fetch('/api/badges', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ names }) })).json(); } catch { return; }
    for (const [n, u] of Object.entries(r.badges || {})) BADGE.set(norm(n), u || null);
    $$('[data-crest]').forEach((el) => {
      const u = BADGE.get(norm(el.dataset.crest));
      if (u && !el.querySelector('img')) el.innerHTML = `<img src="${esc(imgUrl(u + '/small'))}" alt="" onerror="this.remove()">`;
    });
    // The server is still looking some up: ask again shortly.
    if (r.pending && badgeRetry++ < 60) requestCrests(15000);
  }, delay);
}

/* ---------- Live matches as hero slides ---------- */
function sportSlides() {
  const p = homePrefs();
  const d = p.heroSports ? sportsData() : null;
  if (!d) return [];
  return d.live.filter((m) => m.home).slice(0, 3).map((m) => ({ sport: true, key: 'sport:' + m.key, name: matchTitle(m), m }));
}
function sportSlideHTML(s) {
  const m = s.m, now = Date.now();
  const h1 = hue(norm(m.home)), h2 = hue(norm(m.away));
  return `
    <div class="sf-media"><div class="sp-stage" style="--h1:${h1};--h2:${h2}"></div></div>
    <div class="sp-art" aria-hidden="true">${crestHTML(m.home, 'xl')}<span class="sp-vs">v</span>${crestHTML(m.away, 'xl')}</div>
    <div class="sf-shade sp-shade"></div>
    <div class="sf-body sp-body">
      <div class="sf-kicker"><span class="sp-live"><i class="live-dot"></i>Live</span><span>${esc(m.comp || 'Live sport')}</span>${m.mine.length ? `<span class="sp-mine">${I('star', 'fill')}Your team</span>` : ''}</div>
      <h1 class="sp-title"><span>${esc(m.home)}</span><em>v</em><span>${esc(m.away)}</span></h1>
      <div class="sf-meta sp-meta"><span class="sp-ch">${chLogo(m.ch)}<span>${esc(cleanName(m.ch.name))}</span></span><span class="sp-left">${leftText(m.end - now)}</span></div>
      <div class="sp-prog"><i style="width:${pctOf(m).toFixed(1)}%"></i></div>
      <div class="sf-actions">
        <button class="btn light" type="button" data-match="${esc(m.ch.key)}" data-live="1">${I('play')}Watch live</button>
        <button class="btn glass" type="button" data-act="sports-all">All live sports</button>
      </div>
    </div>`;
}
// The guide came in, or a minute passed: put the matches on now into the carousel.
function spotRefreshSports() {
  if (!$('#spot') || !SPOT.films) return;
  const sp = sportSlides();
  const cur = SPOT.top && SPOT.top[SPOT.i];
  const next = [...sp, ...SPOT.films];
  const sig = (l) => l.map((x) => x.key).join('|');
  if (SPOT.top && sig(next) === sig(SPOT.top)) return;
  SPOT.top = next;
  const at = cur ? next.findIndex((x) => x.key === cur.key) : 0;
  SPOT.i = at < 0 ? 0 : at;
  if (!cur || cur.sport || at < 0) paintSpot(next);
  else { const dots = $('#spot .sf-dots'); if (dots) dots.outerHTML = spotDotsHTML(next); }
}

// The rows at the top of Home: my teams, then everything live.
function paintSportRows() {
  const box = $('#sportRows');
  if (!box) return;
  const p = homePrefs();
  const d = sportsData();
  if (!d) { box.innerHTML = ''; return; }
  const now = Date.now();
  const mine = p.teamsRow ? d.all.filter((m) => m.mine.length && m.home && m.end > now).slice(0, 20) : [];
  const live = p.sportsRow ? d.live : [];
  const rowHTML = (id, title, list, sub) => list.length ? `<div class="srow" data-id="${id}">
      <div class="row-head"><h2 data-net="0">${title}</h2><span class="count mono">${fmt(list.length)}</span>${sub || ''}</div>
      <div class="mtrack">${list.map(mtHTML).join('')}</div>
    </div>` : '';
  const teamsEmpty = p.teamsRow && !myTeams().length && d.all.some((m) => m.home)
    ? `<div class="srow" data-id="teams-cta"><button class="teams-cta" type="button" data-act="customize" data-tab="teams">${I('star')}<span><b>Follow your teams</b><small>See their matches here and get a heads-up before kick-off.</small></span>${I('chevRight')}</button></div>` : '';
  box.innerHTML = rowHTML('teams', 'My teams', mine, `<button class="see" type="button" data-act="customize" data-tab="teams">Edit${I('chevRight')}</button>`) + teamsEmpty
    + rowHTML('sports', '<i class="live-dot"></i>Live sports', live, `<button class="see" type="button" data-act="sports-all">See all${I('chevRight')}</button>`);
  requestCrests();
}
function mtHTML(m) {
  const now = Date.now();
  const on = m.start <= now;
  const day = whenText(m.start).startsWith('In ') ? 'Today' : whenText(m.start).split(' ')[0];
  return `<button class="mt${on ? ' on-air' : ''}${m.mine.length ? ' mine' : ''}" type="button" data-match="${esc(m.ch.key)}" data-mk="${esc(m.key)}" data-live="${on ? 1 : 0}" data-when="${esc(whenText(m.start))}" title="${esc(m.title)}">
    <span class="mt-top"><span class="mt-comp">${esc(m.comp || cleanName(m.ch.name))}</span>${on ? '<span class="mt-live"><i class="live-dot"></i>Live</span>' : ''}</span>
    ${m.home ? `<span class="mt-face">
      <span class="mt-side">${crestHTML(m.home)}<b>${esc(m.home)}</b></span>
      <span class="mt-mid">${on ? '<em>v</em>' : `<em class="mt-ko">${esc(clock(m.start))}</em><small>${esc(day)}</small>`}</span>
      <span class="mt-side">${crestHTML(m.away)}<b>${esc(m.away)}</b></span>
    </span>` : `<span class="mt-pic">${chLogo(m.ch) || `<i style="--h:${hue(norm(m.ch.name))}">${esc(teamInitials(cleanName(m.ch.name)))}</i>`}</span><span class="mt-event">${esc(m.event)}</span>`}
    <span class="mt-foot"><span class="mt-ch">${m.home ? chLogo(m.ch) : ''}<span>${esc(m.slot ? cleanName(m.ch.name.replace(SLOT_RE, '$1')) : cleanName(m.ch.name))}</span></span>${on ? `<span class="mt-left">${esc(m.untimed ? 'Today' : m.slot ? clock(m.start) : leftText(m.end - now))}</span>` : ''}</span>
    ${on && !m.slot ? `<i class="mt-bar"><b style="width:${pctOf(m).toFixed(1)}%"></b></i>` : ''}
  </button>`;
}
function refreshSports() {
  if (S.page === 'home') { paintSportRows(); spotRefreshSports(); }
  else if (S.page === 'channels' && S.chip === '@sports') computeGrid();
}

/* ---------- Alerts ---------- */
function checkTeamAlerts() {
  if (!myTeams().length || store.get('teamAlerts', true) === false) return;
  const d = sportsData();
  if (!d) return;
  const now = Date.now();
  const sent = LS.get('teamSent', {});
  for (const k in sent) if (now - sent[k] > 3 * 864e5) delete sent[k];
  for (const m of d.all) {
    if (!m.mine.length || !m.home) continue;
    if (m.start - now > 10 * 60e3 || m.end <= now) continue;
    // A slot with no time has no fixed start (it counts from now on every rebuild): one alert a day for those.
    const k = `${PID}:${m.key}@${m.untimed ? new Date(now).toDateString() : Math.round(m.start / 60e3)}`;
    if (sent[k]) continue;
    sent[k] = now;
    alertMatch(m);
  }
  LS.set('teamSent', sent);
}
function alertMatch(m) {
  const now = Date.now();
  const when = m.start <= now ? 'Live now' : `Starts in ${Math.max(1, Math.round((m.start - now) / 60000))} min`;
  const ch = cleanName(m.ch.name);
  const el = document.createElement('div');
  el.className = 'toast team-toast';
  el.innerHTML = `<span class="tt-badges">${crestHTML(m.home, 'sm')}${crestHTML(m.away, 'sm')}</span><span class="tt-text"><b>${esc(matchTitle(m))}</b><small>${esc(when)} on ${esc(ch)}</small></span><button class="btn sm light" type="button" data-match="${esc(m.ch.key)}" data-live="1">${I('play')}Watch</button><button class="tt-x" type="button" aria-label="Dismiss">${I('x')}</button>`;
  const box = $('#toasts');
  box.appendChild(el);
  requestCrests();
  const bye = () => { el.classList.add('out'); setTimeout(() => el.remove(), 300); };
  el.querySelector('.tt-x').addEventListener('click', bye);
  el.querySelector('[data-match]').addEventListener('click', bye);
  setTimeout(bye, 20000);
  try {
    if ('Notification' in window && Notification.permission === 'granted' && (document.hidden || !document.hasFocus())) {
      const n = new Notification(matchTitle(m), { body: `${when} on ${ch}`, tag: m.key, silent: false });
      n.onclick = () => { window.focus(); watchMatch(m.ch.key); n.close(); };
    }
  } catch {}
}

function watchMatch(key, live = true, when = '') {
  const ch = S.byKey.get(key);
  if (!ch) return;
  if (!live) toast(`Kick-off ${when.toLowerCase().startsWith('in ') ? when.toLowerCase() : when} on ${cleanName(ch.name)}. Tuning in now.`);
  tune(ch, { list: liveSportsChannels() });
  setMode('watch');
}

document.addEventListener('click', (e) => {
  const m = e.target.closest('[data-match]');
  if (m) { e.stopPropagation(); return watchMatch(m.dataset.match, m.dataset.live === '1', m.dataset.when || ''); }
  if (e.target.closest('[data-act="sports-all"]')) { e.stopPropagation(); goPage('channels', { chip: '@sports' }); }
}, true);

setInterval(() => { refreshSports(); checkTeamAlerts(); }, 60e3);
// First look once the guide is in.
(function waitGuide() {
  if (sportsReady()) { refreshSports(); checkTeamAlerts(); return; }
  setTimeout(waitGuide, 3000);
})();
