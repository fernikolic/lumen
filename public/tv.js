/* =========================================================
   TV mode: everything works from a remote with arrows, Select, Back, Menu and Play/Pause.
   On by default inside the Android TV / Fire TV app; add ?tv to the URL to try it in a browser.
   Arrows move focus to the nearest control in that direction, on whatever layer is on top
   (menu, dialog, trailer, profile picker, detail page, player controls, then the page itself).
   ========================================================= */
const TV = {
  on: /[?&]tv\b/.test(location.search) || !!window.LumenNative,
  controls: false, // focus is inside the player controls
  exitArmed: 0,
  mark: null,           // what had focus on the page, described so it can be found again after a redraw
  rows: new WeakMap(),  // row -> the tile last focused in it
  touched: false,       // a key was pressed since this page opened
  page: '',
  tries: 0,
  lastMove: 0,
};
if (TV.on) {
  document.body.classList.add('tv');
  // Focus scrolls the page smoothly; on a TV that must not close the menu that just opened.
  addEventListener('DOMContentLoaded', () => page.removeEventListener('scroll', closeMenu));
}

const FOCUSABLE = 'button:not([disabled]), a[href], input:not([type="hidden"]), [tabindex]:not([tabindex="-1"]), .tile, .stile, .ptile, .g-prog, .g-ch, .sub-row, .pal-item';
// The hero's slide dots are not stops: Left and Right at the ends of its buttons change slide.
const SKIP = '.tile-more, [data-mscroll], .modal-close, .backdrop, .nav-ind, #wVol, .sfq';
// Lines of things that scroll sideways. Left and Right never leave one.
const ROWISH = '.track, .mtrack, .chips, .drow';

