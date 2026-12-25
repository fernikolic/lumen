import Foundation

/// One provider login. `id` is the same short id the web app uses, so keys ("s:<id>:<series>") match.
public struct XtreamSource: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var server: String
    public var username: String
    public var password: String
    public init(id: String, name: String, server: String, username: String, password: String) {
        self.id = id; self.name = name
        self.server = server.hasSuffix("/") ? String(server.dropLast()) : server
        self.username = username; self.password = password
    }

    public func api(_ params: [String: String] = [:]) -> URL {
        var c = URLComponents(string: server + "/player_api.php")!
        c.queryItems = [URLQueryItem(name: "username", value: username), URLQueryItem(name: "password", value: password)]
            + params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }
    private func path(_ kind: String, _ id: String, _ ext: String) -> URL {
        let u = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? username
        let p = password.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? password
        return URL(string: "\(server)/\(kind)/\(u)/\(p)/\(id).\(ext)")!
    }
    public func movieURL(_ m: MediaItem) -> URL { path("movie", m.id, m.ext) }
    public func episodeURL(_ e: Episode) -> URL { path("series", e.epId, e.ext) }
    public func liveURL(streamId: String, format: String = "m3u8") -> URL { path("live", streamId, format) }
}

public enum MediaKind: String, Codable, Sendable { case movie, series }

public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    public var kind: MediaKind
    public var id: String
    public var key: String
    public var name: String
    public var year: Int?
    public var poster: String
    public var backdrop: String
    public var plot: String
    public var genre: String
    public var rating: Double
    public var category: String
    public var added: Int
    public var ext: String
    public var tmdb: String
    public var cast: String = ""
    public var director: String = ""
}

public struct Episode: Identifiable, Hashable, Codable, Sendable {
    public var id: String { key }
    public var key: String
    public var epId: String
    public var ext: String
    public var season: Int
    public var num: Int
    public var title: String
    public var plot: String
    public var still: String
    public var durationSecs: Double
    public var seriesKey: String
    public var seriesName: String
}

/// get_vod_info / get_series_info "info": what the detail page shows when TMDB has nothing.
public struct TitleInfo: Sendable {
    public var plot = "", genre = "", cast = "", director = "", trailer = "", tmdb = "", runtime = "", backdrop = "", ext = ""
    public var durationSecs = 0.0
    public init() {}
    static func parse(_ i: [String: Any], movie: [String: Any]? = nil) -> TitleInfo {
        var t = TitleInfo()
        t.plot = J.str(i["plot"]).isEmpty ? J.str(i["description"]) : J.str(i["plot"])
        t.genre = J.str(i["genre"]); t.cast = J.str(i["cast"]).isEmpty ? J.str(i["actors"]) : J.str(i["cast"]); t.director = J.str(i["director"])
        t.trailer = J.str(i["youtube_trailer"]); t.tmdb = J.str(i["tmdb_id"]).isEmpty ? J.str(i["tmdb"]) : J.str(i["tmdb_id"])
        t.runtime = J.str(i["episode_run_time"]).isEmpty ? J.str(i["runtime"]) : J.str(i["episode_run_time"])
        t.durationSecs = J.num(i["duration_secs"])
        t.backdrop = J.str((i["backdrop_path"] as? [Any])?.first)
        t.ext = J.str(movie?["container_extension"])
        return t
    }
}

public struct SeriesInfo: Sendable {
    public var seasons: [Int]
    public var bySeason: [Int: [Episode]]
    public var info = TitleInfo()

    /// The episode after `ep`, crossing into the next season (nextEpisode in public/media.js).
    public func next(after ep: Episode) -> Episode? {
        let list = bySeason[ep.season] ?? []
        if let i = list.firstIndex(where: { $0.epId == ep.epId }), i < list.count - 1 { return list[i + 1] }
        guard let si = seasons.firstIndex(of: ep.season), si + 1 < seasons.count else { return nil }
        return bySeason[seasons[si + 1]]?.first
    }
    /// The episode with this provider id, in any season (detailPlay in public/media.js looks the saved one up this way).
    public func episode(id: String) -> Episode? {
        for s in seasons { if let e = bySeason[s]?.first(where: { $0.epId == id }) { return e } }
        return nil
    }
}

/// Xtream panels return numbers as strings, strings as numbers, and nulls anywhere. Read leniently.
enum J {
    static func str(_ v: Any?) -> String {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return ""
        }
    }
    static func num(_ v: Any?) -> Double { Double(str(v).trimmingCharacters(in: .whitespaces)) ?? 0 }
    static func int(_ v: Any?) -> Int { Int(num(v)) }
}

