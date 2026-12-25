import Foundation
@testable import LumenCore

nonisolated(unsafe) var failures = 0
func expect(_ ok: Bool, _ line: Int = #line) { if !ok { failures += 1; print("FAIL line \(line)") } }

// The same scenarios were run against public/intro.js and public/audio.js in the web app.
// If one side changes, these numbers must change with it.

struct IntroTests {
    final class Clock { var t = Date(timeIntervalSince1970: 0) }

    func learnsRefinesAndReuses() {
        let clock = Clock()
        let L = IntroLearner(now: { clock.t })
        let s = "s:src:3218"
        func tick(_ ep: String, _ t: Double) { L.tick(episodeKey: ep, seriesKey: s, t: t) }

        // Unknown show: no button in the first seconds, then the 85s jump.
        tick("e1", 0); tick("e1", 2)
        expect(!L.shouldShow(episodeKey: "e1", seriesKey: s, t: 2, playing: true))
        tick("e1", 20)
        expect(L.shouldShow(episodeKey: "e1", seriesKey: s, t: 20, playing: true))
        let to = L.skip(episodeKey: "e1", seriesKey: s, t: 20, duration: 3500)
        expect(to == 105)
        tick("e1", 105)
        expect(!L.shouldShow(episodeKey: "e1", seriesKey: s, t: 105, playing: true))
        expect(L.marks[s] == IntroMark(from: 20, to: 105))

        // Seeking back 10s right after keeps the corrected spot.
        clock.t += 5
        tick("e1", 95)
        expect(L.marks[s] == IntroMark(from: 20, to: 95))

        // Next episode: the button shows only inside the learned window, and lands on 95.
        tick("e2", 0); tick("e2", 1.5)
        expect(!L.shouldShow(episodeKey: "e2", seriesKey: s, t: 10, playing: true))
        expect(L.shouldShow(episodeKey: "e2", seriesKey: s, t: 19, playing: true))
        expect(!L.shouldShow(episodeKey: "e2", seriesKey: s, t: 93, playing: true))
        expect(L.skip(episodeKey: "e2", seriesKey: s, t: 19, duration: 3500) == 95)
    }

    func learnsFromManualSkip() {
        let L = IntroLearner()
        let s = "s:src:3712"
        for t in [0.0, 40, 41, 120] { L.tick(episodeKey: "e1", seriesKey: s, t: t) }
        expect(L.marks[s] == IntroMark(from: 41, to: 120))
    }

    func ignoresLateOrHugeSeeks() {
        let L = IntroLearner()
        let s = "s:x"
        for t in [0.0, 10, 400, 405, 1000] { L.tick(episodeKey: "e1", seriesKey: s, t: t) }
        expect(L.marks[s] == nil)
    }
}

struct AudioTests {
    func labels() {
        let out = AudioLabel.display([
            AudioTrackInfo(id: "0", lang: "eng", label: "English", channels: 6, on: true),
            AudioTrackInfo(id: "1", lang: "spa", label: "und", on: false),
            AudioTrackInfo(id: "2", lang: "nor", label: "", on: false),
            AudioTrackInfo(id: "3", lang: "", label: "Track 4", channels: 8, on: false),
        ]).map(\.label)
        expect(out == ["English · 5.1", "Spanish", "Norwegian", "Track 4 · 7.1"])
    }
    func autoPick() {
        let t = [AudioTrackInfo(id: "0", lang: "eng", label: "", on: true), AudioTrackInfo(id: "1", lang: "spa", label: "", on: false)]
        expect(AudioLabel.autoPick(t, preferred: "es")?.id == "1")
        expect(AudioLabel.autoPick(t, preferred: "en") == nil)
        expect(AudioLabel.autoPick(t, preferred: "fr") == nil)
        expect(AudioLabel.lang("en-US") == "en" && AudioLabel.lang("und") == "")
    }
}

struct XtreamTests {
    func titles() {
        expect(Titles.parse("EN | The Bear (2022) 4K").name == "The Bear")
        expect(Titles.parse("EN | The Bear (2022) 4K").year == 2022)
        expect(Titles.parse("[MULTI] Dune: Part Two - 2024").name == "Dune: Part Two")
        expect(Titles.episode("Breaking Bad - S01E02 - Cat's in the Bag...", num: 2) == "Cat's in the Bag...")
        expect(Titles.episode("", num: 3) == "Episode 3")
        expect(Titles.runtime(minutes: 65) == "1h 5m" && Titles.clock(seconds: 3723) == "1:02:03")
    }

    func parsesLenientJSON() {
        let cats: Any = [["category_id": "7", "category_name": " Drama "]]
        let list: Any = [
            ["series_id": 3218, "name": "EN | Breaking Bad (2008)", "category_id": 7, "rating": "9.5", "cover": "http://x/c.jpg"],
            ["series_id": NSNull(), "name": "broken"],
        ]
        let r = XtreamClient.parseLibrary(.series, sourceId: "src", categories: cats, list: list)
        expect(r.items.count == 1)
        expect(r.items[0].key == "s:src:3218" && r.items[0].name == "Breaking Bad" && r.items[0].year == 2008)
        expect(r.items[0].category == "Drama" && r.items[0].rating == 9.5 && r.categories == ["Drama"])

        let info: Any = ["episodes": [
            "2": [["id": "21", "episode_num": "1", "title": "S02E01 - Seven Thirty-Seven", "container_extension": "mkv"]],
            "1": [["id": "12", "episode_num": 2, "title": "Cat's in the Bag"], ["id": "11", "episode_num": 1, "title": "Pilot"]],
        ]]
        let s = XtreamClient.parseSeriesInfo(info, series: r.items[0], sourceId: "src")
        expect(s.seasons == [1, 2] && s.bySeason[1]?.map(\.epId) == ["11", "12"])
        expect(s.next(after: s.bySeason[1]![1])?.title == "Seven Thirty-Seven")
        expect(s.next(after: s.bySeason[2]![0]) == nil)

        let src = XtreamSource(id: "src", name: "P", server: "http://host:80/", username: "u s", password: "p/w")
        expect(src.episodeURL(s.bySeason[2]![0]).absoluteString == "http://host:80/series/u%20s/p%2Fw/21.mkv")
    }
}

IntroTests().learnsRefinesAndReuses()
IntroTests().learnsFromManualSkip()
IntroTests().ignoresLateOrHugeSeeks()
AudioTests().labels()
AudioTests().autoPick()
XtreamTests().titles()
XtreamTests().parsesLenientJSON()
// catLabel: same answers as public/media.js.
expect(Catalog.catLabel("[EN]Thriller&Crime - MultiSub") == "Thriller & Crime")
expect(Catalog.catLabel("EN | ACTION") == "Action")
expect(Catalog.catLabel("| es | COMEDIA") == "Comedia (ES)")
expect(Catalog.titleKey("Amélie", 2001) == "amelie:2001")
expect(Catalog.hue("Dune") == { var h: UInt32 = 0; for u in "Dune".utf16 { h = h &* 31 &+ UInt32(u) }; return Int(h % 360) }())
expect(TMDBRules.pickTrailer([TMDBVideo(key: "aaaaaaaaaaa", site: "YouTube", type: "Teaser", official: true, iso6391: "en", size: 1080),
                              TMDBVideo(key: "bbbbbbbbbbb", site: "YouTube", type: "Trailer", official: false, iso6391: nil, size: 720)]) == "bbbbbbbbbbb")
expect(TMDBRules.pickLogo([TMDBImage(filePath: "/a.svg", iso6391: "en", voteAverage: 9, voteCount: 1, width: 100),
                           TMDBImage(filePath: "/b.png", iso6391: "en", voteAverage: 5, voteCount: 1, width: 100),
                           TMDBImage(filePath: "/c.png", iso6391: "fr", voteAverage: 10, voteCount: 1, width: 100)])?.filePath == "/b.png")
// Live: worked examples from the spec, run against the real web code.
for (raw, want) in [("PT: Sport TV 1 FHD", "Sport TV 1"), ("|UK| Sky Sports Main Event HD", "Sky Sports Main Event"), ("UK: BBC One (Backup)", "BBC One"),
                    ("ES | DAZN LaLiga 4K", "DAZN LaLiga"), ("Eurosport 1 HD ʰᵉᵛᶜ", "Eurosport 1"), ("RTP 1 [PT] (HD)", "RTP 1"), ("SKY SPORTS F1: Grand Prix", "Grand Prix")] {
    if LiveRules.cleanName(raw) != want { print("cleanName \(raw) → \(LiveRules.cleanName(raw))"); failures += 1 }
}
for (g, r, l) in [("|EN|Netflix - MultiSub", "More", "EN|Netflix - MultiSub"), ("PT | SPORTS", "Portugal", "SPORTS"), ("UK Sports", "United Kingdom", "Sports"),
                  ("DE: Sky Sport", "Germany", "Sky Sport"), ("Portugal Sports", "Portugal", "Sports"), ("MBC Group Channels", "Arabic", "MBC Group Channels"),
                  ("US | NBA", "USA", "NBA"), ("Sport TV (PT)", "International sports", "Sport TV (PT)"), ("AR | beIN", "Arabic", "beIN"),
                  ("Netflix+", "Streaming services", "Netflix+"), ("Adults XXX", "Adults", "Adults XXX"), ("Spanish Channels", "Spain", "Channels"), ("|NO| VIAPLAY", "More", "NO| VIAPLAY")] {
    let x = Regions.regionOf(g)
    if x.region != r || x.label != l { print("regionOf \(g) → \(x)"); failures += 1 }
}
expect(Regions.groupLabel("Spanish Channels") == "Spain" && Regions.flag("Norway") == "🇳🇴")
// The web app's data/lumen.json decodes as the TV's store, and PINs hash the same way.
if let d = try? Data(contentsOf: URL(fileURLWithPath: "../../data/lumen.json")) {
    do { let db = try JSONDecoder().decode(LumenDB.self, from: d); print("store: \(db.profiles.count) profile(s), My List \(db.data.values.first?.mlist?.count ?? 0), covers \(db.data.values.first?.covers?.count ?? 0)") }
    catch { print("store decode failed: \(error)"); failures += 1 }
}
expect(Profiles.pinHash(id: "abc", pin: "1234") == "0192a469ec036e5c132a078619179eb88a7242910ed4198bab7a7c99adc6787e")
// Subtitles (public/subs.js parseSubs).
do {
    let srt = "\u{FEFF}1\r\n00:00:01,500 --> 00:00:03,000\r\n<font color=\"red\">Hello</font> <i>there</i>\r\n\r\n2\r\n00:01:02.25 --> 00:01:04.000\r\n{\\an8}Second\r\nline\r\n\r\nbad block\r\n"
    let c = Subs.parse(srt)
    expect(c.count == 2 && c[0].s == 1.5 && c[0].e == 3 && c[0].t == "Hello <i>there</i>" && c[1].s == 62.25 && c[1].t == "Second\nline")
    let vtt = "WEBVTT\n\n01:00:00.000 --> 01:00:01.000 align:start\nHour"
    expect(Subs.parse(vtt).first?.s == 3600)
    expect(Subs.cue(c, at: 2.0, offset: 0)?.t.hasPrefix("Hello") == true && Subs.cue(c, at: 2.0, offset: 1.0) == nil && Subs.cue(c, at: 3.5, offset: 1.0) != nil)
    expect(Subs.langName("pt-br") == "Portuguese (Brazil)" && Subs.langName("xx") == "XX")
    // subFileName(): the same answers as the web app.
    expect(Subs.fileName("Bad.Day.for.the.Cut.2017.WEB-DL.XviD.AC3-FGT") == "WEB-DL XviD AC3-FGT")
    expect(Subs.fileName("Bad.Day.for.the.Cut.2017.720p.NF.WEB-DL.DD5.1.H.264-SiGMA_forced") == "720p NF WEB-DL DD5.1 H.264-SiGMA forced")
    expect(Subs.fileName("Bad.Day.for.the.Cut.2017.1080p.BluRay.H264.AAC-RARBGBad.Day.for.the.Cut.2017.1080p.BluRay.H264.AAC-RARBG") == "1080p BluRay H264 AAC-RARBG")
    expect(Subs.fileName("Show.Name.S02E05.The.Title.1080p.WEB.H264-GRP.srt") == "The Title 1080p WEB H264-GRP")
    expect(Subs.fileName("Some Movie (2019) BluRay 1080p") == "BluRay 1080p" && Subs.fileName("Movie.2017") == "Movie 2017")
    expect(Subs.fileName("plain name") == "plain name" && Subs.fileName("The.Office.3x07.HDTV.XviD-LOL") == "HDTV XviD-LOL" && Subs.fileName("") == "")
    expect(Subs.fileNote(Subs.Result(id: 1, name: "", lang: "en", downloads: 9339, hi: true, ai: false, trusted: true)) == "9,339 downloads · Trusted uploader · For hard of hearing")
    // Lumen's cover picks: the generated copy of public/covers.json answers by type and TMDB id.
    expect(CuratedCovers.poster(type: "movie", id: 28) != nil && CuratedCovers.poster(type: "tv", id: 28) == nil && CuratedCovers.poster(type: "movie", id: 0) == nil)
}

// Apple previews for trailers: the title has to match and the year be within one.
do {
    let rs: [[String: Any]] = [["kind": "feature-movie", "trackName": "Dune: Part Two", "releaseDate": "2024-03-01T08:00:00Z", "previewUrl": "https://x/a.m4v"],
                               ["kind": "feature-movie", "trackName": "Dune", "releaseDate": "1984-12-14T08:00:00Z", "previewUrl": "https://x/b.m4v"]]
    expect(AppleTrailer.pick(rs, title: "Dune - Part Two", year: 2024)?.absoluteString == "https://x/a.m4v")
    expect(AppleTrailer.pick(rs, title: "Dune", year: 2021) == nil)
    expect(AppleTrailer.pick(rs, title: "Dune", year: nil)?.absoluteString == "https://x/b.m4v")
}

// M3U (app.js parseM3U) on the web's own demo playlist and a few odd lines.
do {
    let demo = try String(contentsOf: URL(fileURLWithPath: "../../public/demo.m3u"), encoding: .utf8)
    let d = try M3U.parse(demo, sourceId: "s")
    print("m3u: demo has \(d.channels.count) channels in \(d.groups.count) groups: \(d.channels.prefix(3).map(\.name))")
    expect(!d.channels.isEmpty && d.channels.allSatisfy { !$0.url.isEmpty })
    let t = "#EXTM3U url-tvg=\"http://g.example/a.xml.gz,http://g.example/b.xml\"\r\n#EXTINF:-1 tvg-id=\"bbc1.uk\" tvg-logo=\"ftp://x\" group-title=\"UK, News\",BBC One, HD\r\nhttp://h/1.ts\r\n#EXTINF:-1,\r\n#EXTGRP:Music\r\nhttp://h/live/2.m3u8\r\nhttp://h/3/stream.ts\r\n"
    let p = try M3U.parse(t, sourceId: "s")
    expect(p.channels.count == 3 && p.channels[0].name == "BBC One, HD" && p.channels[0].group == "UK, News" && p.channels[0].logo == "" && p.channels[0].epgId == "bbc1.uk")
    expect(p.channels[1].name == "bbc1.uk" || p.channels[1].name == "Channel 2")
    expect(p.channels[1].group == "Music" && p.channels[2].name == "stream.ts" && p.channels[2].group == "Uncategorized" && p.channels[2].key == "s:http://h/3/stream.ts")
    expect(M3U.guideURLs(t).count == 2)
    do { _ = try M3U.parse("hello", sourceId: "s"); expect(false) } catch { expect((error as? LocalizedError)?.errorDescription == "That doesn't look like an M3U playlist") }
}

// Sports (public/sports.js) and the XMLTV guide (server.js buildEPG).
do {
    let a = Sports.parse("Futebol: Liga Portugal - Benfica vs Porto (Direto)")
    expect(a?.home == "Benfica" && a?.away == "Porto" && a?.comp == "Liga Portugal" && a?.live == true)
    let b = Sports.parse("Piłka nożna: Liga hiszpańska - mecz: Getafe CF - Atletico Madryt")
    expect(b?.home == "Getafe CF" && b?.away == "Atletico Madryt" && b?.comp == "Liga hiszpańska")
    let c = Sports.parse("F1 - Grand Prix de Mónaco (Live)")
    expect(c?.home == nil && c?.event != nil && c?.live == true)
    expect(Sports.parse("Resumo: Benfica x Porto") == nil)
    // A leading live tag is never the competition: the next real part is.
    let lv = Sports.parse("LIVE: Nogomet: 2. Bundesliga: Nurnberg - Osnabruck")
    expect(lv?.comp == "2. Bundesliga" && lv?.home == "Nurnberg" && lv?.away == "Osnabruck" && lv?.live == true)
    expect(Sports.parse("LIVE: Košarka - Euroleague: Efes - Armani")?.comp == "Euroleague")
    expect(Sports.teamName("Real Madryt") == "Real Madrid")
    expect(Sports.teamName("BENFICA") == "Benfica")
    expect(Sports.sameTeam("Sporting", "Sporting CP") && Sports.sameTeam("Ajax", "AFC Ajax Amsterdam") && !Sports.sameTeam("Benfica", "Porto"))
    expect(XMLTV.time("20261127193000 +0100") == 1795807800000 - 3600e3 && XMLTV.time("20261127193000") == 1795807800000)
    expect(XMLTV.text("<![CDATA[A & B]]>") == "A & B" && XMLTV.text(" Tom &amp; Jerry &#233;&#x41; ") == "Tom & Jerry éA")
}

// Guide text (unent in app.js): HTML entities decoded where the text comes in, twice at most, from the XMLTV
// file and from the per-channel short guide alike.
do {
    expect(XMLTV.unent("Tom &amp; Jerry") == "Tom & Jerry")
    expect(XMLTV.unent("It&#039;s &quot;on&quot; &#x41;&#X42; &lt;b&gt; &APOS;x&apos;") == "It's \"on\" AB <b> 'x'")
    expect(XMLTV.unent("a&nbsp;b") == "a b")
    // Encoded twice: two passes. Three times: one layer is left, as on the web.
    expect(XMLTV.unent("A &amp;amp; B &amp;#039;s") == "A & B 's")
    expect(XMLTV.unent("&amp;amp;amp;") == "&amp;")
    // Not entities, or not valid characters: left alone.
    expect(XMLTV.unent("AT&T &bogus; &#0; &#x110000; &#xD800;") == "AT&T &bogus; &#0; &#x110000; &#xD800;")
    expect(XMLTV.unent("") == "" && XMLTV.unent("plain") == "plain")
    func b64(_ t: String) -> String { Data(t.utf8).base64EncodedString() }
    let short: [String: Any] = ["epg_listings": [["title": b64("Tom &amp; Jerry&#039;s"), "description": b64("&quot;Hi&quot; &amp;amp; bye"), "start_timestamp": 100, "stop_timestamp": 200]]]
    let p = LiveRules.parseShortEPG(short)
    expect(p.count == 1 && p.first?.title == "Tom & Jerry's" && p.first?.desc == "\"Hi\" & bye")
    let cached = Guide.from(json: Data(#"{"at":1,"count":1,"progs":{"a":[[1,2,"Law &amp; Order","&#8220;Pilot&#8221;"]]}}"#.utf8))
    expect(cached?.progs["a"]?.first?.title == "Law & Order" && cached?.progs["a"]?.first?.desc == "\u{201C}Pilot\u{201D}")
}

// Live sports as reworked on the web (parseMatch, descMatch and nameFixture in sports.js). These are the web's own
// outputs on real provider listings: home v away [competition].
do {
    func show(_ m: ParsedMatch?) -> String {
        guard let m else { return "nil" }
        return (m.home.map { "\($0) v \(m.away ?? "")" } ?? "event \(m.event ?? "")") + (m.comp.isEmpty ? "" : " [\(m.comp)]") + (m.live ? ", live" : "")
    }
    func eq(_ got: String, _ want: String, _ line: Int = #line) { if got != want { failures += 1; print("FAIL line \(line): got \(got), want \(want)") } }
    // "Away at Home", with the venue in trailing parentheses dropped.
    eq(show(Sports.parse("NBA Basketball ║ Dallas Mavericks at Philadelphia 76ers (Xfinity Mobile Arena, Philadelphia, Pennsylvania, USA)")), "Philadelphia 76ers v Dallas Mavericks [NBA Basketball]")
    eq(show(Sports.parse("Women's College Volleyball ║ University of Wisconsin (Madison) at Pittsburgh (Alamodome, San Antonio, TX, USA)")), "Pittsburgh v University of Wisconsin (Madison) [Women's College Volleyball]")
    // The title is only the competition: the fixture opens the description.
    eq(show(Sports.parse("Live NHL Ice Hockey", desc: "Boston Bruins v St Louis Blues (Face-off 12.00am). Coverage of the inter-conference match from TD Garden.")), "Boston Bruins v St Louis Blues [NHL Ice Hockey], live")
    eq(show(Sports.parse("NFL Football", desc: "Los Angeles Chargers face the San Francisco 49ers to kickstart week 15 of the 2026 NFL campaign.")), "Los Angeles Chargers v San Francisco 49ers [NFL Football]")
    eq(show(Sports.parse("Super League Rugby", desc: "In the penultimate match of the Betfred Super League's Magic Weekend at Elland Road, Catalans Dragons and Hull KR do battle.")), "Catalans Dragons v Hull KR [Super League Rugby]")
    eq(show(Sports.parse("Carabao Cup Football", desc: "Arsenal and Manchester City go head-to-head in the final of the Carabao Cup at Wembley.")), "Arsenal v Manchester City [Carabao Cup Football]")
    // Highlights, old games, talk shows, "Golf at …" and a description with no fixture: not a game.
    eq(show(Sports.parse("Test Cricket", desc: "South Africa v England. Highlights of day one of the First Test in the three-match series.")), "nil")
    eq(show(Sports.parse("PL Greatest Games", desc: "Liverpool v Newcastle United from the 1995/96 season.")), "nil")
    eq(show(Sports.parse("PL Retro", desc: "Wigan Athletic v Arsenal from 2010.")), "nil")
    for t in ["Kings Postgame Live", "Dubs Talk Live", "This is TNT Sports", "Golf at Augusta"] { eq(show(Sports.parse(t)), "nil") }
    eq(show(Sports.parse("PDC World Darts Championship", desc: "Day three of the 2026-27 World Darts Championship at Alexandra Palace in London gets underway.")), "nil")
    // Unchanged.
    eq(show(Sports.parse("Benfica x Porto")), "Benfica v Porto")
    eq(show(Sports.parse("UEFA Champions League: Arsenal v PSG")), "Arsenal v PSG [UEFA Champions League]")
    eq(show(Sports.parse("Formula 1: Grande Prémio (direto)")), "event Formula 1: Grande Prémio, live")

    // Event channels: the fixture is in the channel's name. 17 December 2026, 18:00 UTC (13:00 in New York), viewer in Lisbon.
    let now = 1_797_530_400_000.0, lisbon = TimeZone(identifier: "Europe/Lisbon")!
    func ch(_ name: String, _ group: String = "US | Events", key: String = "s:1") -> Channel {
        Channel(key: key, num: 1, name: name, group: group, logo: "", streamId: "1", epgId: "", lc: Catalog.norm(name))
    }
    func slot(_ name: String) -> Sports.Fixture? { Sports.nameFixture(ch(name), now: now, local: lisbon) }
    /// "15:00 Eastern today": the start, read on a New York clock on the day it is there.
    func eastern(_ f: Sports.Fixture?) -> String {
        guard let f else { return "nil" }
        if f.untimed { return "untimed" }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        let c = cal.dateComponents([.day, .hour, .minute], from: Date(timeIntervalSince1970: f.start / 1000))
        let today = cal.component(.day, from: Date(timeIntervalSince1970: now / 1000))
        return String(format: "%02d:%02d", c.hour ?? -1, c.minute ?? -1) + (c.day == today ? " Eastern today" : " another day") + (f.end - f.start == 3 * 3600e3 ? "" : " (not 3 h)")
    }
    var f = slot("Paramount+ 03 : Arsenal vs PSG @ 3:00 PM ET")
    eq(show(f?.match), "Arsenal v PSG"); eq(eastern(f), "15:00 Eastern today")
    f = slot("PPV 01: UFC 310 Main Card 10:00pm")
    eq(show(f?.match), "event UFC 310 Main Card"); eq(eastern(f), "22:00 Eastern today")
    f = slot("TSN+ 05 : NHL: Leafs @ Bruins | 7:00 PM")
    eq(show(f?.match), "Leafs v Bruins [NHL]"); eq(eastern(f), "19:00 Eastern today")
    f = slot("Tennis 07 : ATP Finals - Sinner vs Alcaraz")
    eq(show(f?.match), "Sinner v Alcaraz [ATP Finals]"); eq(eastern(f), "untimed")
    expect(f?.start == now - 60e3 && f?.end == now + 3 * 3600e3)
    f = slot("MAX US02 : 2026-12-17 20:00 AEW Dynamite")
    eq(show(f?.match), "event AEW Dynamite"); eq(eastern(f), "20:00 Eastern today")
    f = slot("Flo College 12 : Duke at UNC 9PM")
    eq(show(f?.match), "UNC v Duke"); eq(eastern(f), "21:00 Eastern today")
    // Empty slots, channels that aren't slots, and an untimed slot that names no two sides.
    for n in ["Paramount+ 01 :", "NHL 1: [ Live Events ]", "Ligue 1 | Match 1", "US: NBA League Pass 01 HD [ Home ]", "Sky Sports Plus Event 1", "PPV 04: 9 amazing knockouts"] {
        if slot(n) != nil { failures += 1; print("FAIL: a fixture read from “\(n)”") }
    }
    expect(Sports.slotLabel("Paramount+ 03 : Arsenal vs PSG @ 3:00 PM ET") == "Paramount+ 03")
    // A British service prints London time; with no hint, the viewer's own.
    let uk = Sports.nameFixture(ch("Sky Sports+ 04 : Leeds v Hull 8:00pm", "UK | Events"), now: now, local: lisbon)
    expect(uk?.start == 1_797_537_600_000)   // 20:00 in London on the 17th
    let own = Sports.nameFixture(ch("Arena 2 : Benfica vs Porto 20:15", "PT | Desporto"), now: now, local: TimeZone(identifier: "Asia/Tokyo")!)
    expect(own?.start == 1_797_592_500_000)  // it is already the 18th in Tokyo: 20:15 there that day
    // sportsData(): event channels join the guide's matches, are told apart from them, and rank after timed games.
    let guide = Guide(at: now, count: 1, progs: ["x": [GuideProg(start: now - 600e3, end: now + 3000e3, title: "Live NHL Ice Hockey", desc: "Boston Bruins v St Louis Blues (Face-off 12.00am).")]], names: [("x", ["Sky Sports Arena"])], progOrder: ["x"])
    let chans = [ch("Sky Sports Arena", "UK | Sports", key: "s:1"), ch("Paramount+ 03 : Arsenal vs PSG @ 12:30 PM ET", key: "s:2"), ch("Tennis 07 : ATP Finals - Sinner vs Alcaraz", key: "s:3"),
                 ch("PPV 01: UFC 310 Main Card 10:00pm", key: "s:4"), ch("Paramount+ 01 :", key: "s:5"), ch("Paramount+ 09 : Arsenal vs PSG @ 12:30 PM ET", key: "s:6")]
    let ix = Sports.build(guide: guide, channels: chans, hidden: [], teams: ["PSG"], favorites: [], now: now)
    eq(ix.live.map { "\($0.name)\($0.slot ? " slot" : "")\($0.untimed ? " untimed" : "")\($0.mine.isEmpty ? "" : " mine")" }.joined(separator: "; "),
       "Arsenal v PSG slot mine; Boston Bruins v St Louis Blues; Sinner v Alcaraz slot untimed")
    eq(ix.all.map(\.name).joined(separator: "; "), "Arsenal v PSG; Boston Bruins v St Louis Blues; Sinner v Alcaraz; UFC 310 Main Card")
    expect(ix.all.first?.alts.map(\.key) == ["s:6"] && ix.liveChannels.map(\.key) == ["s:2", "s:1", "s:3"])
    // An untimed slot of your team is told once, not on every rebuild (its start moves with the clock).
    var sent: [String: Double] = [:]
    let mineNow = Sports.build(guide: guide, channels: [ch("Tennis 07 : Leafs vs PSG", key: "s:7")], hidden: [], teams: ["PSG"], favorites: [], now: now)
    let later = Sports.build(guide: guide, channels: [ch("Tennis 07 : Leafs vs PSG", key: "s:7")], hidden: [], teams: ["PSG"], favorites: [], now: now + 60e3)
    expect(Sports.due(mineNow, pid: "p", sent: &sent, now: now).count == 1 && Sports.due(later, pid: "p", sent: &sent, now: now + 60e3).isEmpty)
    expect(mineNow.all.first?.id == later.all.first?.id)
}

// Channel logos (mkChannel in app.js): http(s) only, and never LyngSat's, which serves a watermark to hotlinks.
do {
    expect(LiveRules.logo("http://x.example/a.png") == "http://x.example/a.png" && LiveRules.logo("HTTPS://x.example/a.png") == "HTTPS://x.example/a.png")
    expect(LiveRules.logo(nil) == "" && LiveRules.logo("") == "" && LiveRules.logo("ftp://x/a.png") == "")
    expect(LiveRules.logo("https://www.lyngsat.com/logo/tv/bb/bbc-one-uk.png") == "" && LiveRules.logo("http://LYNGSAT.com/a.png") == "" && LiveRules.logo("https://lyngsat.com") == "")
    expect(LiveRules.logo("https://notlyngsat.com/a.png") != "" && LiveRules.logo("https://lyngsat.com.example.org/a.png") != "" && LiveRules.logo("https://x.example/lyngsat.com/a.png") != "")
    let m = try M3U.parse("#EXTM3U\n#EXTINF:-1 tvg-logo=\"https://www.lyngsat.com/logo/tv/aa/a.png\",A\nhttp://h/1.ts\n#EXTINF:-1 tvg-logo=\"https://i.example/b.png\",B\nhttp://h/2.ts", sourceId: "s")
    expect(m.channels.count == 2 && m.channels[0].logo == "" && m.channels[1].logo == "https://i.example/b.png")
    let x = XtreamClient.parseChannels(categories: [["category_id": "1", "category_name": "UK"]],
                                    streams: [["name": "A", "stream_id": 1, "category_id": "1", "stream_icon": "http://cdn.lyngsat.com/a.png"], ["name": "B", "stream_id": 2, "category_id": "1", "stream_icon": "http://i.example/b.png"]], sourceId: "s")
    expect(x.channels.count == 2 && x.channels[0].logo == "" && x.channels[1].logo == "http://i.example/b.png")
}

// Home rows (paintMediaRows in media.js): once ten titles trend, the Top 10 row holds them and the Trending rows carry on after it.
do {
    func item(_ i: Int, _ k: MediaKind) -> MediaItem? {
        MediaItem(kind: k, id: "\(i)", key: "\(k == .movie ? "m" : "s"):s:\(i)", name: "T\(i)", year: nil, poster: "http://p/\(i).jpg",
                  backdrop: "", plot: "", genre: "", rating: 0, category: "c", added: 0, ext: "mp4", tmdb: "")
    }
    let films = (0..<14).compactMap { item($0, .movie) }, series = (100..<108).compactMap { item($0, .series) }
    if films.count == 14 && series.count == 8 {
        // Ranked: ten films first, then four films and eight series.
        let ranked = films.prefix(10) + films.suffix(4) + series
        let picks = ranked.map { Spotlight.Pick(key: $0.key, t: nil, logo: nil, trend: true) }
        let rows = Spotlight.homeRows(picks: picks, films: films, series: series, meta: [:])
        let top = rows.first { $0.id == "top10" }, tf = rows.first { $0.id == "tf" }, ts = rows.first { $0.id == "ts" }
        expect(top?.keys == films.prefix(10).map(\.key))
        expect(tf == nil)                                   // four films left: under the six-title minimum
        expect(ts?.keys == series.map(\.key))
        // Nine trending: no Top 10 row, so nothing is held back.
        let few = Spotlight.homeRows(picks: Array(picks.prefix(9)), films: films, series: series, meta: [:])
        expect(few.first { $0.id == "top10" } == nil && few.first { $0.id == "tf" }?.keys == films.prefix(9).map(\.key))
        // Curated shelves on Home: two Films shelves of twelve titles or more, picked by the day, each list starting
        // at (day * 5) % count, no title twice, five media rows at most of six titles or more.
        let lib = (200..<260).compactMap { item($0, .movie) }
        func sh(_ id: String, _ r: Range<Int>) -> Spotlight.Shelf { Spotlight.Shelf(id: "sh:" + id, title: id, keys: r.map { "m:s:\($0)" }) }
        let shelves = [sh("a", 200..<215), sh("small", 215..<220), sh("b", 220..<240), sh("c", 236..<256)]
        // Day 20000: three shelves qualify (a, b, c). A = [20000 % 3] = c, B = [20007 % 3] = a.
        let day = Date(timeIntervalSince1970: 20000 * 86400 + 60)
        let home = Spotlight.homeRows(picks: [], films: lib, series: [], meta: [:], shelves: shelves, now: day)
        expect(home.map(\.id) == ["sh:c", "sh:a"])
        // c has 20 titles: it starts at (20000 * 5) % 20 = 0. a has 15: it starts at 100000 % 15 = 10 and wraps.
        expect(home.first?.keys == (236..<256).map { "m:s:\($0)" })
        expect(home.last?.keys == (Array(210..<215) + Array(200..<210)).map { "m:s:\($0)" })
        // Day 20002: A = [20002 % 3] = b, B = [20009 % 3] = c, four of whose titles (236...239) b has already shown.
        let next = Spotlight.homeRows(picks: [], films: lib, series: [], meta: [:], shelves: shelves, now: day.addingTimeInterval(2 * 86400))
        expect(next.map(\.id) == ["sh:b", "sh:c"] && next.last?.keys.contains("m:s:238") == false && next.last?.keys.count == 16)
        // One shelf: it is A, and there is no B.
        expect(Spotlight.homeRows(picks: [], films: lib, series: [], meta: [:], shelves: [shelves[0]], now: day).map(\.id) == ["sh:a"])
    } else { print("home rows: MediaItem has fields this check doesn't fill; skipped") }
}

// Watch history (saveProgress, the resume lookup and continueList in media.js).
do {
    func ep(_ id: String, _ n: Int, dur: Double = 0) -> Episode {
        Episode(key: "e:s:" + id, epId: id, ext: "mkv", season: 1, num: n, title: "Episode \(n)", plot: "", still: "", durationSecs: dur, seriesKey: "s:s:9", seriesName: "Show")
    }
    var pr: [String: WatchEntry] = [:], eps: [String: EpisodeMark] = [:]
    // A film at 50%: its place is kept, and Play resumes there.
    Watch.save(.movie(key: "m:s:1"), t: 3000, d: 6000, now: 1000, progress: &pr, eps: &eps)
    expect(pr["m:s:1"] == WatchEntry(t: 3000, d: 6000, at: 1000, kind: "movie") && eps.isEmpty)
    expect(Watch.resume(pr["m:s:1"]) == 3000 && Watch.share(pr["m:s:1"]) == 0.5)
    expect(Watch.cardLabel(pr["m:s:1"]!) == "50m left" && Watch.playLabel(pr["m:s:1"], kind: .movie) == "Resume · 50:00 left")
    // A film at 95%: finished, so its entry goes.
    Watch.save(.movie(key: "m:s:1"), t: 5700, d: 6000, now: 2000, progress: &pr, eps: &eps)
    expect(pr["m:s:1"] == nil && Watch.resume(pr["m:s:1"]) == 0)
    // Exactly 94% is not finished yet (the web tests t / d > 0.94).
    Watch.save(.movie(key: "m:s:2"), t: 94, d: 100, now: 2000, progress: &pr, eps: &eps)
    expect(pr["m:s:2"] != nil && Watch.resume(pr["m:s:2"]) == 0)   // and 94% is too late to resume
    // An episode in progress: the series entry names it, and the episode keeps its own bar.
    let e1 = ep("11", 1), e2 = ep("12", 2, dur: 1500)
    Watch.save(.episode(e1, next: e2), t: 600, d: 2400, now: 3000, progress: &pr, eps: &eps)
    expect(pr["s:s:9"] == WatchEntry(t: 600, d: 2400, at: 3000, kind: "series", ep: "11", season: 1, num: 1, epTitle: "Episode 1"))
    expect(eps["e:s:11"] == EpisodeMark(t: 600, d: 2400, at: 3000) && eps["e:s:11"]?.share == 0.25)
    expect(Watch.resume(pr["s:s:9"], episodeId: "11") == 600 && Watch.resume(pr["s:s:9"], episodeId: "12") == 0)
    expect(Watch.cardLabel(pr["s:s:9"]!) == "S1:E1 · 30m left" && Watch.playLabel(pr["s:s:9"], kind: .series) == "Resume S1:E1")
    // An episode at 95% with one after it: the series moves on to the next, at its start.
    Watch.save(.episode(e1, next: e2), t: 2280, d: 2400, now: 4000, progress: &pr, eps: &eps)
    expect(pr["s:s:9"] == WatchEntry(t: 0, d: 1500, at: 4000, kind: "series", ep: "12", season: 1, num: 2, epTitle: "Episode 2"))
    expect(eps["e:s:11"]?.t == 2280 && Watch.resume(pr["s:s:9"], episodeId: "12") == 0 && Watch.cardLabel(pr["s:s:9"]!) == "S1:E2 · 25m left")
    // The last episode at 95%: nothing left to continue.
    Watch.save(.episode(e2, next: nil), t: 1450, d: 1500, now: 5000, progress: &pr, eps: &eps)
    expect(pr["s:s:9"] == nil && eps["e:s:12"]?.t == 1450)
    // No length yet: nothing is saved. Under 20 seconds in: kept, but Play starts at the beginning.
    Watch.save(.movie(key: "m:s:3"), t: 30, d: 0, now: 6000, progress: &pr, eps: &eps)
    expect(pr["m:s:3"] == nil)
    Watch.save(.movie(key: "m:s:3"), t: 12, d: 5400, now: 6000, progress: &pr, eps: &eps)
    expect(pr["m:s:3"] != nil && Watch.resume(pr["m:s:3"]) == 0 && Watch.cardLabel(pr["m:s:3"]!) == "1h 30m left")
    // Continue watching: one kind for Films or Series, both for Home; most recent first; only what the library still has.
    Watch.save(.episode(e1, next: e2), t: 100, d: 2400, now: 7000, progress: &pr, eps: &eps)
    expect(Watch.continuing(pr, kind: .movie) { _ in true }.map(\.key) == ["m:s:3", "m:s:2"])
    expect(Watch.continuing(pr, kind: nil) { _ in true }.map(\.key) == ["s:s:9", "m:s:3", "m:s:2"])
    expect(Watch.continuing(pr, kind: nil) { $0 != "m:s:3" }.map(\.key) == ["s:s:9", "m:s:2"])
    expect(Watch.left(20) == "1m left" && Watch.playLabel(nil, kind: .series) == "Play S1:E1" && Watch.playLabel(nil, kind: .movie) == "Play")
    // The web's file: numbers or text for an id, and it comes back out with the web's keys.
    let web = #"{"progress":{"m:s:1":{"t":61.5,"d":5400,"at":1797530400000,"kind":"movie"},"s:s:9":{"t":0,"d":1,"at":1797530400001,"kind":"series","ep":4412,"season":"2","num":3,"epTitle":"Pilot"}},"eps":{"e:s:4412":{"t":5,"d":10,"at":1}}}"#
    if let d = try? JSONDecoder().decode(ProfileData.self, from: Data(web.utf8)) {
        expect(d.progress?["m:s:1"]?.t == 61.5 && d.progress?["s:s:9"]?.ep == "4412" && d.progress?["s:s:9"]?.season == 2 && d.eps?["e:s:4412"]?.share == 0.5)
        let out = (try? JSONEncoder().encode(d)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let m = (out?["progress"] as? [String: Any])?["m:s:1"] as? [String: Any]
        expect(m.map { Set($0.keys) } == ["t", "d", "at", "kind"] && (m?["at"] as? Double) == 1797530400000)
    } else { expect(false) }
    // Home's category rows: what room is left of fourteen, two at least.
    expect(HomeRecipe.categoryRoom(continueWatching: true, favorites: true, playlists: 0, teamsOn: true, sportsOn: true, spotlight: true) == 4)
    expect(HomeRecipe.categoryRoom(continueWatching: false, favorites: false, playlists: 0, teamsOn: false, sportsOn: false, spotlight: true) == 8)
    expect(HomeRecipe.categoryRoom(continueWatching: true, favorites: true, playlists: 4, teamsOn: true, sportsOn: true, spotlight: true) == 2)
    expect(HomeRecipe.categoryRoom(continueWatching: true, favorites: true, playlists: 1, teamsOn: false, sportsOn: false, spotlight: false) == 12)
}
// More like this (loadMore in media.js): recommendations first, similar only while fewer than six matched; library
// titles only (by TMDB id, then title and year), the title itself and repeats left out; none under four, twenty at most.
do {
    func film(_ i: Int, tmdb: String = "", year: Int? = 2000) -> MediaItem? {
        MediaItem(kind: .movie, id: "\(i)", key: "m:s:\(i)", name: "Film \(i)", year: year, poster: "", backdrop: "", plot: "", genre: "", rating: 0, category: "c", added: i, ext: "mp4", tmdb: tmdb)
    }
    func res(_ id: Int, _ title: String, _ date: String = "2000-05-01") -> TMDBResult? {
        TMDBResult(id: id, title: title, releaseDate: date)
    }
    let lib = (1...30).compactMap { film($0, tmdb: $0 <= 10 ? "\(1000 + $0)" : "") }
    let ix = LibIndex(lib)
    // By TMDB id (1001...1010 are films 1...10), by title and year (Film 11 on), and two the library doesn't have.
    let rec = [res(1001, "Other name"), res(9, "Film 11"), res(8, "Not in the library"), res(1002, "x"), res(1001, "again"), res(7, "Film 12")].compactMap { $0 }
    let sim = [res(6, "Film 13"), res(1003, "y"), res(5, "Film 14"), res(1002, "repeat")].compactMap { $0 }
    if lib.count == 30 && rec.count == 6 && sim.count == 4 {
        // Four from the recommendations: under six, so similar is read too. The title itself (film 2) is left out.
        let a = MoreLike.pick([rec, sim], type: "movie", index: ix, itemKey: "m:s:2")
        expect(a.map(\.key) == ["m:s:1", "m:s:11", "m:s:12", "m:s:13", "m:s:3", "m:s:14"])
        // Recommendations alone, with the title elsewhere: three match, and under four the row is left out.
        expect(MoreLike.pick([rec], type: "movie", index: ix, itemKey: "m:s:1").isEmpty)
        // Six or more from the recommendations: similar isn't read.
        let many = (1001...1007).compactMap { res($0, "z") }
        expect(MoreLike.pick([many, sim], type: "movie", index: ix, itemKey: "m:s:30").map(\.key) == (1...7).map { "m:s:\($0)" })
        // Twenty at most; a series never answers for a film.
        let lots = (11...30).compactMap { res($0, "Film \($0)") } + (1001...1010).compactMap { res($0, "z") }
        expect(MoreLike.pick([lots], type: "movie", index: ix, itemKey: "none").count == 20)
        expect(MoreLike.pick([rec, sim], type: "tv", index: ix, itemKey: "none").isEmpty)
    } else { print("more like this: types this check doesn't fill; skipped"); failures += 1 }
}
// The demo playlist is public/demo.m3u word for word, and Home is never left without rows: a playlist whose
// categories all score under zero gives its categories as they are, biggest first, adult ones left out. A
// category in the catch-all region goes by its own name.
do {
    if let file = try? String(contentsOf: URL(fileURLWithPath: "../../public/demo.m3u"), encoding: .utf8) {
        func lines(_ s: String) -> [String] { s.replacingOccurrences(of: "\r", with: "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init) }
        var a = lines(Demo.m3u), b = lines(file)
        while a.last == "" { a.removeLast() }
        while b.last == "" { b.removeLast() }
        expect(a == b)
    } else { print("demo playlist: public/demo.m3u not found from here; run lumencheck in apple/LumenCore"); failures += 1 }
    expect(Demo.name == "Demo channels" && Demo.note == "Built-in demo playlist" && Demo.button == "Try with demo channels")
    expect(Demo.isDemo(SourceRec(m3u: Demo.url, id: "d", name: Demo.name)) && !Demo.isDemo(SourceRec(m3u: "http://example.com/list.m3u", id: "x", name: "x")))
    if let p = try? M3U.parse(Demo.m3u, sourceId: "d") {
        expect(p.channels.count == 4)
        let visible = p.groups.map { g in (g, p.channels.filter { $0.group == g }.count) }
        expect(visible.map(\.0) == ["Films", "Test Patterns"] && visible.map(\.1) == [2, 2])
        let rows = Regions.autoHomeGroups(visible, favoritesPerGroup: [:], countries: [])
        expect(rows == ["Films", "Test Patterns"])
        expect(rows.map { Regions.groupLabel($0) } == ["Films", "Test Patterns"])
    } else { print("demo playlist: did not parse"); failures += 1 }
    // Biggest first, ties in their own order, the adult one left out, eight at most.
    let odd = Regions.autoHomeGroups([("Odd A", 1), ("XXX Late", 9), ("Odd B", 5), ("Odd C", 5)], favoritesPerGroup: [:], countries: [])
    expect(odd == ["Odd B", "Odd C", "Odd A"])
    expect(Regions.autoHomeGroups((1...12).map { ("Odd \($0)", 2) }, favoritesPerGroup: [:], countries: []).count == 8)
    // A scored pick is used as it is: the fallback is for an empty one.
    expect(Regions.autoHomeGroups([("Odd A", 1), ("Spanish Channels", 40)], favoritesPerGroup: [:], countries: ["Spain"]) == ["Spanish Channels"])
    // A country stays in front of its category.
    expect(Regions.groupLabel("Spanish Sports") == "Spain · Sports" && Regions.groupLabel("Spanish Channels") == "Spain")
}
// A connection failure is said in plain words (plainError in app.js); any other failure keeps its own message.
do {
    let plain = "Your provider did not answer. Check the internet connection on this device, then try again."
    expect(LoadFailure.noAnswer == plain)
    expect(LoadFailure.message(URLError(.timedOut)) == plain)
    for c in [URLError.Code.cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed] { expect(LoadFailure.message(URLError(c)) == plain) }
    // The same failure as the system hands it over, as an NSError.
    expect(LoadFailure.message(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)) == plain)
    // A 403 from the provider, a login that failed and an answer that can't be read keep their own words.
    expect(LoadFailure.message(XtreamError.http(403)) == "Your provider answered 403.")
    expect(LoadFailure.message(XtreamError.login) == "Login failed. Check the server, username and password.")
    expect(LoadFailure.message(URLError(.badServerResponse)) != plain && LoadFailure.message(URLError(.cancelled)) != plain)
}
// A score needs 20 votes (scoreOf in media.js): the compact score shows the average with 20 votes or more, else nothing.
do {
    expect(TMDBSummary.score(vote: 10.0, votes: 3) == 0)
    expect(TMDBSummary.score(vote: 8.5, votes: 825) == 8.5)
    expect(TMDBSummary.score(vote: 7.1, votes: 19) == 0 && TMDBSummary.score(vote: 7.1, votes: 20) == 7.1)
    expect(TMDBSummary.score(vote: 0, votes: 500) == 0 && TMDBSummary.scoreVotes == 20)
    // On a summary as TMDB answers: no votes given counts as none.
    expect(TMDBSummary(TMDBResult(id: 1, title: "x"), type: "movie").score == 0)
}
// The colour wash under the billboard: a poster's mean colour keeps its hue, with saturation capped at 60% and
// lightness set to 32%; a subject with no picture has its own hue at 45% and 32%.
do {
    func near(_ a: Double, _ b: Double, _ eps: Double = 0.005) -> Bool { abs(a - b) < eps }
    // A loud red: the hue stays, the saturation comes down to the cap.
    let red = Wash.tone(r: 230, g: 20, b: 20)
    expect(near(red.h, 0) && near(red.s, 0.60) && near(red.l, 0.32))
    // A muted blue (hsl 210.6, 24.9%, 40%): under the cap, so its own saturation stays, in whole degrees and percents.
    let blue = Wash.tone(r: 77, g: 102, b: 128)
    expect(blue == Wash.Tone(h: 211, s: 0.25, l: 0.32))
    // A red on the blue side of the circle (hue -10): written as 350.
    expect(Wash.tone(r: 200, g: 40, b: 67).h == 350)
    // Grey has no hue and no saturation: the wash is a plain grey at the set lightness.
    let grey = Wash.tone(r: 128, g: 128, b: 128)
    expect(grey == Wash.Tone(h: 0, s: 0, l: 0.32))
    // Hue runs the whole circle: green at 120, a magenta past 300.
    expect(near(Wash.hsl(r: 0, g: 255, b: 0).h, 120) && near(Wash.hsl(r: 255, g: 0, b: 128).h, 329.9, 0.2))
    // The mean of four opaque pixels. A half-clear pixel counts with its own colour, a clear one as black.
    let m = Wash.mean(premultiplied: [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255])
    expect(near(m.r, 127.5) && near(m.g, 127.5) && near(m.b, 127.5))
    let half = Wash.mean(premultiplied: [100, 0, 0, 128, 0, 0, 0, 0])
    expect(near(half.r, 99.6, 0.1) && half.g == 0)
    expect(Wash.tone(hue: 200) == Wash.Tone(h: 200, s: 0.45, l: 0.32))
    expect(Wash.strength == 0.22 && Wash.centerX == 0.78 && Wash.centerY == 0.70 && Wash.reachX == 0.70 && Wash.reachY == 0.34 && Wash.clearAt == 0.70 && Wash.sampleW == 16 && Wash.sampleH == 24)
}
// Films and Series: where each row is filed in Browse, and which fourteen the page carries (rowGroup and pageRows in media.js).
do {
    typealias R = PageRows.Row
    func g(_ id: String, _ label: String = "") -> String { PageRows.group(id: id, label: label).rawValue }
    expect(g("mine") == "yours" && g("new") == "yours" && g("cont") == "yours" && g("collections") == "yours")
    expect(g("sh:oscars") == "curated" && g("sh:gems") == "curated" && g("sh:us90s") == "places" && g("sh:berlin") == "places" && g("sh:la") == "places" && g("sh:kdrama") == "places" && g("sh:latenight") == "curated")
    for (label, want) in [("Action", "genres"), ("Sci-Fi", "genres"), ("Thriller & Crime", "genres"), ("Family & Fantasy", "genres"), ("Documentary", "genres"), ("Documentarios", "genres"),
                          ("Animation Series", "genres"), ("Science Fiction", "genres"), ("Comedia (ES)", "places"), ("Action (ES)", "places"), ("Western", "genres"),
                          ("Harry Potter Collection", "collections"), ("Star Wars Saga", "collections"), ("Sagas", "collections"), ("Trilogies", "collections"), ("Marvel", "collections"), ("Marvel Studios", "collections"),
                          ("DC Universe", "collections"), ("Dcu", "provider"), ("Korean Cinema", "places"), ("United Kingdom", "places"), ("Italiano", "places"), ("Turkish Series", "places"),
                          ("Netflix", "provider"), ("Amazon", "provider"), ("4K", "provider"), ("Musicals", "provider"), ("Warner", "provider"), ("Crimea", "provider")] {
        if g("c:" + label, label) != want { failures += 1; print("FAIL rowGroup \(label) → \(g("c:" + label, label)), want \(want)") }
    }
    expect(PageRows.collName("Harry Potter Collection") == "Harry Potter" && PageRows.collName("James Bond  COLLECTION") == "James Bond" && PageRows.collName("Collection of Shorts") == "Collection of Shorts")
    // The page: yours, curated (six titles or more), Collections (three collections of two or more), two places by the
    // day, three genres, then the provider's own until fourteen.
    let places = ["europe", "asia", "us70s", "us80s", "berlin"].map { R(id: "sh:" + $0, label: $0, count: 20) }
    var all: [R] = [R(id: "mine", label: "My List", count: 2), R(id: "new", label: "Recently added", count: 40), R(id: "sh:oscars", label: "Oscar winners", count: 30), R(id: "sh:gems", label: "Hidden gems", count: 5)]
    all += places
    all += [R(id: "c:1", label: "Action", count: 100), R(id: "c:2", label: "Comedy", count: 80), R(id: "c:3", label: "Drama", count: 5), R(id: "c:4", label: "Horror", count: 60), R(id: "c:5", label: "Romance", count: 50),
            R(id: "c:6", label: "Netflix", count: 400), R(id: "c:7", label: "Korean Cinema", count: 90), R(id: "c:8", label: "Alien Collection", count: 6), R(id: "c:9", label: "Rocky Collection", count: 1),
            R(id: "c:10", label: "Bond Collection", count: 25), R(id: "c:11", label: "Star Wars Saga", count: 9), R(id: "c:12", label: "Amazon", count: 5)]
    all += (0..<8).map { R(id: "c:p\($0)", label: "Provider \($0)", count: 10) }
    // Day 20000: five places. [20000 % 5] = europe, [20007 % 5] = us70s.
    let day = Date(timeIntervalSince1970: 20000 * 86400 + 5)
    let page = PageRows.page(all, now: day)
    expect(page.rows == ["mine", "new", "sh:oscars", "collections", "sh:europe", "sh:us70s", "c:1", "c:2", "c:4", "c:6", "c:p0", "c:p1", "c:p2", "c:p3"])
    expect(page.collections == ["c:8", "c:10", "c:11"])
    // Continue watching takes one of the fourteen places.
    expect(PageRows.page(all, continuing: true, now: day).rows.count == 13)
    // Day 20003: [20003 % 5] and [20010 % 5] are us80s and europe.
    expect(PageRows.page(all, now: day.addingTimeInterval(3 * 86400)).rows[4...5] == ["sh:us80s", "sh:europe"])
    // Two places or fewer: all of them. Two collections: no Collections row.
    let few = all.filter { !["sh:asia", "sh:us70s", "sh:us80s", "c:11"].contains($0.id) }
    expect(Array(PageRows.page(few, now: day).rows.prefix(6)) == ["mine", "new", "sh:oscars", "sh:europe", "sh:berlin", "c:1"])
    // Browse: every row under its heading, in the hub's order; one-film collections left out; small rows still listed.
    let hub = PageRows.browse(all)
    expect(hub.map(\.title) == ["Curated", "Genres", "Collections", "Countries and eras", "From your provider"])
    expect(hub[0].rows.map(\.id) == ["sh:oscars", "sh:gems"] && hub[1].rows.map(\.id) == ["c:1", "c:2", "c:3", "c:4", "c:5"] && hub[2].rows.map(\.id) == ["c:8", "c:10", "c:11"])
    expect(hub[3].rows.map(\.id) == places.map(\.id) + ["c:7"] && hub[4].rows.first?.id == "c:6" && hub[4].rows.count == 10)
    expect(PageRows.name(all.first { $0.id == "c:10" }!) == "Bond" && PageRows.name(all[2]) == "Oscar winners")
}
// The guide as server.js parsed it, for the two checks below: the newest file in the desktop app's `.cache/epg`.
// (The files are named by a hash of the guide's address, which carries the login: never write one down here.)
func webGuide() throws -> URL {
    let dir = URL(fileURLWithPath: "../../.cache/epg")
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]).filter { $0.pathExtension == "json" }
    let when = { (u: URL) in (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
    guard let newest = files.max(by: { when($0) < when($1) }) else { throw CocoaError(.fileNoSuchFile) }
    return newest
}

// `--sports <dir>`: every title in a real guide against the web's answers. The folder holds expected.json (parse,
// teams and keys as sports.js answers them), guide.xml.gz and guide-meta.json.
if let i = CommandLine.arguments.firstIndex(of: "--sports"), i + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let exp = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("expected.json"))) as! [String: Any]
    var bad = 0, n = 0
    for (t, v) in exp["parse"] as! [String: Any] {
        n += 1
        let s = Sports.parse(t), m = v as? [String: Any]
        let ok: Bool
        if let m {
            ok = s != nil && s!.home == m["home"] as? String && s!.away == m["away"] as? String && s!.event == m["event"] as? String
                && s!.comp == (m["comp"] as? String ?? "") && s!.live == (m["live"] as? Bool ?? false)
        } else { ok = s == nil }
        if !ok { bad += 1; if bad <= 12 { print("parse differs: \(t)\n   web: \(m.map { "\($0)" } ?? "nil")\n   tv:  \(s.map { "\($0)" } ?? "nil")") } }
    }
    print("sports: \(n) titles, \(bad) differ")
    expect(bad == 0)
    var tb = 0
    for (s, v) in exp["teams"] as! [String: [String]] {
        let got = [Sports.teamName(s), Sports.teamId(s), Sports.initials(Sports.teamName(s))]
        if got != v { tb += 1; if tb <= 12 { print("team differs: \(s) web \(v) tv \(got)") } }
    }
    print("teams: \((exp["teams"] as! [String: Any]).count) names, \(tb) differ")
    expect(tb == 0)
    var kb = 0
    for (s, v) in exp["keys"] as! [String: String] where Guide.epgKey(s) != v { kb += 1; if kb <= 8 { print("epgKey differs: \(s) web \(v) tv \(Guide.epgKey(s))") } }
    print("epgKey: \((exp["keys"] as! [String: Any]).count) names, \(kb) differ")
    expect(kb == 0)
    let meta = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("guide-meta.json"))) as! [String: Any]
    let t0 = Date()
    let g = try GuideLoader.parseFile(dir.appendingPathComponent("guide.xml.gz"), now: (meta["at"] as! NSNumber).doubleValue)
    print("xmltv: \(g.count) programmes on \(g.progs.count) channels, \(g.names.count) names, in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s (web: \(meta["count"]!) on \(meta["ids"]!))")
    expect(g.count == (meta["count"] as! NSNumber).intValue && g.progs.count == (meta["ids"] as! NSNumber).intValue)
    // The parsed file must equal the laptop's parse of the real one.
    let lap = Guide.from(json: try Data(contentsOf: webGuide()))!
    var pd = 0
    // The laptop's descriptions were cut at 300 after trimming, so a few end in a space the TV's re-read trims.
    let trimmed = { (l: [GuideProg]) in l.map { GuideProg(start: $0.start, end: $0.end, title: $0.title, desc: $0.desc.trimmingCharacters(in: .whitespacesAndNewlines)) } }
    for (k, l) in lap.progs where g.progs[k].map(trimmed) != trimmed(l) { pd += 1; if pd <= 3 { let a = trimmed(l), b = g.progs[k].map(trimmed) ?? []; let j = (0..<min(a.count, b.count)).first { a[$0] != b[$0] } ?? min(a.count, b.count); print("guide differs on \(k) at \(j) of \(a.count)/\(b.count): \(j < a.count ? "\(a[j])" : "-") vs \(j < b.count ? "\(b[j])" : "-")") } }
    expect(pd == 0)
    let re = Guide.from(json: g.json()!)!
    print("cache round trip: count \(re.count == g.count) names \(re.names == g.names) ids \(re.ids == g.ids) progs \(re.progs == g.progs)")
    expect(re.count == g.count && re.names == g.names && re.ids == g.ids && re.progs == g.progs)
}

// `swift run lumencheck --sportslive ../../data/lumen.json`: the sports index from the provider's channel list
// (one read-only call) and the laptop's parsed guide, with the first profile's hidden groups and teams.
if let i = CommandLine.arguments.firstIndex(of: "--sportslive"), i + 1 < CommandLine.arguments.count {
    let db = try JSONDecoder().decode(LumenDB.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i + 1])))
    if let src = db.activeSource, let pid = db.profiles.first?.id {
        let pd = db.data[pid] ?? ProfileData()
        let (chans, _) = try await XtreamClient(src).channels()
        let g = Guide.from(json: try Data(contentsOf: webGuide()))!
        let hidden = Set(pd.hidden?[src.id] ?? [])
        let teams = (pd.teams ?? []) + ["Benfica", "Real Madrid"]
        let t0 = Date()
        let ix = Sports.build(guide: g, channels: chans, hidden: hidden, teams: teams, favorites: Set(pd.favorites ?? []), now: g.at + 3600e3)
        print("sportslive: \(chans.count) channels, \(chans.filter(Sports.isSportChannel).count) sports channels, \(chans.filter { g.id(for: $0) != nil }.count) with a guide id")
        print("sportslive: \(ix.all.count) matches, \(ix.live.count) live, built in \(String(format: "%.2f", Date().timeIntervalSince(t0))) s")
        for m in ix.live.prefix(6) { print("  live: \(m.name) [\(m.comp)] on \(LiveRules.cleanName(m.ch.name)) mine=\(m.mine)") }
        for m in ix.teamMatches(now: g.at + 3600e3).prefix(6) { print("  team: \(m.name) \(Sports.whenText(m.start, now: g.at + 3600e3)) on \(LiveRules.cleanName(m.ch.name))") }
        print("  suggestions: \(ix.suggestions(now: g.at + 3600e3).prefix(12).map(\.t))")
        expect(ix.all.count > 0)
    }
}

