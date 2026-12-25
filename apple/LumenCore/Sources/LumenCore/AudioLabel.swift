import Foundation

/// Audio track naming and the remembered language. Port of public/audio.js; keep the map and rules identical.
public struct AudioTrackInfo: Hashable, Sendable {
    public var id: String
    public var lang: String
    public var label: String
    public var channels: Int
    public var on: Bool
    public init(id: String, lang: String, label: String, channels: Int = 0, on: Bool) {
        self.id = id; self.lang = lang; self.label = label; self.channels = channels; self.on = on
    }
}

public enum AudioLabel {
    static let iso639: [String: String] = ["eng": "en", "spa": "es", "nor": "no", "nob": "nb", "nno": "nn", "fre": "fr", "fra": "fr", "ger": "de", "deu": "de", "ita": "it", "por": "pt", "cat": "ca", "dut": "nl", "nld": "nl", "swe": "sv", "dan": "da", "fin": "fi", "pol": "pl", "tur": "tr", "ara": "ar", "rus": "ru", "jpn": "ja", "kor": "ko", "chi": "zh", "zho": "zh", "hin": "hi", "gre": "el", "ell": "el", "heb": "he", "hun": "hu", "cze": "cs", "ces": "cs", "rum": "ro", "ron": "ro", "ukr": "uk", "srp": "sr", "hrv": "hr", "bul": "bg", "tha": "th", "vie": "vi", "ind": "id", "may": "ms", "msa": "ms", "baq": "eu", "eus": "eu", "glg": "gl", "isl": "is", "per": "fa", "fas": "fa"]

    /// "eng", "en-US", "EN" → "en". Unknown or "und" → "".
    public static func lang(_ l: String) -> String {
        let c = l.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        return iso639[c] ?? (c.count == 2 ? c : "")
    }
    public static func languageName(_ l: String) -> String {
        let c = lang(l)
        guard !c.isEmpty else { return "" }
        return Locale(identifier: "en").localizedString(forLanguageCode: c) ?? c
    }
    static func channelSuffix(_ n: Int) -> String { n >= 8 ? " · 7.1" : n >= 6 ? " · 5.1" : "" }

    /// Providers label tracks well ("English 5.1") or not at all ("und", "Track 2"). Prefer the language.
    public static func display(_ tracks: [AudioTrackInfo]) -> [AudioTrackInfo] {
        tracks.enumerated().map { i, t in
            let name = languageName(t.lang)
            let generic = t.label.range(of: #"^(und|track ?\d+|audio ?\d*|stereo|default)$"#, options: [.regularExpression, .caseInsensitive]) != nil
            var label = !t.label.isEmpty && !generic ? t.label : (name.isEmpty ? "Track \(i + 1)" : name)
            if t.channels > 0, label.range(of: #"5\.1|7\.1"#, options: .regularExpression) == nil { label += channelSuffix(t.channels) }
            var out = t
            out.label = label
            return out
        }
    }

    /// The track to switch to for the profile's language, or nil to leave things as they are.
    public static func autoPick(_ tracks: [AudioTrackInfo], preferred: String?) -> AudioTrackInfo? {
        guard let want = preferred, !want.isEmpty, tracks.count > 1 else { return nil }
        if let cur = tracks.first(where: \.on), lang(cur.lang) == want { return nil }
        return tracks.first { lang($0.lang) == want }
    }
}
