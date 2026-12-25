/* =========================================================
   Skip intro. IPTV files carry no intro markers, so Lumen learns them per series, from you:
   - Before it knows a series, "Skip intro" shows in the first five minutes of an episode and jumps 85s.
     Seek with ←/→ in the next 25 seconds to land exactly where the episode starts, and that's kept.
   - Skipping ahead yourself (30s to 2.5 min, early in an episode) teaches it the same way.
   - Once it knows, the button shows only while the intro plays, in every episode of that series.
   The timings belong to the household, so every profile benefits.
   ========================================================= */
HOUSE.add('intros');
const INTRO = { learn: null, done: '', lastT: 0, lastKey: '' };
const INTRO_JUMP = 85, INTRO_EARLY = 300, REFINE_MS = 25000;
const introMarks = () => store.get('intros', {});
const introMark = (c) => (c && c.kind === 'episode' ? introMarks()[c.seriesKey] : null);
function keepIntro(c, from, to) {
  if (!c || !(to > from)) return;
  store.set('intros', { ...introMarks(), [c.seriesKey]: { from: Math.round(from), to: Math.round(to) } });
}
function introWindow(c) {
  const m = introMark(c);
  return m ? [Math.max(0, m.from - 2), m.to - 3] : [8, INTRO_EARLY];
}
function introVisible() { const b = $('#wSkip'); return !!b && !b.hidden; }
function paintSkip() {
  const b = $('#wSkip');
  if (!b) return;
  const c = S.current, t = video.currentTime;
  let show = false;
  if (c && c.kind === 'episode' && S.mode === 'watch' && playerState === 'playing' && INTRO.done !== c.key) {
    const [a, z] = introWindow(c);
    show = t >= a && t < z;
  }
  if (b.hidden === show) b.hidden = !show;
}
function skipIntro() {
  const c = S.current;
  if (!c || c.kind !== 'episode') return;
  const m = introMark(c), t = video.currentTime;
  const to = m ? m.to : t + INTRO_JUMP;
  INTRO.done = c.key;
  INTRO.learn = { key: c.key, from: m ? m.from : t, at: Date.now() };
  if (!m) keepIntro(c, t, to);
  video.currentTime = Math.min(to, (video.duration || to + 1) - 1);
  paintSkip();
  if (typeof paintSeek === 'function') paintSeek();
  if (!m) toast('Not quite right? Use ← → to land where the episode starts. Lumen remembers it for this show.');
}

// Jumps show up as a gap between two timeupdates; that covers the seek bar, the arrow keys and the
// TV remote alike (the TV app's player sends no seek events).
video.addEventListener('timeupdate', () => {
  const c = S.current;
  if (!c || c.kind !== 'episode') { INTRO.lastT = 0; return; }
  const t = video.currentTime;
  if (INTRO.lastKey !== c.key) { INTRO.lastKey = c.key; INTRO.lastT = t; INTRO.learn = null; paintSkip(); return; }
  const from = INTRO.lastT, jump = t - from;
  INTRO.lastT = t;
  if (Math.abs(jump) > 3 && from > 1) {
    const L = INTRO.learn;
    if (L && L.key === c.key && Date.now() - L.at < REFINE_MS) { keepIntro(c, L.from, t); L.at = Date.now(); }
    else if (!introMark(c) && from < INTRO_EARLY + 60 && jump >= 30 && jump <= 150) {
      keepIntro(c, from, t);
      INTRO.done = c.key;
      INTRO.learn = { key: c.key, from, at: Date.now() };
    }
  }
  paintSkip();
});
video.addEventListener('loadedmetadata', () => { INTRO.lastKey = ''; paintSkip(); });
document.addEventListener('click', (e) => { if (e.target.closest('#wSkip')) { e.stopPropagation(); skipIntro(); } }, true);
// Enter skips while the button is up (the TV remote's Select does the same, see tv.js).
document.addEventListener('keydown', (e) => {
  if (e.key !== 'Enter' || S.mode !== 'watch' || !introVisible() || e.metaKey || e.ctrlKey) return;
  if (typeof epsPanelOpen === 'function' && epsPanelOpen()) return;
  if (document.activeElement && document.activeElement.closest && document.activeElement.closest('.watch-ui button, .menu')) return;
  e.preventDefault(); e.stopImmediatePropagation();
  skipIntro();
}, true);
