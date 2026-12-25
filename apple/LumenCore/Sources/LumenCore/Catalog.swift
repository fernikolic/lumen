import Foundation

/// Small text rules shared by every catalog screen (app.js, media.js, shelves.js).
public enum Catalog {
    /// norm(): lowercase, accents stripped.
    public static func norm(_ s: String) -> String {
        let d = s.lowercased().decomposedStringWithCanonicalMapping
        return String(String.UnicodeScalarView(d.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }))
    }
    /// titleKey(name, year): letters and digits only, optional ":year".
    public static func titleKey(_ name: String, _ year: Int? = nil) -> String {
        jsReplace(norm(name), "[^a-z0-9]+") + (year.map { $0 > 0 ? ":\($0)" : "" } ?? "")
    }
    public static func dupKey(_ x: MediaItem) -> String { let k = titleKey(x.name); return k.count >= 3 ? k : x.key }

    /// catLabel(): provider category names arrive as "[EN]Thriller&Crime - MultiSub" or "EN | ACTION".
    public static func catLabel(_ c: String) -> String {
        var raw = c
        if let re = try? NSRegularExpression(pattern: #"^\s*\|\s*([A-Za-z]{2,3})\s*\|\s*"#),
           let m = re.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let r = Range(m.range, in: raw), let l = Range(m.range(at: 1), in: raw) {
            raw = raw.replacingCharacters(in: r, with: raw[l].uppercased() + " | ")
        }
        let lang = (jsFirstMatch(raw, #"^\s*\[([A-Z]{2,3})\]"#) ?? jsFirstMatch(raw, #"^\s*([A-Z]{2,3})\s*[|:\-–]"#) ?? "").uppercased()
        var t = jsReplace(raw, #"\[[^\]]*\]|\([^)]*\)"#, " ")
        t = jsReplace(t, #"^\s*[A-Z]{2,3}\s*[|:\-–]\s*"#)
        t = jsReplace(t, #"\s*(?:[-–|]\s*(?:multi ?sub|multi|vost\w*|sub\w*|dub\w*)|\s+multi ?sub)\s*$"#, ignoreCase: true)
        t = jsReplace(t, #"\s*&\s*"#, " & ")
        t = jsReplace(t, #"\s+"#, " ").trimmingCharacters(in: .whitespaces)
        if !t.isEmpty && t == t.uppercased() {
            var out = "", cap = true
            for ch in t.lowercased() {
                out.append(cap ? Character(String(ch).uppercased()) : ch)
                cap = ch == " " || ch == "&"
            }
            t = out
        }
        if t.isEmpty { return raw }
        return !lang.isEmpty && lang != "EN" ? "\(t) (\(lang))" : t
    }

    public static func cleanGenres(_ g: String) -> [String] {
        g.components(separatedBy: CharacterSet(charactersIn: ",/|")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    public static func splitNames(_ v: String) -> [String] {
        v.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0.count < 60 }
    }
    public static func initials(_ n: String) -> String {
        n.split(whereSeparator: \.isWhitespace).prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
    /// hue(): same number as app.js so placeholders get the same colour on both apps.
    public static func hue(_ s: String) -> Int {
        var h: UInt32 = 0
        for u in s.utf16 { h = h &* 31 &+ UInt32(u) }
        return Int(h % 360)
    }
    public static func number(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }
    /// The filter box on Films/Series: every word must appear in name + year.
    public static func matches(_ item: MediaItem, tokens: [String]) -> Bool {
        let hay = norm(item.name + " " + (item.year.map(String.init) ?? ""))
        return tokens.allSatisfy { hay.contains($0) }
    }
    public static func tokens(_ q: String) -> [String] {
        norm(q).trimmingCharacters(in: .whitespaces).split(whereSeparator: \.isWhitespace).map(String.init)
    }
}
