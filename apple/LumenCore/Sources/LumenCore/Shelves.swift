import Foundation

/// libIndex / libMatch / shelfMatch (media.js, shelves.js): finds a TMDB title in your library.
public struct LibIndex: Sendable {
    public var byTmdb: [String: MediaItem] = [:]
    public var byTitle: [String: MediaItem] = [:]

    public init(_ items: [MediaItem]) {
        func put(_ d: inout [String: MediaItem], _ k: String, _ x: MediaItem) {
            if let o = d[k], o.added >= x.added { return }
            d[k] = x
        }
        for x in items {
            if let id = Int(x.tmdb.trimmingCharacters(in: .whitespaces)), id != 0 { put(&byTmdb, "\(x.kind == .series ? "tv" : "movie"):\(id)", x) }
            put(&byTitle, Catalog.titleKey(x.name, x.year), x)
            put(&byTitle, Catalog.titleKey(x.name), x)
        }
    }
    static func kindOK(_ x: MediaItem, _ type: String) -> Bool { (x.kind == .series) == (type == "tv") }

    public func match(_ t: TMDBResult, _ type: String) -> MediaItem? {
        let year = Titles.year(in: t.date)
        var x = byTmdb["\(type):\(t.id)"] ?? byTitle[Catalog.titleKey(t.displayName, year)]
        if x == nil, let y = byTitle[Catalog.titleKey(t.displayName)] {
            if year == nil || y.year == nil || abs((y.year ?? 0) - (year ?? 0)) <= 1 { x = y }
        }
        guard let m = x, Self.kindOK(m, type) else { return nil }
        return m
    }
    public func shelfMatch(_ t: TMDBResult, _ type: String) -> MediaItem? {
        if let x = byTmdb["\(type):\(t.id)"] { return Self.kindOK(x, type) ? x : nil }
        return Catalog.titleKey(t.displayName).count >= 3 ? match(t, type) : nil
    }
    /// Home trending uses a looser match: no year-distance check.
    public func trendMatch(_ t: TMDBResult, _ type: String) -> MediaItem? {
        let year = Titles.year(in: t.date)
        guard let x = byTmdb["\(type):\(t.id)"] ?? byTitle[Catalog.titleKey(t.displayName, year)] ?? byTitle[Catalog.titleKey(t.displayName)],
              Self.kindOK(x, type) else { return nil }
        return x
    }
}

/// More like this (loadMore in public/media.js): TMDB's recommendations for a title, then its /similar list
/// when fewer than six of those are in the library; kept to titles the library has, the title itself left out.
public enum MoreLike {
    /// With this many from the recommendations, the similar list isn't asked for.
    public static let enough = 6
    /// Fewer than this says nothing about a title: the row is left out.
    public static let least = 4
    public static let most = 20
    /// The lists TMDB is asked for, in order.
    public static let lists = ["recommendations", "similar"]

    /// One of TMDB's lists, in its order, matched to the library: by TMDB id, then by title and year
    /// (shelfMatch). What is already taken (the title itself, to begin with) isn't taken again.
    public static func add(_ results: [TMDBResult], type: String, index: LibIndex, to list: inout [MediaItem], seen: inout Set<String>) {
        for r in results {
            guard let hit = index.shelfMatch(r, type), seen.insert(hit.key).inserted else { continue }
            list.append(hit)
        }
    }
    /// What the row shows: nothing under four, twenty at most.
    public static func settle(_ list: [MediaItem]) -> [MediaItem] { list.count < least ? [] : Array(list.prefix(most)) }
    /// The whole rule over lists already in hand, each asked for only while fewer than six have matched.
    public static func pick(_ lists: [[TMDBResult]], type: String, index: LibIndex, itemKey: String) -> [MediaItem] {
        var out: [MediaItem] = [], seen: Set<String> = [itemKey]
        for l in lists {
            add(l, type: type, index: index, to: &out, seen: &seen)
            if out.count >= enough { break }
        }
        return settle(out)
    }
}

