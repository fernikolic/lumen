import Foundation

// TMDB: same endpoints, params, cache lifetimes and request limit as server.js handleTmdb + media.js.

public struct TMDBResult: Codable, Hashable, Sendable {
    public var id: Int
    public var title: String?
    public var name: String?
    public var posterPath: String?
    public var backdropPath: String?
    public var voteAverage: Double?
    public var voteCount: Int?
    public var overview: String?
    public var releaseDate: String?
    public var firstAirDate: String?
    public var mediaType: String?
    public var popularity: Double?
    public var character: String?
    public var job: String?
    public var displayName: String { title ?? name ?? "" }
    public var date: String { releaseDate ?? firstAirDate ?? "" }
    public init(id: Int, title: String? = nil, name: String? = nil, releaseDate: String? = nil, firstAirDate: String? = nil) {
        self.id = id; self.title = title; self.name = name; self.releaseDate = releaseDate; self.firstAirDate = firstAirDate
    }
}
public struct TMDBPage: Codable, Sendable { public var results: [TMDBResult]?; public var totalPages: Int? }

/// `_t` on an item: the match summary.
public struct TMDBSummary: Codable, Hashable, Sendable {
    public var id: Int
    public var type: String
    public var poster: String?
    public var backdrop: String?
    public var vote: Double
    public var votes: Int
    public var overview: String
    public var title: String
    public var date: String
    public init(_ r: TMDBResult, type: String) {
        id = r.id; self.type = type; poster = r.posterPath; backdrop = r.backdropPath
        vote = r.voteAverage ?? 0; votes = r.voteCount ?? 0; overview = r.overview ?? ""
        title = r.displayName; date = r.date
    }
    /// A score is shown once enough people have voted (scoreOf in media.js): the average with 20 votes or
    /// more, else 0, which shows nothing. A 10.0 from three votes says nothing about a film. This is the
    /// compact score: a poster's caption, the billboard, the heroes, a title page's header line. The About
    /// section's Rating row always gives the average with its count.
    public static let scoreVotes = 20
    public static func score(vote: Double, votes: Int) -> Double { votes >= scoreVotes ? vote : 0 }
    public var score: Double { Self.score(vote: vote, votes: votes) }
}

public struct TMDBNamed: Codable, Hashable, Sendable { public var id: Int?; public var name: String; public var logoPath: String? }
public struct TMDBCast: Codable, Hashable, Sendable {
    public var id: Int; public var name: String; public var profilePath: String?; public var character: String?
    public var roles: [Role]?
    public struct Role: Codable, Hashable, Sendable { public var character: String? }
}
public struct TMDBCrew: Codable, Hashable, Sendable {
    public var id: Int; public var name: String; public var profilePath: String?; public var job: String?
    public var jobs: [Job]?
    public struct Job: Codable, Hashable, Sendable { public var job: String? }
}
public struct TMDBCredits: Codable, Hashable, Sendable { public var cast: [TMDBCast]?; public var crew: [TMDBCrew]? }

public struct TMDBFull: Codable, Sendable {
    public var id: Int
    public var genres: [TMDBNamed]?
    public var runtime: Int?
    public var numberOfSeasons: Int?
    public var numberOfEpisodes: Int?
    public var episodeRunTime: [Int]?
    public var lastEpisodeToAir: Ep?
    public var tagline: String?
    public var overview: String?
    public var status: String?
    public var firstAirDate: String?
    public var lastAirDate: String?
    public var releaseDate: String?
    public var createdBy: [TMDBNamed]?
    public var networks: [TMDBNamed]?
    public var productionCompanies: [TMDBNamed]?
    public var productionCountries: [TMDBNamed]?
    public var originalLanguage: String?
    public var releaseDates: Wrap<Release>?
    public var contentRatings: Wrap<Rating>?
    public var credits: TMDBCredits?
    public var aggregateCredits: TMDBCredits?
    public struct Ep: Codable, Sendable { public var runtime: Int? }
    public struct Wrap<T: Codable & Sendable>: Codable, Sendable { public var results: [T]? }
    public struct Release: Codable, Sendable {
        public var iso31661: String?; public var releaseDates: [D]?
        public struct D: Codable, Sendable { public var certification: String? }
    }
    public struct Rating: Codable, Sendable { public var iso31661: String?; public var rating: String? }
}

