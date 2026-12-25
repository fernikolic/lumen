import Foundation

// Channel logos the provider didn't send, from the iptv-org open database (server.js /api/logos, LocalServer.kt logos()).
// The index is built once a week from logos.json + channels.json and kept in Caches.

public enum Logos {
    static let countryAlias = ["GB": "UK", "EN": "UK", "ENG": "UK", "USA": "US", "SP": "ES", "ESP": "ES", "GER": "DE", "DEU": "DE", "FRA": "FR", "ITA": "IT", "POR": "PT", "NOR": "NO", "SWE": "SE", "DEN": "DK"]
    static let quality = JSRe(#"\b(hd|fhd|uhd|sd|hq|lq|4k|8k|hevc|h ?265|h ?264|1080[pi]?|720p?|2160p|50fps|60fps|25fps|raw|vip|backup|bak|multi|multisub|vo|vose|orig|original|live|tv hd)\b"#)
    static let prefix = JSRe(#"^\s*[\[(|]?\s*([a-z]{2,3})\s*[\])|:\-•·⋅]+\s*"#)
    static let suffixCountry = JSRe(#"[(\[]\s*([a-z]{2})\s*[)\]]\s*$"#)
    static let brackets = JSRe(#"\([^)]*\)|\[[^\]]*\]"#)
    static let notAlnum = JSRe("[^a-z0-9]+")

    /// "UK: Sky Sports Main Event HD" → ("skysportsmainevent", "UK").
    public static func nameKey(_ name: String) -> (key: String, country: String?) {
        var s = String(String.UnicodeScalarView(name.decomposedStringWithCompatibilityMapping.unicodeScalars.filter { ![.nonspacingMark, .spacingMark, .enclosingMark].contains($0.properties.generalCategory) })).lowercased()
        var country: String?
        if let m = prefix.match(s), let all = m[0], let c = m[1] { country = c.uppercased(); s = String(s.dropFirst(all.count)) }
        if country == nil, let m = suffixCountry.match(s), let c = m[1] { country = c.uppercased() }
        s = brackets.replace(s, " ").replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "+", with: " plus ")
        s = notAlnum.replace(quality.replace(s, " "))
        return (s, country.map { countryAlias[$0] ?? $0 })
    }

    public typealias Index = [String: [[String]]]   // key → [[country, url]]

    /// Builds the index from the two iptv-org files (best logo per channel: not a feed, in use, wide enough, sensible shape).
    public static func build(logos: Data, channels: Data) -> Index {
        var best: [String: (String, Double)] = [:]
        for o in (try? JSONSerialization.jsonObject(with: logos)) as? [[String: Any]] ?? [] {
            guard let ch = o["channel"] as? String, let url = o["url"] as? String, !ch.isEmpty, !url.isEmpty else { continue }
            let feed = o["feed"] is String
            let inUse = o["in_use"] as? Bool ?? false
            let w = (o["width"] as? NSNumber)?.doubleValue ?? 0, h = (o["height"] as? NSNumber)?.doubleValue ?? 0
            let fmt = o["format"] as? String ?? ""
            let ratio = w > 0 && h > 0 ? w / h : 1.5
            let score = (feed ? 0 : 100) + (inUse ? 50 : 0) + min(w, 512) / 8 + ((0.9...3.2).contains(ratio) ? 20 : 0) + (fmt == "PNG" ? 4 : 0)
            if (best[ch]?.1 ?? -1) < score { best[ch] = (url, score) }
        }
        var index: Index = [:]
        for o in (try? JSONSerialization.jsonObject(with: channels)) as? [[String: Any]] ?? [] {
            guard let id = o["id"] as? String, let logo = best[id] else { continue }
            if let c = o["closed"], !(c is NSNull) { continue }
            let country = o["country"] as? String ?? ""
            for n in [o["name"] as? String ?? ""] + (o["alt_names"] as? [String] ?? []) {
                let k = nameKey(n).key
                if k.count < 2 { continue }
                var l = index[k] ?? []
                if !l.contains(where: { $0[0] == country }) { l.append([country, logo.0]); index[k] = l }
            }
        }
        return index
    }

    static let tvEnd = JSRe("(tv|channel)$"), langEnd = JSRe("english$|international$"), digitsEnd = JSRe(#"\d+$"#)

    public static func match(_ idx: Index, _ name: String) -> String? {
        let (key, country) = nameKey(name)
        if key.isEmpty { return nil }
        var tries: [String] = []
        for k in [key, key + "tv", key.hasPrefix("channel") ? String(key.dropFirst(7)) : key, tvEnd.replace(key, "", g: false), langEnd.replace(key, "", g: false), digitsEnd.replace(key, "", g: false)]
        where k.count >= 2 && !tries.contains(k) { tries.append(k) }
        if let c = country { for k in tries { if let u = idx[k]?.first(where: { $0[0] == c }) { return u[1] } } }
        for k in tries {
            if k.count < 3 { continue }
            guard let l = idx[k], !l.isEmpty else { continue }
            if country != nil && k.count < 10 && l.count > 1 { continue }
            return (l.first { ["US", "UK", "INT"].contains($0[0]) } ?? l[0])[1]
        }
        return nil
    }

    /// The cached index (a week), or a fresh one.
    public static func index(cacheDir: URL, session: URLSession = .shared) async throws -> Index {
        let f = cacheDir.appendingPathComponent("logo-index.json")
        if let a = try? FileManager.default.attributesOfItem(atPath: f.path), let d = a[.modificationDate] as? Date,
           Date().timeIntervalSince(d) < 7 * 86400, let data = try? Data(contentsOf: f), let idx = try? JSONDecoder().decode(Index.self, from: data) { return idx }
        async let l = session.data(from: URL(string: "https://iptv-org.github.io/api/logos.json")!)
        async let c = session.data(from: URL(string: "https://iptv-org.github.io/api/channels.json")!)
        let idx = build(logos: try await l.0, channels: try await c.0)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        if !idx.isEmpty, let d = try? JSONEncoder().encode(idx) { try? d.write(to: f, options: .atomic) }
        return idx
    }
}
