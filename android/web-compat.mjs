// Makes the copied web UI run on old Android TV boxes.
// Cheap boxes often ship a WebView that never updates (Chrome 52 on Android 7, ~66 on Android 9),
// which can't parse modern JS (?. ?? ||= async spread…). Lower the syntax with esbuild and
// load a few small polyfills before anything else. Runs on the copy inside the APK only;
// ../public stays as written for the desktop.
//   node web-compat.mjs <public dir> <out dir>
import { transform } from 'esbuild';
import { transform as cssTransform, browserslistToTargets } from 'lightningcss';
import { readFileSync, writeFileSync, readdirSync, rmSync, cpSync } from 'node:fs';
import { join } from 'node:path';

const [src, dir] = process.argv.slice(2);
if (!src || !dir) throw new Error('usage: node web-compat.mjs <public dir> <out dir>');
rmSync(dir, { recursive: true, force: true });
cpSync(src, dir, { recursive: true });
const JS_TARGET = 'chrome52';
// The TV page is always laid out 1280 CSS px wide (MainActivity sets the zoom), 720 tall.
const VW = 1280 / 100, VH = 720 / 100;
const ratios = []; // [selector, height/width] for the aspect-ratio fallback in compat.js

// \p{L} ("any letter") in a regular expression is a syntax error before Chrome 64, and one such expression stops its
// whole script from loading: on an Android 7 box that took the sports rows and Home's hero with it. esbuild leaves
// regular expressions alone, so the letter ranges are written out here: Latin with its accents, Greek, Cyrillic,
// Armenian, Hebrew, Arabic, Devanagari, Thai, kana, CJK and Hangul.
const LETTERS = 'A-Za-z\\u00AA\\u00B5\\u00BA\\u00C0-\\u00D6\\u00D8-\\u00F6\\u00F8-\\u02C1\\u0370-\\u03FF\\u0400-\\u052F\\u0531-\\u0587\\u05D0-\\u05EA\\u0620-\\u064A\\u0671-\\u06D3\\u0900-\\u097F\\u0E01-\\u0E2E\\u1E00-\\u1FFF\\u3040-\\u30FF\\u4E00-\\u9FFF\\uAC00-\\uD7A3';
function oldLetters(code, file) {
  const out = code.replace(/(\\{1,2})p\{L\}/g, (all, slashes, at) => {
    // Inside [ ... ] the ranges go in as they are; on its own, \p{L} becomes a class of them.
    const line = code.slice(code.lastIndexOf('\n', at) + 1, at);
    const inClass = line.lastIndexOf('[') > line.lastIndexOf(']');
    // In a string handed to new RegExp the backslash is written twice, and so are the ones in the ranges.
    const ranges = slashes.length === 2 ? LETTERS.replace(/\\u/g, '\\\\u') : LETTERS;
    return inClass ? ranges : `[${ranges}]`;
  });
  if (/\\p\{/.test(out)) throw new Error(`web-compat: ${file} uses a \\p{...} class this step does not know; add it to oldLetters`);
  return out;
}

for (const f of readdirSync(dir)) {
  const p = join(dir, f);
  if (f.endsWith('.js')) {
    const out = await transform(readFileSync(p, 'utf8'), { loader: 'js', target: JS_TARGET, charset: 'utf8', legalComments: 'none' });
    writeFileSync(p, oldLetters(out.code, f));
  } else if (f.endsWith('.css')) {
    writeFileSync(p, oldCss(readFileSync(p, 'utf8')));
  }
}

// ---------- CSS ----------

function oldCss(src) {
  // Remember every aspect-ratio box before anything rewrites the file.
  for (const m of src.replace(/\/\*[\s\S]*?\*\//g, '').matchAll(/([^{}]+)\{([^{}]*)\}/g)) {
    const a = /(?:^|;)\s*aspect-ratio:\s*([\d.]+)\s*(?:\/\s*([\d.]+))?/.exec(m[2]);
    if (a) for (const sel of m[1].split(',')) if (!/^\s*@/.test(sel)) ratios.push([sel.trim(), (+a[2] || 1) / +a[1]]);
  }
  // On a TV every focus comes from the remote, so :focus is what :focus-visible means (Chrome 86+ only).
  let css = src.replace(/:focus-visible/g, ':focus');
  // Lower what can be lowered: inset, :is(), place-items, nesting, colors…
  css = cssTransform({ filename: 'lumen.css', code: Buffer.from(css), minify: false,
    targets: browserslistToTargets(['chrome 61']) }).code.toString();
  css = css + flexGapFallback(css);
  // clamp()/min()/max() need Chrome 79. The TV layout is a fixed 1280x720, so work them out here
  // and write the number. Custom properties included: a fallback line wouldn't help those.
  return css.replace(/(^|[;{\s])(--?[a-z-]+|[a-z-]+)\s*:\s*([^;{}]*\b(?:clamp|min|max)\([^;{}]*)(;|\})/g, (all, pre, prop, val, end) => {
    const fixed = evalFns(val);
    return fixed ? `${pre}${prop}: ${fixed}${end}` : all;
  });
}

// gap on flex boxes needs Chrome 84. For rules that are both display:flex and gap, add margins
// between children under html.no-fgap (set by compat.js when the box lacks it). Wrapping rows are skipped.
function flexGapFallback(css) {
  const out = [];
  for (const m of css.replace(/\/\*[\s\S]*?\*\//g, '').matchAll(/([^{}@;]+)\{([^{}]*)\}/g)) {
    const body = m[2];
    if (!/(^|;)\s*display:\s*(inline-)?flex\b/.test(body)) continue;
    const g = /(^|;)\s*(?:gap|column-gap|row-gap):\s*([^;]+)/.exec(body);
    if (!g || /flex-wrap:\s*wrap/.test(body) || /flex-flow:[^;]*wrap/.test(body)) continue;
    const col = /flex-direction:\s*column/.test(body) || /flex-flow:\s*column/.test(body);
    const parts = g[2].trim().split(/\s+(?![^(]*\))/);
    const size = col ? parts[0] : (parts[1] || parts[0]);
    if (!size || size === '0' || size === 'normal') continue;
    const sels = m[1].split(',').map((x) => x.trim()).filter(Boolean).map((x) => `html.no-fgap ${x} > * + *`).join(', ');
    out.push(`${sels} { margin-${col ? 'top' : 'left'}: ${size}; }`);
  }
  return '\n/* flex gap fallback (web-compat) */\n' + out.join('\n');
}

// Replace clamp/min/max/calc(...) with px at 1280x720, innermost first. null if any part can't be known.
function evalFns(val) {
  let out = val, guard = 0;
  const fn = /\b(clamp|min|max|calc)\(([^()]*)\)/;
  while (/\b(clamp|min|max)\(/.test(out) && guard++ < 40) {
    const m = fn.exec(out);
    if (!m) return null;
    let v;
    if (m[1] === 'calc') v = px(m[2]);
    else {
      const args = splitArgs(m[2]).map(px);
      if (args.some((x) => x == null)) return null;
      v = m[1] === 'min' ? Math.min(...args) : m[1] === 'max' ? Math.max(...args) : Math.min(Math.max(args[0], args[1]), args[2]);
    }
    if (v == null) return null;
    out = out.slice(0, m.index) + `${+v.toFixed(2)}px` + out.slice(m.index + m[0].length);
  }
  return /\b(clamp|min|max)\(/.test(out) ? null : out;
}
function splitArgs(s) { const r = []; let d = 0, cur = ''; for (const c of s) { if (c === '(') d++; if (c === ')') d--; if (c === ',' && !d) { r.push(cur); cur = ''; } else cur += c; } r.push(cur); return r.map((x) => x.trim()); }
function px(e) {
  e = e.replace(/^calc\((.*)\)$/, '$1');
  const toks = e.replace(/([\d.]+)(px|vw|vh|rem)?/g, (t, n, u) => String(+n * (u === 'vw' ? VW : u === 'vh' ? VH : u === 'rem' ? 16 : 1)));
  if (!/^[\d.\s+\-*/()]+$/.test(toks)) return null; // %, em, var()… can't be known here
  try { const v = Function(`return (${toks})`)(); return Number.isFinite(v) ? v : null; } catch { return null; }
}

// Plain ES5, so it runs on anything. Only what the app actually calls.
const polyfills = `(function () {
  var O = Object, AP = Array.prototype, SP = String.prototype, EP = Element.prototype;
  if (!O.getOwnPropertyDescriptors) O.getOwnPropertyDescriptors = function (o) { var r = {}; O.getOwnPropertyNames(o).concat(O.getOwnPropertySymbols ? O.getOwnPropertySymbols(o) : []).forEach(function (k) { r[k] = O.getOwnPropertyDescriptor(o, k); }); return r; };
  if (!O.entries) O.entries = function (o) { return O.keys(o).map(function (k) { return [k, o[k]]; }); };
  if (!O.values) O.values = function (o) { return O.keys(o).map(function (k) { return o[k]; }); };
  if (!O.fromEntries) O.fromEntries = function (it) { var r = {}; Array.from(it).forEach(function (e) { r[e[0]] = e[1]; }); return r; };
  if (!AP.flat) AP.flat = function (d) { d = d === undefined ? 1 : d; return d < 1 ? AP.slice.call(this) : AP.reduce.call(this, function (a, v) { return a.concat(Array.isArray(v) ? AP.flat.call(v, d - 1) : v); }, []); };
  if (!AP.flatMap) AP.flatMap = function (f, t) { return AP.map.call(this, f, t).flat(); };
  if (!SP.padStart) SP.padStart = function (n, s) { var t = String(this); s = s === undefined ? ' ' : String(s); while (t.length < n) t = s + t; return t.length > n ? t.slice(t.length - n) : t; };
  if (!SP.padEnd) SP.padEnd = function (n, s) { var t = String(this); s = s === undefined ? ' ' : String(s); while (t.length < n) t += s; return t.slice(0, Math.max(n, String(this).length)); };
  if (!SP.trimStart) SP.trimStart = function () { return this.replace(/^\\s+/, ''); };
  if (!SP.trimEnd) SP.trimEnd = function () { return this.replace(/\\s+$/, ''); };
  if (window.Promise && !Promise.prototype.finally) Promise.prototype.finally = function (f) { return this.then(function (v) { return Promise.resolve(f()).then(function () { return v; }); }, function (e) { return Promise.resolve(f()).then(function () { throw e; }); }); };
  if (window.NodeList && !NodeList.prototype.forEach) NodeList.prototype.forEach = AP.forEach;
  function nodes(args) { var f = document.createDocumentFragment(); AP.forEach.call(args, function (n) { f.appendChild(n instanceof Node ? n : document.createTextNode(String(n))); }); return f; }
  [EP, Document.prototype, DocumentFragment.prototype].forEach(function (P) {
    if (!P.append) P.append = function () { this.appendChild(nodes(arguments)); };
    if (!P.prepend) P.prepend = function () { this.insertBefore(nodes(arguments), this.firstChild); };
    if (!P.replaceChildren) P.replaceChildren = function () { while (this.firstChild) this.removeChild(this.firstChild); this.append.apply(this, arguments); };
  });
  [EP, CharacterData.prototype].forEach(function (P) {
    if (!P.before) P.before = function () { if (this.parentNode) this.parentNode.insertBefore(nodes(arguments), this); };
    if (!P.after) P.after = function () { if (this.parentNode) this.parentNode.insertBefore(nodes(arguments), this.nextSibling); };
    if (!P.replaceWith) P.replaceWith = function () { if (this.parentNode) this.parentNode.replaceChild(nodes(arguments), this); };
    if (!P.remove) P.remove = function () { if (this.parentNode) this.parentNode.removeChild(this); };
  });
  if (!EP.toggleAttribute) EP.toggleAttribute = function (n, f) { var on = f === undefined ? !this.hasAttribute(n) : !!f; if (on) this.setAttribute(n, ''); else this.removeAttribute(n); return on; };
  function scrollFn(rel) { return function (a, b) { var x = typeof a === 'object' && a ? a.left : a, y = typeof a === 'object' && a ? a.top : b;
    if (rel) { x = (x || 0) + this.scrollLeft; y = (y || 0) + this.scrollTop; }
    if (x !== undefined && x === x) this.scrollLeft = x; if (y !== undefined && y === y) this.scrollTop = y; }; }
  if (!EP.scrollTo) EP.scrollTo = scrollFn(false);
  if (!EP.scrollBy) EP.scrollBy = scrollFn(true);
  if (window.HTMLFormElement && !HTMLFormElement.prototype.requestSubmit) HTMLFormElement.prototype.requestSubmit = function () {
    var e = document.createEvent('Event'); e.initEvent('submit', true, true); if (this.dispatchEvent(e)) this.submit(); };
  if (window.AbortSignal && !AbortSignal.timeout) AbortSignal.timeout = function (ms) { var c = new AbortController(); setTimeout(function () { c.abort(); }, ms); return c.signal; };
  if (!window.AbortController) {
    window.AbortController = function () { this.signal = { aborted: false, addEventListener: function () {}, removeEventListener: function () {} }; };
    AbortController.prototype.abort = function () { this.signal.aborted = true; };
    window.AbortSignal = { timeout: function () { return new AbortController().signal; } };
  }
  // aspect-ratio needs Chrome 88: size those boxes from their width instead.
  if (!(window.CSS && CSS.supports && CSS.supports('aspect-ratio', '1 / 1'))) {
    var RATIOS = __RATIOS__, sel = RATIOS.map(function (r) { return r[0]; }).join(','), queued = false;
    var fit = function () { queued = false; AP.forEach.call(document.querySelectorAll(sel), function (el) {
      for (var i = 0; i < RATIOS.length; i++) if (el.matches(RATIOS[i][0])) { var w = el.offsetWidth; if (w) el.style.height = (w * RATIOS[i][1]).toFixed(1) + 'px'; return; } }); };
    var later = function () { if (!queued) { queued = true; requestAnimationFrame(fit); } };
    document.addEventListener('DOMContentLoaded', function () { new MutationObserver(later).observe(document.body, { childList: true, subtree: true }); later(); });
    window.addEventListener('resize', later);
  }
  // Flex gap can't be asked for with @supports: measure it.
  (function () { var d = document.createElement('div'); d.style.cssText = 'display:flex;flex-direction:column;row-gap:1px;position:absolute';
    d.appendChild(document.createElement('div')); d.appendChild(document.createElement('div'));
    document.documentElement.appendChild(d); if (d.scrollHeight !== 1) document.documentElement.className += ' no-fgap'; d.parentNode.removeChild(d); })();
  if (!window.queueMicrotask) window.queueMicrotask = function (f) { Promise.resolve().then(f); };
  if (!window.globalThis) window.globalThis = window;
  // Rows and grids are laid out with CSS grid (Chrome 57). An Android 7 box still on the WebView it shipped with
  // (Chrome 52) draws headings with nothing under them, so it gets a plain screen that says what to update.
  if (!(window.CSS && CSS.supports && CSS.supports('display', 'grid'))) {
    window.__lumenTooOld = true;
    // The page never takes the remote's keys here, so Back leaves the app (MainActivity.sendKey).
    try { Object.defineProperty(window, '__lumenKey', { get: function () { return undefined; }, set: function () {} }); } catch (e) {}
    document.addEventListener('DOMContentLoaded', function () {
      var d = document.createElement('div');
      d.setAttribute('style', 'position:fixed;left:0;top:0;right:0;bottom:0;z-index:99999;background:#100E0C;color:#F2EDE4;font:400 24px/1.5 sans-serif;text-align:center;padding:220px 200px 0');
      d.innerHTML = '<div style="font:700 40px/1.2 sans-serif;margin-bottom:24px">This box needs an update to run Lumen</div>'
        + '<div style="color:#B8B0A2">Lumen needs a newer Android System WebView than this box has. Open the Play Store on this box, update the app called Android System WebView, then open Lumen again.</div>'
        + '<div style="color:#857D70;margin-top:40px;font-size:20px">Press Back to leave.</div>';
      document.body.appendChild(d);
    });
  }
})();
`;
writeFileSync(join(dir, 'compat.js'), polyfills.replace('__RATIOS__', JSON.stringify(ratios)));

// Load the polyfills first (plain script, before the deferred ones).
const idx = join(dir, 'index.html');
const html = readFileSync(idx, 'utf8');
// After the last stylesheet (tv.css), so the page's scripts still run in their own order.
const LAST_CSS = '<link rel="stylesheet" href="/tv.css">';
if (!html.includes(LAST_CSS)) throw new Error('web-compat: index.html no longer links /tv.css last; update LAST_CSS');
// A TV's WebView is 960 CSS pixels wide (1920 at 320dpi). The TV layout is drawn for 1280 by 720, so the page asks
// for that width and the WebView fits it to the screen (MainActivity turns overview mode on). With the browser's
// own "width=device-width" every size came out a third too large and the hero ran off the bottom of the screen.
const VIEWPORT = '<meta name="viewport" content="width=device-width, initial-scale=1">';
const TV_VIEWPORT = '<meta name="viewport" content="width=1280">';
if (!html.includes(VIEWPORT) && !html.includes(TV_VIEWPORT)) throw new Error('web-compat: index.html no longer has the viewport tag this step rewrites; update VIEWPORT');
let out = html.replace(VIEWPORT, TV_VIEWPORT);
if (!out.includes('/compat.js')) out = out.replace(LAST_CSS, LAST_CSS + '\n  <script src="/compat.js"></script>');
if (out !== html) writeFileSync(idx, out);
console.log(`web-compat: lowered JS/CSS to ${JS_TARGET} in ${dir}`);