// `swift run lumencheck --logos ../../data/lumen.json`: channel logos from iptv-org for every channel name,
// written to /tmp/lumen-logos.json to compare with the laptop's /api/logos.
if let i = CommandLine.arguments.firstIndex(of: "--logos"), i + 1 < CommandLine.arguments.count {
    let db = try JSONDecoder().decode(LumenDB.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i + 1])))
    if let src = db.activeSource {
        let names = Array(Set(try await XtreamClient(src).channels().channels.map(\.name))).sorted()
        let idx = try await Logos.index(cacheDir: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lumen-logos"))
        var out: [String: String] = [:]
        for n in names { if let u = Logos.match(idx, n) { out[n] = u } }
        print("logos: index \(idx.count) names, \(out.count) of \(names.count) channels matched")
        try JSONSerialization.data(withJSONObject: ["names": names, "tv": out]).write(to: URL(fileURLWithPath: "/tmp/lumen-logos.json"))
        expect(out.count > 0)
    }
}

// `swift run lumencheck --subs`: one OpenSubtitles search (no download) with the key in lumen.config.json.
if CommandLine.arguments.contains("--subs") {
    let cfg = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "../../lumen.config.json"))) as? [String: Any] ?? [:]
    let key = (cfg["openSubtitlesKey"] as? String ?? "").trimmingCharacters(in: .whitespaces)
    let c = Subs.Client(key: key, cacheDir: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lumen-subs"))
    let r = try await c.search(.episode(tmdb: 1396, query: "Breaking Bad", season: 1, episode: 2), lang: "en")
    let m = try await c.search(.movie(tmdb: nil, query: "Heat", year: 1995), lang: "es")
    print("subs: Breaking Bad S1E2 en \(r.count) results, top \(r.first.map { "\($0.name) trusted=\($0.trusted) dl=\($0.downloads)" } ?? "-"); Heat (1995) es \(m.count)")
    expect(!r.isEmpty)
}

