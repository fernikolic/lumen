/* =========================================================
   Native playback bridge (Android TV / Fire TV app only).
   Inside the app, window.LumenNative exists and video plays in Android's own player (Media3),
   underneath a transparent page. The <video> element keeps working as the app's event bus:
   its properties read from the native player and native events are re-dispatched on it,
   so the rest of Lumen doesn't know the difference.
   ========================================================= */
(() => {
  if (!window.LumenNative) return;
  document.documentElement.classList.add('native');
  const video = document.getElementById('video');
  const N = { paused: true, t: 0, d: NaN, live: true, vol: 1, muted: false, w: 0, h: 0, buf: 0, rate: 1 };
  const ranges = (a, b) => ({ length: b > a ? 1 : 0, start: () => a, end: () => b });
  const def = (k, get, set) => Object.defineProperty(video, k, { configurable: true, get, set });
  def('paused', () => N.paused);
  def('currentTime', () => N.t, (v) => { N.t = Number(v) || 0; LumenNative.seek(Math.round(N.t * 1000)); });
  def('duration', () => (N.live ? Infinity : N.d));
  def('buffered', () => ranges(0, N.buf));
  def('seekable', () => (N.live ? ranges(0, 0) : ranges(0, N.d || 0)));
  def('volume', () => N.vol, (v) => { N.vol = Math.max(0, Math.min(1, Number(v))); LumenNative.setVolume(N.muted ? 0 : N.vol); video.dispatchEvent(new Event('volumechange')); });
  def('muted', () => N.muted, (v) => { N.muted = !!v; LumenNative.setVolume(N.muted ? 0 : N.vol); video.dispatchEvent(new Event('volumechange')); });
  def('videoWidth', () => N.w);
  def('videoHeight', () => N.h);
  def('src', () => '', () => {});
  video.play = () => { LumenNative.resume(); return Promise.resolve(); };
  video.pause = () => LumenNative.pause();
  video.load = () => {};
  video.requestPictureInPicture = () => Promise.reject(new Error('Not on TV'));

  // Kotlin calls this with each player event.
  window.__lumenNative = (type, d = {}) => {
    if ('t' in d) N.t = d.t;
    if ('d' in d) N.d = d.d;
    if ('live' in d) N.live = d.live;
    if ('buf' in d) N.buf = d.buf;
    if ('w' in d) { N.w = d.w; N.h = d.h; }
    if (type === 'playing' || type === 'play') N.paused = false;
    if (type === 'pause' || type === 'ended' || type === 'error') N.paused = true;
    if (type === 'error') { video.dispatchEvent(new CustomEvent('lumen-error', { detail: d })); return; }
    if (type === 'tracks') { N.audio = d.audio || []; video.dispatchEvent(new Event('lumen-tracks')); return; }
    video.dispatchEvent(new Event(type));
    if (type === 'timeupdate') paintSubs();
  };
  // Remote keys Android doesn't turn into web keys (Back, Menu, media keys) arrive here.
  window.__lumenKey = (key, code) => {
    const t = document.activeElement || document.body;
    t.dispatchEvent(new KeyboardEvent('keydown', { key, keyCode: code, bubbles: true, cancelable: true }));
  };

  // Audio tracks (audio.js). Older installs of the app can't switch them, so they list none.
  N.audio = [];
  if (typeof LumenNative.setAudio === 'function') window.nativeAudio = { list: () => N.audio, set: (id) => LumenNative.setAudio(String(id)) };

  // Engine used by app.js's startEngine() inside the app.
  window.nativeEngine = (a, onFail) => {
    const onErr = (e) => {
      const d = e.detail || {};
      if (d.code) onFail(httpMsg(d.code));
      else onFail(d.msg || 'This stream could not be played');
    };
    video.addEventListener('lumen-error', onErr);
    N.paused = true; N.t = 0; N.d = NaN; N.live = !a.vod; N.buf = 0; N.audio = [];
    LumenNative.load(JSON.stringify({ url: a.url, type: a.type, vod: !!a.vod }));
    syncRect(true);
    return { type: 'Native', destroy: () => { video.removeEventListener('lumen-error', onErr); LumenNative.stop(); } };
  };

  // Keep the native picture exactly where the page's video sits: hero, full screen or mini player.
  const scrEl = document.getElementById('screen');
  let last = '', animUntil = 0;
  function syncRect(force) {
    const r = scrEl.getBoundingClientRect();
    const st = getComputedStyle(scrEl);
    const shown = scrEl.dataset.state === 'playing' || scrEl.dataset.state === 'loading';
    const visible = shown && Number(st.opacity) > 0.05 && st.visibility !== 'hidden' && r.width > 2;
    const fit = scrEl.dataset.mode === 'watch' ? 'fit' : 'zoom';
    const key = [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height), visible, fit, innerWidth].join(',');
    if (force || key !== last) {
      last = key; LumenNative.setRect(r.left, r.top, r.width, r.height, innerWidth, visible, fit);
      const st = document.documentElement.style;
      st.setProperty('--vx', r.left + 'px'); st.setProperty('--vy', r.top + 'px'); st.setProperty('--vw', r.width + 'px'); st.setProperty('--vh', r.height + 'px');
    }
  }
  // Lets the page background step aside while a video plays (old WebViews have no :has()).
  const syncPlaying = () => document.body.classList.toggle('np-playing', scrEl.dataset.state === 'playing');
  new MutationObserver(syncPlaying).observe(scrEl, { attributes: true, attributeFilter: ['data-state'] });
  syncPlaying();
  const loop = () => { syncRect(); if (performance.now() < animUntil) requestAnimationFrame(loop); };
  const animate = () => { animUntil = performance.now() + 900; requestAnimationFrame(loop); };
  new MutationObserver(animate).observe(scrEl, { attributes: true, attributeFilter: ['data-mode', 'data-state', 'style', 'class'] });
  addEventListener('resize', animate);
  document.addEventListener('scroll', animate, true);
  setInterval(syncRect, 1000);

  // Subtitles Lumen loaded (.srt files, OpenSubtitles) are drawn over the native picture.
  const box = document.createElement('div');
  box.id = 'nativeSubs';
  scrEl.appendChild(box);
  let shownText = '';
  function paintSubs() {
    const S2 = window.SUB;
    let txt = '';
    if (S2 && S2.track && S2.track.mode === 'showing' && S2.cues.length) {
      const t = N.t - S2.offset;
      const c = S2.cues.find((x) => x.s <= t && x.e >= t);
      if (c) txt = c.t;
    }
    if (txt !== shownText) {
      shownText = txt;
      box.innerHTML = txt ? `<span>${txt.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/&lt;(\/?[ibu])&gt;/g, '<$1>').replace(/\n/g, '<br>')}</span>` : '';
    }
  }
})();
