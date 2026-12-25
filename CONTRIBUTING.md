# Contributing

One person maintains Lumen, so small and focused pull requests get merged fastest. For anything big, open an issue first and we'll talk it through.

## The one rule

Lumen is two TV apps that must stay feature-identical: the web UI (`public/`, also the Android and Fire TV app) and the native Apple TV app (`apple/`). A change people can see ships on both, with its row in `PARITY.md` updated.

If you can only do one side (no Mac, say), open the pull request anyway and say so. Somebody can port the other half.

## Run it without a provider

```bash
npm start            # the app, on http://localhost:4747
npm run demo         # a stand-in provider, on http://127.0.0.1:8765
```

Sign in to the stand-in with any username and password. Its library is open movies and public-domain films, so screenshots in issues and pull requests are safe to share. Add `?tv` to the app's address and make the window 1280 by 720 to see what a TV sees.

On the Apple TV simulator, a Debug build signs itself in with the launch arguments `-lumenEmpty 1 -lumenServer http://127.0.0.1:8765`.

## Checks

```bash
npm install && npm test                       # web scripts, server, design tokens, covers
cd apple/LumenCore && swift run lumencheck    # Apple TV logic, on a Mac with Swift 6
cd android && ./gradlew compileStoreDebugKotlin
```

Things that catch people out:

- The web scripts are classic scripts that share one scope, so a top-level name used in two files stops the second one loading. `npm test` checks them joined together.
- `public/tokens.css`, `apple/LumenTV/Theme.swift` and `android/app/src/main/res/values/colors.xml` are generated. Edit `tokens.json` and run `node tools/tokens.mjs`.
- Default covers live in `public/covers.json`. Run `node tools/covers.mjs` after changing it.
- The award lists are a Wikidata snapshot. `python3 tools/awards.py` refreshes them.

## Keep logins out

Never commit a provider address, a login, a key or a screenshot of a real library. `lumen.config.json`, `data/` and `apple/LumenTV/DevSource.json` are gitignored because they hold yours. Before you share a build:

```bash
python3 tools/scan_secrets.py path/to/the.apk
```

It looks for your own logins inside the file and prints which ones it found, never their values. Only share the Android `store` flavor and Apple TV Release builds: `personal` and Debug builds carry your login on purpose.
