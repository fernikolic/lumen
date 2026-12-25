import Foundation

// M3U playlists (app.js parseM3U / loadM3U): live channels only, with the guide file the header links to.
public enum M3U {
    static let attr = JSRe(#"([\w-]+)="([^"]*)""#)
    static let tvgURL = JSRe(#"(?:x-tvg-url|url-tvg|tvg-url)="([^"]+)""#, i: true)

    public enum Failure: Error, LocalizedError {
        case notM3U, empty
        public var errorDescription: String? {
            switch self { case .notM3U: return "That doesn't look like an M3U playlist"; case .empty: return "No channels found in this playlist" }
        }
    }

    static func mk(key: String, num: Int, name: String, logo: String?, group: String?, url: String, epgId: String) -> Channel {
        let n = name.jsTrim.isEmpty ? "Untitled" : name.jsTrim
        let g = (group ?? "").jsTrim.isEmpty ? "Uncategorized" : (group ?? "").jsTrim
        let l = LiveRules.logo(logo)
        var c = Channel(key: key, num: num, name: n, group: g, logo: l, streamId: "", epgId: epgId, lc: Catalog.norm(n))
        c.url = url
        return c
    }

    public static func parse(_ text: String, sourceId: String) throws -> (channels: [Channel], groups: [String]) {
        if text.range(of: "#EXTM3U", options: .caseInsensitive) == nil && text.range(of: "#EXTINF", options: .caseInsensitive) == nil { throw Failure.notM3U }
        var out: [Channel] = []
        var cur: [String: String]?, curName: String?, grp: String?
        for raw in text.components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()).jsTrim : raw.jsTrim
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTINF") {
                var a: [String: String] = [:]
                _ = attr.replace(line) { g in a[g[1].lowercased()] = g[2]; return "" }
                let stripped = attr.replace(line, "")
                if let ci = stripped.firstIndex(of: ",") { curName = String(stripped[stripped.index(after: ci)...]).jsTrim } else { curName = a["tvg-name"] }
                cur = a
            } else if line.hasPrefix("#EXTGRP:") { grp = String(line.dropFirst(8)).jsTrim }
            else if !line.hasPrefix("#") {
                let a = cur ?? [:]
                let name = cur == nil ? String(line.split(separator: "/").last ?? "") : (curName ?? "")
                let epg = a["tvg-id"] ?? ""
                let n = !name.isEmpty ? name : !epg.isEmpty ? epg : "Channel \(out.count + 1)"
                let num = Int(a["tvg-chno"] ?? "").flatMap { $0 != 0 ? $0 : nil } ?? out.count + 1
                out.append(mk(key: "\(sourceId):\(line)", num: num, name: n, logo: a["tvg-logo"], group: a["group-title"] ?? grp, url: line, epgId: epg))
                cur = nil; curName = nil; grp = nil
            }
        }
        if out.isEmpty { throw Failure.empty }
        var groups: [String] = []; var seen = Set<String>()
        for c in out where seen.insert(c.group).inserted { groups.append(c.group) }
        return (out, groups)
    }

    /// Guide files named in the #EXTM3U line.
    public static func guideURLs(_ text: String) -> [URL] {
        let head = text.components(separatedBy: "\n").first { $0.range(of: "^#EXTM3U", options: [.regularExpression, .caseInsensitive]) != nil } ?? ""
        var out: [URL] = []
        _ = tvgURL.replace(head) { g in
            for u in g[1].components(separatedBy: ",") { let t = u.jsTrim; if t.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil, let x = URL(string: t) { out.append(x) } }
            return ""
        }
        return out
    }

    /// urlKind() + attemptsFor(): what to try for a playlist channel.
    public static func attempts(_ url: String) -> [URL] {
        guard let u = URL(string: url) else { return [] }
        return [u]
    }

    public static func fetch(_ url: URL, session: URLSession = .shared) async throws -> String {
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.setValue("VLC/3.0.20 LibVLC/3.0.20", forHTTPHeaderField: "User-Agent")
        let (d, r) = try await session.data(for: req)
        let code = (r as? HTTPURLResponse)?.statusCode ?? 200
        if code == 401 || ((code == 511 || code == 512) && url.query?.contains("password=") == true) { throw XtreamError.login }
        if code == 404 { throw Failure2.message("Server not found at that address. Check the URL and port.") }
        if code >= 400 { throw Failure2.message("Your provider refused the connection (code \(code)). This usually means it only allows certain apps, or it blocks your IP or VPN. Check that your subscription is active and try again with any VPN turned off.") }
        return String(decoding: d, as: UTF8.self)
    }
    public enum Failure2: Error, LocalizedError { case message(String); public var errorDescription: String? { if case .message(let m) = self { return m }; return nil } }
}
