# Lumen for Fire TV and Android TV

The same UI as the desktop app, served from inside the APK by a small local server (`LocalServer.kt`).
Video plays in Media3 ExoPlayer under a transparent WebView, so the TV's own hardware decoders do the work.
Everything is driven with the remote: arrows, Select, Back, Menu, and the play/pause, rewind, fast-forward and channel keys.

## Build

```bash
npm install            # once, in the repository's root: the web build tools
cd android
./gradlew assembleStoreDebug
```

You need JDK 17 (set `JAVA_HOME` to it), the Android SDK with platform 35, and Node. Tell Gradle where the SDK is with `ANDROID_HOME`, or put `sdk.dir=/path/to/sdk` in `android/local.properties`. The APK lands at `app/build/outputs/apk/store/debug/app-store-debug.apk` (about 6 MB).

There are two flavors:

- **store** ships empty and asks for a source on first launch. This is the one to share, and the one on the Releases page.
- **personal** (`./gradlew assemblePersonalDebug`) bakes in your provider and TMDB key, so the TV opens straight into your library.
  The values come from `../lumen.config.json`. If that file names no provider, the active one saved by the desktop app in `../data/lumen.json` is used.
  Keep this APK to yourself, because it carries your login.

## Put it on a Fire Stick

### One-time setup on the Fire Stick

1. Go to Settings › My Fire TV › About and click the device name seven times. This unlocks Developer options.
2. In Settings › My Fire TV › Developer options:
   - turn on **ADB debugging**;
   - turn on **Apps from Unknown Sources** (on newer models: Install unknown apps, then allow the app you'll install with).
3. Find the Fire Stick's IP address under Settings › My Fire TV › About › Network.

### Option A: install from your computer over Wi-Fi

The computer and the Fire Stick must be on the same network.

```bash
adb connect TV_IP:5555
```

Put your Fire Stick's IP in place of TV_IP. The TV asks once to allow USB debugging from this computer: choose Always allow, then OK.

```bash
adb install -r app/build/outputs/apk/store/debug/app-store-debug.apk
```

Lumen then shows up under Your Apps & Channels. Run the same install command again to update it; your profiles and playlists stay.

### Option B: the Downloader app, no computer needed at the TV

1. Install **Downloader** (by AFTVnews) from the Amazon Appstore, and allow it under Install unknown apps.
2. Put the APK somewhere the Fire Stick can reach over HTTP. A copy from the Releases page works as it is; for one you built:
   ```bash
   cd app/build/outputs/apk/store/debug && python3 -m http.server 8000
   ```
3. In Downloader, enter the APK's address (`http://<your-computer's-ip>:8000/app-store-debug.apk`), then install.
4. Stop the web server afterwards (Ctrl+C).

## Android TV and Google TV

Same steps: enable Developer options (Settings › System › About › click Build seven times), turn on USB debugging, then `adb connect <ip>:5555` and `adb install`.

## What a box needs

- **A 1280 by 720 layout on any TV.** A TV reports 960 by 540 to a WebView. `web-compat.mjs` rewrites the page's viewport tag to `width=1280` and `MainActivity` turns overview mode on, so the page is drawn at the size it was designed for and scaled to the screen.
- **Android System WebView 57 or newer.** Rows and grids are CSS grid. A box still on the WebView that Android 7 shipped with (Chrome 52) shows one screen that says to update Android System WebView. Fire TV keeps its WebView current by itself.

## Test on the emulator

Make an Android TV device in Android Studio's Device Manager (or with `avdmanager`), start it, then:

```bash
adb install -r app/build/outputs/apk/store/debug/app-store-debug.apk
```

Send remote keys with `adb shell input keyevent KEYCODE_DPAD_DOWN` (also `DPAD_CENTER`, `BACK`, `MENU`, `MEDIA_PLAY_PAUSE`).

Worth covering: a current Android TV, and Android 7.1 with its factory WebView 52, which shows the update screen. `adb exec-out screencap -p > shot.png` takes a picture.

A debug build's page can be inspected from your computer while it runs on a box or an emulator:

```bash
adb forward tcp:9333 localabstract:webview_devtools_remote_$(adb shell pidof app.lumen.tv)
```

Then open `chrome://inspect` in Chrome, or read `http://127.0.0.1:9333/json` for the page's DevTools socket.
