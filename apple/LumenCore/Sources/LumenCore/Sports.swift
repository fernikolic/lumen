import Foundation

// Live sports and favorite teams (public/sports.js). Matches come from two places, and only channels in
// categories you haven't hidden count:
// 1. The provider's full guide file (XMLTV): every programme on a sports channel that names a fixture, in its title
//    ("Benfica x Porto", "Arsenal v Chelsea", "Getafe - Atlético", "Dallas Mavericks at Philadelphia 76ers") or, when
//    the title is only the competition ("Live NHL Ice Hockey"), at the start of its description.
// 2. Event channels. Most sports channels have no guide at all: the provider writes tonight's fixture into the
//    channel's own name ("Paramount+ 03 : Arsenal vs PSG @ 3:00 PM ET"). Those names are read too, and refreshed.

public struct ParsedMatch: Hashable, Sendable {
    public var home: String?
    public var away: String?
    public var event: String?
    public var comp: String
    public var live: Bool
}

public struct Match: Identifiable, Hashable, Sendable {
    /// An untimed slot is given "a minute ago" as its start on every rebuild: its identity is the fixture alone.
    public var id: String { key + "@" + (untimed ? "today" : String(Int(start))) }
    public var home: String?
    public var away: String?
    public var event: String?
    public var comp: String
    public var live: Bool
    public var start: Double
    public var end: Double
    public var ch: Channel
    public var title: String
    public var key: String
    public var solo: Bool
    public var mine: [String]
    public var alts: [Channel] = []
    /// Read from an event channel's name (nameFixture), and whether that name gave no time.
    public var slot = false
    public var untimed = false

    public var isTeams: Bool { home != nil }
    /// matchTitle(): "Benfica v Porto", or the event.
    public var name: String { home.map { "\($0) v \(away ?? "")" } ?? event ?? title }
    public func onAir(_ now: Double = Sports.nowMs()) -> Bool { start <= now && end > now }
    public func progress(_ now: Double = Sports.nowMs()) -> Double { min(1, max(0, (now - start) / (end - start))) }
}

public enum Sports {
    public static func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

