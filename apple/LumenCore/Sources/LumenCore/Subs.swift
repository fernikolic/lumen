import Foundation

// Subtitles (public/subs.js): .srt/.vtt parsing, the OpenSubtitles search and download (server.js / LocalServer.kt),
// the language list, and how results are ranked.

public struct Cue: Hashable, Sendable {
    public var s: Double
    public var e: Double
    public var t: String
}

public enum Subs {
    public static let langs: [(String, String)] = [("en", "English"), ("es", "Spanish"), ("no", "Norwegian"), ("fr", "French"), ("de", "German"), ("pt-pt", "Portuguese"), ("pt-br", "Portuguese (Brazil)"), ("it", "Italian"), ("nl", "Dutch"), ("sv", "Swedish"), ("da", "Danish"), ("ar", "Arabic"), ("tr", "Turkish"), ("pl", "Polish")]
    public static func langName(_ k: String) -> String { langs.first { $0.0 == k }?.1 ?? k.uppercased() }

    static let time = JSRe(#"(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})"#)
    static func parseTime(_ t: String) -> Double? {
        guard let m = time.match(t), let mm = m[2].flatMap(Double.init), let ss = m[3].flatMap(Double.init), let ms = m[4] else { return nil }
        let h = m[1].flatMap(Double.init) ?? 0
        return h * 3600 + mm * 60 + ss + (Double(ms.padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0) / 1000
    }
    static let blocks = JSRe(#"\n{2,}"#), assTags = JSRe(#"\{\\[^}]*\}"#), tags = JSRe(#"<(?!/?[ibu]>)[^>]+>"#)

    /// parseSubs(): every cue with a start, an end and some text.
    public static func parse(_ text: String) -> [Cue] {
        var t = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        t = t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out: [Cue] = []
        for b in blocks.split(t) {
            let lines = b.components(separatedBy: "\n")
            guard let i = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[i].components(separatedBy: "-->")
            guard parts.count >= 2, let s = parseTime(parts[0]), let e = parseTime(parts[1]) else { continue }
            let body = tags.replace(assTags.replace(lines[(i + 1)...].joined(separator: "\n"))).jsTrim
            if !body.isEmpty { out.append(Cue(s: s, e: e, t: body)) }
        }
        return out
    }
    /// The cue on screen at `t` (seconds), with the timing nudge applied like native.js paintSubs().
    public static func cue(_ cues: [Cue], at t: Double, offset: Double) -> Cue? {
        let x = t - offset
        return cues.first { $0.s <= x && $0.e >= x }
    }

    public struct Result: Sendable, Hashable { public var id: Int; public var name: String; public var lang: String; public var downloads: Int; public var hi: Bool; public var ai: Bool; public var trusted: Bool; public var forced = false }

    /// SUB_MAX: how many files the list offers for one language.
    public static let maxFiles = 12

    /// subFileName(): what to call a file in the list. Uploaders name files after the copy of the film they were timed for
    /// ("Bad.Day.for.the.Cut.2017.WEB-DL.XviD.AC3-FGT"); the part after the year or episode number tells two files apart,
    /// so that is what shows: "WEB-DL XviD AC3-FGT".
    static let fnExt = JSRe(#"\.(srt|vtt|sub|ass|ssa|txt)$"#, i: true)
    static let fnSplit = JSRe(#"^.*(?:^|[ ._(\[-])(?:(?:19|20)\d{2}|S\d{1,2}[ ._]?E\d{1,3}|\d{1,2}x\d{2,3})(?:$|[ ._)\]-]+)(.*)$"#, i: true)
    static let fnDots = JSRe(#"_|(?<!\d)\.|\.(?!\d)"#), fnH26 = JSRe(#"\bH 26([45])\b"#, i: true)
    static let fnSpaces = JSRe(#"\s+"#), fnEdges = JSRe(#"^[\s\-)\]]+|[\s\-(\[]+$"#)
    public static func fileName(_ raw: String) -> String {
        let first = raw.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let n = fnExt.replace(first.trimmingCharacters(in: .whitespaces), "")
        func tidy(_ s: String) -> String { fnEdges.replace(fnSpaces.replace(fnH26.replace(fnDots.replace(s, " "), "H.26$1"), " "), "") }
        let rest = fnSplit.match(n).flatMap { $0.count > 1 ? $0[1] : nil }.map(tidy) ?? ""
        return rest.count >= 3 ? rest : tidy(n)
    }

    /// The line under a file's name: "9,339 downloads · Trusted uploader · For hard of hearing".
    public static func fileNote(_ x: Result) -> String {
        let n = NumberFormatter(); n.numberStyle = .decimal; n.locale = Locale(identifier: "en_US")
        return [x.downloads > 0 ? "\(n.string(from: NSNumber(value: x.downloads)) ?? String(x.downloads)) downloads" : "",
                x.trusted ? "Trusted uploader" : "", x.hi ? "For hard of hearing" : "", x.forced ? "Foreign parts only" : "", x.ai ? "Machine translated" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public enum Query: Sendable {
        case movie(tmdb: Int?, query: String, year: Int?)
        case episode(tmdb: Int?, query: String, season: Int, episode: Int)
    }

    public enum Failure: Error, LocalizedError {
        case message(String)
        public var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    /// OpenSubtitles over HTTPS with the key from lumen.config.json (private installs only, like the Android 'personal' flavor).
    public actor Client {
        let key: String
        let dir: URL
        let session: URLSession
        public init(key: String, cacheDir: URL, session: URLSession = .shared) { self.key = key; dir = cacheDir; self.session = session }

        func request(_ path: String, body: [String: Any]? = nil) -> URLRequest {
            var r = URLRequest(url: URL(string: "https://api.opensubtitles.com/api/v1" + path)!, timeoutInterval: 15)
            r.setValue(key, forHTTPHeaderField: "Api-Key")
            r.setValue("Lumen v2.0", forHTTPHeaderField: "User-Agent")
            r.setValue("application/json", forHTTPHeaderField: "Accept")
            if let body { r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try? JSONSerialization.data(withJSONObject: body) }
            return r
        }

        /// searchSubs(): every file for the title in one language, each once, trusted first, then made by people, then most downloaded; at most maxFiles.
        public func search(_ q: Query, lang: String) async throws -> [Result] {
            var p: [String: String] = ["languages": jsLang(lang)]
            switch q {
            case let .episode(tmdb, query, season, episode):
                if let tmdb { p["parent_tmdb_id"] = String(tmdb) } else { p["query"] = query }
                p["season_number"] = String(season); p["episode_number"] = String(episode); p["type"] = "episode"
            case let .movie(tmdb, query, year):
                if let tmdb { p["tmdb_id"] = String(tmdb) } else { p["query"] = query; if let year { p["year"] = String(year) } }
                p["type"] = "movie"
            }
            var c = URLComponents(); c.queryItems = p.keys.sorted().map { URLQueryItem(name: $0, value: p[$0]) }
            let (d, r) = try await session.data(for: request("/subtitles?" + (c.percentEncodedQuery ?? "")))
            let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
            let code = (r as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else { throw Failure.message(o["message"] as? String ?? "OpenSubtitles answered \(code)") }
            let list: [Result] = (o["data"] as? [[String: Any]] ?? []).compactMap { x in
                let a = x["attributes"] as? [String: Any] ?? [:]
                guard let f = (a["files"] as? [[String: Any]])?.first, let id = (f["file_id"] as? NSNumber)?.intValue, id > 0 else { return nil }
                return Result(id: id, name: a["release"] as? String ?? f["file_name"] as? String ?? "", lang: a["language"] as? String ?? "",
                              downloads: (a["download_count"] as? NSNumber)?.intValue ?? 0, hi: a["hearing_impaired"] as? Bool ?? false,
                              ai: (a["ai_translated"] as? Bool ?? false) || (a["machine_translated"] as? Bool ?? false), trusted: a["from_trusted"] as? Bool ?? false,
                              forced: a["foreign_parts_only"] as? Bool ?? false)
            }
            var seen = Set<Int>()
            return Array(list.filter { seen.insert($0.id).inserted }.enumerated().sorted { x, y in
                let a = x.element, b = y.element
                if a.trusted != b.trusted { return a.trusted }
                if a.ai != b.ai { return !a.ai }
                if a.downloads != b.downloads { return a.downloads > b.downloads }
                return x.offset < y.offset
            }.map(\.element).prefix(Subs.maxFiles))
        }
        func jsLang(_ l: String) -> String { String(l.lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || $0 == "," || $0 == "-" }.map(Character.init)) }

        /// The file as WebVTT, cached on disk by id.
        public func file(_ id: Int) async throws -> [Cue] {
            let f = dir.appendingPathComponent("\(id).vtt")
            if let t = try? String(contentsOf: f, encoding: .utf8) { let c = Subs.parse(t); if !c.isEmpty { return c } }
            let (d, r) = try await session.data(for: request("/download", body: ["file_id": id, "sub_format": "webvtt"]))
            let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
            let code = (r as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code), let link = (o["link"] as? String).flatMap(URL.init(string:)) else {
                throw Failure.message(o["message"] as? String ?? "OpenSubtitles answered \(code)")
            }
            let (t, _) = try await session.data(from: link)
            let text = String(decoding: t, as: UTF8.self)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? text.write(to: f, atomically: true, encoding: .utf8)
            let cues = Subs.parse(text)
            if cues.isEmpty { throw Failure.message("That subtitle file was empty") }
            return cues
        }
    }
}
