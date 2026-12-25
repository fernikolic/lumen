/* =========================================================
   Audio tracks: pick the language when a film, episode or channel carries more than one.
   Three places can list them, depending on how the picture is playing:
   - the TV app's own player (Media3), through native.js;
   - hls.js, for HLS streams with alternate audio;
   - Safari's <video>, which lists the tracks of MP4 files and native HLS.
   Chrome can't switch the audio inside an MP4/MKV file, so there the menu simply doesn't show it.
   The last language picked is remembered per profile and chosen by itself next time.
   ========================================================= */
const AUD_639 = { eng: 'en', spa: 'es', nor: 'no', nob: 'nb', nno: 'nn', fre: 'fr', fra: 'fr', ger: 'de', deu: 'de', ita: 'it', por: 'pt', cat: 'ca', dut: 'nl', nld: 'nl', swe: 'sv', dan: 'da', fin: 'fi', pol: 'pl', tur: 'tr', ara: 'ar', rus: 'ru', jpn: 'ja', kor: 'ko', chi: 'zh', zho: 'zh', hin: 'hi', gre: 'el', ell: 'el', heb: 'he', hun: 'hu', cze: 'cs', ces: 'cs', rum: 'ro', ron: 'ro', ukr: 'uk', srp: 'sr', hrv: 'hr', bul: 'bg', tha: 'th', vie: 'vi', ind: 'id', may: 'ms', msa: 'ms', baq: 'eu', eus: 'eu', glg: 'gl', isl: 'is', per: 'fa', fas: 'fa' };
const audLang = (l) => { l = String(l || '').toLowerCase().split(/[-_]/)[0]; return AUD_639[l] || (l.length === 2 ? l : ''); };
let audNames;
function audLangName(l) {
  const c = audLang(l);
  if (!c) return '';
  try { audNames ||= new Intl.DisplayNames(['en'], { type: 'language' }); return audNames.of(c) || c; } catch { return c; }
}
const audCh = (n) => (n >= 8 ? ' · 7.1' : n >= 6 ? ' · 5.1' : '');

// The tracks of whatever is playing now: [{ id, lang, label, on }].
function audioTracks() {
  let raw = [];
  if (window.nativeAudio) raw = nativeAudio.list().map((t) => ({ id: t.id, lang: t.lang, label: t.label, on: t.on, ch: t.ch }));
  else if (engine && engine.hls) raw = (engine.hls.audioTracks || []).map((t, i) => ({ id: i, lang: t.lang, label: t.name, on: engine.hls.audioTrack === i, ch: parseInt(t.channels, 10) || 0 }));
  else if (video.audioTracks) raw = [...video.audioTracks].map((t) => ({ id: t.id, lang: t.language, label: t.label, on: t.enabled }));
  return raw.map((t, i) => {
    const name = audLangName(t.lang);
    // Providers label tracks well ("English 5.1") or not at all ("und", "Track 2"). Prefer the language.
    const label = t.label && !/^(und|track ?\d+|audio ?\d*|stereo|default)$/i.test(t.label) ? t.label : name || `Track ${i + 1}`;
    return { ...t, label: label + (t.ch && !/5\.1|7\.1/.test(label) ? audCh(t.ch) : '') };
  });
}
function setAudioTrack(t, remember = true) {
  if (window.nativeAudio) nativeAudio.set(t.id);
  else if (engine && engine.hls) engine.hls.audioTrack = t.id;
  else if (video.audioTracks) for (const x of video.audioTracks) x.enabled = x.id === t.id;
  if (remember && audLang(t.lang)) { S.prefs.audioLang = audLang(t.lang); store.set('prefs', S.prefs); }
}
// New tracks: switch to the profile's language when the stream has it and isn't already on it.
let audAutoFor = '';
function audioAuto() {
  const want = S.prefs.audioLang, c = S.current;
  if (!want || !c) return;
  const list = audioTracks();
  if (list.length < 2) return;
  const key = c.key + '|' + list.length;
  if (audAutoFor === key) return;
  audAutoFor = key;
  const cur = list.find((t) => t.on);
  if (cur && audLang(cur.lang) === want) return;
  const hit = list.find((t) => audLang(t.lang) === want);
  if (hit) setAudioTrack(hit, false);
}
video.addEventListener('lumen-tracks', audioAuto);
video.addEventListener('loadedmetadata', () => setTimeout(audioAuto, 300));
if (video.audioTracks && video.audioTracks.addEventListener) video.audioTracks.addEventListener('addtrack', () => setTimeout(audioAuto, 0));
