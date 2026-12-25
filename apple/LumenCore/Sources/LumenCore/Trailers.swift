import Foundation

/// Trailers that tvOS can play itself: Apple's own film previews (iTunes Search API, public, no key).
/// The web and Android play the YouTube trailer in an embedded player; tvOS has no web view, so the Apple TV
/// plays Apple's preview of the same film when the store has it, and hands the rest to the YouTube app.
public enum AppleTrailer {
    static func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: "and")
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "", options: .regularExpression)
    }

    /// The preview whose film title matches and whose year is within one of the one we know.
    public static func pick(_ results: [[String: Any]], title: String, year: Int?) -> URL? {
        let want = norm(title)
        guard !want.isEmpty else { return nil }
        let hits = results.filter { r in
            guard r["kind"] as? String == "feature-movie", let n = r["trackName"] as? String, norm(n) == want, r["previewUrl"] is String else { return false }
            guard let y = year, let d = r["releaseDate"] as? String, let ry = Int(d.prefix(4)) else { return true }
            return abs(ry - y) <= 1
        }
        return (hits.first?["previewUrl"] as? String).flatMap(URL.init(string:))
    }

    public static func find(title: String, year: Int?, session: URLSession = .shared) async -> URL? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: title), URLQueryItem(name: "limit", value: "25")]
        guard let u = c.url, let (d, _) = try? await session.data(from: u),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let rs = o["results"] as? [[String: Any]] else { return nil }
        return pick(rs, title: title, year: year)
    }
}
