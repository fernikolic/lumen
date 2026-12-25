import Foundation
import CryptoKit

// The same document the web app keeps in data/lumen.json: household keys, profiles, per-profile data.
// Fields the TV doesn't use are kept as they came so nothing is lost when a file moves between the two.

public struct SourceRec: Codable, Hashable, Sendable {
    public var id: String
    public var type: String?
    public var name: String
    public var server: String?
    public var username: String?
    public var password: String?
    public var url: String?
    public init(_ s: XtreamSource) { id = s.id; type = "xtream"; name = s.name; server = s.server; username = s.username; password = s.password }
    public init(m3u url: String, id: String, name: String) { self.id = id; type = "m3u"; self.name = name; self.url = url }
    public var isM3U: Bool { type == "m3u" }
    public var xtream: XtreamSource? {
        guard (type ?? "xtream") == "xtream", let s = server, !s.isEmpty else { return nil }
        return XtreamSource(id: id, name: name, server: s, username: username ?? "", password: password ?? "")
    }
}

public struct House: Codable, Sendable {
    public var sources: [SourceRec] = []
    public var active: String?
    public var tmdbKey: String?
    public var intros: [String: IntroMark]?
    public init() {}
}

public struct Profile: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var hue: Int
    public var pin: String?
    public init(id: String, name: String, hue: Int, pin: String? = nil) { self.id = id; self.name = name; self.hue = hue; self.pin = pin }
}

public struct Playlist: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var keys: [String]
    public init(id: String, name: String, keys: [String]) { self.id = id; self.name = name; self.keys = keys }
}

public struct SubPrefs: Codable, Hashable, Sendable {
    public var lang: String? = "en"
    public var auto: Bool? = false
    public var size: String? = "m"
    public init() {}
}
public struct Prefs: Codable, Hashable, Sendable {
    public var format: String?
    public var volume: Double?
    public var muted: Bool?
    public var subs: SubPrefs?
    public var audioLang: String?
    public init() {}
}
public struct HomePrefs: Codable, Hashable, Sendable {
    public var heroSports: Bool?
    public var sportsRow: Bool?
    public var teamsRow: Bool?
    public var favs: Bool?
    public var lists: Bool?
    public var rows: [String]?
    public init() {}
}

public struct ProfileData: Codable, Sendable {
    public var favorites: [String]?
    public var hidden: [String: [String]]?
    public var prefs: Prefs?
    public var last: String?
    public var playlists: [Playlist]?
    public var mlist: [String]?
    public var covers: [String: String]?
    public var countries: [String]?
    public var home: HomePrefs?
    public var teams: [String]?
    public var teamAlerts: Bool?
    /// Watch history (Watch.swift): where this profile is in each film and series, and in each episode.
    public var progress: [String: WatchEntry]?
    public var eps: [String: EpisodeMark]?
    public init() {}
}

public struct LumenDB: Codable, Sendable {
    public var v = 1
    public var house = House()
    public var profiles: [Profile] = []
    public var data: [String: ProfileData] = [:]
    public init() {}

    /// First run: one profile called "Me", no sources (app.js).
    public static func fresh() -> LumenDB {
        var db = LumenDB()
        let id = Profiles.uid()
        db.profiles = [Profile(id: id, name: "Me", hue: 28)]
        db.data[id] = ProfileData()
        return db
    }
    public var activeSource: XtreamSource? { activeRec?.xtream }
    /// The source in use, Xtream or M3U.
    public var activeRec: SourceRec? { house.sources.first { $0.id == house.active } ?? house.sources.first }
}

public enum Profiles {
    public static let hues = [28, 352, 312, 262, 214, 186, 148, 48]
    public static let max = 8
    /// SHA256("lumen:{id}:{pin}"), so PINs set in the web app work on the TV.
    public static func pinHash(id: String, pin: String) -> String {
        SHA256.hash(data: Data("lumen:\(id):\(pin)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
    public static func uid() -> String {
        let a = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return String((0..<8).map { _ in a.randomElement()! })
    }
}