public struct TMDBImage: Codable, Hashable, Sendable {
    public var filePath: String; public var iso6391: String?; public var voteAverage: Double?; public var voteCount: Int?; public var width: Int?
}
public struct TMDBImages: Codable, Sendable { public var logos: [TMDBImage]?; public var posters: [TMDBImage]? }
public struct TMDBVideo: Codable, Sendable {
    public var key: String?; public var site: String?; public var type: String?; public var official: Bool?; public var iso6391: String?; public var size: Int?
}
public struct TMDBPerson: Codable, Sendable {
    public var id: Int; public var name: String; public var profilePath: String?; public var knownForDepartment: String?
    public var birthday: String?; public var deathday: String?; public var placeOfBirth: String?; public var biography: String?
}
public struct TMDBCombined: Codable, Sendable { public var cast: [TMDBResult]?; public var crew: [TMDBResult]? }

public enum TMDBError: Error, LocalizedError, Equatable {
    case noKey, rejected, unreachable, http(Int)
    public var errorDescription: String? {
        switch self {
        case .noKey: return "No TMDB key."
        case .rejected: return "TMDB rejected that key."
        case .unreachable, .http: return "Could not reach TMDB."
        }
    }
}

public enum TMDBImageSize: String, Sendable { case w154, w185, w342, w500, w780, w1280, h632 }
public func tmdbImage(_ path: String?, _ size: TMDBImageSize) -> URL? {
    guard let p = path, !p.isEmpty else { return nil }
    return URL(string: "https://image.tmdb.org/t/p/\(size.rawValue)\(p)")
}