// `swift run lumencheck --live ../../data/lumen.json`: read-only calls to the active provider.
if let i = CommandLine.arguments.firstIndex(of: "--live"), i + 1 < CommandLine.arguments.count {
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    let db = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    let house = db["house"] as? [String: Any] ?? [:]
    let sources = house["sources"] as? [[String: Any]] ?? []
    let active = J.str(house["active"])
    if let s = sources.first(where: { J.str($0["id"]) == active }) ?? sources.first {
        let src = XtreamSource(id: J.str(s["id"]), name: J.str(s["name"]), server: J.str(s["server"]), username: J.str(s["username"]), password: J.str(s["password"]))
        let c = XtreamClient(src)
        let series = try await c.library(.series)
        let films = try await c.library(.movie)
        // Category names for the cross-check against public/media.js catLabel (tools/catlabel-check.js).
        let cats = films.categories + series.categories
        try? JSONSerialization.data(withJSONObject: cats.map { [$0, Catalog.catLabel($0)] }).write(to: URL(fileURLWithPath: "/tmp/lumen-catlabels.json"))
        let key = J.str(house["tmdbKey"])
        if !key.isEmpty {
            let t = TMDB(key: key, cacheDir: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lumen-tmdb"))
            let idx = LibIndex(films.items + series.items)
            let tr = Spotlight.trending(await t.trending(), index: idx)
            print("live: trending in library \(tr.count): \(tr.prefix(10).map { $0.0.name })")
            let awards = try? JSONDecoder().decode(Awards.self, from: Data(contentsOf: URL(fileURLWithPath: "../../public/lists/awards.json")))
            let sh = await Shelves.build(.movie, index: idx, awards: awards, tmdb: t)
            print("live: film shelves " + Shelves.list(.movie).map { "\($0.id)=\(sh[$0.id]?.count ?? 0)" }.joined(separator: " "))
            if let bb = series.items.first(where: { $0.name.localizedCaseInsensitiveContains("breaking bad") }), let m = await t.match(bb) {
                let logo = await t.logo(m)
                let f = await t.full(m)
                let cr = f.flatMap { $0.aggregateCredits }.map { TMDBRules.credits($0, tv: true) }
                print("live: \(m.title) tmdb \(m.id) vote \(m.vote) logo \(logo.isEmpty ? "-" : "yes") cert \(f.map { TMDBRules.cert($0, tv: true) } ?? "-") cast \(cr?.cast.prefix(3).map(\.name) ?? []) crew \(cr?.crew.map(\.name) ?? []) trailer \(await t.trailer(m))")
            }
        }
        print("live: \(films.items.count) films, \(series.items.count) series, \(series.categories.count) series categories")
        if let bb = series.items.first(where: { $0.name.localizedCaseInsensitiveContains("breaking bad") }) {
            let info = try await c.seriesInfo(bb)
            let e = info.bySeason[1]?[1]
            print("live: \(bb.name) (\(bb.year.map(String.init) ?? "?")): seasons \(info.seasons), S1E2 = \(e?.title ?? "-"), next = \(e.flatMap { info.next(after: $0)?.title } ?? "-")")
            expect(info.seasons.count > 0)
        }
    }
}
print(failures == 0 ? "all checks passed" : "\(failures) checks failed")
exit(failures == 0 ? 0 : 1)