    static let sportCh = JSRe(#"sport|dazn|espn|eleven|bein|eurosport|arena|tsn|ssc|setanta|laliga|la liga|bundesliga|serie a|ligue ?1|premier|nba|nfl|nhl|mlb|ufc|tennis|golf|\bf1\b|motor|racing|polsat ?sport|ziggo|viaplay|movistar|benfica|btv|canal 11|v ?sport|supersport|deportes|tudn|tyc|bt ?sport|tnt ?sports|futbol|football|calcio|\bliga\b|sky ?sport|match!"#, i: true)
    static let sportGroup = JSRe(Regions.sportRe, i: true)
    public static func isSportChannel(_ c: Channel) -> Bool { sportGroup.test(c.group) || sportCh.test(c.name) }

    static let notMatch = JSRe(#"\b(replay|repeti[cç][aã]o|reprise|resumo|resumen|rescaldo|highlights?|melhores momentos|magazine|preview|antevis[aã]o|pr[eé][- ]?jogo|pre[- ]?match|post[- ]?match|p[oó]s[- ]?jogo|best of|cl[aá]ssicos?|classics?|review|noticias|not[ií]cias|news|est[uú]dio|studio|countdown|zusammenfassung|wiederholung|r[eé]sum[eé]|rediff|differita|sintesi|skr[oó]t|powt[oó]rka|en diferido|diferido|gols? da rodada|podsumowanie|magazyn|przed meczem|po meczu|goals?|análise|analysis|draw|sorteio)\b|\(r\)|\brep\b|\b\d{1,2}[./]\d{1,2}[./](19|20)\d{2}\b"#, i: true)
    /// NOT_GAME: shows around a game, and old games sold as programmes: never the game itself.
    static let notGame = JSRe(#"\b(post[- ]?game|pre[- ]?game|talk|podcast|show|tonight|retro|greatest|years|archives?|official film|specials?|coming soon|through the night|rewind|flashback|programmes?|programming|teleshopping)\b|^this is\b"#, i: true)
    /// VENUE_TAIL: a venue at the end of a US listing: "(Xfinity Mobile Arena, Philadelphia, Pennsylvania, USA)".
    static let venueTail = JSRe(#"\s*\((?:[^()]*,[^()]*|[^()]*\b(?:arena|stadium|stadion|center|centre|field|park|dome|garden|coliseum|speedway|raceway)\b[^()]*)\)\s*$"#, i: true)
    /// AT_BAD: "Golf at Augusta", "Live at the Apollo": not a visiting team.
    static let atBad = JSRe(#"^(live|golf|racing|darts|cricket|snooker|rugby|boxing|cycling|athletics|tennis|football|soccer|basketball|hockey|baseball|wrestling|night|day|morning)$"#, i: true)
    static let liveTag = JSRe(#"\b(direto|ao vivo|en vivo|en directo|directo|en direct|in diretta|diretta|canl[ıi]|na żywo|uživo|live)\b|\((d|l)\)"#, i: true)
    static let sideBad = JSRe(#"^(final|finals|semi-?finals?|quarter-?finals?|round|day|dia|jornada|race|corrida|qualifying|qualifica[cç][aã]o|treinos?|practice|live|direto|en vivo|ao vivo|play-?offs?|group|grupo|game|games|jogos?|match|mecz|partido|spiel|\d+)\b"#, i: true)
    static let generic = JSRe(#"^(futebol|football|soccer|fútbol|futbol|piłka nożna|mecz|jogos?|games?|partido|spiel|match|sport|desporto|deportes|calcio|tenis|tennis|basquetebol|basketball|koszykówka|nogomet|košarka|kosarka|rukomet|odbojka|fudbal|fussball|fußball|voetbal|fotball|fotboll|labdarúgás|ποδόσφαιρο|futebol ao vivo)$"#, i: true)
    static let letter = JSRe(#"\p{L}"#)
    static let ws = JSRe(#"\s+"#)

    static func sideOk(_ s: String) -> Bool {
        s.jsLength >= 2 && s.jsLength <= 42 && !sideBad.test(s) && letter.test(s) && ws.split(s).count <= 6
    }
    static let tidyA = JSRe(#"^[\s\-–—|:.,]+"#), tidyB = JSRe(#"\s*\b(direto|ao vivo|en vivo|live)\b\s*$"#, i: true), tidyC = JSRe(#"[\s.,;:]+$"#)
    static func tidySide(_ s: String) -> String { tidyC.replace(tidyB.replace(tidyA.replace(s, g: false), g: false), g: false).jsTrim }

    static let tags = JSRe(#"\s*\((?:direto|live|en vivo|ao vivo|d|l|hd|uhd|4k)\)\s*"#, i: true)
    static let spaces2 = JSRe(#"\s{2,}"#)
    static let segSplit = JSRe(#"\s+[-–—|]\s+|:\s+"#)
    static let season = JSRe(#"^\d{2,4}([/-]\d{2,4})?$"#)
    /// LIVE_ONLY: a part of a title that is only the live tag ("LIVE: Nogomet: 2. Bundesliga: ..."). It is never the competition.
    static let liveOnly = JSRe(#"^(direto|ao vivo|en vivo|en directo|directo|en direct|in diretta|diretta|canl[ıi]|na żywo|uživo|live)$"#, i: true)
    static let seasonTail = JSRe(#"\s+\d{2,4}[/-]\d{2,4}$"#)
    static let versus = JSRe(#"^(.+?)\s+(?:vs\.?|v\.?|x|×|@)\s+(.+)$"#, i: true)
    static let bar = JSRe(#"\s*║\s*"#)
    static let atSides = JSRe(#"^([A-Z0-9].*?)\s+at\s+([A-Z0-9].+)$"#)
    static let theStart = JSRe(#"^the\b"#, i: true)
    static let compEdges = JSRe(#"^[\s:–-]+|[\s:–-]+$"#)

    // The fixture a guide writes at the start of a description when its title is only the competition:
    // "Boston Bruins v St Louis Blues (Face-off 12.00am). Coverage of…", "Los Angeles Chargers face the San Francisco 49ers to…",
    // "…, Catalans Dragons and Hull KR do battle." Highlights and old games say so, and are left out.
    static let descOld = JSRe(#"\b(highlights?|look back|revisit|re-?live|classic|best of|replay|archive|documentary|episode|recap|rerun|encore|from (?:the )?(?:19|20)\d{2})\b"#, i: true)
    static let descVs = JSRe(#"^(?:live[:.,]?\s+)?(?:the\s+)?(.{2,42}?)\s+(?:vs?\.?)\s+(?:the\s+)?(.{2,42}?)(?=\s*(?:[(.,;:]|\s[-–]\s|$)|\s+(?:in|at|from|as|live|on)\b)"#)
    static let descVerb = JSRe(#"^(?:the\s+)?(.{2,42}?)\s+(face|host|take on|entertain|welcome|visit|travel to)\s+(?:the\s+)?(.{2,42}?)(?=\s+(?:to|in|at|as|for|on|with|after|looking)\b|[.,;(]|$)"#)
    static let descAnd = JSRe(#"(?:^|,\s+)(?:the\s+)?([A-Z][^,.]{1,40}?)\s+and\s+(?:the\s+)?([A-Z][^,.]{1,40}?)\s+(?:go head-to-head|do battle|clash|face off|lock horns|collide|square off)\b"#)
    static let visits = JSRe("visit|travel")
    // A side in running text is a run of name words: "Wellington Phoenix cross the Tasman to" opens with
    // "Wellington Phoenix", "Live coverage as Liverpool" ends with "Liverpool".
    static let sideJoin = JSRe(#"^(de|da|do|dos|del|della|di|la|le|el|al|of|the|and|und|y|e|van|der|den|ten|st|&)$"#, i: true)
    static let nameWord = JSRe(#"^[A-Z0-9\u00C0-\u00DE(#]"#)

    /// properSide(): the run of name words at the start of a phrase, or at its end.
    static func properSide(_ s: String, fromEnd: Bool = false) -> String {
        var words = ws.split(tidySide(s))
        if fromEnd { words.reverse() }
        var out: [String] = []
        for w in words { if nameWord.test(w) || (!out.isEmpty && sideJoin.test(w)) { out.append(w) } else { break } }
        while let l = out.last, sideJoin.test(l) { out.removeLast() }
        if fromEnd { out.reverse() }
        return out.joined(separator: " ")
    }
    /// descMatch(): the two sides named at the start of a description, home first, or nil.
    static func descMatch(_ desc: String?) -> (String, String)? {
        let d = String(decoding: Array((desc ?? "").jsTrim.utf16.prefix(220)), as: UTF16.self)
        if d.isEmpty || descOld.test(d) { return nil }
        func pair(_ a: String, _ b: String) -> (String, String)? { !a.isEmpty && !b.isEmpty && sideOk(a) && sideOk(b) ? (a, b) : nil }
        if let m = descVs.match(d), let a = m[1], let b = m[2], let r = pair(properSide(a, fromEnd: true), properSide(b)) { return r }
        if let m = descVerb.match(d), let a = m[1], let v = m[2], let b = m[3], let r = pair(properSide(a), properSide(b)) {
            return visits.test(v) ? (r.1, r.0) : r
        }
        if let m = descAnd.match(d), let a = m[1], let b = m[2] { return pair(properSide(a, fromEnd: true), properSide(b)) }
        return nil
    }
    static let colon = JSRe(#":\s+"#)
    static let dash = JSRe(#"\s+[-–]\s+"#)
    static let dashEnd = JSRe(#"\s+[-–]\s*$"#)

    /// parseMatch(): two sides and a competition, a live event, or nil for replays, studios, magazines and talk shows.
    /// `desc` is the programme's description: when the title is only the competition, the fixture is read from there.
    public static func parse(_ raw: String, desc: String? = nil) -> ParsedMatch? {
        let title = raw.jsTrim
        if title.isEmpty || notMatch.test(title) || notGame.test(title) { return nil }
        let live = liveTag.test(title)
        let clean = spaces2.replace(tags.replace(venueTail.replace(bar.replace(title, " - "), "", g: false), " "), " ").jsTrim
        let segs = segSplit.split(clean).map(\.jsTrim).filter { !$0.isEmpty }
        func comp(_ skip: Int) -> String {
            let rest = segs.enumerated().filter { $0.offset != skip }.map(\.element).filter { !generic.test($0) && !liveOnly.test($0) && !season.test($0) }
            return seasonTail.replace(rest.first ?? "", g: false).jsTrim
        }
        for i in stride(from: segs.count - 1, through: 0, by: -1) {
            if let m = versus.match(segs[i]), let a = m[1], let b = m[2], sideOk(a), sideOk(b) {
                return ParsedMatch(home: tidySide(a), away: tidySide(b), event: nil, comp: comp(i), live: live)
            }
        }
        // US listings name the visitors first: "Dallas Mavericks at Philadelphia 76ers".
        for i in stride(from: segs.count - 1, through: 0, by: -1) {
            if let m = atSides.match(segs[i]), let a = m[1], let b = m[2], sideOk(a), sideOk(b), !atBad.test(a.jsTrim), !theStart.test(b) {
                return ParsedMatch(home: tidySide(b), away: tidySide(a), event: nil, comp: comp(i), live: live)
            }
        }
        // "Piłka nożna: Liga hiszpańska - mecz: Getafe CF - Atletico Madryt"
        let parts = colon.split(clean)
        if parts.count > 1 {
            let p = dash.split(parts[parts.count - 1])
            if p.count == 2, sideOk(p[0]), sideOk(p[1]) {
                let head = dash.split(parts.dropLast().joined(separator: " - ")).filter { !generic.test($0.jsTrim) && !liveOnly.test($0.jsTrim) }
                return ParsedMatch(home: tidySide(p[0]), away: tidySide(p[1]), event: nil, comp: (head.first ?? "").jsTrim, live: live)
            }
        }
        // "Live NHL Ice Hockey", with "Boston Bruins v St Louis Blues (Face-off 12.00am)." under it.
        if let dm = descMatch(desc) {
            let c = spaces2.replace(compEdges.replace(liveTag.replace(clean, "", g: false), ""), " ").jsTrim
            return ParsedMatch(home: dm.0, away: dm.1, event: nil, comp: c, live: live)
        }
        // A live event that isn't one team against another: a race, a final, a fight night.
        if live {
            let e = spaces2.replace(dashEnd.replace(liveTag.replace(clean, "", g: false), "", g: false), " ").jsTrim
            return ParsedMatch(home: nil, away: nil, event: e, comp: "", live: true)
        }
        return nil
    }

    // MARK: event channels
    // "Paramount+ 03 : Arsenal vs PSG @ 3:00 PM ET", "PPV 01: UFC 310 Main Card 10:00pm", "TSN+ 05 : NHL: Leafs @ Bruins | 7:00 PM".
    // The part before the colon is the slot; an empty slot ("Paramount+ 03 :", "NHL 1: [ Live Events ]") has nothing on.

    static let slotRe = JSRe(#"^(.{2,40}?\d{1,3}\s*(?:hd|fhd|uhd|4k)?)\s*[:|]\s*(.+)$"#, i: true)
    static let slotEmpty = JSRe(#"^(?:\[.*\]|(?:match|event|live|ppv|game|channel|feed|stream|backup|home|away|raw)\s*\d*|no (?:event|game|match).*|offline|n\/?a|tba|tbd|-+)$"#, i: true)
    /// TZ: the zone a slot's time is written in.
    static let zones: [String: String] = ["et": "America/New_York", "est": "America/New_York", "edt": "America/New_York", "ct": "America/Chicago", "cst": "America/Chicago", "cdt": "America/Chicago",
                                          "mt": "America/Denver", "pt": "America/Los_Angeles", "pst": "America/Los_Angeles", "pdt": "America/Los_Angeles",
                                          "gmt": "Europe/London", "bst": "Europe/London", "uk": "Europe/London", "utc": "UTC", "cet": "Europe/Paris", "cest": "Europe/Paris"]
    static let zoneUS = JSRe(#"(^|\W)(us|usa|ca)(\W|$)|paramount|\bmax\b|espn|peacock|\bflo\b|nba|nhl|nfl|mlb|milb|tsn|ppv"#, i: true)
    static let zoneUK = JSRe(#"(^|\W)uk(\W|$)|sky|tnt|premier sports"#, i: true)
    /// zoneGuess(): when a slot gives no zone, US and Canadian services print Eastern time, British ones London time,
    /// the rest the viewer's own ("").
    static func zoneGuess(_ s: String) -> String { zoneUS.test(s) ? zones["et"]! : zoneUK.test(s) ? zones["uk"]! : "" }

    /// zonedToday(): "h:mm today" in a time zone (the viewer's own when it's empty or unknown), in ms.
    static func zonedToday(_ h: Int, _ min: Int, zone: String, now: Double, local: TimeZone = .current) -> Double {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = (zone.isEmpty ? nil : TimeZone(identifier: zone)) ?? local
        let d = Date(timeIntervalSince1970: now / 1000)
        var c = cal.dateComponents([.year, .month, .day], from: d)
        c.hour = h; c.minute = min; c.second = 0
        return (cal.date(from: c) ?? d).timeIntervalSince1970 * 1000
    }

    static let timeRe = JSRe(#"(\d{1,2})(?:[:h](\d{2})|\.(\d{2})(?=\s*[ap]m))?(?:\s*(am|pm)(?![a-z]))?(?:\s*\(?(et|est|edt|ct|cst|cdt|mt|pt|pst|pdt|gmt|bst|uk|utc|cet|cest)\b\)?)?"#, i: true)
    static let timeBefore = JSRe(#"[\d:.\/-]"#)
    /// nameTime(): the kick-off time written in a slot, and the text without it. A bare number ("UFC 310") is not
    /// a time: it needs minutes or am/pm. `start` is 0 when the name gives none.
    static func nameTime(_ text: String, guess: String, now: Double, local: TimeZone = .current) -> (start: Double, rest: String) {
        for m in timeRe.all(text) {
            let g = m.groups
            let mins = g[2] ?? g[3]
            if mins == nil && g[4] == nil { continue }
            // The tail of a date or a longer number.
            if m.range.lowerBound > text.startIndex, timeBefore.test(String(text[text.index(before: m.range.lowerBound)])) { continue }
            guard var h = Int(g[1] ?? "") else { continue }
            let min = Int(mins ?? "0") ?? 0
            if h > 23 || min > 59 { continue }
            if let ap = g[4] { let pm = ap.lowercased() == "pm"; if h == 12 { h = pm ? 12 : 0 } else if pm { h += 12 } }
            let zone = g[5].flatMap { zones[$0.lowercased()] } ?? guess
            return (zonedToday(h, min, zone: zone, now: now, local: local), String(text[..<m.range.lowerBound]) + " " + String(text[m.range.upperBound...]))
        }
        return (0, text)
    }

    static let slotDate = JSRe(#"\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}[\/.]\d{1,2}(?:[\/.]\d{2,4})?\b|\b(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*\b\.?|\b\d{1,2}(?:st|nd|rd|th)?\s+(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b|\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+\d{1,2}(?:st|nd|rd|th)?\b"#, i: true)
    static let slotTail = JSRe(#"[@|(\[]\s*[)\]]?\s*$"#)
    static let slotEdges = JSRe(#"^[\s@|:–-]+|[\s@|:–-]+$"#)
    static let slotPipe = JSRe(#"\s*[|]\s*"#)
    static let slotLetters = JSRe(#"[A-Za-zÀ-ɏ]{3}"#)

    /// What an event channel's name says is on: the fixture or event, when it starts and ends, and whether the name gave no time.
    public struct Fixture: Hashable, Sendable {
        public var match: ParsedMatch
        public var start: Double
        public var end: Double
        public var untimed: Bool
    }
    /// nameFixture(): a timed slot lasts three hours from its time and can be any event (a fight night, a race);
    /// without a time only a fixture between two sides is trusted, and it counts as on now.
    public static func nameFixture(_ ch: Channel, now: Double = nowMs(), local: TimeZone = .current) -> Fixture? {
        guard let s = slotRe.match(ch.name), let slot = s[1], let tail = s[2] else { return nil }
        let text = tail.jsTrim
        if text.jsLength < 5 || slotEmpty.test(text) { return nil }
        let t = nameTime(text, guess: zoneGuess(ch.group + " " + slot), now: now, local: local)
        let rest = spaces2.replace(slotPipe.replace(slotEdges.replace(slotTail.replace(slotDate.replace(t.rest, " "), "", g: false), ""), " - "), " ").jsTrim
        if rest.jsLength < 4 || !slotLetters.test(rest) || slotEmpty.test(rest) { return nil }
        var m = parse(rest)
        if m?.event != nil { m = nil }
        if m == nil {
            if t.start == 0 || notMatch.test(rest) || notGame.test(rest) { return nil }
            m = ParsedMatch(home: nil, away: nil, event: rest, comp: "", live: false)
        }
        guard let m else { return nil }
        if t.start > 0 { return Fixture(match: m, start: t.start, end: t.start + 3 * 3600e3, untimed: false) }
        return Fixture(match: m, start: now - 60e3, end: now + 3 * 3600e3, untimed: true)
    }
    /// The slot an event channel's name opens with, cleaned, for the card's foot: "Paramount+ 03".
    public static func slotLabel(_ name: String) -> String { LiveRules.cleanName(slotRe.replace(name, "$1", g: false)) }

    // MARK: one name per team

    static let clubWords = JSRe(#"\b(fc|cf|sc|ac|acf|afc|bc|sl|scu|cd|ud|sv|ssc|ss|as|rc|ca|cp|fk|sk|nk|bk|if|ik|club|clube|de|da|do|calcio|1907|04)\b"#)
    static let notLetterDigit = JSRe(#"[^\p{L}0-9]+"#)
    /// "SL Benfica", "Sl Benfica" and "Benfica" are one club.
    public static func clubKey(_ t: String) -> String { notLetterDigit.replace(clubWords.replace(Catalog.norm(t), " ")) }

    static let teamNames: [String: String] = [
        "barca": "Barcelona", "fc barcelona": "Barcelona", "slb": "Benfica", "sl benfica": "Benfica", "sport lisboa e benfica": "Benfica",
        "real madryt": "Real Madrid", "atletico madryt": "Atlético Madrid", "atletico de madrid": "Atlético Madrid", "atletico madrid": "Atlético Madrid",
        "inter mediolan": "Inter", "inter milan": "Inter", "internazionale": "Inter", "juventus turyn": "Juventus", "juventus fc": "Juventus",
        "bayern monachium": "Bayern Munich", "bayern munchen": "Bayern Munich", "bayern munique": "Bayern Munich", "fc bayern": "Bayern Munich",
        "olympique marsylia": "Marseille", "olympique de marseille": "Marseille", "olympique marseille": "Marseille", "olympique lyon": "Lyon", "olympique lyonnais": "Lyon",
        "paris saint-germain": "PSG", "paris saint germain": "PSG", "paris sg": "PSG", "psg": "PSG",
        "szachtar donieck": "Shakhtar Donetsk", "shakhtar donetsk": "Shakhtar Donetsk", "dynamo kijow": "Dynamo Kyiv", "dinamo kiev": "Dynamo Kyiv",
        "kairat almaty": "Kairat Almaty", "hamburgo sv": "Hamburger SV", "hamburger sv": "Hamburger SV", "hsv": "Hamburger SV",
        "sewilla": "Sevilla", "fc sewilla": "Sevilla", "sevilla fc": "Sevilla", "walencja": "Valencia", "valencia cf": "Valencia", "neapol": "Napoli", "ssc napoli": "Napoli", "ssc neapol": "Napoli",
        "as roma": "Roma", "lazio rzym": "Lazio", "ss lazio": "Lazio", "ac milan": "AC Milan", "milan": "AC Milan",
        "sporting": "Sporting CP", "sporting lizbona": "Sporting CP", "sporting clube de portugal": "Sporting CP", "fc porto": "Porto", "sc braga": "Braga", "sporting braga": "Braga",
        "manchester utd": "Manchester United", "man utd": "Manchester United", "man united": "Manchester United", "man city": "Manchester City", "spurs": "Tottenham",
        "tottenham hotspur": "Tottenham", "wolves": "Wolverhampton", "newcastle utd": "Newcastle United", "west ham utd": "West Ham United",
        "afc ajax": "Ajax", "ajax amsterdam": "Ajax", "afc ajax amsterdam": "Ajax", "psv eindhoven": "PSV", "feyenoord rotterdam": "Feyenoord",
        "crvena zvezda": "Red Star Belgrade", "czerwona gwiazda belgrad": "Red Star Belgrade", "galatasaray sk": "Galatasaray", "fenerbahce sk": "Fenerbahçe",
        // National teams
        "polska": "Poland", "francja": "France", "niemcy": "Germany", "hiszpania": "Spain", "wlochy": "Italy", "anglia": "England", "portugalia": "Portugal",
        "holandia": "Netherlands", "belgia": "Belgium", "chorwacja": "Croatia", "brazylia": "Brazil", "argentyna": "Argentina", "szwecja": "Sweden", "norwegia": "Norway",
        "dania": "Denmark", "czechy": "Czechia", "ukraina": "Ukraine", "serbia": "Serbia", "szkocja": "Scotland", "walia": "Wales", "turcja": "Turkey", "grecja": "Greece",
        "alemanha": "Germany", "espanha": "Spain", "franca": "France", "italia": "Italy", "inglaterra": "England", "holanda": "Netherlands", "belgica": "Belgium", "brasil": "Brazil",
        "suecia": "Sweden", "noruega": "Norway", "dinamarca": "Denmark", "escocia": "Scotland", "croacia": "Croatia", "alemania": "Germany", "espana": "Spain", "francia": "France",
    ]
    static let teamWords: [(JSRe, String)] = [
        ("madryt", "Madrid"), ("marsylia", "Marseille"), ("monachium", "Munich"), ("mediolan", "Milan"), ("turyn", "Turin"),
        ("neapol", "Napoli"), ("sewilla", "Sevilla"), ("walencja", "Valencia"), ("lizbona", "Lisbon"), ("donieck", "Donetsk"), ("szachtar", "Shakhtar"),
        ("ałmaty", "Almaty"), ("kij[oó]w", "Kyiv"), ("hamburgo", "Hamburg"), ("marsella", "Marseille"), ("milão", "Milan"), ("munique", "Munich"),
        ("brema", "Bremen"), ("kolonia", "Köln"), ("moguncja", "Mainz"), ("glasgow rangers", "Rangers"),
    ].map { (JSRe("\\b" + $0.0 + "\\b", i: true), $0.1) }

    static let nameJunk = JSRe(#"[^\p{L}0-9 \&.'\-]+"#)
    public static func nameKey(_ t: String) -> String {
        let n = Catalog.norm(t).replacingOccurrences(of: "ł", with: "l").replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "ß", with: "ss")
        return ws.replace(nameJunk.replace(n, " "), " ").jsTrim
    }

    static let capWord = JSRe(#"(^|[\s(\-/])(\p{L})"#)
    nonisolated(unsafe) static var cache: [String: String] = [:]
    static let lock = NSLock()

    /// teamName(): "Real Madryt" → "Real Madrid", "BENFICA" → "Benfica".
    public static func teamName(_ t: String) -> String {
        let raw = t.jsTrim
        lock.lock(); if let c = cache[raw] { lock.unlock(); return c }; lock.unlock()
        var out = teamNames[nameKey(raw)] ?? ""
        if out.isEmpty {
            out = raw
            for (re, w) in teamWords { out = re.replace(out, w) }
            out = teamNames[nameKey(out)] ?? out
            if out == out.uppercased() && out.jsLength > 4 || out == out.lowercased() {
                out = capWord.replace(out.lowercased()) { $0[1] + $0[2].uppercased() }
            }
        }
        lock.lock(); cache[raw] = out; lock.unlock()
        return out
    }

    static let lL = JSRe("[łl]")
    /// The identity used to compare teams: "Sporting" and "Sporting CP", "Ajax" and "AFC Ajax Amsterdam" are one.
    public static func teamId(_ t: String) -> String {
        let k = lL.replace(clubKey(nameKey(teamName(t))), "l")
        return k.isEmpty ? nameKey(t) : k
    }
    public static func sameTeam(_ a: String, _ b: String) -> Bool {
        let x = teamId(a), y = teamId(b)
        return x == y || (x.jsLength >= 4 && y.jsLength >= 4 && (x.hasPrefix(y) || y.hasPrefix(x)))
    }

    static let individual = JSRe(#"tenis|tennis|wta|atp|itf|snooker|dart|golf|ufc|mma|boks|boxing|boxe|f1|formula|moto ?gp|motogp|nascar|indycar|szachy|chess|badminton|squash|sk[oó]ki|biathlon|ski|cycling|kolarstwo|ciclismo|athletics|lekkoatletyka|judo|wrestling|wwe|aew"#, i: true)

    static let initialsJunk = JSRe(#"\b(fc|cf|sc|ac|sl|cd|ud|sv|afc|ssc|as|rc|real|club|clube|de|da|do|the)\b"#, i: true)
    /// "FC Porto" → "PO", "Sporting Braga" → "SB".
    public static func initials(_ t: String) -> String {
        let w = ws.split(initialsJunk.replace(t, " ").jsTrim).filter { !$0.isEmpty }
        let s = w.count > 1 ? String(w[0].prefix(1)) + String(w[1].prefix(1)) : String((w.first ?? t).prefix(3))
        return s.uppercased()
    }

    /// whenText(): "In 12 min", "Today 20:45", "Tomorrow 18:00", "Sat 21:00".
    public static func whenText(_ t: Double, now: Double = nowMs(), calendar: Calendar = .current) -> String {
        let d = Date(timeIntervalSince1970: t / 1000), n = Date(timeIntervalSince1970: now / 1000)
        let day = calendar.dateComponents([.day], from: calendar.startOfDay(for: n), to: calendar.startOfDay(for: d)).day ?? 0
        let time = clock(d)
        if day == 0 { return t - now < 3600e3 && t > now ? "In \(max(1, Int(((t - now) / 60000).rounded()))) min" : "Today \(time)" }
        if day == 1 { return "Tomorrow \(time)" }
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE")
        return "\(f.string(from: d)) \(time)"
    }
    public static func clock(_ d: Date) -> String {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("jmm")
        return f.string(from: d)
    }

    static let backup = JSRe(#"\((b|backup)\)"#, i: true)
    static let slash = JSRe("/")

    // MARK: the index

    public struct Index: Sendable {
        public var all: [Match] = []
        public var live: [Match] = []
        public var at: Double = 0
        public init() {}

        /// liveSportsChannels(): one channel per name, in the live ranking.
        public var liveChannels: [Channel] {
            var seen = Set<String>()
            return live.map(\.ch).filter { seen.insert(LiveRules.cleanName($0.name).lowercased()).inserted }
        }
        /// teamMatches(): next and live matches for the teams you follow.
        public func teamMatches(now: Double = nowMs()) -> [Match] { all.filter { !$0.mine.isEmpty && $0.isTeams && $0.end > now } }

        public struct Suggestion: Sendable, Hashable {
            public var t: String
            public var names: [String: Int]
            public var next: Double
            public var live: Bool
            public var comp: String
        }
        /// teamSuggestions(true): teams in the guide this week, most listed, live and soon first.
        public func suggestions(now: Double = nowMs()) -> [Suggestion] {
            final class E { let id: String; let first: String; var names: [String: Int] = [:]; var order: [String] = []; var c = 0; var next = Double.infinity; var live = false; var comp = ""
                init(_ id: String, _ first: String) { self.id = id; self.first = first } }
            var by: [String: E] = [:], order: [E] = []
            for m in all {
                guard let h = m.home, let a = m.away, !m.solo else { continue }
                for t in [h, a] {
                    let id = teamId(t)
                    if id.jsLength < 2 { continue }
                    var e = by[id]
                    if e == nil { e = order.first { sameTeam($0.first, t) } }
                    if e == nil { let n = E(id, t); by[id] = n; order.append(n); e = n }
                    guard let x = e else { continue }
                    if x.names[t] == nil { x.order.append(t) }
                    x.names[t, default: 0] += 1
                    x.c += 1
                    if m.start < x.next { x.next = m.start; x.comp = m.comp }
                    if m.start <= now && m.end > now { x.live = true }
                }
            }
            let score = { (e: E) in Double(e.c * 2) + (e.live ? 6 : 0) + (e.next - now < 864e5 ? 3 : 0) }
            // Stable sort, like Array.prototype.sort.
            let list = order.enumerated().sorted { let a = score($0.element), b = score($1.element); return a != b ? a > b : $0.offset < $1.offset }.map(\.element)
            return list.map { e in
                let best = e.order.enumerated().sorted { x, y in
                    let a = e.names[x.element]!, b = e.names[y.element]!
                    if a != b { return a > b }
                    if x.element.jsLength != y.element.jsLength { return x.element.jsLength < y.element.jsLength }
                    return x.offset < y.offset
                }.first!.element
                return Suggestion(t: best, names: e.names, next: e.next, live: e.live, comp: e.comp)
            }
        }
    }

    /// sportsData(): every match on the sports channels you show, one entry per match, best channel each.
    public static func build(guide: Guide, channels: [Channel], hidden: Set<String>, teams: [String], favorites: Set<String>, now: Double = nowMs()) -> Index {
        func score(_ x: Channel) -> Double { (favorites.contains(x.key) ? 10 : 0) + LiveRules.variantScore(x.name) - (backup.test(x.name) ? 3 : 0) }
        var byId: [String: Channel] = [:], idOrder: [String] = []
        for c in channels where !hidden.contains(c.group) && isSportChannel(c) {
            guard let id = guide.id(for: c) else { continue }
            if let cur = byId[id] { if score(c) > score(cur) { byId[id] = c } } else { byId[id] = c; idOrder.append(id) }
        }
        let res = teams.map { t in (t, JSRe("(^|[^\\p{L}0-9])" + NSRegularExpression.escapedPattern(for: Catalog.norm(t)) + "($|[^\\p{L}0-9])")) }
        var slot = Set<String>()
        var cands: [Match] = []
        for id in idOrder {
            let ch = byId[id]!
            for p in guide.progs[id] ?? [] {
                if p.end <= now || p.start > now + 7 * 864e5 { continue }
                guard let pm = parse(p.title, desc: p.desc) else { continue }
                if pm.event != nil && !(p.start <= now) { continue }   // events only while they're on
                let sk = ch.key + "@" + String(Int((p.start / 600e3).rounded()))
                if !slot.insert(sk).inserted { continue }
                var m = Match(home: pm.home.map(teamName), away: pm.away.map(teamName), event: pm.event, comp: pm.comp, live: pm.live,
                              start: p.start, end: p.end, ch: ch, title: p.title, key: "", solo: false, mine: [])
                if let h = m.home, let a = m.away {
                    m.key = teamId(h) + "|" + teamId(a)
                    m.solo = individual.test(m.comp + " " + ch.name + " " + ch.group) || slash.test(h + a)
                    m.mine = teams.filter { sameTeam($0, h) || sameTeam($0, a) }
                } else {
                    m.key = Catalog.norm(m.event ?? "") + "|" + ch.key
                    let n = Catalog.norm(p.title)
                    m.mine = res.filter { $0.1.test(n) }.map(\.0)
                }
                cands.append(m)
            }
        }
        // Event channels: no guide, the fixture is in the channel's name.
        for ch in channels where !hidden.contains(ch.group) && isSportChannel(ch) && guide.id(for: ch) == nil {
            guard let f = nameFixture(ch, now: now), f.end > now else { continue }
            var m = Match(home: f.match.home.map(teamName), away: f.match.away.map(teamName), event: f.match.event, comp: f.match.comp, live: f.match.live,
                          start: f.start, end: f.end, ch: ch, title: ch.name, key: "", solo: false, mine: [])
            m.slot = true; m.untimed = f.untimed
            if let h = m.home, let a = m.away {
                m.key = teamId(h) + "|" + teamId(a)
                m.solo = individual.test(m.comp + " " + ch.name + " " + ch.group) || slash.test(h + a)
                m.mine = teams.filter { sameTeam($0, h) || sameTeam($0, a) }
            } else {
                m.key = Catalog.norm(m.event ?? "") + "|" + ch.key
                let n = Catalog.norm(ch.name)
                m.mine = res.filter { $0.1.test(n) }.map(\.0)
            }
            cands.append(m)
        }
        // One entry per match. Later airings within 30 hours are re-runs; a listing flagged live wins,
        // then a favorite channel, then the earliest.
        func pref(_ m: Match) -> Int { (m.live ? 0 : 2) + (favorites.contains(m.ch.key) ? 0 : 1) }
        cands = cands.enumerated().sorted { a, b in
            let x = pref(a.element), y = pref(b.element)
            if x != y { return x < y }
            if a.element.start != b.element.start { return a.element.start < b.element.start }
            return a.offset < b.offset
        }.map(\.element)
        var seen: [String: [Int]] = [:]
        var all: [Match] = []
        for m in cands {
            if let d = (seen[m.key] ?? []).first(where: { abs(all[$0].start - m.start) < 30 * 3600e3 }) {
                if abs(all[d].start - m.start) < 15 * 60e3 { all[d].alts.append(m.ch) }
                continue
            }
            seen[m.key, default: []].append(all.count)
            all.append(m)
        }
        all = all.enumerated().sorted { $0.element.start != $1.element.start ? $0.element.start < $1.element.start : $0.offset < $1.offset }.map(\.element)
        // Your teams first, then games between two sides, then listings the guide marks as live, then your favorite channels.
        func rank(_ m: Match) -> Int { (m.mine.isEmpty ? 16 : 0) + (m.isTeams ? 0 : 8) + (m.untimed ? 4 : 0) + (m.live ? 0 : 2) + (favorites.contains(m.ch.key) ? 0 : 1) }
        let live = all.enumerated().filter { $0.element.start <= now && $0.element.end > now }.sorted { a, b in
            let x = rank(a.element), y = rank(b.element)
            if x != y { return x < y }
            if a.element.start != b.element.start { return a.element.start > b.element.start }
            return a.offset < b.offset
        }.map(\.element)
        var ix = Index()
        ix.all = all; ix.live = live; ix.at = now
        return ix
    }

    // MARK: alerts

    /// checkTeamAlerts(): matches of your teams starting within 10 minutes or live, not told yet.
    /// `sent` is the device's `teamSent` map (key → ms); entries older than 3 days are dropped.
    public static func due(_ ix: Index, pid: String, sent: inout [String: Double], now: Double = nowMs()) -> [Match] {
        sent = sent.filter { now - $0.value <= 3 * 864e5 }
        var out: [Match] = []
        for m in ix.all where !m.mine.isEmpty && m.isTeams {
            if m.start - now > 10 * 60e3 || m.end <= now { continue }
            // An untimed slot's start moves with the clock, so it's told once a day, not once a minute.
            let k = m.untimed ? "\(pid):\(m.key)@day\(Int(now / 864e5))" : "\(pid):\(m.key)@\(Int((m.start / 60e3).rounded()))"
            if sent[k] != nil { continue }
            sent[k] = now
            out.append(m)
        }
        return out
    }
    public static func alertWhen(_ m: Match, now: Double = nowMs()) -> String {
        m.start <= now ? "Live now" : "Starts in \(max(1, Int(((m.start - now) / 60000).rounded()))) min"
    }

    // MARK: crests (TheSportsDB, like server.js)

    static let crestJunk = JSRe(#"\b(fc|cf|sc|ac|sl|scu|cd|ud|sv|afc|ssc|as|rc|ca|cp|fk|sk|nk|bk|if|ik|club|clube|de|da|do)\b"#)
    static let crestTry = JSRe(#"\b(fc|cf|sc|ac|sl|scu|cd|ud|sv|afc|ssc|fk|sk|nk)\b\.?"#, i: true)
    public static func badgeKey(_ n: String) -> String { ws.replace(Catalog.norm(n), " ").jsTrim }
    static func clubCore(_ n: String) -> String { notLetterDigit.replace(crestJunk.replace(badgeKey(n), " ")) }
    public static func crestQueries(_ name: String) -> [String] {
        var out: [String] = []
        for q in [name, spaces2.replace(crestTry.replace(name), " ").jsTrim] where !q.isEmpty && !out.contains(q) { out.append(q) }
        return out
    }
    /// pickBadge(): accept a hit only when it really is that club ("Lyon" for "Olympique Lyon", never "Novo Hamburgo" for "Hamburgo").
    public static func pickBadge(_ name: String, _ teams: [[String: Any]]) -> String? {
        let core = clubCore(name)
        for t in teams {
            guard let b = t["strBadge"] as? String, !b.isEmpty else { continue }
            let names = ([t["strTeam"] as? String ?? ""] + (t["strTeamAlternate"] as? String ?? "").components(separatedBy: ",")).map(clubCore).filter { $0.jsLength >= 3 }
            if names.contains(where: { $0 == core || core.contains($0) || ($0.contains(core) && core.jsLength >= 5 && $0.hasPrefix(core)) }) { return b }
        }
        return nil
    }
}
