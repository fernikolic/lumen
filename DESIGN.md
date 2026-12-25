---
name: Lumen
description: Lamp. A warm dark room where the thing you point at is lit.
colors:
  bg: "#100E0C"
  surface: "#1A1714"
  surface2: "#25211D"
  surface3: "#312C27"
  text: "#F2EDE4"
  text2: "#D2CBBF"
  muted: "#A39B8F"
  faint: "#8A8378"
  accent: "#F0AA50"
  accent-ink: "#1A1206"
  live: "#C43138"
  live-text: "#F2686C"
  danger-fill: "#B92F34"
  ok: "#5CC489"
typography:
  display: { fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif", fontSize: "56px", fontWeight: 700, lineHeight: 0.95, letterSpacing: "-0.035em" }
  page: { fontFamily: "ui-serif, 'New York', 'Iowan Old Style', 'Palatino Linotype', 'Noto Serif', Georgia, serif", fontSize: "32px", fontWeight: 500, lineHeight: 1.1, letterSpacing: "-0.01em" }
  row: { fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif", fontSize: "20px", fontWeight: 700, lineHeight: 1.2, letterSpacing: "-0.005em" }
  label: { fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif", fontSize: "15px", fontWeight: 400, lineHeight: 1.5, letterSpacing: "-0.01em" }
  body: { fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif", fontSize: "14px", fontWeight: 400, lineHeight: 1.3 }
  caption: { fontFamily: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif", fontSize: "12px", fontWeight: 500, lineHeight: 1.2 }
rounded:
  badge: "4px"
  tile: "8px"
  sheet: "16px"
spacing:
  "1": "4px"
  "2": "8px"
  "3": "12px"
  "4": "16px"
  "5": "24px"
  "6": "32px"
  "7": "48px"
  "8": "64px"
components:
  button-primary: { backgroundColor: "{colors.text}", textColor: "{colors.accent-ink}", typography: "{typography.label}", rounded: "{rounded.tile}", height: "44px", padding: "0 22px" }
  button-secondary: { backgroundColor: "{colors.surface2}", textColor: "{colors.text}", typography: "{typography.label}", rounded: "{rounded.tile}", height: "44px", padding: "0 22px" }
  tile: { backgroundColor: "{colors.surface}", textColor: "{colors.text}", rounded: "{rounded.tile}" }
  lit-row: { textColor: "{colors.text}", typography: "{typography.body}", rounded: "{rounded.tile}", padding: "8px 12px" }
  lit-row-selected: { backgroundColor: "{colors.surface2}", textColor: "{colors.text}" }
  lit-row-focus: { backgroundColor: "{colors.text}", textColor: "{colors.accent-ink}" }
  picked: { backgroundColor: "{colors.surface3}", textColor: "{colors.text}", rounded: "{rounded.tile}" }
  sports-card: { backgroundColor: "{colors.surface}", textColor: "{colors.text}", rounded: "{rounded.tile}", width: "312px", padding: "14px 16px 16px" }
  live-pill: { backgroundColor: "{colors.live}", textColor: "{colors.text}", typography: "{typography.caption}", rounded: "999px", height: "20px" }
  switch-on: { backgroundColor: "{colors.accent}", textColor: "{colors.accent-ink}" }
  switch-off: { backgroundColor: "{colors.surface3}", textColor: "{colors.text}" }
  sheet: { backgroundColor: "{colors.surface}", textColor: "{colors.text}", rounded: "{rounded.sheet}" }
  skeleton: { backgroundColor: "{colors.surface2}", rounded: "{rounded.tile}" }
---

# Design System: Lumen

## Overview

**Creative North Star: "Lamp"**

The room is dark and the thing you point at is lit. The ground is a warm black, the type is ivory, and one amber taken from the lamp mark is the light: it glows under the control in focus, fills elapsed time and marks what is switched on or picked. Red is kept for what is live right now.

Lumen has two front ends that share this system. The web UI in `public/` runs in a desktop browser and inside the Android and Fire TV WebView (laid out 1280x720, `body.tv`). The Apple TV app in `apple/LumenTV` is native SwiftUI. Both read their values from `tokens.json`, so a colour, size, corner or timing is decided once.

**Key Characteristics:**
- A warm black ground with three warm surfaces stepping up from it.
- Ivory type and icons. Pure white appears nowhere.
- Amber is light: focus glow, progress, on, picked.
- Focus on a TV has two forms: the lit object and the lit row.
- Sans for the interface, serif for the editorial voice.

## Colors

A warm near-black room, ivory ink, one amber and one red.

### Primary
- **Lamp amber** (`accent`): the amber of the lamp mark. It means lit. Allowed uses: the glow under the focused control, elapsed time in progress and seek bars, a switch that is on, the underline of the selected tab, the edge and tick of what is picked, a player button that is switched on, the edge of a followed team's match and its Following or Your team label.
- **Amber ink** (`accent-ink`): text and icons on amber or ivory fills. Second lines on an ivory fill use this ink at about 70% strength.

### Secondary
- **Live red** (`live`): the fill of the LIVE pill, the pulsing live dot, the guide's now marker.
- **Live red as text** (`live-text`): the word Live on the ground, and error or Remove labels. The fill red is too dark to read as text.
- **Error banner red** (`danger-fill`): error banners, with ivory text.
- **Ready green** (`ok`): the status dot for connected, ready, active.

### Neutral
- **Room** (`bg`): the page ground on every screen, and the Android window colour.
- **Surface** (`surface`): tiles, cards and sports cards at rest, settings sheets.
- **Raised surface** (`surface2`): hovered surfaces, inputs, the selected row in a list, skeletons, secondary buttons on Apple TV.
- **Chip surface** (`surface3`): switches that are off, chips at rest on Apple TV, a picked item's fill.
- **Ivory** (`text`): primary text, icons, the primary button's fill, the fill and edge of focus.
- **Secondary ivory** (`text2`): plots, meta lines, ratings, row titles on the web.
- **Muted** (`muted`) and **Faint** (`faint`): labels, counts, time left. Faint is the quietest text that still passes AA on the ground.
- **Lines**: ivory at 10%, 16% and 28% (`--line`, `--line-2`, `--line-3`; `Theme.line`, `line2`, `line3`).

### Named Rules
**The Lit Rule.** Amber marks something that is lit: in focus, switched on, picked, or already played. Amber never decorates.

**The Live Rule.** The red fill means live now. Errors read in `live-text` and sit on `danger-fill`.

**The Ivory Rule.** The lightest colour on screen is ivory. Dark type on ivory or amber is `accent-ink`.

**The AA Rule.** `tools/tokens.mjs` refuses to write if a listed text and ground pair falls under 4.5:1. A new colour pair is added to that list.

## Typography

**Interface font:** the system sans (SF Pro on Apple, Roboto on Android, Segoe UI on Windows).
**Editorial font:** the system serif (New York on Apple, Noto Serif on Android), medium weight.

**Character:** sans carries everything you operate. Serif is the curator's voice and appears only on names of places and shelves. No typeface is bundled.

### Hierarchy
Six sizes, one scale per platform. The frontmatter holds the desktop values.

| Role | Desktop | TV web | tvOS | Used for |
|---|---|---|---|---|
| `caption` | 12 | 16 | 24 | Badges, counts, time left. The floor |
| `body` | 14 | 18 | 28 | Plots, list rows, tile labels |
| `label` | 15 | 20 | 30 | Buttons, navigation, menu items |
| `row` | 20 | 24 | 36 | Row titles |
| `page` | 32 | 36 | 54 | Page titles |
| `display` | 56 | 56 | 84 | A title drawn in type when there is no title art |

Weights are regular (400), medium (500) and bold (700). The web reads sizes from `--fs-*` and weights from `--w-*`. Apple TV reads `Theme.Size` and uses `Font.lumenSerif` for serif.

### Named Rules
**The Serif Rule.** Serif is used for page titles (Live TV, Films, Series, My List, the guide), curated shelf titles (web rows whose id starts with `sh:`), sheet titles (Settings, Customize), the wordmark and profile initials. Provider category rows and everything you operate stay sans.

**The Floor Rule.** Caption is the smallest text. On a 1080p TV it measures 24 screen pixels on both platforms.

## Layout

A top bar with five destinations, search and profile (the native tab bar on Apple TV), a billboard, then horizontal rows of tiles. Live TV adds a category rail on the left.

- **Margins:** desktop `clamp(32px, 4vw, 60px)`. TV web 64px left and right, 36px top and bottom. tvOS 80pt and 60pt. Both TV values are 5% of the screen.
- **Tiles:** posters are 2:3, channel and episode tiles are 16:9. Posters are 160px wide on TV web and 250pt on tvOS. Channel tiles are `clamp(200px, 17vw, 280px)` on the web and 300pt on tvOS. A sports card is 312px wide on the web.
- **Spacing steps:** 4, 8, 12, 16, 24, 32, 48, 64 (`--sp-1` to `--sp-8`); tvOS multiplies each by 1.5 (`Theme.space`).
- **TV fit:** rail names and poster names take two lines on a TV. The billboard plot shows in one line.
- **Desktop only:** the web folds at 1100, 900, 760, 700, 640, 600 and 560px. The TV layouts are fixed at 1280x720 and 1920x1080.

## Elevation & Depth

Depth comes from the three surface steps. Tiles and posters carry a soft black shadow at rest so artwork sits on the ground. The one coloured shadow is the focus glow.

### Shadow Vocabulary
- **Focus, lit object** (`--focus`: `0 0 0 3px` ivory, `0 14px 44px -6px` amber at 55%): the focused tile, poster, card or button on TV web. On tvOS the same light is `Theme.Focus`: a 4.5pt ivory edge, an amber glow of radius 33 falling 21pt below.
- **Tile at rest** (`0 12px 24px -16px rgba(0,0,0,0.45)`): channel cards.
- **Poster at rest** (`0 1px 2px rgba(0,0,0,0.12), 0 16px 26px -14px rgba(0,0,0,0.35)`).
- **Sheet** (`0 40px 90px -24px rgba(0,0,0,0.45)`): settings sheets.

### Motion
Three durations and one ease-out curve, `cubic-bezier(0.22, 1, 0.36, 1)`.
- **focus, 120ms** (`--t-focus`, `Theme.Motion.focus`): a control answering focus, hover or press.
- **panel, 240ms** (`--t-panel`): drawers, menus, sheets, toasts, images fading in.
- **page, 400ms** (`--t-page`): a page or its backdrop changing.

On a TV only transform and opacity move. Loops and fills (the skeleton, the live dot, the 9 second billboard slide) keep their own times. Reduced motion is honoured on both platforms: the web shortens every transition, Apple TV drops the lift and fades panels.

## Shapes

Three corners. **Badge** (4px web, 6pt tvOS) for badges, tags, progress bars and small marks. **Tile** (8px, 12pt) for tiles, posters, buttons, inputs, list rows and sports cards. **Sheet** (16px, 24pt) for dialogs, menus and panels. Circles are used for faces, crests, round icon buttons and dots. The LIVE pill and the switch are full pills.

## Components

### Buttons
- **Primary** (Play, Watch live, Save, Connect, Try again): ivory fill with amber ink, at rest and in focus.
- **Secondary:** a quiet fill with ivory type. On Apple TV it sits on `surface2` and turns ivory with ink when the remote is on it. On the web it is an ivory wash at 15% and takes the lit object edge and glow.
- **Variants:** round (a single icon in a circle), compact (row headers, caption size), danger (label in `live-text`).
- **Focus and press:** focus lifts the button and throws the amber glow below it. Pressing sets it down. Disabled is 40% opacity on Apple TV.
- Apple TV: `LampButtonStyle`, written `.buttonStyle(.lamp(.primary))`. Web: `.btn.light`, `.btn.glass`, `.btn.line`.

### Tiles
Posters, channel cards, episode stills and person faces. At rest they sit on `surface` with the tile corner. In focus they are the lit object: a lift (1.06 in the tokens), the ivory edge and the amber glow. Progress is a badge-cornered bar along the bottom, filled amber. Apple TV: `.lampGlow()` on the card and `.lampEdge()` on its label. Web: `.tile .card`, `.ptile .poster`, `.utile .u-art`.

### Lit rows
Every row in a list: the Live TV rail, guide cells, episodes, search results, menus, settings rows, the subtitle drawer. Focus fills the row with ivory, and the name, second line, count and icon all turn to amber ink. The selected row that is out of focus sits on `surface2` with ivory type. A lit row lifts 1.02 on Apple TV and stays flat on the web. Apple TV: `LitRow`, and `LitToggle` for a switch row. Web: `.rail-item`, `.ws-row`, `.we-ep`, `.menu-item`, `.set-row`, `.pal-item`, `.g-prog`.

### Sports cards
A `surface` card with the tile corner. Top line: the competition in caption, and the word Live with a red dot in `live-text` when the match is on. Middle: both crests with the team names in bold body, or the channel logo when the sides are unknown. Foot: channel logo and name, time left, and an amber bar for elapsed time. A followed team's match carries an amber edge at 60%. In focus it is a lit object. Web: `.mt`. Apple TV: `MatchTile`.

### Drawers, panels and sheets
A drawer sits beside the picture and stays open after each pick (audio and subtitles, episodes). A sheet is centred (Settings, Customize) with a serif title, the sheet corner and a `surface` fill. Rows inside are lit rows. Tabs inside a sheet are text with an amber underline on the selected one. Panels enter in 240ms and fade under reduced motion (`lampSlide` on Apple TV).

### Switches, live marks, skeletons
- **Switch:** a pill, amber when on, `surface3` when off.
- **LIVE pill:** `live` fill, ivory bold caption in capitals, an ivory dot. The live dot beside a label pulses on a 2 second loop.
- **Skeleton:** a `surface2` block at the size and corner of what is coming. The web sweeps a faint highlight across it every 1.6 seconds. Apple TV pulses its opacity every 1.1 seconds (`Skeleton`, `RowSkeleton`). Both hold still under reduced motion.

### Picked, focused, live
- **Focused:** ivory. An ivory edge with amber glow on an object, an ivory fill with amber ink on a row. There is one focused control on screen.
- **Picked or yours:** a raised fill (`surface3` on the web, `surface2` on Apple TV) with an amber edge at 60% and an amber tick. A picked row that takes focus turns fully ivory, tick included (`restTint`).
- **Selected in a list:** `surface2` with ivory type. Selected tab: amber underline.
- **Live:** red. The pill on artwork, the dot and the word Live on the ground.

## Changing a token

1. Edit `tokens.json`. It is the only place a colour, size, weight, corner, spacing step or duration is decided.
2. Run `node tools/tokens.mjs`. It writes `public/tokens.css`, `apple/LumenTV/Theme.swift` and the Android window colour, and stops if a text pair fails AA.
3. Run `node tools/tokens.mjs --check` to confirm the generated files are current. Never edit the generated files by hand.
4. Verify both platforms as `CLAUDE.md` describes and update the Identity row in `PARITY.md`.

Load order on the web is `tokens.css`, `base.css`, `components.css`, `pages.css`, `tv.css`. New rules use the tokens and never a literal.

## Still literal or platform-specific

- **Apple-only constants** in `enum Lamp` (Components.swift), waiting for a place in `tokens.json`: skeleton pulse 1.1s, row lift 1.02, Top 10 numeral 190pt, round button 72 and 54pt, quiet ink 0.7, pick edge 0.6 at 2pt.
- **Focus on tvOS** adds the edge and glow over the system card lift. The web draws the whole effect itself.
- **Focus lift on TV web** is written per control (1.03 to 1.10). `--focus-scale` is read in one rule.
- **Selected chip:** amber on Apple TV, ivory on the web.
- **Spacing on the web** is mostly literal pixels; `--sp-*` is read in 16 places. Pills (`999px`) and loop times are literal on purpose.
- **Off-palette literals left in `pages.css`:** dialog and toast fill `rgba(42,42,42,0.96)`, the episodes drawer `rgba(12,12,14,0.82)`, cool greys `#141416`, `#111214`, `#16171b`, `#1a1b1f`, the yellow favorite star `#ffd60a` and `#ffd34d`, error pinks `#ffc2c2` and `#ffcaca`, a green partial switch outside sheets. These are leftovers and are not part of Lamp.
- **Backdrop blur** remains on web menus, sheets and the top bar with no TV opt-out.
- **The mark** keeps its own colours from `PRODUCT.md` (ivory `#D6D2CA` on `#140E0A`).

## Do's and Don'ts

### Do:
- **Do** take every colour, size, weight, corner and duration from the tokens: `var(--fs-body)`, `var(--r-tile)`, `Theme.Size.body`, `Theme.Radius.tile`.
- **Do** give every focusable control one of the two focus forms. A thing with artwork or a platter is a lit object. A line in a list is a lit row.
- **Do** carry amber ink through the whole lit row, including counts, icons and second lines.
- **Do** show what is picked with the amber edge and tick, so ivory keeps meaning focus.
- **Do** give every tile and card a picture: artwork, both crests, or the channel logo.
- **Do** ship a visual change on the web and on Apple TV in the same piece of work, with the same labels and timings.

### Don't:
- **Don't** use pure white, a neutral grey or a cool grey. The ground and surfaces are warm and the lightest colour is ivory.
- **Don't** use the red fill for anything that is off air. Progress, selection and the tuned channel are amber or ivory.
- **Don't** use amber as decoration or as a second button colour. Amber text is kept for a state that is on or yours (Following, Your team, a tick).
- **Don't** set text under the caption size on any platform.
- **Don't** set buttons, navigation, list rows or provider category titles in serif.
- **Don't** animate layout, blur or colour-heavy effects on a TV. A Fire TV Stick has to stay smooth.
- **Don't** edit `public/tokens.css` or `Theme.swift` by hand.

## Channel logos

Provider logos arrive in every shape. One rule set on both platforms (`analyze()` and `logoZoom()` in `public/app.js`, `LogoTint` on Apple TV) makes each one readable on a card:

1. A logo with its own solid background (three of its four corners are opaque) fills the card, and the card takes the colour of those corners.
2. A logo that is dark all over is inverted.
3. A colour logo with dark lettering (one in five of its drawn pixels is dark) sits on warm paper (`text2`), in its own colours.
4. Every other logo sits on the flat `surface2` plate.

A logo that floats small in its image is enlarged until it fills 92 percent of its box one way, three times at most, and centred.

## Controls added after the first pass

- A choice between two or three things is a row of chips: amber when picked, ivory on focus. Apple TV has no system segmented control left.
- A text field is a raised surface with a magnifier and a readable placeholder; focus is the ivory edge with the glow.
- A channel tile's caption is two lines of fixed height: the name, then the programme with the time left at the end.
- A poster's caption is the name (two lines at most) with the year and rating directly under it.

## Default covers

`public/covers.json` is a list of covers chosen by eye. A title in it shows that cover unless the viewer picked their own. The brief: one strong image, the title, no billing block, review quotes, laurels or collage of faces. See README.md for how to change it.

## The billboard (TV)

On a TV the top 46 percent of Home, Films and Series describes whatever tile has focus, so nothing has to be opened to learn what a title is. The rows sit under it: the focused row's heading right below the billboard, the next row's heading in view at the bottom of the screen.

- **Film or series:** the backdrop in its own 16:9 shape at the right, as tall as the billboard, its left edge dissolved into the background. On the dark at the left: the kind (Film, Series), the title art or the name, one line of facts (genres, year, runtime or seasons, certificate, rating), two lines of plot.
- **Channel:** the Live pill and the channel's name, the programme on now, its times and time left, the amber bar, what is next. The channel's logo on its plate at the right.
- **Match:** the two crests large at the right, the competition, "Home v Away", the channel, time left and the bar (or the kick-off time for a game still to come).
- **Timing:** the billboard waits 300ms after focus lands before it changes, so moving fast along a row does not make it flicker. New content fades in over the page time (400ms); each layer is solid, so two titles never show through each other.
- **When it shows:** while a tile in the rows has focus. Up from the first row goes to the hero's main button; the hero and the bar return and the billboard fades out. On a row's own buttons (Edit, See all) it keeps what it last showed.
- A title's name is set at display size up to 22 characters and at page size beyond that, two lines at most.

## Rows on a TV

- The focused tile holds one place, the row's left edge, and the row slides under it (web and Android; Apple TV uses the system's own row scrolling). A Top 10 tile is anchored by its numeral.
- The bar steps aside while focus is down the page and returns when focus goes back up to it.
- The safe area: 64px at the sides of a 1280px screen (80pt on Apple TV); the bar's labels start 36px down.

## Search and sheets on a TV

- Search is a screen of its own: the field across the top, then one row of tiles per kind of result (Matches, On now, Channels, Films, Series, Categories). Left and Right walk a row, Up and Down change row and keep the place along it. The lit tile has the same lift, ivory edge and glow as any other.
- The large sheets (Settings, Customize, Choose a cover, Add a source) are pages: the whole screen, one column 920px wide. Small prompts (a PIN, a confirmation) stay small, on the solid surface.

## Browsing

- **Home** follows one recipe, top to bottom: Continue watching, Favorites, My teams, Live sports, Top 10, up to five rows of films and series, the profile's playlists, category rows. Fourteen rows at most. Two of the film rows are curated shelves, a different pair each day. A film row with fewer than six titles is left out. What the viewer chose by hand (favorites, playlists, categories picked in Customize) always shows.
- **Films and Series** carry fourteen rows at most: yours (Continue watching, My List, Recently added), the curated shelves, one row of collections, two shelves of places and eras that change with the day, three genres, then the provider's categories. Everything else is in Browse.
- **Browse** is a page of groups: Curated, Genres, Collections, Countries and eras, From your provider. An entry opens as a page of its own: its name in the serif, its count, a grid of posters with captions.
- **A collection** is one tile: the poster of its best-known film, its name, how many films. It opens as a grid.
- **Continue watching** uses the wide card: the backdrop, the title art over its foot, the amber bar, and under it the name and what is left ("S1:E3 · 23m left", "1h 15m left"). Select resumes at once.
- **Live TV on a TV** is a list with a preview: one channel a line (logo plate, name, what is on, time left), the lit row for focus, and at the right the focused channel in full: logo, times, title, bar, description, what is next. It opens on Favorites.

## A title's page

One surface for a film or a series; a poster opens it at once.

- **Hero:** the backdrop behind, scrimmed at the left and the bottom. At the left: the kind and certificate, the title art or name, one line of facts, three lines of plot, then Play, Trailer, My List, More. Play says what it will do ("Resume S1:E3").
- **More** holds what is used less: Play from the start, Remove from Continue watching, Change cover, playlists.
- **Sections** follow, each a heading and one row that scrolls sideways: Episodes (wide cards: still, number and name, runtime, two lines), Cast (faces), More like this (posters from the library), About (tagline in the serif italic, then facts in three columns with names as links).
- On a TV the bar steps aside and Back closes the page.

## The player on a TV

- The words stand on a floor: the lower half of the picture goes to near black behind the title, the bar and the strip.
- The scrubber is a stop for the remote. With focus it thickens, shows an ivory knob with the amber glow, and a bubble above the knob says the position. Left and Right move through the film from it.
- Each button names itself under its icon while it has focus.

## Motion in use

Three times and one curve: focus 120ms, panel 240ms, page 400ms, ease-out. On a TV things move and fade and do nothing else; there is no blur behind anything. Under Reduce Motion each of these is a cut or a plain fade.

- **Lit numeral:** the Top 10 numerals are the serif on surface3, 1.36 posters tall, behind the poster's left edge. The focused poster's numeral turns amber over the focus time. The tenth place is wider so both figures show.
- **Wash:** the row of tiles sits on a faint pool of the focused title's colour, centred 78% across and 70% down and clear by the billboard's edge. It changes with the billboard over the page time.
- **Poster into page:** a copy of the chosen poster swells and fades as its page comes in, over the page time.
- **Lamp into avatars:** on the first showing after launch the picker's avatars come out of the centre, 50ms apart.
- **Travelling glow (web and Android):** where a move scrolls nothing, the ivory edge and amber glow travel from the old tile to the new over the panel time, then the tile wears its own. On Apple TV each card keeps the system card's own glow and lift.
- **Billboard:** waits 300ms before it changes.