public struct Awards: Decodable, Sendable {
    public var updated: String
    public var oscars: [[AwardCell]] = []
    public var festivals: [[AwardCell]] = []
    public var criterion: [[AwardCell]] = []
    public var emmys: [[AwardCell]] = []
    public enum AwardCell: Decodable, Sendable {
        case n(Int), s(String)
        public init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let i = try? c.decode(Int.self) { self = .n(i) } else { self = .s((try? c.decode(String.self)) ?? "") }
        }
        var int: Int { if case .n(let i) = self { return i }; return 0 }
        var str: String { if case .s(let s) = self { return s }; return "" }
    }
    public func list(_ name: String) -> [[AwardCell]] {
        switch name { case "oscars": return oscars; case "festivals": return festivals; case "criterion": return criterion; case "emmys": return emmys; default: return [] }
    }
}

public struct Shelf: Sendable {
    public enum Source: Sendable {
        case discover(params: [String: String], pages: Int, awards: String? = nil, byYear: Bool = false)
        case awards(String)
        case genre(@Sendable (MediaItem) -> Bool)
    }
    public var id: String
    public var title: String
    public var source: Source
    /// Provider categories this shelf replaces (series Reality).
    public var hidesCategory: (@Sendable (String) -> Bool)?
}

public enum Shelves {
    public static let minTitles = 8
    public static let version = 3
    public static let ttl: TimeInterval = 3 * 86400
    static let euroLangs = "fr|de|it|es|sv|da|no|nb|nl|pl|pt|fi|el|cs|hu|ro|is|ca|sr|hr|bg|sk|sl|et|lv|lt|uk"
    static let euroCountries = "FR|DE|IT|ES|SE|DK|NO|NL|BE|PL|PT|FI|GR|CZ|HU|RO|IS|AT|CH|IE|RS|HR|BG|SK|SI|EE|LV|LT|UA|LU"
    static func gemsCutoff(_ now: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: now.addingTimeInterval(-730 * 86400))
    }

    public static func list(_ kind: MediaKind, now: Date = Date()) -> [Shelf] {
        let europe = ["with_original_language": euroLangs, "with_origin_country": euroCountries, "vote_average.gte": "6.5", "sort_by": "vote_count.desc"]
        if kind == .movie {
            return [
                Shelf(id: "oscars", title: "Oscar winners", source: .awards("oscars")),
                Shelf(id: "festivals", title: "Cannes, Venice and Berlin winners", source: .awards("festivals")),
                Shelf(id: "arthouse", title: "Arthouse", source: .discover(params: ["with_companies": "41077|90733", "sort_by": "vote_count.desc"], pages: 11, awards: "criterion", byYear: true)),
                Shelf(id: "europe", title: "European cinema", source: .discover(params: europe, pages: 10)),
                Shelf(id: "asia", title: "Asian cinema", source: .discover(params: ["with_original_language": "ja|ko|zh|cn", "vote_average.gte": "6.5", "sort_by": "vote_count.desc"], pages: 10)),
                Shelf(id: "gems", title: "Hidden gems", source: .discover(params: ["vote_average.gte": "7.5", "vote_count.gte": "1000", "vote_count.lte": "5000", "without_genres": "99,10402,10770,16,10749", "primary_release_date.lte": gemsCutoff(now), "sort_by": "vote_average.desc"], pages: 8)),
                Shelf(id: "docs", title: "Documentaries", source: .discover(params: ["with_genres": "99", "vote_count.gte": "50", "sort_by": "vote_count.desc"], pages: 8)),
                // Deeper shelves: decades, national cinemas, and where films are set (TMDB keyword ids). Same as shelves.js.
                Shelf(id: "us70s", title: "American films of the 70s", source: .discover(params: ["with_origin_country": "US", "primary_release_date.gte": "1970-01-01", "primary_release_date.lte": "1979-12-31", "vote_count.gte": "150", "sort_by": "vote_count.desc"], pages: 5)),
                Shelf(id: "us80s", title: "American films of the 80s", source: .discover(params: ["with_origin_country": "US", "primary_release_date.gte": "1980-01-01", "primary_release_date.lte": "1989-12-31", "vote_count.gte": "150", "sort_by": "vote_count.desc"], pages: 5)),
                Shelf(id: "us90s", title: "American films of the 90s", source: .discover(params: ["with_origin_country": "US", "primary_release_date.gte": "1990-01-01", "primary_release_date.lte": "1999-12-31", "vote_count.gte": "150", "sort_by": "vote_count.desc"], pages: 5)),
                Shelf(id: "french", title: "French masterpieces", source: .discover(params: ["with_original_language": "fr", "vote_average.gte": "7.3", "vote_count.gte": "300", "sort_by": "vote_count.desc"], pages: 5)),
                Shelf(id: "italian", title: "Italian classics", source: .discover(params: ["with_original_language": "it", "primary_release_date.lte": "1989-12-31", "vote_average.gte": "7", "vote_count.gte": "100", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "japanese", title: "Japanese classics", source: .discover(params: ["with_original_language": "ja", "primary_release_date.lte": "1989-12-31", "vote_average.gte": "7", "vote_count.gte": "100", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "kothrill", title: "Korean thrillers", source: .discover(params: ["with_original_language": "ko", "with_genres": "53", "vote_count.gte": "100", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "nordic", title: "Nordic noir", source: .discover(params: ["with_original_language": "sv|da|no|nb|fi|is", "with_genres": "80", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "berlin", title: "Set in Berlin", source: .discover(params: ["with_keywords": "220|385768", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "paris", title: "Set in Paris", source: .discover(params: ["with_keywords": "90", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "nyc", title: "Set in New York", source: .discover(params: ["with_keywords": "242", "sort_by": "vote_count.desc"], pages: 5)),
                Shelf(id: "london", title: "Set in London", source: .discover(params: ["with_keywords": "212", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "la", title: "Set in Los Angeles", source: .discover(params: ["with_keywords": "12670", "sort_by": "vote_count.desc"], pages: 4)),
                Shelf(id: "rome", title: "Set in Rome", source: .discover(params: ["with_keywords": "588", "sort_by": "vote_count.desc"], pages: 3)),
                Shelf(id: "tokyo", title: "Set in Tokyo", source: .discover(params: ["with_keywords": "12369", "sort_by": "vote_count.desc"], pages: 3)),
            ]
        }
        return [
            Shelf(id: "reality", title: "Reality", source: .genre({ x in
                x.genre.range(of: "reality", options: .caseInsensitive) != nil || Catalog.catLabel(x.category).range(of: "^reality", options: [.regularExpression, .caseInsensitive]) != nil
            }), hidesCategory: { c in Catalog.catLabel(c).range(of: "^reality", options: [.regularExpression, .caseInsensitive]) != nil }),
            Shelf(id: "emmys", title: "Emmy winners", source: .awards("emmys")),
            Shelf(id: "europe", title: "European series", source: .discover(params: europe, pages: 8)),
            Shelf(id: "docs", title: "Documentary series", source: .genre({ $0.genre.range(of: "documentary", options: .caseInsensitive) != nil })),
            Shelf(id: "nordic", title: "Nordic noir", source: .discover(params: ["with_original_language": "sv|da|no|nb|fi|is", "with_genres": "80", "sort_by": "vote_count.desc"], pages: 3)),
            Shelf(id: "kdrama", title: "Korean dramas", source: .discover(params: ["with_original_language": "ko", "with_genres": "18", "vote_count.gte": "50", "sort_by": "vote_count.desc"], pages: 4)),
            Shelf(id: "ukcrime", title: "British crime", source: .discover(params: ["with_origin_country": "GB", "with_genres": "80", "sort_by": "vote_count.desc"], pages: 4)),
            Shelf(id: "nyc", title: "Set in New York", source: .discover(params: ["with_keywords": "242", "sort_by": "vote_count.desc"], pages: 3)),
            Shelf(id: "london", title: "Set in London", source: .discover(params: ["with_keywords": "212", "sort_by": "vote_count.desc"], pages: 3)),
        ]
    }

    static func awardResults(_ a: Awards?, _ name: String, tv: Bool) -> [TMDBResult] {
        (a?.list(name) ?? []).compactMap { row in
            guard row.count >= 1 else { return nil }
            let id = row[0].int, y = row.count > 1 ? row[1].int : 0, t = row.count > 2 ? row[2].str : ""
            let date = y > 0 ? "\(y)-06-01" : ""
            return tv ? TMDBResult(id: id, name: t, firstAirDate: date) : TMDBResult(id: id, title: t, releaseDate: date)
        }
    }

    /// buildCurated(kind): item keys per shelf id (TMDB and award shelves only).
    public static func build(_ kind: MediaKind, index: LibIndex, awards: Awards?, tmdb: TMDB?) async -> [String: [String]] {
        let type = kind == .series ? "tv" : "movie"
        var out: [String: [String]] = [:]
        for sh in list(kind) {
            var cands: [TMDBResult] = []
            var byYear = false
            switch sh.source {
            case .genre: continue
            case .awards(let a): cands = awardResults(awards, a, tv: type == "tv")
            case .discover(let p, let pages, let a, let by):
                if let t = tmdb { cands = await t.discover(type, p, pages: pages) }
                if let a { cands += awardResults(awards, a, tv: type == "tv") }
                byYear = by
            }
            if byYear {
                cands = cands.enumerated().sorted { a, b in
                    let ya = Titles.year(in: a.element.date) ?? 0, yb = Titles.year(in: b.element.date) ?? 0
                    return ya != yb ? ya > yb : a.offset < b.offset
                }.map(\.element)
            }
            var seen = Set<String>(), keys: [String] = []
            for c in cands {
                guard let x = index.shelfMatch(c, type), !seen.contains(Catalog.dupKey(x)) else { continue }
                seen.insert(Catalog.dupKey(x)); keys.append(x.key)
            }
            out[sh.id] = keys
        }
        return out
    }

    /// Genre shelves, computed live: real titles first, then other scripts, newest first, one per title.
    public static func genreList(_ items: [MediaItem], _ test: (MediaItem) -> Bool) -> [MediaItem] {
        let l = items.filter(test)
        let real = l.filter { Catalog.titleKey($0.name).count >= 3 }.sorted { $0.added > $1.added }
        let other = l.filter { Catalog.titleKey($0.name).count < 3 }.sorted { $0.added > $1.added }
        var seen = Set<String>()
        return (real + other).filter { seen.insert(Catalog.dupKey($0)).inserted }
    }
}

/// Home spotlight and rows (buildSpotlight, paintMediaRows in media.js).
public enum Spotlight {
    public struct Pick: Codable, Hashable, Sendable {
        public var key: String; public var t: TMDBSummary?; public var logo: String?; public var trend: Bool
        public init(key: String, t: TMDBSummary?, logo: String?, trend: Bool) { self.key = key; self.t = t; self.logo = logo; self.trend = trend }
    }
    public static let freshFor: TimeInterval = 6 * 3600
    public static let keepFor: TimeInterval = 7 * 86400
    public static let slideMs = 9000

    /// Step 1: TMDB weekly trending, in order, matched to the library.
    public static func trending(_ results: [TMDBResult], index: LibIndex) -> [(MediaItem, TMDBSummary)] {
        var keys = Set<String>(), titles = Set<String>(), out: [(MediaItem, TMDBSummary)] = []
        for r in results {
            guard let mt = r.mediaType, mt == "movie" || mt == "tv", let x = index.trendMatch(r, mt) else { continue }
            guard !keys.contains(x.key), !titles.contains(Catalog.titleKey(x.name)) else { continue }
            keys.insert(x.key); titles.insert(Catalog.titleKey(x.name))
            out.append((x, TMDBSummary(r, type: mt)))
        }
        return out
    }
    /// Step 2 rule: new and well rated.
    public static func freshOK(_ x: MediaItem, _ t: TMDBSummary?, hasTmdb: Bool) -> Bool {
        if let t { return t.vote >= 7 && t.votes >= 150 && (t.backdrop ?? "").isEmpty == false }
        return !hasTmdb && x.rating >= 7 && !x.backdrop.isEmpty
    }
    /// Carousel: good slides first, five at most.
    public static func slides(_ picks: [Pick]) -> [Pick] {
        func good(_ p: Pick) -> Bool { guard let t = p.t, !(t.backdrop ?? "").isEmpty else { return false }; return t.vote >= 6.5 || t.votes < 40 }
        return Array((picks.filter(good) + picks.filter { !good($0) }).prefix(5))
    }

    public struct Row: Sendable { public var id: String; public var title: String; public var keys: [String]; public var ranked: Bool = false }
    /// A curated shelf of the Films page, as Home's rows take it: its row id ("sh:oscars"), title and titles in order.
    public struct Shelf: Sendable {
        public var id: String; public var title: String; public var keys: [String]
        public init(id: String, title: String, keys: [String]) { self.id = id; self.title = title; self.keys = keys }
    }

    /// #spotRow then #mediaRows (paintMediaRows in media.js). First the Top 10 (or, with fewer than ten trending,
    /// the spotlight's own titles). Then up to five rows of films and series, each with six titles or more, from
    /// these in order: Trending films, Trending series, curated shelf A, New and highly rated, curated shelf B,
    /// Recently added, Critically acclaimed. No title shows twice. The two shelves are Films shelves of twelve
    /// titles or more, a different pair each day, each starting at a different place in its list.
    public static func homeRows(picks: [Pick], films: [MediaItem], series: [MediaItem], meta: [String: TMDBSummary], shelves: [Shelf] = [], now: Date = Date()) -> [Row] {
        var rows: [Row] = []
        let trend = picks.filter(\.trend)
        if trend.count >= 10 { rows.append(Row(id: "top10", title: "Top 10 in your library this week", keys: trend.prefix(10).map(\.key), ranked: true)) }
        else if picks.count > 5 { rows.append(Row(id: "spot", title: "New and highly rated", keys: picks.map(\.key))) }

        let all = films + series
        let byKey = Dictionary(all.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var used = Set(trend.prefix(10).map(\.key))
        // Twenty at most, none already in a row above. The takes run in the web's order (both shelves first).
        func take(_ l: [MediaItem], _ n: Int = 20) -> [String] {
            var out: [String] = [], mine = Set<String>()
            for x in l where out.count < n && !used.contains(x.key) && mine.insert(x.key).inserted { out.append(x.key) }
            used.formUnion(out); return out
        }
        func art(_ x: MediaItem) -> Bool { if let t = meta[x.key] { return t.poster != nil || t.backdrop != nil }; return !x.poster.isEmpty }
        // The Top 10 row (shown once ten titles trend) already holds the first ten: the Trending rows carry on after them.
        let top10: Set<String> = trend.count >= 10 ? used : []
        let tf = trend.filter { byKey[$0.key]?.kind == .movie && !top10.contains($0.key) }.map(\.key)
        let ts = trend.filter { byKey[$0.key]?.kind == .series && !top10.contains($0.key) }.map(\.key)
        used.formUnion(tf); used.formUnion(ts)

        let day = Int((now.timeIntervalSince1970 * 1000 / 86_400_000).rounded(.down))
        let big = shelves.map { (shelf: $0, list: $0.keys.compactMap { byKey[$0] }) }.filter { $0.list.count >= HomeRecipe.shelfTitles }
        func shelf(_ n: Int) -> Row? {
            guard !big.isEmpty, n == 0 || big.count >= 2 else { return nil }
            let r = big[(day + n * 7) % big.count]
            if n > 0, r.shelf.id == big[day % big.count].shelf.id { return nil }
            let from = (day * 5) % r.list.count
            return Row(id: r.shelf.id, title: r.shelf.title, keys: take((Array(r.list[from...]) + Array(r.list[..<from])).filter(art)))
        }
        let a = shelf(0), b = shelf(1)
        let yearNow = Calendar.current.component(.year, from: now)
        let rated = all.filter { (meta[$0.key]?.vote ?? 0) > 0 && art($0) }
        let nhr = Row(id: "nhr", title: "New and highly rated", keys: take(rated.filter {
            let t = meta[$0.key]!; return t.vote >= 7 && t.votes >= 100 && ($0.year ?? Titles.year(in: t.date) ?? 0) >= yearNow - 1
        }.sorted { $0.added > $1.added }))
        let recent = Row(id: "recent", title: "Recently added", keys: take(all.filter {
            $0.added > 0 && art($0) && (meta[$0.key].map { $0.vote >= 6 } ?? true)
        }.sorted { $0.added > $1.added }))
        let acclaimed = Row(id: "acclaimed", title: "Critically acclaimed", keys: take(rated.filter {
            let t = meta[$0.key]!; return t.vote >= 7.8 && t.votes >= 1500
        }.sorted { meta[$0.key]!.vote > meta[$1.key]!.vote }))
        let media: [Row?] = [Row(id: "tf", title: "Trending films", keys: tf), Row(id: "ts", title: "Trending series", keys: ts), a, nhr, b, recent, acclaimed]
        return rows + media.compactMap { $0 }.filter { $0.keys.count >= HomeRecipe.minTitles }.prefix(HomeRecipe.mediaRows)
    }
}