function tvLayer() {
  if (typeof menuEl !== 'undefined' && menuEl) return menuEl;
  if (typeof modal !== 'undefined' && modal) return document.getElementById('modalRoot');
  const tr = document.getElementById('trailer'); if (tr) return tr;
  const br = document.querySelector('#mGenres.open .shelf-index'); if (br) return br; // the Browse list on Films and Series
  const pv = document.getElementById('person'); if (pv && pv.classList.contains('open')) return pv;
  if (document.body.classList.contains('picking')) return document.getElementById('profiles');
  const d = document.getElementById('detail'); if (d && d.classList.contains('open') && S.mode !== 'watch') return d;
  if (S.mode === 'watch') { const sp = document.getElementById('wSubsPanel'); if (sp && !sp.hidden) return sp; const ep = document.getElementById('wEpsPanel'); if (ep && !ep.hidden) return ep; return TV.controls ? document.querySelector('.watch-ui') : null; }
  return null; // the page and the top bar
}
function visible(el) {
  if (el.closest(SKIP)) return false;
  const r = el.getBoundingClientRect();
  if (r.width < 2 || r.height < 2 || r.bottom < -innerHeight || r.top > innerHeight * 2 || r.right < -innerWidth || r.left > innerWidth * 2) return false;
  const cs = getComputedStyle(el);
  return cs.visibility !== 'hidden' && Number(cs.opacity) > 0.05 && !el.closest('[hidden], .hidden');
}
function candidates(layer) {
  const roots = layer ? [layer] : [document.getElementById('topbar'), document.getElementById('view')].filter(Boolean);
  const out = [];
  // In the player, only what is actually on screen (the strip scrolls; tiles past the edge come in as focus reaches them).
  const onScreen = (el) => { if (!layer || !layer.classList.contains('watch-ui')) return true; const r = el.getBoundingClientRect(); return r.right > 0 && r.left < innerWidth; };
  for (const root of roots) for (const el of root.querySelectorAll(FOCUSABLE)) if (visible(el) && onScreen(el)) out.push(el);
  // Inside a tile, the tile itself is the stop, not the buttons drawn on it.
  return out.filter((el) => !(el.parentElement && el.parentElement.closest('.tile, .ptile, .stile, .g-prog')));
}
function tvFocus(el, layer) {
  if (!el) return false;
  if (el.tabIndex < 0 && !el.hasAttribute('tabindex')) el.tabIndex = -1;
  let shift = null;
  const was = document.activeElement;
  if (!layer && (el.closest('.track') || el.closest('#view')) && typeof focusTile === 'function') { focusTile(el); shift = focusShift; }
  else {
    el.focus({ preventScroll: true });
    if (layer && layer.id === 'detail' && el.closest('.dh, .dsec')) shift = tvDetailScroll(el, layer);
    else el.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'smooth' });
  }
  // Where a move scrolls nothing (a short row, a grid), the ivory edge and amber glow travel from the old tile to the new.
  if (shift && !shift.x && !shift.y && was && was !== el && was.isConnected && (!layer || layer.id === 'detail') && ringFits(was) && ringFits(el)) ringSlide(was, el); else ringHide();
  const tile = el.matches('.tile, .ptile');
  // A tile keeps its lift while a menu is open on it; once focus moves on along the page, it lets go.
  if (tile || !layer) $$('.kfocus').forEach((x) => x !== el && x.classList.remove('kfocus'));
  if (tile) el.classList.add('kfocus');
  const line = el.closest(ROWISH);
  if (line) TV.rows.set(line, el);
  if (!layer) tvMark(el);
  // Said here as well as on focusin: a window that is not in front moves focus without sending the event.
  if (!layer) bbFollow(el);
  if (!layer && typeof channelPreview === 'function' && el.matches('.lt-page .tile')) channelPreview(el.dataset.key);
  barSync();
  return true;
}
// A title's page: the hero shows whole, a section comes to the middle of the screen, and along a row the focused card
// keeps to the left edge while the row slides under it.
function tvDetailScroll(el, d) {
  const shift = { x: 0, y: 0 };
  if (el.closest('.dh')) { d.scrollTo({ top: 0, behavior: 'smooth' }); return shift; }
  const sec = el.closest('.dsec');
  shift.y = scrollGoal(d, 'y', sec.offsetTop - Math.max(40, (d.clientHeight - sec.offsetHeight) / 2));
  const row = el.closest('.drow');
  if (row) shift.x = scrollGoal(row, 'x', el.offsetLeft - (parseFloat(getComputedStyle(row).paddingLeft) || 0));
  return shift;
}
// Describe the focused control by what it is (its row and its key), so the same one can be found after the view is redrawn.
const rowTitle = (el) => { const row = el.closest('.row, .srow, .sport-rows'); const h = row && row.querySelector('h2'); return h ? h.textContent.trim() : ''; };
function tvMark(el) {
  const d = el.dataset;
  const q = (v) => String(v).replace(/["\\]/g, '\\$&');
  const sel = el.id ? '#' + CSS.escape(el.id)
    : d.key ? `[data-key="${q(d.key)}"]`
    : d.mkey ? `[data-mkey="${q(d.mkey)}"]`
    : d.page ? `#nav [data-page="${q(d.page)}"]`
    : d.act ? `#view [data-act="${q(d.act)}"]`
    : null;
  TV.mark = { page: S.page, row: rowTitle(el), sel };
}
function tvFindMark() {
  const m = TV.mark;
  if (!m || m.page !== S.page || !m.sel) return null;
  const all = [...document.querySelectorAll(m.sel)].filter(visible);
  return all.find((el) => rowTitle(el) === m.row) || all[0] || null;
}
// Where focus starts on a page: the hero's Play at the top, otherwise the first thing on screen.
function tvStart() {
  const hero = document.querySelector('#view .m-hero .btn.light');
  if (page.scrollTop < 40 && hero && visible(hero)) return hero;
  const list = candidates(null).filter((el) => el.closest('#view'));
  const onScreen = (el) => { const r = el.getBoundingClientRect(); return r.top >= 60 && r.bottom <= innerHeight && r.left >= 0 && r.right <= innerWidth; };
  return list.find(onScreen) || list[0] || document.querySelector('#topbar .nav button.on');
}
const layerStart = (layer) => { for (const q of ['.menu-item', '.sub-row', '.modal.settings .set-row.act', '.btn.light', '.chip.on', '.on', 'button']) { const el = layer.querySelector(q); if (el && visible(el)) return el; } return candidates(layer)[0]; };
// Something always has focus on a TV. When a redraw, a closed menu or a new page leaves none, put it back.
function tvHeal() {
  if (!TV.on) return;
  bbSync();
  if (TV.page !== S.page) { TV.page = S.page; TV.touched = false; }
  const a = document.activeElement;
  const lost = !a || a === document.body || !a.isConnected;
  if (document.querySelector('.palette')) return; // search keeps its own focus
  const layer = tvLayer();
  if (S.mode === 'watch' && !layer) return; // watching: the remote drives the player
  if (layer) { if (lost || !layer.contains(a)) tvFocus(layerStart(layer), layer); return; }
  // A page that just opened: go to the hero's Play as soon as it is there, unless the remote has been used since.
  if (!TV.touched && (lost || a.closest('#topbar'))) {
    const hero = document.querySelector('#view .m-hero .btn.light');
    if (hero && visible(hero) && page.scrollTop < 40) { tvFocus(hero, null); return; }
  }
  if (!lost) return;
  const el = tvFindMark();
  if (el) { TV.tries = 0; tvFocus(el, null); return; }
  // Rows fill in a moment after a redraw: give the same tile a chance to come back before settling for another.
  if (TV.mark && TV.mark.page === S.page && TV.mark.sel && TV.tries < 5) { TV.tries++; setTimeout(tvHeal, 120); return; }
  TV.tries = 0;
  tvFocus(tvStart(), null);
}
// On the same line: at least half of the shorter one overlaps the other, top to bottom.
function sameLine(from, list) {
  const a = from.getBoundingClientRect();
  return list.filter((el) => { const b = el.getBoundingClientRect(); return Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > Math.min(a.height, b.height) * 0.5; });
}
// Nearest control in a direction: distance along the direction, plus a penalty for drifting sideways.
function pick(from, dir, list) {
  const a = from.getBoundingClientRect();
  const ax = a.left + a.width / 2, ay = a.top + a.height / 2;
  let best = null, bestScore = Infinity;
  for (const el of list) {
    if (el === from || el.contains(from) || from.contains(el)) continue;
    const b = el.getBoundingClientRect();
    const bx = b.left + b.width / 2, by = b.top + b.height / 2;
    let main, side;
    if (dir === 'right') { if (b.left < a.right - 4) continue; main = b.left - a.right; side = Math.abs(by - ay); }
    else if (dir === 'left') { if (b.right > a.left + 4) continue; main = a.left - b.right; side = Math.abs(by - ay); }
    else if (dir === 'down') { if (b.top < a.bottom - 4) continue; main = b.top - a.bottom; side = Math.abs(bx - ax); }
    else { if (b.bottom > a.top + 4) continue; main = a.top - b.bottom; side = Math.abs(bx - ax); }
    // Rows on TV are wide: moving up or down prefers the closest row, then the closest column in it.
    const score = dir === 'up' || dir === 'down' ? Math.max(0, main) * 3 + side : Math.max(0, main) + side * 2.5;
    if (score < bestScore) { bestScore = score; best = el; }
  }
  return best;
}
function tvMove(dir) {
  const layer = tvLayer();
  const list = candidates(layer);
  let cur = document.activeElement;
  if (!cur || cur === document.body || !list.includes(cur.closest(FOCUSABLE) || cur)) {
    // Nothing focused on this layer yet: start at the most useful place.
    return tvFocus(layer ? layerStart(layer) : tvFindMark() || tvStart(), layer);
  }
  cur = cur.closest(FOCUSABLE) || cur;
  const side = dir === 'left' || dir === 'right';
  // Sideways stays on the line you are on; a row ends at its last tile. Outside rows, fall back to the nearest control.
  // Up and Down go from row to row. A row's own buttons (See all, Remove from Home, at the right end of its heading)
  // are reached with Up from that row's tiles; coming from another row you land on the tiles.
  const rowOf = (el) => el.closest('.row, .srow');
  const vlist = side ? list : list.filter((el) => !el.closest('.row-head') || rowOf(el) === rowOf(cur));
  let next = side ? pick(cur, dir, sameLine(cur, list)) : pick(cur, dir, vlist);
  if (!next && side && !cur.closest(ROWISH)) next = pick(cur, dir, list);
  // A short row has no tile under its buttons (Edit, See all), so the nearest control above is some other row and
  // the buttons can't be reached. In such a row Up from a tile goes to the row's buttons, and Down from a row's
  // buttons always comes back to that row's tiles.
  if (!side && !layer && rowOf(cur)) {
    const mine = list.filter((el) => rowOf(el) === rowOf(cur));
    const heads = mine.filter((el) => el.closest('.row-head'));
    const tiles = mine.filter((el) => !el.closest('.row-head'));
    const inHead = !!cur.closest('.row-head');
    if (dir === 'up' && !inHead && heads.length && tiles.length) {
      const edge = Math.min(...heads.map((el) => el.getBoundingClientRect().left));
      if (!tiles.some((el) => el.getBoundingClientRect().right > edge)) next = heads[0];
    }
    if (dir === 'down' && inHead && tiles.length) next = pick(cur, dir, tiles) || next;
  }
  // Up or Down into another row lands where you left that row. A row not visited yet takes the tile that starts
  // nearest to where this one starts: from a wide card (an episode) you land on the first face below it, where the
  // nearest centre was the second face and the row then scrolled its first one off the screen.
  if (next && !side) {
    const line = next.closest(ROWISH), from = cur.closest(ROWISH);
    const was = line && line !== from && TV.rows.get(line);
    if (was && was.isConnected && visible(was)) next = was;
    else if (line && from && line !== from && !line.matches('.chips') && !from.matches('.chips')) {
      const left = (cur.closest('.t10') || cur).getBoundingClientRect().left;
      let best = next, gap = Infinity;
      for (const el of vlist) {
        if (el.closest(ROWISH) !== line) continue;
        const d = Math.abs((el.closest('.t10') || el).getBoundingClientRect().left - left);
        if (d < gap) { gap = d; best = el; }
      }
      next = best;
    }
  }
  // Up out of the rows into the hero always lands on its main button, wherever along the row you were.
  if (next && dir === 'up' && !layer && next.closest('.sf-hero') && !cur.closest('.sf-hero')) {
    const main = next.closest('.sf-hero').querySelector('.sf-actions .btn.light');
    if (main && visible(main)) next = main;
  }
  // The ends of the hero's buttons change slide.
  if (!next && side && !layer && cur.closest('.sf-hero') && typeof spotGo === 'function' && typeof SPOT !== 'undefined' && SPOT.top && SPOT.top.length > 1) {
    spotGo(SPOT.i + (dir === 'right' ? 1 : -1));
    return true;
  }
  // End of a row: ask it for more tiles and try again.
  if (!next && dir === 'right') {
    const track = cur.closest('.track');
    if (track) {
      if (typeof fillTrack === 'function' && track.closest('#view') && !track.classList.contains('ptrack')) fillTrack(track, 24);
      if (typeof fillMTrack === 'function' && track.classList.contains('ptrack')) fillMTrack(track, 24);
      next = cur.nextElementSibling;
    }
  }
  // Long grids draw only what's on screen: scroll, then look again.
  if (!next && !layer && (dir === 'down' || dir === 'up')) {
    const before = page.scrollTop;
    page.scrollBy({ top: (dir === 'down' ? 1 : -1) * innerHeight * 0.5 });
    if (page.scrollTop !== before) { requestAnimationFrame(() => requestAnimationFrame(() => { const n = pick(cur, dir, candidates(null)); if (n) tvFocus(n, null); })); return true; }
  }
  if (!next && !layer && dir === 'up') next = document.querySelector('#topbar .nav button.on');
  else if (next && !layer && !cur.closest('#topbar') && next.closest('#topbar')) next = document.querySelector('#topbar .nav button.on') || next;
  return next ? tvFocus(next, layer) : false;
}

function tvMenu() {
  const el = document.activeElement;
  const r = el && el.getBoundingClientRect ? el.getBoundingClientRect() : { left: innerWidth / 2, bottom: innerHeight / 2 };
  const tile = el && el.closest && el.closest('.tile, .stile');
  const ptile = el && el.closest && el.closest('.ptile');
  if (S.mode === 'watch') return tvControls(true);
  if (ptile && typeof openMediaMenu === 'function') return openMediaMenu(mediaItem(ptile.dataset.mkey), r.left + 12, r.bottom + 8);
  if (tile) return openChannelMenu(S.byKey.get(tile.dataset.key), r.left + 12, r.bottom + 8);
  if (typeof detailItem !== 'undefined' && detailItem && typeof openMediaMenu === 'function') return openMediaMenu(detailItem, r.left, r.bottom + 8);
  openAccountMenu();
}
function tvControls(on) {
  TV.controls = on;
  document.body.classList.toggle('tv-controls', on);
  if (on) { pokeChrome(); tvFocus(document.querySelector('#wPlay') || document.querySelector('.watch-ui button'), document.querySelector('.watch-ui')); }
  else document.activeElement && document.activeElement.blur && document.activeElement.blur();
}
// Back: close the top layer. At Home with nothing open, a second Back leaves the app.
function tvRestore() {
  requestAnimationFrame(() => {
    if (tvLayer() || S.mode === 'watch') return;
    const el = TV.base;
    if (el && document.body.contains(el) && visible(el)) tvFocus(el, null);
    else tvHeal();
  });
}
function tvBack() {
  if (typeof menuEl !== 'undefined' && menuEl) { closeMenu(); return tvRestore(); }
  // The first sign-in can't be closed, so Back there counts as leaving the app.
  if (typeof modal !== 'undefined' && modal) { if (!modal.dismissable) return tvExit(); closeModal(); return tvRestore(); }
  if (document.getElementById('trailer')) { closeTrailer(); return tvRestore(); }
  if (typeof closePerson === 'function' && closePerson()) return setTimeout(tvRestore, 280);
  if (document.body.classList.contains('picking')) { if (started && curProfile()) return hidePicker(); return tvExit(); }
  if (S.mode === 'watch') {
    // The subtitles drawer steps back a page at a time; out of its first page, focus returns to its button.
    if (typeof subsPanelBack === 'function' && subsPanelBack()) return subsPanelOpen() ? undefined : tvFocus(document.getElementById('wSubs'), document.querySelector('.watch-ui'));
    if (typeof closeEpsPanel === 'function' && closeEpsPanel()) return tvFocus(document.getElementById('wEps'), document.querySelector('.watch-ui'));
    if (TV.controls) return tvControls(false);
    if (document.fullscreenElement) document.exitFullscreen();
    // A remote can't reach the corner player, so Back stops the picture and the sound with it.
    stop();
    setMode(browseMode());
    return tvRestore();
  }
  if (typeof detailItem !== 'undefined' && detailItem) { closeDetail(); return tvRestore(); }
  if (typeof closeShelf === 'function' && closeShelf()) return; // a shelf opened from Browse: back to the rows
  if (S.page !== 'home') return goPage('home');
  if (page.scrollTop > 40) { page.scrollTo({ top: 0, behavior: 'smooth' }); return tvFocus(document.querySelector('#view .btn.light'), null); }
  tvExit();
}
// First Back shows a hint; the next Back leaves, however long it takes to press it. Any other key cancels (see keydown).
function tvExit() {
  if (TV.exitArmed) return window.LumenNative && LumenNative.exit();
  TV.exitArmed = 1;
  toast('Press Back again to leave Lumen');
}

document.addEventListener('keydown', (e) => {
  if (!TV.on) return;
  TV.touched = true;
  if (S.mode !== 'watch' && TV.controls) tvControls(false);
  if (!tvLayer() && S.mode !== 'watch' && document.activeElement && document.activeElement !== document.body) TV.base = document.activeElement;
  const k = e.key;
  const handled = () => { e.preventDefault(); e.stopImmediatePropagation(); };
  const box = e.target.tagName === 'INPUT' && /^(checkbox|radio)$/.test(e.target.type);
  const typing = /INPUT|TEXTAREA/.test(e.target.tagName) && !box;
  // A typed character is never a remote key. Android key codes for Menu, Play/Pause, FF and Rewind
  // (82, 85, 90, 89) are the same numbers as r, u, z and y, so check the character first.
  const back = k === 'Escape' || k === 'GoBack' || k === 'BrowserBack' || e.keyCode === 4;
  if (!back) TV.exitArmed = 0; // any other key, typing included, cancels a pending exit
  if (k && k.length === 1) return;
  // Back in a filled search box clears it (app.js); everywhere else, including the sign-in form, Back goes back.
  if (back) { if (typing && e.target.value && k === 'Escape' && !(typeof modal !== 'undefined' && modal)) return; handled(); return tvBack(); }
  if (k === 'ContextMenu' || k === 'Menu' || e.keyCode === 82 || e.keyCode === 93) { handled(); return tvMenu(); }
  if (k === 'MediaPlayPause' || k === 'MediaPlay' || k === 'MediaPause' || e.keyCode === 85 || e.keyCode === 179) { handled(); pokeChrome(); return togglePlay(); }
  if (k === 'MediaFastForward' || k === 'MediaRewind' || e.keyCode === 90 || e.keyCode === 89) {
    handled(); const fwd = k === 'MediaFastForward' || e.keyCode === 90;
    if (S.current && S.current.vod) seekBy(fwd ? 30 : -10); else zap(fwd ? 1 : -1);
    return;
  }
  if (k === 'ChannelUp' || k === 'PageUp') { handled(); return zap(-1); }
  if (k === 'ChannelDown' || k === 'PageDown') { handled(); return zap(1); }
  // A text field reached with the remote: Select opens the keyboard (moving onto it doesn't).
  // (In the Android app Select never gets here; the app calls tvType itself.)
  if (typing && k === 'Enter' && !e.target.dataset.kb && kbField(e.target)) {
    handled();
    const el = e.target;
    el.blur();
    tvType(el);
    el.focus();
    return;
  }
  // The search palette and text fields keep their own arrow keys, except to leave a field.
  if (document.querySelector('.palette')) return;
  if (typing && (k === 'ArrowLeft' || k === 'ArrowRight' || k === 'Enter')) return;
  const dir = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right' }[k];
  // The scrubber is a focus stop: from it Left and Right move through the film (ten seconds a press, thirty while
  // the key is held) and Select pauses or plays.
  if (S.mode === 'watch' && TV.controls && e.target.id === 'wSeekBar' && !tvLayer().matches('.w-eps')) {
    if (dir === 'left' || dir === 'right') { handled(); pokeChrome(); return seekBy((dir === 'right' ? 1 : -1) * (e.repeat ? 30 : 10)); }
    if (k === 'Enter') { handled(); pokeChrome(); return togglePlay(); }
  }
  if (S.mode === 'watch' && !TV.controls && !tvLayer()) {
    // Watching: live keeps Up/Down for channels and Left/Right for the strip; a film seeks.
    const failed = document.getElementById('screen').dataset.state === 'error';
    if (k === 'Enter') {
      handled();
      // A stream that failed: Select tries it again (Up and Down still change channel).
      if (failed) return S.current && play(S.current);
      if (typeof introVisible === 'function' && introVisible()) return skipIntro();
      if (S.current && S.current.vod) { togglePlay(); return tvControls(true); }
      const ch = S.zapList[stripFocus];
      if (ch && S.current && ch.key !== S.current.key) { tune(ch); return pokeChrome(); }
      return tvControls(true);
    }
    if (S.current && S.current.vod && (dir === 'up' || dir === 'down')) { handled(); return failed ? undefined : tvControls(true); }
    return; // app.js handles zapping, the strip and seeking
  }
  if (dir) {
    handled();
    // A held arrow repeats faster than the page can follow: take one step every 90 ms.
    const now = performance.now();
    if (e.repeat && now - TV.lastMove < 90) return;
    TV.lastMove = now;
    pokeChrome && S.mode === 'watch' && pokeChrome();
    tvMove(dir);
    return;
  }
  if (k === 'Enter') {
    const el = document.activeElement;
    if (box) { handled(); el.click(); } // Select ticks a checkbox
    else if (el && el !== document.body && !/BUTTON|A|INPUT/.test(el.tagName)) { handled(); el.click(); }
  }
}, true);

// Put focus back whenever the page changes under it, and show where Select goes when a stream fails.
if (TV.on) addEventListener('DOMContentLoaded', () => {
  let queued = false;
  // A timer, not an animation frame: frames stop while the page is hidden, and focus must be right when it comes back.
  new MutationObserver(() => { if (!queued) { queued = true; setTimeout(() => { queued = false; tvHeal(); }, 40); } }).observe(document.body, { childList: true, subtree: true });
  const scr = document.getElementById('screen');
  new MutationObserver(() => {
    if (S.mode !== 'watch' || tvLayer()) return;
    const retry = scr.querySelector('.st-error [data-act="retry"]');
    if (scr.dataset.state === 'error' && retry) retry.focus({ preventScroll: true });
    else if (document.activeElement === retry) retry.blur();
  }).observe(scr, { attributes: true, attributeFilter: ['data-state'] });
});

// Keep player controls on screen while the remote is in them.
setInterval(() => { if (TV.on && TV.controls && S.mode === 'watch') pokeChrome(); }, 1500);

// On a TV, landing on a text field only highlights it, so Down can carry on past it to the buttons;
// otherwise Android's keyboard opens and takes the arrow keys. Search opens the keyboard straight away.
const kbField = (el) => el && el.matches && el.matches('input:not([type=file]):not([type=checkbox]):not([type=radio]), textarea') && !el.closest('.palette');
const kbArm = (on) => window.LumenNative && LumenNative.field && LumenNative.field(on);
// Open a highlighted field for typing.
function tvType(el = document.activeElement) {
  if (!kbField(el)) return false;
  el.dataset.kb = '1';
  // Put back the field's own keyboard (url, numeric…) so addresses don't get sentence caps or autocorrect.
  if (el.dataset.im) el.setAttribute('inputmode', el.dataset.im); else el.removeAttribute('inputmode');
  kbArm(false);
  return true;
}
document.addEventListener('focusin', (e) => {
  if (!TV.on || !kbField(e.target) || e.target.dataset.kb) return;
  const im = e.target.getAttribute('inputmode');
  if (im && im !== 'none') e.target.dataset.im = im;
  e.target.setAttribute('inputmode', 'none');
  kbArm(true);
}, true);
document.addEventListener('focusout', (e) => {
  if (!TV.on || !kbField(e.target)) return;
  kbArm(false);
  if (e.target.dataset.kb) { delete e.target.dataset.kb; e.target.setAttribute('inputmode', 'none'); }
}, true);

/* =========================================================
   The billboard (TV): the top of Home, Films and Series describes the tile that has focus:
   its picture, its name or title art, one line of facts and two of plot. Channels show what is on,
   matches show the two sides. It waits a moment before changing, so fast scrolling stays calm.
   ========================================================= */
const BB = { on: false, key: '', timer: 0, off: 0 };
const BB_WAIT = 300;
const bbBox = () => document.getElementById('bb');
const bbHeight = () => { const b = bbBox(); return b ? b.offsetHeight : 0; };
const bbPage = () => TV.on && S.mode !== 'watch' && !!document.querySelector('#view > .sf-hero');
// The tile the billboard can describe: a poster, a Continue watching card, a channel or a match, in a row.
function bbTile(el) {
  if (!el || !el.closest || !bbPage()) return null;
  const t = el.closest('.ptile, .utile, .tile, .mt');
  return t && t.closest('.track, .mtrack') && t.closest('#view .rows') ? t : null;
}
// The row a focused control belongs to on a billboard page (its tiles and its own buttons alike).
function bbRowOf(el) {
  if (!el || !el.closest || !bbPage() || el.closest('.pgrid')) return null;
  const row = el.closest('.row, .srow');
  return row && row.closest('#view .rows') && row.querySelector('.track, .mtrack') ? row : null;
}
const bbKey = (t) => { const d = t.dataset; return d.mkey || d.up ? 'm:' + (d.mkey || d.up) : d.mk ? 's:' + d.mk : d.ckey ? 'k:' + d.ckey : d.key ? 'c:' + d.key : ''; };
function bbFollow(el) {
  if (!TV.on || tvLayer()) return; // a sheet, a menu or a title's page is open over the rows: leave the billboard as it is
  if (!bbRowOf(el)) return bbHide(); // the hero's buttons, the top bar, a grid
  const tile = bbTile(el);
  if (!tile) return; // the row's own buttons (Edit, See all): keep what it shows
  // A page that is still opening parks focus on a tile until its hero arrives: the billboard waits for the remote.
  if (!BB.on && !TV.touched) return;
  const key = bbKey(tile);
  clearTimeout(BB.timer);
  if (!BB.on) { bbPaint(key); return bbShow(); }
  if (key !== BB.key) BB.timer = setTimeout(() => { if (bbTile(document.activeElement) === tile) bbPaint(key); }, BB_WAIT);
}
function bbShow() {
  clearTimeout(BB.off);
  BB.on = true;
  document.body.classList.add('bb-on');
}
function bbHide() {
  clearTimeout(BB.timer);
  if (!BB.on) return;
  BB.on = false;
  BB.key = '';
  document.body.classList.remove('bb-on');
  BB.off = setTimeout(() => { const b = bbBox(); if (b && !BB.on) b.innerHTML = ''; }, 300);
}
// A redraw, a new page or the player can leave it showing with nothing under it.
function bbSync() {
  if (!BB.on || tvLayer()) return;
  const a = document.activeElement;
  if (!bbPage() || (a && a !== document.body && a.isConnected && !bbRowOf(a))) bbHide();
}
function bbThing(key) {
  const id = key.slice(2);
  if (key[0] === 'm') return { item: typeof mediaItem === 'function' ? mediaItem(id) : null };
  if (key[0] === 'c') return { ch: S.byKey.get(id) };
  if (key[0] === 'k') return { coll: typeof mediaAll !== 'undefined' ? mediaAll.find((r) => r.id === id) : null };
  return { m: typeof SPORTS !== 'undefined' ? SPORTS.all.find((x) => x.key === id) : null };
}
function bbHTML(key) {
  const x = bbThing(key);
  return x.item ? bbMediaHTML(x.item) : x.ch ? bbChannelHTML(x.ch) : x.m ? bbMatchHTML(x.m) : x.coll ? bbCollHTML(x.coll) : '';
}
// A collection: its best-known film's picture, its name, how many films, and the first few names.
function bbCollHTML(r) {
  const byVotes = [...r.list].sort((a, b) => ((b._t && b._t.votes) || 0) - ((a._t && a._t.votes) || 0));
  const pic = byVotes.find((x) => backdropFor(x));
  const bd = pic ? backdropFor(pic) : '';
  const name = collName(r.title);
  const names = [...r.list].sort((a, b) => (a.year || 0) - (b.year || 0)).slice(0, 4).map((x) => x.name).join(' · ');
  return `<div class="sf-media">${bd ? `<img class="sf-bd" src="${esc(bd)}" alt="" onload="this.classList.add('ok')">` : `<div class="sf-bd fallback ok" style="--h:${hue(r.title)}"></div>`}</div>
    <div class="sf-shade"></div>
    <div class="sf-body">
      <div class="bb-kind">Collection</div>
      <h1 class="sf-title${name.length > 22 ? ' long' : ''}">${esc(name)}</h1>
      <div class="sf-meta"><span>${fmt(r.list.length)} films</span></div>
      <p class="sf-plot">${esc(names)}</p>
    </div>`;
}
// A new title fades in over the old one; each layer is solid, so two names never show through each other.
function bbPaint(key) {
  const box = bbBox();
  const html = box && key && bbHTML(key);
  if (!html) return;
  BB.key = key;
  const layer = document.createElement('div');
  layer.className = 'bb-in';
  layer.innerHTML = html;
  const old = [...box.children];
  box.appendChild(layer);
  setTimeout(() => old.forEach((o) => o.remove()), 420);
  bbFill(key, layer);
  washSet(key);
}
// The rows take a faint wash in the focused title's colour. Two layers trade places, so the change is a fade.
const WASH = { at: 0 };
function washSet(key) {
  const box = document.getElementById('fxWash');
  if (!box) return;
  const x = bbThing(key);
  const put = (hsl) => {
    if (BB.key !== key) return;
    const on = box.children[(WASH.at ^= 1)], off = box.children[WASH.at ^ 1];
    on.style.setProperty('--wash', hsl);
    on.classList.add('on');
    off.classList.remove('on');
  };
  if (x.item && typeof posterTint === 'function') return void posterTint(x.item).then(put);
  const name = x.ch ? x.ch.name : x.m ? norm(x.m.home || x.m.title) : x.coll ? x.coll.title : '';
  put(`${hue(name)}, 45%, 32%`);
}
// The same thing learned something (the guide arrived, the details came in): redraw in place, without the fade.
function bbRefresh(key) {
  const box = bbBox();
  if (!BB.on || BB.key !== key || !box || !box.lastElementChild) return;
  const html = bbHTML(key);
  if (html) { box.lastElementChild.innerHTML = html; $$('.sf-bd', box.lastElementChild).forEach((i) => i.classList.add('ok')); }
}
function bbFill(key, layer) {
  const x = bbThing(key);
  if (x.m) { if (typeof requestCrests === 'function') requestCrests(0); return; }
  const item = x.item;
  if (!item) return;
  const same = () => BB.key === key && layer.isConnected;
  // The title art and the facts arrive after the name: put them in as they come.
  if (item._logo === undefined || !item._t) titleLogo(item).then((l) => {
    if (!same()) return;
    const h = $('.sf-title', layer);
    if (l && h) { h.className = 'sf-title has-logo'; h.innerHTML = `<img src="${esc(l)}" alt="">`; }
    const bd = backdropFor(item), media = $('.sf-media', layer);
    if (bd && media && !$('img.sf-bd', media)) media.innerHTML = `<img class="sf-bd" src="${esc(bd)}" alt="" onload="this.classList.add('ok')">`;
    const plot = (item._t && item._t.overview) || item.plot;
    if (plot && !$('.sf-plot', layer)) $('.sf-body', layer).insertAdjacentHTML('beforeend', `<p class="sf-plot">${esc(plot)}</p>`);
  }).catch(() => {});
  if (!item._full) tmdbFull(item).then(() => { const m = $('.sf-meta', layer); if (m && same()) m.innerHTML = spotMetaHTML(item); }).catch(() => {});
}
function bbMediaHTML(item) {
  const t = item._t, bd = backdropFor(item), logo = item._logo;
  const plot = (t && t.overview) || item.plot;
  return `<div class="sf-media">${bd ? `<img class="sf-bd" src="${esc(bd)}" alt="" onload="this.classList.add('ok')">` : `<div class="sf-bd fallback ok" style="--h:${hue(item.name)}"></div>`}</div>
    <div class="sf-shade"></div>
    <div class="sf-body">
      <div class="bb-kind">${item.kind === 'series' ? 'Series' : 'Film'}</div>
      <h1 class="sf-title${logo ? ' has-logo' : item.name.length > 22 ? ' long' : ''}">${logo ? `<img src="${esc(logo)}" alt="">` : esc(item.name)}</h1>
      <div class="sf-meta">${spotMetaHTML(item)}</div>
      ${plot ? `<p class="sf-plot">${esc(plot)}</p>` : ''}
    </div>`;
}
function bbChannelHTML(c) {
  // Asks for the listings when it has none. Listings already in memory land inside that first call, so look again.
  const g = epgFor(c) || epgFor(c);
  const cur = g && g.cur, next = g && g.next && g.next !== cur ? g.next : null;
  const now = Date.now(), name = cleanName(c.name);
  const where = typeof groupLabel === 'function' && c.group ? groupLabel(c.group) : '';
  const pct = cur ? Math.min(100, Math.max(0, ((now - cur.start) / (cur.end - cur.start)) * 100)) : 0;
  return `<div class="sf-media"><div class="sf-bd fallback ok" style="--h:${hue(c.name)}"></div></div>
    <div class="bb-logo">${cardHTML(c)}</div>
    <div class="sf-shade"></div>
    <div class="sf-body">
      <div class="sf-kicker bb-live"><span class="live-pill">Live</span><span>${esc(cur ? name : where)}</span></div>
      <h1 class="sf-title${(cur ? cur.title : name).length > 22 ? ' long' : ''}">${esc(cur ? cur.title : name)}</h1>
      ${cur ? `<div class="sf-meta"><span>${clock(cur.start)} – ${clock(cur.end)}</span><span>${leftText(cur.end - now)}</span></div>
      <div class="sp-prog"><i style="width:${pct.toFixed(1)}%"></i></div>` : ''}
      ${next ? `<p class="sf-plot">Next: ${esc(next.title)} at ${clock(next.start)}</p>` : ''}
    </div>`;
}
function bbMatchHTML(m) {
  const now = Date.now(), on = m.start <= now, two = !!m.home;
  return `<div class="sf-media"><div class="sp-stage" style="--h1:${hue(norm(m.home || m.title))};--h2:${hue(norm(m.away || m.ch.name))}"></div></div>
    ${two ? `<div class="sp-art">${crestHTML(m.home, 'xl')}<span class="sp-vs">v</span>${crestHTML(m.away, 'xl')}</div>` : `<div class="bb-logo">${cardHTML(m.ch)}</div>`}
    <div class="sf-shade sp-shade"></div>
    <div class="sf-body sp-body">
      <div class="sf-kicker">${on ? '<span class="sp-live"><i class="live-dot"></i>Live</span>' : ''}<span>${esc(m.comp || 'Sport')}</span>${m.mine.length ? `<span class="sp-mine">${I('star', 'fill')}Your team</span>` : ''}</div>
      <h1 class="sp-title">${two ? `<span>${esc(m.home)}</span><em>v</em><span>${esc(m.away)}</span>` : `<span>${esc(m.event || m.title)}</span>`}</h1>
      <div class="sf-meta sp-meta"><span class="sp-ch">${chLogo(m.ch)}<span>${esc(cleanName(m.ch.name))}</span></span><span class="sp-left">${on ? leftText(m.end - now) : esc(whenText(m.start))}</span></div>
      ${on && !m.slot ? `<div class="sp-prog"><i style="width:${pctOf(m).toFixed(1)}%"></i></div>` : ''}
    </div>`;
}
// The top bar steps aside while focus is down the page, and returns with it.
function barSync() {
  if (!TV.on) return;
  const a = document.activeElement;
  const inBar = !!(a && a.closest && a.closest('#topbar'));
  document.body.classList.toggle('bar-off', !inBar && !tvLayer() && S.mode !== 'watch' && (BB.on || page.scrollTop > 60));
}
if (TV.on) {
  document.addEventListener('focusin', (e) => { bbFollow(e.target); requestAnimationFrame(barSync); });
  addEventListener('DOMContentLoaded', () => page.addEventListener('scroll', () => requestAnimationFrame(barSync), { passive: true }));
}

/* =========================================================
   The travelling glow (TV). Where focus moves and nothing scrolls (a short row, a grid), the ivory edge and the amber
   glow leave the old tile and travel to the new one, then hand over to the tile's own edge. A move that scrolls is
   left alone: there the row slides under the lit place and each tile wears its own edge.
   ========================================================= */
const RING = { el: null, tile: null, timer: 0, scale: 1.06 };
const ringOK = () => TV.on && !matchMedia('(prefers-reduced-motion: reduce)').matches;
const ringFits = (el) => ringOK() && !!el.matches && el.matches('.tile, .ptile, .utile, .mt, .ecard') && !!el.closest('.track, .mtrack, .drow, .pgrid') && !el.closest('.as-list');
const litOf = (el) => (el.matches('.mt') ? el : el.querySelector(el.matches('.tile') ? '.card' : el.matches('.utile') ? '.u-art' : el.matches('.ecard') ? '.ecard-still' : '.poster'));
function ringBox() {
  if (!RING.el) {
    RING.el = document.createElement('div');
    RING.el.className = 'fx-ring';
    document.body.appendChild(RING.el);
    RING.scale = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--focus-scale')) || 1.06;
  }
  return RING.el;
}
function ringSet(x, y, w, h) {
  const ring = ringBox();
  ring.style.width = w + 'px';
  ring.style.height = h + 'px';
  ring.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0)`;
}
function ringSlide(from, to) {
  const a = litOf(from), b = litOf(to);
  if (!a || !b) return ringHide();
  ringHide();
  const ring = ringBox();
  const ra = a.getBoundingClientRect(), rb = b.getBoundingClientRect();
  const f = to.matches('.mt') ? 1.04 : RING.scale;
  const w = b.offsetWidth * f, h = b.offsetHeight * f;
  // Start on the old tile with no animation, then travel to where the new one will stand once it has lifted.
  ring.classList.add('jump');
  ring.style.borderRadius = getComputedStyle(b).borderRadius;
  ringSet(ra.left + ra.width / 2 - w / 2, ra.top + ra.height / 2 - h / 2, w, h);
  ring.classList.add('on');
  void ring.offsetWidth;
  ring.classList.remove('jump');
  ringSet(rb.left + rb.width / 2 - w / 2, rb.top + rb.height / 2 - h / 2, w, h);
  to.classList.add('ringed');
  RING.tile = to;
  RING.timer = setTimeout(ringHide, 250);
}
// The tile takes its own edge back and the travelling one fades.
function ringHide() {
  clearTimeout(RING.timer);
  if (RING.tile) RING.tile.classList.remove('ringed');
  RING.tile = null;
  if (RING.el) RING.el.classList.remove('on');
}

/* The scrubber's time bubble rides just above the bar, where the line of facts sits. While the scrubber has focus
   that line steps aside (.watch-ui.seeking in pages.css) and comes back when focus leaves. */
document.addEventListener('focusin', (e) => {
  const ui = document.querySelector('.watch-ui');
  if (ui) ui.classList.toggle('seeking', !!(e.target && e.target.id === 'wSeekBar'));
});
