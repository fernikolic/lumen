# Lumen

Two TV apps that must stay feature-identical:

- **Android / Fire TV** (`android/`): the web UI in `public/` inside a WebView, video in Media3 under it. Desktop browser uses the same `public/`.
- **Apple TV** (`apple/`): native SwiftUI, video in VLCKit (`TVVLCKit` via CocoaPods). Logic that isn't UI lives in `apple/LumenCore`, a Swift package whose checks run on the Mac with `swift run lumencheck`.

## Parity rule

Every user-facing change ships on both platforms in the same piece of work, or it isn't done.

1. Change `public/` (and `android/` if it touches the native player).
2. Make the same change in `apple/`. Port behavior, not code: same labels, same keys/remote buttons, same defaults, same timings.
3. Update the row in `PARITY.md`. A feature that can't match (platform limit) gets a note there saying why and what the Apple TV does instead.
4. Verify both: preview for the web UI, `npm test`, `swift run lumencheck` in `apple/LumenCore`, a tvOS simulator build, and `./gradlew compilePersonalDebugKotlin` for Android. `npm run demo` is a stand-in provider with a public-domain library: use it for anything that doesn't need a real one, and for every screenshot that leaves this machine.

Shared numbers and rules (intro jump 85s, refine window 25s, the audio language map, episode title cleanup) are written once per platform and must match. When one changes, change the other and the tests.

## Never

- Commit a provider login, a key, a real library's screenshot, or a file name from `.cache/epg` (it is a hash of a login).
- Bake provider logins into anything uploaded (TestFlight, the shared APK). Only the `personal` Android flavor and local Debug builds may carry them.
