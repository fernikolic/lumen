# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

People who already pay an IPTV provider (an Xtream Codes login or an M3U playlist) and want a good player for it on the TV in their living room. They hold a remote, sit about three metres from the screen, and the room is usually dim. The devices are a Fire TV or Android TV and an Apple TV; the same web UI also runs in a laptop browser.

Lumen is free and open source (MIT).

## Product Purpose

Lumen turns a raw IPTV subscription (thousands of channels, films and series under provider-made names, with uneven artwork) into something that browses like a streaming service: profiles, a guide, live sport, curated shelves, a learned skip intro.

It works when someone finds something to watch within a few presses of the remote and never has to read the provider's category names to do it.

## Positioning

Curated shelves built only from what the user's own provider carries (Oscar winners, Nordic noir, Set in Paris), matched by TMDB id. An editorial voice over a library the user already pays for.

Lumen is local. There is no Lumen account, and profiles, lists and logins stay on the device.

## Operating Context

- **Input:** a TV remote with arrows, Select, Back, Menu and Play/Pause. Keyboard and pointer on the laptop.
- **Two front ends, one product:** the web UI in `public/` (desktop browser, and inside the Android / Fire TV WebView, laid out 1280 CSS px wide) and a native SwiftUI app on Apple TV (1920pt wide). Every user-facing change ships on both; `PARITY.md` tracks it.
- **Sources:** one provider login shared by the household; each profile keeps its own favorites, playlists, covers and hidden categories.
- **Metadata:** a free TMDB key supplies posters, backdrops, title art, ratings and credits. Without it Lumen shows the provider's own artwork.
- **Guide:** the provider's XMLTV file and per-channel listings; quality varies by provider.

## Capabilities and Constraints

- Live TV with a category rail by country, a guide, live sport with followed teams, zapping, favorites and playlists.
- Films and series with detail pages, seasons and episodes, people pages, trailers, cover picker, subtitles and audio tracks, auto next episode, learned skip intro.
- Profiles with an optional 4-digit PIN.
- Provider logins are never baked into anything uploaded (TestFlight, the shared APK). Only the personal Android flavor and local Debug builds may carry them.
- Many provider accounts allow one connection at a time, so only one stream plays.
- A Fire TV Stick is the weakest target: effects have to stay cheap there.
- One person builds and maintains Lumen.

Decided on 17 December 2026:

- Continue Watching and resume come back, stored on the device per profile.
- The pull-out card folds into the detail page: one detail surface.
- TV navigation stays a top bar (the native tab bar on Apple TV).
- System fonts on each platform; no bundled typeface.

Distribution: source on GitHub, and an APK to sideload. No store listings.

## Brand Commitments

- The name Lumen and the lamp mark: fifteen vertical bars, amber `#F0AA50` and ivory `#D6D2CA` on warm black `#140E0A`.
- The identity direction is "Lamp": a warm dark room, ivory type, one amber accent taken from the mark.
- Voice: plain words that say what a thing does. "Opens on Favorites", "Remove from Home", "Sound is off. Click to unmute".

## Evidence on Hand

- Demo content is `public/demo.m3u` (four public test streams) and `tools/open-library.json` (open movies and public-domain films, served by `npm run demo`). A real provider's library never appears in anything shared.
- `public/lists/awards.json`: a Wikidata snapshot of award winners and Criterion titles behind the curated shelves.
- There are no testimonials, user numbers, press or pricing. Future work must leave those out.

## Product Principles

1. The focused title is always described: name, year, rating and a line of plot, without opening anything.
2. The shelves are the voice. Curated rows get the best position; provider categories come after, with cleaned names.
3. Both TVs behave the same: same labels, same remote keys, same defaults, same timings.
4. Everything works from the remote, from three metres.
5. What Lumen knows stays on the device.

## Accessibility & Inclusion

- The smallest text on a TV is 24px on a 1080p screen (16 CSS px in the Android layout, 24pt on Apple TV).
- Text meets WCAG AA contrast against whatever it sits on, including artwork.
- Every control shows where focus is, and every action is reachable with the remote.
- Reduced motion is honoured on both platforms.