public actor TMDB {
    public static let maxInFlight = 4
    let key: String
    let cacheDir: URL?
    let session: URLSession
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(key: String, cacheDir: URL?, session: URLSession = .shared) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines); self.cacheDir = cacheDir; self.session = session
        if let d = cacheDir { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    /// Cache lifetimes from server.js: trending 6 h, search 3 days, discover 7 days, the rest 14 days.
    public static func ttl(_ path: String) -> TimeInterval {
        if path.hasPrefix("/trending") { return 6 * 3600 }
        if path.hasPrefix("/search") { return 3 * 86400 }
        if path.hasPrefix("/discover") { return 7 * 86400 }
        return 14 * 86400
    }

    private func acquire(_ prio: Bool) async {
        if active < Self.maxInFlight { active += 1; return }
        await withCheckedContinuation { c in if prio { waiters.insert(c, at: 0) } else { waiters.append(c) } }
    }
    private func release() {
        if waiters.isEmpty { active -= 1 } else { waiters.removeFirst().resume() }
    }

    private func cacheFile(_ path: String, _ params: [String: String]) -> URL? {
        guard let d = cacheDir else { return nil }
        let id = path + "?" + params.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        var h: UInt64 = 1469598103934665603
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return d.appendingPathComponent(String(h, radix: 16) + ".json")
    }

    public func data(_ path: String, _ params: [String: String] = [:], prio: Bool = false) async throws -> Data {
        guard !key.isEmpty else { throw TMDBError.noKey }
        let file = cacheFile(path, params)
        if let f = file, let attrs = try? FileManager.default.attributesOfItem(atPath: f.path),
           let m = attrs[.modificationDate] as? Date, Date().timeIntervalSince(m) < Self.ttl(path),
           let d = try? Data(contentsOf: f) { return d }
        await acquire(prio)
        defer { release() }
        let d = try await Self.fetch(session: session, key: key, path: path, params: params)
        if let f = file { try? d.write(to: f, options: .atomic) }
        return d
    }

    static func fetch(session: URLSession, key: String, path: String, params: [String: String]) async throws -> Data {
        var c = URLComponents(string: "https://api.themoviedb.org/3" + path)!
        var q = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let bearer = key.hasPrefix("eyJ")
        if !bearer { q.append(URLQueryItem(name: "api_key", value: key)) }
        c.queryItems = q.isEmpty ? nil : q
        var req = URLRequest(url: c.url!, timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if bearer { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let (d, r): (Data, URLResponse)
        do { (d, r) = try await session.data(for: req) } catch { throw TMDBError.unreachable }
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw TMDBError.rejected }
        guard (200..<300).contains(code) else { throw TMDBError.http(code) }
        return d
    }

    /// The Settings key check: GET /configuration with the typed key.
    public static func validate(_ key: String, session: URLSession = .shared) async -> TMDBError? {
        do { _ = try await fetch(session: session, key: key.trimmingCharacters(in: .whitespacesAndNewlines), path: "/configuration", params: [:]); return nil }
        catch let e as TMDBError { return e == .rejected ? .rejected : .unreachable }
        catch { return .unreachable }
    }

    public func get<T: Decodable>(_ type: T.Type, _ path: String, _ params: [String: String] = [:], prio: Bool = false) async throws -> T {
        let d = try await data(path, params, prio: prio)
        let dec = JSONDecoder(); dec.keyDecodingStrategy = .convertFromSnakeCase
        return try dec.decode(T.self, from: d)
    }

    // MARK: lookups (media.js)

    /// tmdbFor(): provider TMDB id first, then search with year, then without.
    public func match(_ item: MediaItem, prio: Bool = false) async -> TMDBSummary? {
        let type = item.kind == .series ? "tv" : "movie"
        if let tid = Int(item.tmdb.trimmingCharacters(in: .whitespaces)), tid != 0,
           let r = try? await get(TMDBResult.self, "/\(type)/\(tid)", prio: prio) {
            return TMDBSummary(r, type: type)
        }
        var res: [TMDBResult] = []
        if let y = item.year {
            let p = ["query": item.name, "include_adult": "false", (type == "movie" ? "year" : "first_air_date_year"): String(y)]
            res = (try? await get(TMDBPage.self, "/search/\(type)", p, prio: prio))?.results ?? []
        }
        if res.isEmpty {
            res = (try? await get(TMDBPage.self, "/search/\(type)", ["query": item.name, "include_adult": "false"], prio: prio))?.results ?? []
        }
        return res.first.map { TMDBSummary($0, type: type) }
    }

    public func full(_ t: TMDBSummary) async -> TMDBFull? {
        let extra = t.type == "tv" ? "content_ratings,aggregate_credits" : "release_dates,credits"
        return try? await get(TMDBFull.self, "/\(t.type)/\(t.id)", ["append_to_response": extra], prio: true)
    }
    public func credits(_ t: TMDBSummary) async -> TMDBCredits? {
        try? await get(TMDBCredits.self, "/\(t.type)/\(t.id)/" + (t.type == "tv" ? "aggregate_credits" : "credits"), prio: true)
    }

    /// titleLogo(): English or language-free logos, English first, then votes, then width; PNG preferred.
    public func logo(_ t: TMDBSummary) async -> String {
        let im = try? await get(TMDBImages.self, "/\(t.type)/\(t.id)/images", ["include_image_language": "en,null"], prio: true)
        return TMDBRules.pickLogo(im?.logos ?? []).flatMap { tmdbImage($0.filePath, .w500)?.absoluteString } ?? ""
    }
    public func posters(_ t: TMDBSummary) async -> [TMDBImage] {
        let im = try? await get(TMDBImages.self, "/\(t.type)/\(t.id)/images", ["include_image_language": "en,null,es,fr,de,it,ja,ko,pt,no,sv,da,pl,nl,ru,zh"], prio: true)
        return (im?.posters ?? []).filter { $0.filePath != t.poster }.sorted {
            ($0.voteCount ?? 0, $0.voteAverage ?? 0) > ($1.voteCount ?? 0, $1.voteAverage ?? 0)
        }
    }
    public func trailer(_ t: TMDBSummary, provider: String = "") async -> String {
        let p = provider.trimmingCharacters(in: .whitespaces)
        if TMDBRules.isYouTubeKey(p) { return p }
        struct V: Decodable { var results: [TMDBVideo]? }
        let v = try? await get(V.self, "/\(t.type)/\(t.id)/videos", ["include_video_language": "en,null"], prio: true)
        return TMDBRules.pickTrailer(v?.results ?? [])
    }
    public func trending() async -> [TMDBResult] {
        var out: [TMDBResult] = []
        for p in 1...2 { out += (try? await get(TMDBPage.self, "/trending/all/week", ["page": String(p)], prio: true))?.results ?? [] }
        return out
    }
    /// loadMore(): the title's recommendations, then its similar list while fewer than six are in the library.
    public func moreLike(_ t: TMDBSummary, itemKey: String, index: LibIndex) async -> [MediaItem] {
        var out: [MediaItem] = [], seen: Set<String> = [itemKey]
        for kind in MoreLike.lists {
            let r = (try? await get(TMDBPage.self, "/\(t.type)/\(t.id)/\(kind)", [:], prio: true))?.results ?? []
            MoreLike.add(r, type: t.type, index: index, to: &out, seen: &seen)
            if out.count >= MoreLike.enough { break }
        }
        return MoreLike.settle(out)
    }
    public func discover(_ type: String, _ params: [String: String], pages: Int) async -> [TMDBResult] {
        var byPage: [Int: [TMDBResult]] = [:]
        var total = pages
        // 4 workers like shelves.js; stop at total_pages.
        await withTaskGroup(of: (Int, TMDBPage?).self) { g in
            var next = 1
            func add() { let p = next; next += 1; g.addTask { (p, try? await self.get(TMDBPage.self, "/discover/\(type)", params.merging(["page": String(p)]) { $1 })) } }
            for _ in 0..<min(4, pages) { add() }
            while let (p, r) = await g.next() {
                byPage[p] = r?.results ?? []
                if let tp = r?.totalPages { total = min(total, tp) }
                if next <= total { add() }
            }
        }
        return (1...max(1, pages)).flatMap { byPage[$0] ?? [] }
    }
    public func person(named name: String, id: Int?) async -> (TMDBPerson?, TMDBCombined?) {
        var pid = id
        if pid == nil { pid = (try? await get(TMDBPage.self, "/search/person", ["query": name, "include_adult": "false"], prio: true))?.results?.first?.id }
        guard let p = pid else { return (nil, nil) }
        async let a = try? get(TMDBPerson.self, "/person/\(p)", prio: true)
        async let b = try? get(TMDBCombined.self, "/person/\(p)/combined_credits", prio: true)
        return (await a, await b)
    }
}

/// Pure rules from media.js, testable without the network.
public enum TMDBRules {
    public static func isYouTubeKey(_ s: String) -> Bool { s.range(of: #"^[\w-]{11}$"#, options: .regularExpression) != nil }

    public static func pickLogo(_ logos: [TMDBImage]) -> TMDBImage? {
        let ok = logos.filter { $0.iso6391 == "en" || ($0.iso6391 ?? "").isEmpty }
        let sorted = ok.enumerated().sorted { a, b in
            let ea = a.element.iso6391 == "en" ? 0 : 1, eb = b.element.iso6391 == "en" ? 0 : 1
            if ea != eb { return ea < eb }
            if (a.element.voteAverage ?? 0) != (b.element.voteAverage ?? 0) { return (a.element.voteAverage ?? 0) > (b.element.voteAverage ?? 0) }
            if (a.element.width ?? 0) != (b.element.width ?? 0) { return (a.element.width ?? 0) > (b.element.width ?? 0) }
            return a.offset < b.offset
        }.map(\.element)
        return sorted.first { $0.filePath.lowercased().hasSuffix(".png") } ?? sorted.first
    }

    public static func pickTrailer(_ vids: [TMDBVideo]) -> String {
        let ok = vids.filter { $0.site == "YouTube" && isYouTubeKey($0.key ?? "") }
        func rank(_ v: TMDBVideo) -> Int {
            (v.type == "Trailer" ? 100 : v.type == "Teaser" ? 50 : 0) + (v.official == true ? 20 : 0) + (v.iso6391 == "en" ? 10 : 0) + ((v.size ?? 0) >= 1080 ? 5 : 0)
        }
        return ok.enumerated().max { a, b in rank(a.element) != rank(b.element) ? rank(a.element) < rank(b.element) : a.offset > b.offset }?.element.key ?? ""
    }

    public static let certRegions = ["US", "GB", "ES", "DE", "NO", "FR"]
    public static func cert(_ f: TMDBFull, tv: Bool) -> String {
        for r in certRegions {
            if tv {
                if let v = f.contentRatings?.results?.first(where: { $0.iso31661 == r })?.rating, !v.isEmpty { return v }
            } else if let x = f.releaseDates?.results?.first(where: { $0.iso31661 == r }),
                      let v = x.releaseDates?.compactMap(\.certification).first(where: { !$0.isEmpty }) { return v }
        }
        return ""
    }

    public struct Person: Hashable, Sendable {
        public var id: Int?; public var name: String; public var photo: String?; public var role: String
        public init(id: Int? = nil, name: String, photo: String? = nil, role: String = "") { self.id = id; self.name = name; self.photo = photo; self.role = role }
    }
    public struct CrewLine: Hashable, Sendable { public var job: String; public var people: [Person] }

    /// creditsFrom(): 18 cast, crew by job order, Screenplay/Novel shown as Writer.
    public static func credits(_ c: TMDBCredits, tv: Bool) -> (cast: [Person], crew: [Person]) {
        let cast = (c.cast ?? []).prefix(18).map { Person(id: $0.id, name: $0.name, photo: $0.profilePath, role: $0.character ?? $0.roles?.first?.character ?? "") }
        let jobs = tv ? ["Executive Producer"] : ["Director", "Screenplay", "Writer", "Novel"]
        var seen = Set<Int>(), crew: [Person] = []
        for p in c.crew ?? [] {
            let job = p.job ?? p.jobs?.first?.job ?? ""
            guard jobs.contains(job), !seen.contains(p.id) else { continue }
            seen.insert(p.id)
            crew.append(Person(id: p.id, name: p.name, photo: p.profilePath, role: job == "Screenplay" || job == "Novel" ? "Writer" : job))
        }
        crew = crew.enumerated().sorted { (jobs.firstIndex(of: $0.element.role) ?? 99, $0.offset) < (jobs.firstIndex(of: $1.element.role) ?? 99, $1.offset) }.map(\.element)
        return (Array(cast), Array(crew.prefix(tv ? 3 : 5)))
    }
    /// Groups crew for the detail page: Director(s), Writer(s), Created by.
    public static func crewLines(_ crew: [Person]) -> [CrewLine] {
        var order: [String] = [], by: [String: [Person]] = [:]
        for p in crew { if by[p.role] == nil { order.append(p.role) }; by[p.role, default: []].append(p) }
        return order.map { job in
            let list = by[job]!
            let label = job == "Executive Producer" ? "Created by" : (list.count > 1 ? job + "s" : job)
            return CrewLine(job: label, people: list)
        }
    }
}
