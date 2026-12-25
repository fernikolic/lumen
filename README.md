# Lumen

An IPTV player for the TV in your living room. It takes an Xtream Codes login or an M3U playlist and turns it into something you'd actually want to browse with a remote.

It runs natively on Apple TV, on Fire TV and Android TV, and in the browser on your computer. Free, open source, no Lumen account, no tracking.

![The Films page on Apple TV](docs/img/home.jpg)

I built it for myself and run it on the TVs at home. A raw playlist is thousands of channels and films filed under names like `|EN| SILENT ERA`. I wanted posters, a guide, and something to watch within a few presses of the remote.

**Lumen is a player and nothing else.** It comes with no channels, no films and no logins. You bring your own source, and it's on you to have the right to watch what's in it.

*The screenshots use the demo library in `tools/open-library.json`: Blender's open movies and films in the public domain.*

## What it does

- **Curated shelves.** Oscar winners, festival winners, arthouse, Nordic noir, Set in Paris. Every shelf holds only titles your own source carries, matched by TMDB id.
- **Films and series.** Posters, backdrops, cast, trailers, seasons, Continue watching, auto next episode.
- **Live TV.** Channels grouped by country, what's on now, an 8-hour guide, favorites, fast zapping.
- **Live sport.** Reads the guide for matches on now. Follow a team and you get a heads-up 10 minutes before kick-off.
- **Skip intro that learns.** Playlists carry no intro markers, so you skip once, nudge it to the right spot, and Lumen keeps it for that show.
- **Profiles.** Each with its own favorites, lists, covers and hidden categories, and a PIN if you want one.
- **Subtitles and audio tracks.** It remembers the language you picked.

![A title page](docs/img/title.jpg)

![Live TV](docs/img/live.jpg)

## Try it on your computer

You need Node 18 or newer. There's nothing to install.

```bash
git clone https://github.com/fernikolic/lumen.git
cd lumen
npm start
```

Open http://localhost:4747 and sign in, or press **Try with demo channels** if you don't have a source.

To see the whole thing with a full library and a guide, run the demo provider in a second terminal and sign in to `http://127.0.0.1:8765` with any username and password:

```bash
npm run demo
```

## Get the posters

Films and series look their best with a TMDB key, which is free for personal use. Make one at [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api) and paste it in Settings › Films and series. Without it Lumen shows whatever artwork your source has.

## Put it on your TV

### Fire TV and Android TV

Download the APK from [Releases](https://github.com/fernikolic/lumen/releases) and sideload it. The Downloader app on the Fire Stick works, and so does `adb install`. [android/README.md](android/README.md) has every step, plus how to build it yourself.

### Apple TV

There's no App Store version, so you build it from a Mac with Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and [CocoaPods](https://cocoapods.org). A free Apple ID is enough. Apps signed that way stop opening after 7 days, and running the install again brings them back with your data still there.

```bash
brew install xcodegen cocoapods
cd apple
LUMEN_TEAM=YOURTEAMID LUMEN_BUNDLE_ID=com.yourname.lumen ./install-tv.sh
```

Pair the Apple TV first in Xcode › Window › Devices and Simulators. Your team id is in Xcode › Settings › Accounts. If your Apple TV isn't called "Living Room", add `LUMEN_TV="Its name"`.

To try it in the simulator, run `./build.sh`, open `Lumen.xcworkspace` and press Run.

## Sources

| Source | What you get |
|---|---|
| Xtream Codes (server, username, password) | Live TV, the guide, films and series |
| M3U link | Live TV, and the guide when the playlist names one (`x-tvg-url`). `get.php` links are tried as Xtream first |
| M3U file | Same, from a file. Computer only |

## What leaves your device

Your logins, profiles, lists and history stay on the device. On the computer that's `data/lumen.json`, readable only by your user account, with provider passwords in plain text inside it.

Lumen talks to your source, and to these:

| Service | For |
|---|---|
| TMDB | Posters, ratings, cast, shelves (only with your key) |
| iptv-org | Channel logos |
| TheSportsDB | Team crests |
| OpenSubtitles | Subtitle search (only with your key) |
| YouTube, and Apple's iTunes search on Apple TV | Trailers |

The desktop server listens on 127.0.0.1 only, and its proxy will fetch any address it's asked for. If you reach it from outside through a tunnel, put a login in front.

## Optional config

Copy `lumen.config.example.json` to `lumen.config.json` to keep your source and keys in a file. That's also where the OpenSubtitles key goes (free at [opensubtitles.com](https://www.opensubtitles.com/en/consumers)). The file is gitignored.

## Keys on the computer

`⌘K` search · arrows move · `↵` watch · `esc` back · `J/K` change channel · `⌫` last channel · `S` favorite · `L` add to playlist · `1–9` jump to a favorite · `E` episodes · `C` audio and subtitles · `F` fullscreen · `P` picture in picture · `⇧P` switch profile · `M` mute · `←/→` seek 10s · `,` settings · `?` all of them

## Good to know

- Many accounts allow one connection at a time. Lumen closes the old stream before it opens the next.
- Chrome can't play AC-3 audio, and browsers in general struggle with MKV, HEVC and DTS. The Apple TV app plays all of those. The Android one plays whatever your box can decode.
- Subtitle search needs an OpenSubtitles key in the config file, so it works on the computer and in TV builds you make yourself. The APK on the Releases page leaves it out.
- AirPlay works from Safari, for HLS channels and MP4 films.
- An Android box still on the WebView that came with Android 7 has to update Android System WebView first. Lumen tells you when that's the case.

## How it fits together

| Piece | Choice |
|---|---|
| Web UI | Plain JavaScript and CSS in `public/`, no framework, no build step |
| Desktop server | `server.js`, Node with zero dependencies: streams, guide parsing, caches |
| Fire TV and Android TV | The same web UI in a WebView over a Media3 player, in `android/` |
| Apple TV | Native SwiftUI and VLCKit in `apple/`, with the logic in the `LumenCore` package |
| Design | `tokens.json` is the one source for colours, type and motion on every platform |

The two TV apps have to stay feature-identical, and [PARITY.md](PARITY.md) tracks that row by row. [DESIGN.md](DESIGN.md) is the design system.

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) first. It's short.

## License

MIT, see [LICENSE](LICENSE). Libraries and data from other people are listed in [THIRD_PARTY.md](THIRD_PARTY.md).

This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.