/// What a failed load says under its title (plainError in app.js). A connection failure is said in plain
/// words, the same sentence on both apps: the system's own wording differs by platform and can carry the
/// provider's address. Any other failure keeps its own message.
public enum LoadFailure {
    public static let noAnswer = "Your provider did not answer. Check the internet connection on this device, then try again."
    /// Could not connect, timed out, host not found, connection dropped, offline.
    public static let connection: Set<URLError.Code> = [.timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed]
    public static func message(_ error: Error) -> String {
        if let u = error as? URLError, connection.contains(u.code) { return noAnswer }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

public enum XtreamError: Error, LocalizedError {
    case http(Int), badResponse, login, status(String)
    public var errorDescription: String? {
        switch self {
        case .login: return "Login failed. Check the server, username and password."
        case .status(let s): return "Account status: \(s)"
        case .http(let c): return "Your provider answered \(c)."
        case .badResponse: return "Your provider sent something Lumen can't read."
        }
    }
}

public struct XtreamClient: Sendable {
    public let source: XtreamSource
    let session: URLSession
    public init(_ source: XtreamSource, session: URLSession = .shared) { self.source = source; self.session = session }

    func json(_ params: [String: String]) async throws -> Any {
        var req = URLRequest(url: source.api(params), timeoutInterval: 30)
        req.setValue("Lumen", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw XtreamError.http(h.statusCode) }
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// Checks the login. Returns nil when it works, or what to tell the person.
    public func authenticate() async -> String? {
        do {
            let r = try await json([:]) as? [String: Any]
            let info = r?["user_info"] as? [String: Any]
            if J.int(info?["auth"]) == 1 { return nil }
            return "Your provider didn't accept that username and password."
        } catch let e as XtreamError { return e.errorDescription }
        catch { return "Couldn't reach that server. Check the address and port." }
    }

    /// Films or series with category names, in the provider's category order.
    public func library(_ kind: MediaKind) async throws -> (items: [MediaItem], categories: [String]) {
        async let c = json(["action": kind == .movie ? "get_vod_categories" : "get_series_categories"])
        async let l = json(["action": kind == .movie ? "get_vod_streams" : "get_series"])
        return Self.parseLibrary(kind, sourceId: source.id, categories: try await c, list: try await l)
    }

    public static func parseLibrary(_ kind: MediaKind, sourceId: String, categories: Any, list: Any) -> (items: [MediaItem], categories: [String]) {
        var catName: [String: String] = [:], order: [String] = []
        for c in categories as? [[String: Any]] ?? [] {
            let n = J.str(c["category_name"]).trimmingCharacters(in: .whitespaces)
            catName[J.str(c["category_id"])] = n
            order.append(n)
        }
        var items: [MediaItem] = []
        for s in list as? [[String: Any]] ?? [] {
            let id = J.str(kind == .movie ? s["stream_id"] : s["series_id"])
            guard !id.isEmpty else { continue }
            let yearHint = J.int(s["year"]) > 0 ? J.int(s["year"]) : Titles.year(in: J.str(s["releaseDate"]).isEmpty ? J.str(s["release_date"]) : J.str(s["releaseDate"]))
            let t = Titles.parse(J.str(s["name"]), yearHint: yearHint)
            let icon = J.str(s["stream_icon"]).isEmpty ? J.str(s["cover"]) : J.str(s["stream_icon"])
            items.append(MediaItem(
                kind: kind, id: id, key: "\(kind == .movie ? "m" : "s"):\(sourceId):\(id)",
                name: t.name, year: t.year,
                poster: icon.lowercased().hasPrefix("http") ? icon : "",
                backdrop: J.str((s["backdrop_path"] as? [Any])?.first),
                plot: J.str(s["plot"]), genre: J.str(s["genre"]), rating: J.num(s["rating"]),
                category: catName[J.str(s["category_id"])].flatMap { $0.isEmpty ? nil : $0 } ?? "Other",
                added: J.int(s["added"]) > 0 ? J.int(s["added"]) : J.int(s["last_modified"]),
                ext: J.str(s["container_extension"]).isEmpty ? "mp4" : J.str(s["container_extension"]),
                tmdb: J.str(s["tmdb"]).isEmpty ? J.str(s["tmdb_id"]) : J.str(s["tmdb"]),
                cast: J.str(s["cast"]), director: J.str(s["director"])
            ))
        }
        let present = Set(items.map(\.category))
        var cats: [String] = []
        for n in order where present.contains(n) && !cats.contains(n) { cats.append(n) }
        for n in items.map(\.category) where !cats.contains(n) { cats.append(n) }
        return (items, cats)
    }

    public func vodInfo(_ m: MediaItem) async throws -> TitleInfo {
        let r = try await json(["action": "get_vod_info", "vod_id": m.id]) as? [String: Any]
        return TitleInfo.parse(r?["info"] as? [String: Any] ?? [:], movie: r?["movie_data"] as? [String: Any])
    }

    public func seriesInfo(_ series: MediaItem) async throws -> SeriesInfo {
        Self.parseSeriesInfo(try await json(["action": "get_series_info", "series_id": series.id]), series: series, sourceId: source.id)
    }

    public static func parseSeriesInfo(_ r: Any, series: MediaItem, sourceId: String) -> SeriesInfo {
        let eps = (r as? [String: Any])?["episodes"] as? [String: Any] ?? [:]
        let seasons = eps.keys.compactMap { Int($0) }.sorted()
        var by: [Int: [Episode]] = [:]
        for sn in seasons {
            let list = eps[String(sn)] as? [[String: Any]] ?? []
            by[sn] = list.enumerated().map { i, e in
                let info = e["info"] as? [String: Any] ?? [:]
                let num = J.int(e["episode_num"]) > 0 ? J.int(e["episode_num"]) : i + 1
                let still = J.str(info["movie_image"]).isEmpty ? J.str(info["cover_big"]) : J.str(info["movie_image"])
                let ext = J.str(e["container_extension"])
                return Episode(
                    key: "e:\(sourceId):\(J.str(e["id"]))", epId: J.str(e["id"]), ext: ext.isEmpty ? "mp4" : ext,
                    season: sn, num: num, title: Titles.episode(J.str(e["title"]), num: num),
                    plot: J.str(info["plot"]), still: still, durationSecs: J.num(info["duration_secs"]),
                    seriesKey: series.key, seriesName: series.name)
            }.sorted { $0.num < $1.num }
        }
        return SeriesInfo(seasons: seasons, bySeason: by, info: TitleInfo.parse((r as? [String: Any])?["info"] as? [String: Any] ?? [:]))
    }
}
