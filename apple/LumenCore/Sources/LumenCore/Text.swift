import Foundation

/// Regex replace with JavaScript semantics (NSRegularExpression), so ports of `public/*.js` behave the same.
func jsReplace(_ s: String, _ pattern: String, _ template: String = "", ignoreCase: Bool = false) -> String {
    guard let re = cachedRegex(pattern, ignoreCase: ignoreCase) else { return s }
    return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
}
func jsFirstMatch(_ s: String, _ pattern: String, group: Int = 1) -> String? {
    guard let re = cachedRegex(pattern),
          let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
          let r = Range(m.range(at: group), in: s) else { return nil }
    return String(s[r])
}

/// Compiled once per pattern. Compiling on every call made Live TV and Home take seconds to draw on the TV
/// (cleanName runs eight patterns on each of 1,500+ channels).
func cachedRegex(_ pattern: String, ignoreCase: Bool = false) -> NSRegularExpression? {
    let k = (ignoreCase ? "i:" : "c:") + pattern
    if let hit = regexCache.get(k) { return hit }
    guard let re = try? NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : []) else { return nil }
    regexCache.set(k, re)
    return re
}
/// regex test, like String.range(of:options:.regularExpression) but with the compiled pattern kept.
func jsTest(_ s: String, _ pattern: String, ignoreCase: Bool = false) -> Bool {
    cachedRegex(pattern, ignoreCase: ignoreCase)?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
}
private let regexCache = Memo<NSRegularExpression>()

/// A thread-safe string-keyed cache for pure functions of a string (compiled patterns, cleaned names).
final class Memo<V>: @unchecked Sendable {
    private var d: [String: V] = [:]
    private let lock = NSLock()
    private let limit: Int
    init(limit: Int = 50_000) { self.limit = limit }
    func get(_ k: String) -> V? { lock.lock(); defer { lock.unlock() }; return d[k] }
    func set(_ k: String, _ v: V) { lock.lock(); defer { lock.unlock() }; if d.count >= limit { d.removeAll(keepingCapacity: true) }; d[k] = v }
    func callAsFunction(_ k: String, _ f: () -> V) -> V { if let v = get(k) { return v }; let v = f(); set(k, v); return v }
}

public enum Titles {
    /// Port of `parseTitle` in public/media.js: strips provider prefixes ("EN | ", "[4K]"), quality tags and the year.
    public static func parse(_ raw: String, yearHint: Int? = nil) -> (name: String, year: Int?) {
        let original = raw.trimmingCharacters(in: .whitespaces)
        var n = original
        n = jsReplace(n, #"^\s*(?:\[[^\]]{1,14}\]\s*|\|[^|]{1,14}\|\s*|[A-Z]{2,3}(?:\s*/\s*[A-Z]{2,3})?\s*[|:\-–•]\s+)+"#)
        n = jsReplace(n, #"\b(4K|UHD|FHD|HD|SD|HEVC|H\.?26[45]|x26[45]|1080p|720p|2160p|MULTI|MULTISUB|SUB|DUB|VOSE|HDR|DV)\b"#, ignoreCase: true)
        var year = yearHint
        if let y = jsFirstMatch(n, #"[(\[]\s*((?:19|20)\d{2})\s*[)\]]"#) {
            year = year ?? Int(y)
            n = jsReplaceFirst(n, #"[(\[]\s*((?:19|20)\d{2})\s*[)\]]"#)
        }
        if year == nil, let y = jsFirstMatch(n, #"\s[-–]?\s*((?:19|20)\d{2})\s*$"#) {
            year = Int(y)
            n = jsReplace(n, #"\s[-–]?\s*((?:19|20)\d{2})\s*$"#)
        }
        n = jsReplace(n, #"\(\s*\)|\[\s*\]"#)
        n = jsReplace(n, #"\s{2,}"#, " ")
        n = jsReplace(n, #"[\s\-–|:•]+$"#).trimmingCharacters(in: .whitespaces)
        return (n.isEmpty ? original : n, year)
    }
    public static func year(in v: String?) -> Int? { jsFirstMatch(v ?? "", #"((?:19|20)\d{2})"#).flatMap(Int.init) }

    /// Episode titles often repeat the show and number ("Breaking Bad - S01E02 - Cat's in the Bag").
    public static func episode(_ raw: String, num: Int) -> String {
        let t = jsReplace(raw, #"^.*?S\d+\s*E\d+\s*[-–:]?\s*"#, ignoreCase: true)
        return t.isEmpty ? "Episode \(num)" : t
    }

    /// "1h 5m", "45m", "2h" (fmtRuntime in public/media.js).
    public static func runtime(minutes: Double) -> String {
        let m = Int(minutes.rounded())
        guard m > 0 else { return "" }
        let h = m / 60
        return h > 0 ? (m % 60 > 0 ? "\(h)h \(m % 60)m" : "\(h)h") : "\(m)m"
    }
    /// "1:02:03" or "4:05" (fmtDur).
    public static func clock(seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        let h = s / 3600, m = (s % 3600) / 60, x = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, x) : String(format: "%d:%02d", m, x)
    }
}

func jsReplaceFirst(_ s: String, _ pattern: String) -> String {
    guard let re = cachedRegex(pattern),
          let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
          let r = Range(m.range, in: s) else { return s }
    var out = s
    out.removeSubrange(r)
    return out
}
