import Foundation

// Live TV: channels, names, regions, Home rows and the short guide (app.js, categories.js).

public struct Channel: Identifiable, Hashable, Sendable {
    public var id: String { key }
    public var key: String
    public var num: Int
    public var name: String
    public var group: String
    public var logo: String
    public var streamId: String
    public var epgId: String
    public var lc: String
    /// The stream address, for channels from an M3U playlist.
    public var url: String = ""
    /// A logo from iptv-org when the provider's is missing or broken.
    public var alt: String = ""
    public var logoChain: [URL] { var out: [URL] = []; for s in [logo, alt] where !s.isEmpty { if let u = URL(string: s), !out.contains(u) { out.append(u) } }; return out }
}

public struct Programme: Hashable, Sendable {
    public var title: String
    public var desc: String
    public var start: Date
    public var end: Date
}

public enum LiveRules {
    public static func isDivider(_ n: String) -> Bool {
        n.range(of: #"^\s*[#*=~_\-|•.]{3,}"#, options: .regularExpression) != nil || n.range(of: #"[#*=~_\-]{3,}\s*$"#, options: .regularExpression) != nil
    }

    /// cleanName(): "PT: Sport TV 1 FHD" → "Sport TV 1".
    public static func cleanName(_ name: String) -> String { cleanMemo(name) { cleanNameUncached(name) } }
    private static let cleanMemo = Memo<String>()
    static func cleanNameUncached(_ name: String) -> String {
        var s = name
        s = jsReplaceFirst(s, #"^\s*[\[(|]?\s*[A-Za-z]{2,3}\s*[\])|:\-•·]+\s*"#)
        s = jsReplaceFirst(s, #"^\s*[A-Z0-9][A-Z0-9 &+.]{1,12}:\s+"#)
        for _ in 0..<3 { s = jsReplaceFirst(s, #"\s*[(\[][^)\]]*[)\]]\s*$"#) }
        s = jsReplace(s, #"(?<![A-Za-z0-9_])(FHD|UHD|HD|SD|4K|HEVC|H\.?265|RAW|50 ?FPS|60 ?FPS)(?![A-Za-z0-9_])"#, ignoreCase: true)
        s = jsReplace(s, "[\u{02B0}-\u{02FF}\u{1D2C}-\u{1DBF}\u{2070}-\u{209F}]+")
        s = jsReplace(s, "[|#]+", " ")
        s = jsReplace(s, #"\s{2,}"#, " ")
        s = jsReplace(s, #"[\s\-:•·]+$"#).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? name : s
    }

    static func has(_ n: String, _ p: String) -> Bool {
        jsTest(n, "(?<![A-Za-z0-9_])(?:\(p))(?![A-Za-z0-9_])", ignoreCase: true)
    }
    public static func badge(_ n: String) -> String? {
        if has(n, "4K|UHD") { return "4K" }
        if has(n, "FHD") { return nil }
        if has(n, "HD") { return nil }
        if has(n, "SD") { return "SD" }
        return nil
    }
    public static func variantScore(_ n: String) -> Double { scoreMemo(n) { variantScoreUncached(n) } }
    private static let scoreMemo = Memo<Double>()
    static func variantScoreUncached(_ n: String) -> Double {
        (has(n, "FHD") ? 4 : has(n, "HD") ? 3 : has(n, "4K|UHD") ? 2.5 : has(n, "SD") ? 1 : 2)
            - (jsTest(n, #"HEVC|H\.?265"#, ignoreCase: true) ? 0.5 : 0)
    }
    /// One tile per channel: the best of "BBC One HD", "BBC One FHD", "BBC One SD".
    public static func collapseVariants(_ list: [Channel]) -> [Channel] {
        var best: [String: (Double, String)] = [:]
        for c in list {
            let k = cleanName(c.name).lowercased(), s = variantScore(c.name)
            if let b = best[k], b.0 >= s { continue }
            best[k] = (s, c.key)
        }
        let keep = Set(best.values.map(\.1))
        return list.filter { keep.contains($0.key) }
    }
    public static func variants(of ch: Channel, in all: [Channel]) -> [Channel] {
        let k = cleanName(ch.name).lowercased()
        return all.filter { $0.key != ch.key && $0.group == ch.group && cleanName($0.name).lowercased() == k }
            .sorted { variantScore($0.name) > variantScore($1.name) }
    }

    public static func leftText(_ secs: TimeInterval) -> String {
        let m = max(1, Int((secs / 60).rounded()))
        return (m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min") + " left"
    }

    /// mkChannel(): a logo has to be an http(s) address, and not LyngSat's, which answers a hotlinked logo with its
    /// own watermark. Those count as no logo, so the open logo database gets asked instead.
    public static func logo(_ s: String?) -> String {
        guard let s, s.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil,
              s.range(of: #"^https?://([^/]*\.)?lyngsat\.com(/|$)"#, options: [.regularExpression, .caseInsensitive]) == nil else { return "" }
        return s
    }

    // MARK: short EPG

    static let none = #"informa[cç][aã]o n[aã]o dispon|sem transmiss|sem emiss[aã]o|off air|no information|not available|no programme info|no program info|keine (sendung|information)|sin informaci"#

    static func b64(_ s: String) -> String {
        guard let d = Data(base64Encoded: s), let t = String(data: d, encoding: .utf8) else { return s }
        return t
    }
    static func ts(_ stamp: Any?, _ str: Any?) -> Date {
        let n = J.num(stamp)
        if n > 0 { return Date(timeIntervalSince1970: n) }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; f.timeZone = .current
        return f.date(from: J.str(str)) ?? Date(timeIntervalSince1970: 0)
    }
    public static func parseShortEPG(_ r: Any) -> [Programme] {
        ((r as? [String: Any])?["epg_listings"] as? [[String: Any]] ?? []).map {
            Programme(title: XMLTV.unent(b64(J.str($0["title"]))), desc: XMLTV.unent(b64(J.str($0["description"]))),
                      start: ts($0["start_timestamp"], $0["start"]), end: ts($0["stop_timestamp"], $0["end"]))
        }
    }
    /// setEPG(): drop placeholders and old items, merge overlapping feeds.
    public static func clean(_ items: [Programme], now: Date = Date()) -> [Programme] {
        let l = items.filter { $0.end > now.addingTimeInterval(-3600) && !$0.title.isEmpty && $0.title.range(of: none, options: [.regularExpression, .caseInsensitive]) == nil }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.end > $1.end }
        func score(_ e: Programme) -> Int { (e.desc.isEmpty ? 0 : 1000) + e.title.count }
        var kept: [Programme] = []
        for e in l {
            if let last = kept.last, e.start < last.end.addingTimeInterval(-60) {
                if e.start.timeIntervalSince(last.start) < 300 && score(e) > score(last) && (kept.count < 2 || e.start >= kept[kept.count - 2].end.addingTimeInterval(-60)) {
                    kept[kept.count - 1] = e
                }
                continue
            }
            kept.append(e)
        }
        return kept
    }
    public static func nowNext(_ items: [Programme], now: Date = Date()) -> (cur: Programme?, next: Programme?) {
        let cur = items.first { $0.start <= now && $0.end > now }
        let from = cur.map { $0.end.addingTimeInterval(-1) } ?? now
        return (cur, items.first { $0.start >= from })
    }
}

extension XtreamClient {
    public struct Account: Sendable { public var expires: Date?; public var maxConnections: Int?; public var active: Int?; public var status: String; public var formats: [String] }

    public func account() async throws -> Account {
        let r = try await json([:]) as? [String: Any]
        guard let u = r?["user_info"] as? [String: Any], J.int(u["auth"]) != 0 else { throw XtreamError.login }
        let st = J.str(u["status"])
        if !st.isEmpty, st.range(of: "active", options: .caseInsensitive) == nil { throw XtreamError.status(st) }
        let exp = J.num(u["exp_date"])
        return Account(expires: exp > 0 ? Date(timeIntervalSince1970: exp) : nil,
                       maxConnections: J.str(u["max_connections"]).isEmpty ? nil : J.int(u["max_connections"]),
                       active: J.str(u["active_cons"]).isEmpty ? nil : J.int(u["active_cons"]),
                       status: st, formats: (u["allowed_output_formats"] as? [Any] ?? []).map { J.str($0) })
    }

    /// Live channels and groups in the provider's order, dividers dropped.
    public func channels() async throws -> (channels: [Channel], groups: [String]) {
        async let c = json(["action": "get_live_categories"])
        async let s = json(["action": "get_live_streams"])
        return Self.parseChannels(categories: try await c, streams: try await s, sourceId: source.id)
    }
    /// refreshEventNames(): the live list again, as channel key → name. Event channels are renamed through the day.
    public func liveNames() async throws -> [String: String] {
        Self.parseNames(try await json(["action": "get_live_streams"]), sourceId: source.id)
    }
    public static func parseNames(_ streams: Any, sourceId: String) -> [String: String] {
        var out: [String: String] = [:]
        for s in streams as? [[String: Any]] ?? [] {
            let n = J.str(s["name"]).trimmingCharacters(in: .whitespaces)
            if !n.isEmpty { out["\(sourceId):\(J.str(s["stream_id"]))"] = n }
        }
        return out
    }
    public static func parseChannels(categories: Any, streams: Any, sourceId: String) -> (channels: [Channel], groups: [String]) {
        var names: [String: String] = [:], order: [String] = []
        for c in categories as? [[String: Any]] ?? [] {
            let n = J.str(c["category_name"]).trimmingCharacters(in: .whitespaces)
            names[J.str(c["category_id"])] = n; order.append(n)
        }
        var out: [Channel] = []
        for (i, s) in (streams as? [[String: Any]] ?? []).enumerated() {
            let name = (J.str(s["name"]).isEmpty ? "Untitled" : J.str(s["name"])).trimmingCharacters(in: .whitespaces)
            if LiveRules.isDivider(name) { continue }
            var g = (names[J.str(s["category_id"])] ?? "").trimmingCharacters(in: .whitespaces)
            if g.isEmpty { g = "Uncategorized" }
            let icon = J.str(s["stream_icon"])
            out.append(Channel(key: "\(sourceId):\(J.str(s["stream_id"]))", num: J.int(s["num"]) > 0 ? J.int(s["num"]) : i + 1, name: name, group: g,
                               logo: LiveRules.logo(icon),
                               streamId: J.str(s["stream_id"]), epgId: J.str(s["epg_channel_id"]), lc: Catalog.norm(name)))
        }
        let present = Set(out.map(\.group))
        var groups: [String] = []
        for n in order where present.contains(n) && !groups.contains(n) { groups.append(n) }
        for c in out where !groups.contains(c.group) { groups.append(c.group) }
        return (out, groups)
    }

    public func shortEPG(_ streamId: String) async -> [Programme] {
        var items = (try? await json(["action": "get_short_epg", "stream_id": streamId, "limit": "14"])).map(LiveRules.parseShortEPG) ?? []
        let future = { (l: [Programme]) in l.filter { $0.end > Date() }.count }
        if future(items) < 2, let more = (try? await json(["action": "get_simple_data_table", "stream_id": streamId])).map(LiveRules.parseShortEPG),
           future(more) > future(items) { items = more }
        return LiveRules.clean(items)
    }
}

/// categories.js: provider groups → country › category.
public enum Regions {
    static let list: [[String]] = [
        ["Portugal", "pt", "portuguese"], ["Spain", "es", "spanish", "espana"], ["United Kingdom", "gb", "great britain", "england", "british"],
        ["USA", "us", "united states", "american"], ["Germany", "de", "german", "deutschland"], ["Austria", "at"], ["Switzerland", "ch", "swiss"],
        ["France", "fr", "french"], ["Italy", "it", "italian", "italia"], ["Netherlands", "nl", "dutch", "holland"], ["Belgium", "be"],
        ["Poland", "pl", "polish", "polska"], ["Turkey", "tr", "turkish", "turkiye"], ["Greece", "gr", "greek"], ["Cyprus", "cy"],
        ["Albania", "al"], ["Bulgaria", "bg"], ["Romania", "ro"], ["Hungary", "hu"], ["Czechia", "cz", "czech"], ["Slovakia", "sk"],
        ["Slovenia", "si"], ["Croatia", "hr"], ["Serbia", "rs"], ["Bosnia", "ba"], ["Montenegro", "me"], ["Macedonia", "mk"],
        ["Kosovo", "xk"], ["Ukraine", "ua"], ["Russia", "ru", "russian"], ["Armenia", "am"], ["Azerbaijan", "az"], ["Georgia", "ge"],
        ["Sweden", "se", "swedish"], ["Norway", "no", "norwegian"], ["Denmark", "dk", "danish"], ["Finland", "fi", "finnish"],
        ["Nordics", "", "nordic", "scandinavia"], ["Iceland", "is"], ["Ireland", "ie", "irish"], ["Malta", "mt"], ["Lithuania", "lt"],
        ["Latvia", "lv"], ["Estonia", "ee"], ["Canada", "ca", "canadian"], ["Mexico", "mx", "mexican"], ["Brazil", "br", "brasil", "brazilian"],
        ["Argentina", "ar"], ["Chile", "cl"], ["Colombia", "co"], ["Peru", "pe"], ["Ecuador", "ec"], ["Venezuela", "ve"], ["Uruguay", "uy"],
        ["Latin America", "", "latino", "latam", "latin"], ["Caribbean", ""], ["Australia", "au", "australian"], ["New Zealand", "nz"],
        ["India", "in", "indian"], ["Pakistan", "pk"], ["Bangladesh", "bd"], ["Sri Lanka", "lk"], ["Afghanistan", "af"], ["Tajikistan", "tj"],
        ["Iran", "ir", "persian"], ["Kurdistan", "", "kurdish"], ["Iraq", "iq"], ["Israel", "il"], ["Lebanon", "lb"], ["Egypt", "eg"],
        ["Saudi Arabia", "sa", "saudi", "saudia", "ksa"], ["UAE", "ae", "united arab emirates", "emirates"], ["Qatar", "qa"], ["Kuwait", "kw"],
        ["Oman", "om"], ["Bahrain", "bh"], ["Jordan", "jo"], ["Syria", "sy"], ["Libya", "ly"], ["Algeria", "dz"], ["Morocco", "ma"], ["Tunisia", "tn"],
        ["Arabic", "", "arab", "arabia", "mena", "middle east", "=mbc", "=osn", "=rotana", "=bein entertainment"], ["Africa", "", "afrique", "african", "dstv"], ["Nigeria", "ng"], ["South Africa", "za"],
        ["Hong Kong", "hk"], ["China", "cn", "chinese"], ["Japan", "jp", "japanese"], ["South Korea", "kr", "korea", "korean"], ["Philippines", "ph", "filipino"],
        ["Indonesia", "id"], ["Malaysia", "my"], ["Thailand", "th"], ["Vietnam", "vn"],
    ]
    public static let buckets = ["International sports", "Streaming services", "More", "Adults"]
    public static let countryNames = Set(list.map { $0[0] })
    public static let sportRe = #"sport|event|ppv|league|dazn|ufc|boxing|tennis|nfl|nba|mlb|milb|nhl|mls|wnba|football|futbol|bein|tsn|ssc|motosport|dart|racing|golf|eleven|espn|matchroom|alkass|thmanayh|game pass|isle of man|poker"#
    public static func isSport(_ g: String) -> Bool { jsTest(g, sportRe, ignoreCase: true) }

    static let flags: [String: String] = Dictionary(list.map { ($0[0], $0[1]) }, uniquingKeysWith: { a, _ in a })
    static let codes: [String: String] = {
        var m: [String: String] = [:]
        for r in list where !r[1].isEmpty { m[r[1]] = r[0] }
        m["uk"] = "United Kingdom"; m["usa"] = "USA"; m["ar"] = "Arabic"
        return m
    }()
    struct Alias { var a: String; var name: String; var keep: Bool; var re: NSRegularExpression }
    static let aliases: [Alias] = {
        var out: [Alias] = []
        for r in list {
            for raw in [r[0]] + r.dropFirst(2) {
                let keep = raw.hasPrefix("=")
                let a = Catalog.norm(keep ? String(raw.dropFirst()) : raw)
                let re = try! NSRegularExpression(pattern: "(^|[^a-z0-9])" + NSRegularExpression.escapedPattern(for: a) + "(?=$|[^a-z0-9])")
                out.append(Alias(a: a, name: r[0], keep: keep, re: re))
            }
        }
        return out.enumerated().sorted { $0.element.a.count != $1.element.a.count ? $0.element.a.count > $1.element.a.count : $0.offset < $1.offset }.map(\.element)
    }()

    public static func flag(_ region: String) -> String {
        guard let c = flags[region], !c.isEmpty else { return "" }
        return String(String.UnicodeScalarView(c.uppercased().unicodeScalars.compactMap { Unicode.Scalar(127397 + $0.value) }))
    }

    public static func regionOf(_ group: String) -> (region: String, label: String) {
        let r = regionMemo(group) { let x = regionOfUncached(group); return [x.region, x.label] }
        return (r[0], r[1])
    }
    private static let regionMemo = Memo<[String]>()
    static func regionOfUncached(_ group: String) -> (region: String, label: String) {
        let n = Catalog.norm(group)
        var region: String?, cut = ""
        if let re = cachedRegex(#"^([a-z]{2,3})\s*(?:[|:]\s*|\s+)"#),
           let m = re.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)),
           let r0 = Range(m.range, in: n), let r1 = Range(m.range(at: 1), in: n),
           let reg = codes[String(n[r1])], !aliases.contains(where: { n.hasPrefix($0.a + " ") && $0.a.count > 3 }) {
            region = reg; cut = String(n[r0])
        }
        if region == nil {
            var best: (Int, Alias)?
            for a in aliases {
                guard let m = a.re.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) else { continue }
                if best == nil || m.range.location < best!.0 { best = (m.range.location, a) }
            }
            if let b = best?.1 { region = b.name; cut = b.keep ? "" : b.a }
        }
        var label = group
        let c = cut.trimmingCharacters(in: .whitespaces)
        if region != nil, !c.isEmpty {
            let g = group as NSString
            var idx = (group.lowercased() as NSString).range(of: c).location
            if idx == NSNotFound { idx = (n as NSString).range(of: c).location }
            let len = (c as NSString).length
            if idx != NSNotFound, idx <= g.length {
                label = g.substring(to: idx) + " " + (idx + len <= g.length ? g.substring(from: idx + len) : "")
            }
        }
        label = jsReplace(label, #"\(\s+"#, "(")
        label = jsReplace(label, #"\s+\)"#, ")")
        label = jsReplace(label, #"^[\s|:\-–•·]+|[\s|:\-–•·]+$"#)
        label = jsReplace(label, #"\s{2,}"#, " ").trimmingCharacters(in: .whitespaces)
        if region == nil {
            region = group.range(of: #"adult|xxx|18\+"#, options: [.regularExpression, .caseInsensitive]) != nil ? "Adults"
                : isSport(group) ? "International sports"
                : group.range(of: #"stream|online|platform|\+$"#, options: [.regularExpression, .caseInsensitive]) != nil ? "Streaming services" : "More"
        }
        return (region!, label.isEmpty ? "Channels" : label)
    }
    public static func groupLabel(_ g: String) -> String {
        let r = regionOf(g)
        if r.label == "Channels" || r.label == r.region { return r.region }
        // The catch-all region says nothing about a category: one filed there goes by its own name ("Films",
        // where it read "More · Films"). A country stays in front of its own ("Spain · Sports").
        return r.region == "More" ? r.label : "\(r.region) · \(r.label)"
    }

    public struct Region: Identifiable, Sendable { public var id: String { name }; public var name: String; public var flag: String; public var groups: [(name: String, label: String, count: Int)] }
    public static func catalog(_ groups: [(String, Int)]) -> [Region] {
        var order: [String] = [], by: [String: Region] = [:]
        for (g, n) in groups {
            let r = regionOf(g)
            if by[r.region] == nil { order.append(r.region); by[r.region] = Region(name: r.region, flag: flag(r.region), groups: []) }
            by[r.region]!.groups.append((g, r.label, n))
        }
        return order.enumerated().sorted { (buckets.firstIndex(of: $0.element) ?? -1, $0.offset) < (buckets.firstIndex(of: $1.element) ?? -1, $1.offset) }.map { by[$0.element]! }
    }
    /// Groups hidden because the profile picked other countries.
    /// Adult groups never show (app.js ADULT_RE).
    public static func adultHidden(_ groups: [String]) -> Set<String> {
        Set(groups.filter { jsTest($0, #"adult|xxx|18\+"#, ignoreCase: true) })
    }
    public static func countryHidden(_ groups: [String], countries: [String]) -> Set<String> {
        guard !countries.isEmpty else { return [] }
        return Set(groups.filter { let r = regionOf($0).region; return countryNames.contains(r) && !countries.contains(r) })
    }

    static let tzCountry = ["Madrid": "Spain", "Barcelona": "Spain", "Lisbon": "Portugal", "Oslo": "Norway", "Stockholm": "Sweden", "Copenhagen": "Denmark", "Helsinki": "Finland", "Berlin": "Germany", "Vienna": "Austria", "Zurich": "Switzerland", "Paris": "France", "Rome": "Italy", "Amsterdam": "Netherlands", "Brussels": "Belgium", "Warsaw": "Poland", "London": "United Kingdom", "Dublin": "Ireland", "Athens": "Greece", "Istanbul": "Turkey", "Bucharest": "Romania", "Budapest": "Hungary", "Prague": "Czechia", "Zagreb": "Croatia", "Belgrade": "Serbia", "Vancouver": "Canada", "Toronto": "Canada", "Edmonton": "Canada", "Montreal": "Canada", "Winnipeg": "Canada", "Halifax": "Canada", "Mexico_City": "Mexico", "Sao_Paulo": "Brazil", "Buenos_Aires": "Argentina", "Sydney": "Australia", "Melbourne": "Australia", "Auckland": "New Zealand", "Kolkata": "India", "Dubai": "UAE", "Riyadh": "Saudi Arabia", "Cairo": "Egypt"]
    static let langCountry = ["pt": "Portugal", "es": "Spain", "nb": "Norway", "nn": "Norway", "no": "Norway", "sv": "Sweden", "da": "Denmark", "fi": "Finland", "de": "Germany", "fr": "France", "it": "Italy", "pl": "Poland", "nl": "Netherlands", "tr": "Turkey", "el": "Greece", "ar": "Arabic"]

    public static func homeCountries(_ picked: [String], tz: String = TimeZone.current.identifier, lang: String = Locale.preferredLanguages.first?.lowercased() ?? "en") -> [String] {
        if !picked.isEmpty { return picked }
        var l: [String] = []
        if let c = tzCountry[String(tz.split(separator: "/").last ?? "")] { l.append(c) }
        if let c = langCountry[String(lang.prefix(2))] { l.append(c) }
        if lang.hasSuffix("-gb") { l.append("United Kingdom") }
        l += ["United Kingdom", "USA"]
        var seen = Set<String>(); return l.filter { seen.insert($0).inserted }
    }

    /// "Picked for you" Home rows.
    public static func autoHomeGroups(_ visible: [(String, Int)], favoritesPerGroup: [String: Int], countries: [String]) -> [String] {
        let pref = homeCountries(countries)
        func score(_ g: String, _ n: Int) -> Double {
            let r = regionOf(g).region
            if r == "Adults" || jsTest(g, #"adult|xxx|18\+|backup|test|vip"#, ignoreCase: true) { return -1 }
            let rank = pref.firstIndex(of: r)
            return Double((favoritesPerGroup[g] ?? 0) * 100) + Double(rank.map { 60 - $0 * 10 } ?? 0) + (isSport(g) ? 8 : 0)
                + log2(Double(n) + 1) * 3
                - (jsTest(g, #"event|ppv|pay ?per|flo\b|milb|max\b|24/7|replay|vod|radio"#, ignoreCase: true) ? 40 : 0)
                - (r == "More" ? 20 : 0)
        }
        let scored = visible.map { ($0.0, score($0.0, $0.1)) }.filter { $0.1 >= 0 }.enumerated()
            .sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }.map(\.element.0)
        var per: [String: Int] = [:], out: [String] = []
        for g in scored {
            let r = regionOf(g).region
            if (per[r] ?? 0) >= 3 && (favoritesPerGroup[g] ?? 0) == 0 { continue }
            per[r, default: 0] += 1; out.append(g)
            if out.count == 8 { break }
        }
        // A small or unusual playlist can score nothing (no country of the profile's, a few channels to a
        // category), and Home is never left without rows for that: it takes the categories as they are,
        // biggest first (ties keep their order), eight at most, adult ones left out.
        if out.isEmpty {
            return visible.enumerated()
                .filter { regionOf($0.element.0).region != "Adults" && !jsTest($0.element.0, #"adult|xxx|18\+"#, ignoreCase: true) }
                .sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }
                .prefix(8).map(\.element.0)
        }
        return out
    }
}
