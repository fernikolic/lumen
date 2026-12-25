#!/usr/bin/env node
// Writes Lumen's design tokens to both apps from tokens.json, so the web UI and the Apple TV app can't drift apart.
//   node tools/tokens.mjs          write public/tokens.css, apple/LumenTV/Theme.swift and the Android window colour
//   node tools/tokens.mjs --check  exit 1 if either file is out of date (nothing is written)
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const T = JSON.parse(readFileSync(join(root, 'tokens.json'), 'utf8'));
const C = Object.fromEntries(Object.entries(T.color).map(([k, v]) => [k, v.hex.toUpperCase()]));
const rgb = (hex) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));
const triplet = (hex) => rgb(hex).join(', ');
const kebab = (s) => s.replace(/[A-Z]/g, (m) => '-' + m.toLowerCase());

// WCAG contrast, so a token change that breaks legibility is caught here and not on a TV.
const lum = (hex) => { const [r, g, b] = rgb(hex).map((v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
const contrast = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
const pairs = [
  ['text', 'bg', 4.5], ['text2', 'bg', 4.5], ['muted', 'bg', 4.5], ['faint', 'bg', 4.5], ['faint', 'surface', 4.5],
  ['muted', 'surface2', 4.5], ['accent', 'bg', 4.5], ['liveText', 'bg', 4.5], ['ok', 'bg', 4.5],
  ['accentInk', 'accent', 4.5], ['accentInk', 'text', 4.5], ['text', 'live', 4.5], ['text', 'dangerFill', 4.5],
];
const fails = pairs.map(([a, b, min]) => [a, b, contrast(C[a], C[b]), min]).filter(([, , r, min]) => r < min);
if (fails.length) {
  for (const [a, b, r, min] of fails) console.error(`contrast: ${a} on ${b} is ${r.toFixed(2)}:1, needs ${min}:1`);
  process.exit(1);
}

const F = T.focus, M = T.motion, S = T.type.scale, R = T.radius, L = T.layout;
const ease = `cubic-bezier(${M.ease.join(', ')})`;
const focusShadow = `0 0 0 ${F.edge}px var(--c-ivory), 0 ${F.glowY}px ${F.glowBlur}px ${F.glowSpread}px rgba(var(--c-accent-rgb), ${F.glowAlpha})`;
const px = (v) => (typeof v === 'number' ? `${v}px` : v);

/* ---------- web ---------- */
const css = `/* Generated from tokens.json by tools/tokens.mjs. Don't edit this file: change tokens.json and run \`node tools/tokens.mjs\`.
   Loaded first: base.css, components.css, pages.css and tv.css build on these values. */
:root {
  color-scheme: dark;

  /* The palette itself. These names are never redefined anywhere, so any rule can lean on them. */
${Object.entries(C).map(([k, v]) => `  --c${kebab(k[0].toUpperCase() + k.slice(1))}: ${v.toLowerCase()};`).join('\n').replace('--c-text:', '--c-ivory:')}
  --c-ivory-rgb: ${triplet(C.text)};
  --c-bg-rgb: ${triplet(C.bg)};
  --c-surface2-rgb: ${triplet(C.surface2)};
  --c-accent-rgb: ${triplet(C.accent)};
  --c-live-rgb: ${triplet(C.live)};

  /* What the stylesheet asks for by role. */
  --bg: var(--c-bg); --wall: var(--c-bg); --wall-hi: var(--c-bg); --wall-lo: var(--c-bg);
  --surface: var(--c-surface); --surface-2: var(--c-surface2); --surface-3: var(--c-surface3);
  --text: var(--c-ivory); --text-2: var(--c-text2); --muted: var(--c-muted); --faint: var(--c-faint);
  --fg: var(--c-ivory-rgb); --ink: var(--c-bg-rgb);
  --line: rgba(var(--c-ivory-rgb), ${T.alpha.line}); --line-2: rgba(var(--c-ivory-rgb), ${T.alpha.line2}); --line-3: rgba(var(--c-ivory-rgb), ${T.alpha.line3});
  --accent: var(--c-accent); --accent-ink: var(--c-accent-ink);
  --live: var(--c-live); --live-text: var(--c-live-text); --danger: var(--c-live-text); --danger-fill: var(--c-danger-fill);
  --ok: var(--c-ok); --star: var(--c-text2); --ring: var(--c-ivory); --beam: var(--c-accent); --amber: var(--c-accent);

  /* Focus is light: an ivory edge and an amber glow that falls below the control. */
  --focus: ${focusShadow};
  --focus-scale: ${F.scale};

  --font: ${T.type.sans};
  --serif: ${T.type.serif};
  --mono: var(--font);
${Object.entries(T.type.weight).map(([k, v]) => `  --w-${k}: ${v};`).join('\n')}
${Object.entries(S).map(([k, v]) => `  --fs-${k}: ${v.desktop}px;`).join('\n')}

${T.space.map((v, i) => `  --sp-${i + 1}: ${v}px;`).join('\n')}
  --r-tile: ${R.tile.web}px;
  --r-sheet: ${R.sheet.web}px;
  --r-badge: ${R.badge.web}px;

  --t-focus: ${M.focus}ms;
  --t-panel: ${M.panel}ms;
  --t-page: ${M.page}ms;
  --ease: ${ease};

  --gutter: ${px(L.safeX.desktop)};
  --safe-y: 0px;
  --tile-w: ${px(L.tileW.desktop)};
}

/* The TV: bigger type (the page is laid out 1280px wide; on a 1080p screen each px is 1.5 screen px) and the 5% safe area. */
body.tv {
${Object.entries(S).map(([k, v]) => `  --fs-${k}: ${v.tv}px;`).join('\n')}
  --safe-x: ${px(L.safeX.tv)};
  --safe-y: ${px(L.safeY.tv)};
}
`;

/* ---------- Apple TV ---------- */
const sw = (hex) => `Color(hex: 0x${hex.slice(1)})`;
const swift = `import SwiftUI

// Generated from tokens.json by tools/tokens.mjs. Don't edit this file: change tokens.json and run \`node tools/tokens.mjs\`.
// The same values go to the web UI as public/tokens.css, so both apps look like one product.
enum Theme {
${Object.entries(T.color).map(([k, v]) => `    /// ${v.use}\n    static let ${k} = ${sw(C[k])}`).join('\n')}
    static let star = text2
    static let line = text.opacity(${T.alpha.line})
    static let line2 = text.opacity(${T.alpha.line2})
    static let line3 = text.opacity(${T.alpha.line3})

    /// TV-distance margins: 5% of the screen.
    static let gutter: CGFloat = ${L.safeX.tvos}
    static let safeY: CGFloat = ${L.safeY.tvos}
    static let tileW: CGFloat = ${L.posterW.tvos}
    static let channelW: CGFloat = ${L.tileW.tvos}

    /// Type sizes in points. Caption is the floor: nothing on a TV is smaller.
    enum Size {
${Object.entries(S).map(([k, v]) => `        /// ${v.use}\n        static let ${k}: CGFloat = ${v.tvos}`).join('\n')}
    }
    enum Radius {
        static let tile: CGFloat = ${R.tile.tvos}
        static let sheet: CGFloat = ${R.sheet.tvos}
        static let badge: CGFloat = ${R.badge.tvos}
    }
    static let space: [CGFloat] = [${T.space.map((v) => v * 1.5).join(', ')}]

    /// Seconds, with the web's one ease-out curve.
    enum Motion {
        static let focus = ${M.focus / 1000}
        static let panel = ${M.panel / 1000}
        static let page = ${M.page / 1000}
        static func ease(_ d: Double) -> Animation { .timingCurve(${M.ease.join(', ')}, duration: d) }
    }
    /// Focus is light: an ivory edge and an amber glow that falls below the control.
    enum Focus {
        static let edge: CGFloat = ${F.edge * 1.5}
        static let glow = accent.opacity(${F.glowAlpha})
        static let glowRadius: CGFloat = ${F.glowBlur * 0.75}
        static let glowY: CGFloat = ${F.glowY * 1.5}
        static let scale: CGFloat = ${F.scale}
    }
}

extension Font {
    /// The editorial voice (New York): page titles and curated shelf titles.
    static func lumenSerif(_ size: CGFloat, weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .serif) }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
    /// The web app's poster placeholder: a hue per title (hue() in app.js).
    static func titleHue(_ s: String) -> Color {
        var h: UInt32 = 0
        for u in s.unicodeScalars { h = h &* 31 &+ u.value }
        return Color(hue: Double(h % 360) / 360, saturation: 0.35, brightness: 0.22)
    }
}
`;

/* ---------- Android shell ---------- */
// The window behind the web page: the same ground, so launch doesn't flash a different black.
const android = `<?xml version="1.0" encoding="utf-8"?>
<!-- Generated from tokens.json by tools/tokens.mjs. -->
<resources><color name="ink">#FF${C.bg.slice(1)}</color></resources>
`;

const out = [[join(root, 'public/tokens.css'), css], [join(root, 'apple/LumenTV/Theme.swift'), swift], [join(root, 'android/app/src/main/res/values/colors.xml'), android]];
if (process.argv.includes('--check')) {
  const stale = out.filter(([p, s]) => !existsSync(p) || readFileSync(p, 'utf8') !== s).map(([p]) => p.replace(root + '/', ''));
  if (stale.length) { console.error('out of date: ' + stale.join(', ') + '. Run `node tools/tokens.mjs`.'); process.exit(1); }
  console.log('tokens are up to date');
} else {
  for (const [p, s] of out) writeFileSync(p, s);
  console.log('wrote public/tokens.css, apple/LumenTV/Theme.swift and android/app/src/main/res/values/colors.xml');
  for (const [a, b] of [['text', 'bg'], ['text2', 'bg'], ['muted', 'bg'], ['faint', 'bg'], ['accent', 'bg'], ['text', 'live']]) console.log(`  ${a} on ${b}: ${contrast(C[a], C[b]).toFixed(1)}:1`);
}
