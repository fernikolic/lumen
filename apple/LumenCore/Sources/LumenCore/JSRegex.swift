import Foundation

/// A JavaScript regex, compiled once. `\b` is rewritten to JavaScript's ASCII word boundary, so patterns copied
/// from `public/*.js` match the same text (ICU's `\b` also treats letters like "ł" or "ç" as word characters).
public struct JSRe: @unchecked Sendable {
    let re: NSRegularExpression
    static let asciiB = #"(?:(?<=[A-Za-z0-9_])(?![A-Za-z0-9_])|(?<![A-Za-z0-9_])(?=[A-Za-z0-9_]))"#

    public init(_ pattern: String, i: Bool = false) {
        var p = "", esc = false
        for ch in pattern {
            if esc { p += ch == "b" ? Self.asciiB : "\\" + String(ch); esc = false }
            else if ch == "\\" { esc = true }
            else { p.append(ch) }
        }
        re = try! NSRegularExpression(pattern: p, options: i ? [.caseInsensitive] : [])
    }

    func range(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }

    public func test(_ s: String) -> Bool { re.firstMatch(in: s, range: range(s)) != nil }

    /// Groups of the first match (index 0 is the whole match), nil when it doesn't match.
    public func match(_ s: String) -> [String?]? {
        guard let m = re.firstMatch(in: s, range: range(s)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
    }

    /// `s.replace(re, t)`: every match with the `g` flag, else the first. `$1` works in the template.
    public func replace(_ s: String, _ template: String = "", g: Bool = true) -> String {
        if g { return re.stringByReplacingMatches(in: s, range: range(s), withTemplate: template) }
        guard let m = re.firstMatch(in: s, range: range(s)) else { return s }
        let ns = NSMutableString(string: s)
        ns.replaceCharacters(in: m.range, with: re.replacementString(for: m, in: s, offset: 0, template: template))
        return ns as String
    }

    /// Replace with a function of the groups, like `s.replace(re, (m, a, b) => ...)`.
    public func replace(_ s: String, g: Bool = true, _ f: ([String]) -> String) -> String {
        let ms = re.matches(in: s, range: range(s))
        guard !ms.isEmpty else { return s }
        let ns = NSMutableString(string: s)
        for m in (g ? ms : [ms[0]]).reversed() {
            let groups = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
            ns.replaceCharacters(in: m.range, with: f(groups))
        }
        return ns as String
    }

    /// Every match in order, like a `g` regex run with `exec` in a loop: where each one sits and its groups.
    public func all(_ s: String) -> [(range: Range<String.Index>, groups: [String?])] {
        re.matches(in: s, range: range(s)).compactMap { m in
            guard let r = Range(m.range, in: s) else { return nil }
            return (r, (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } })
        }
    }

    /// `s.split(re)` for patterns without capture groups.
    public func split(_ s: String) -> [String] {
        var out: [String] = [], at = s.startIndex
        for m in re.matches(in: s, range: range(s)) {
            guard let r = Range(m.range, in: s) else { continue }
            if r.isEmpty { continue }
            out.append(String(s[at..<r.lowerBound])); at = r.upperBound
        }
        out.append(String(s[at...]))
        return out
    }
}

extension String {
    /// JavaScript's `.length` (UTF-16 units).
    var jsLength: Int { utf16.count }
    var jsTrim: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
