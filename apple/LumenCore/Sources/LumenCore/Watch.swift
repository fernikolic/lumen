import Foundation

// Watch history: where a profile got to in a film or a series. Port of the progress rules in public/media.js
// (progressAll, saveProgress, continueList, the resume lookup in playMedia, fmtLeft). The keys and shapes are the
// web's, so the two apps can share one file; the numbers and rules must stay identical on both.

/// progress[itemKey]: seconds for `t` (where you are) and `d` (the length), milliseconds since 1970 for `at`,
/// "movie" or "series" for `kind`. A series entry also names the episode it is on.
public struct WatchEntry: Codable, Hashable, Sendable {
    public var t: Double
    public var d: Double
    public var at: Double
    public var kind: String
    /// The episode's id on the provider (Episode.epId).
    public var ep: String?
    public var season: Int?
    public var num: Int?
    public var epTitle: String?

    public init(t: Double, d: Double, at: Double, kind: String, ep: String? = nil, season: Int? = nil, num: Int? = nil, epTitle: String? = nil) {
        self.t = t; self.d = d; self.at = at; self.kind = kind; self.ep = ep; self.season = season; self.num = num; self.epTitle = epTitle
    }
    enum CodingKeys: String, CodingKey { case t, d, at, kind, ep, season, num, epTitle }
    /// Read leniently: providers give ids as numbers or as text, and the web keeps them as they came.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = Loose.number(c, .t) ?? 0
        d = Loose.number(c, .d) ?? 0
        at = Loose.number(c, .at) ?? 0
        kind = Loose.text(c, .kind) ?? "movie"
        ep = Loose.text(c, .ep).flatMap { $0.isEmpty ? nil : $0 }
        season = Loose.number(c, .season).map { Int($0) }
        num = Loose.number(c, .num).map { Int($0) }
        epTitle = Loose.text(c, .epTitle)
    }
}

/// eps[episodeKey]: how far into one episode, for the bar on its row.
public struct EpisodeMark: Codable, Hashable, Sendable {
    public var t: Double
    public var d: Double
    public var at: Double
    public init(t: Double, d: Double, at: Double) { self.t = t; self.d = d; self.at = at }
    enum CodingKeys: String, CodingKey { case t, d, at }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = Loose.number(c, .t) ?? 0
        d = Loose.number(c, .d) ?? 0
        at = Loose.number(c, .at) ?? 0
    }
    /// The share watched, 0 to 1.
    public var share: Double { d > 0 ? min(1, max(0, t / d)) : 0 }
}

/// A number or a text, whichever the file holds.
enum Loose {
    static func number<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> Double? {
        if let v = try? c.decodeIfPresent(Double.self, forKey: k) { return v.isFinite ? v : nil }
        if let s = try? c.decodeIfPresent(String.self, forKey: k) { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }
    static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> String? {
        if let s = try? c.decodeIfPresent(String.self, forKey: k) { return s }
        if let v = try? c.decodeIfPresent(Double.self, forKey: k) { return v == v.rounded() && abs(v) < 1e15 ? String(Int64(v)) : String(v) }
        return nil
    }
}

public enum Watch {
    /// Past this share of its length a film or an episode counts as finished.
    public static let done = 0.94
    /// While something plays, where you are is saved this often, in seconds (and at once on pause, at the end of
    /// a seek and when the player closes).
    public static let every = 5.0
    /// Play picks up where you were only from past this many seconds in.
    public static let resumeFrom = 20.0
    /// Continue watching on Home holds this many cards at most.
    public static let homeCards = 20

    /// What is playing, as saving needs to know it. Live channels never save.
    public enum Playing: Sendable {
        case movie(key: String)
        /// An episode, and the one after it when the series has one.
        case episode(Episode, next: Episode?)
    }

    /// saveProgress(): `t` seconds into `d`. A film keeps its place, or loses its entry once finished. A series
    /// keeps one place: the episode in progress, or the next one at its start when this one is finished (no
    /// entry when there is none). The episode's own bar is kept either way.
    public static func save(_ p: Playing, t: Double, d: Double, now: Double, progress: inout [String: WatchEntry], eps: inout [String: EpisodeMark]) {
        guard d > 0, d.isFinite, t.isFinite else { return }
        let finished = t / d > done
        switch p {
        case .movie(let key):
            progress[key] = finished ? nil : WatchEntry(t: t, d: d, at: now, kind: "movie")
        case .episode(let e, let next):
            if !finished {
                progress[e.seriesKey] = WatchEntry(t: t, d: d, at: now, kind: "series", ep: e.epId, season: e.season, num: e.num, epTitle: e.title)
            } else if let n = next {
                progress[e.seriesKey] = WatchEntry(t: 0, d: n.durationSecs > 0 ? n.durationSecs : 1, at: now, kind: "series", ep: n.epId, season: n.season, num: n.num, epTitle: n.title)
            } else {
                progress[e.seriesKey] = nil
            }
            eps[e.key] = EpisodeMark(t: t, d: d, at: now)
        }
    }

    /// The resume lookup at the top of playMedia(): where Play starts. A film from its entry; an episode only
    /// when it is the one the series' entry is on. From past 20 seconds and short of finished, else the start.
    public static func resume(_ p: WatchEntry?, episodeId: String? = nil) -> Double {
        guard let p, p.d > 0 else { return 0 }
        if let episodeId, p.ep != episodeId { return 0 }
        return p.t > resumeFrom && p.t / p.d < done ? p.t : 0
    }

    /// continueList(kind): the entries of one kind whose title is still in the library, most recent first.
    /// With no kind (Home): films and series together, twenty at most.
    public static func continuing(_ progress: [String: WatchEntry], kind: MediaKind?, has: (String) -> Bool) -> [(key: String, entry: WatchEntry)] {
        let list = progress.filter { (kind == nil ? ($0.value.kind == "movie" || $0.value.kind == "series") : $0.value.kind == kind!.rawValue) && has($0.key) }
            .sorted { $0.value.at != $1.value.at ? $0.value.at > $1.value.at : $0.key < $1.key }
            .map { (key: $0.key, entry: $0.value) }
        return kind == nil ? Array(list.prefix(homeCards)) : list
    }

    /// The share watched, 0 to 1 (progressFor).
    public static func share(_ p: WatchEntry?) -> Double {
        guard let p, p.d > 0 else { return 0 }
        return min(1, max(0, p.t / p.d))
    }

    /// fmtLeft(): "23m left", "1h 15m left". A minute at least.
    public static func left(_ seconds: Double) -> String {
        Titles.runtime(minutes: max(1, ((seconds.isFinite ? seconds : 0) / 60).rounded())) + " left"
    }
    /// The line under a Continue watching card: "S1:E3 · 23m left" for a series, "1h 15m left" for a film.
    public static func cardLabel(_ p: WatchEntry) -> String {
        (p.ep != nil ? "S\(p.season ?? 1):E\(p.num ?? 1) · " : "") + left(p.d - p.t)
    }
    /// The detail page's Play button (playLabel in paintDetail): "Resume S1:E3", "Resume · 1:15:00 left",
    /// "Play S1:E1", "Play".
    public static func playLabel(_ p: WatchEntry?, kind: MediaKind) -> String {
        guard let p else { return kind == .series ? "Play S1:E1" : "Play" }
        if p.ep != nil { return "Resume S\(p.season ?? 1):E\(p.num ?? 1)" }
        return "Resume · \(Titles.clock(seconds: p.d - p.t)) left"
    }
}

/// Home's recipe (renderHome in public/app.js): fourteen rows at most, five of them rows of films and series
/// (the Top 10 not counted).
public enum HomeRecipe {
    public static let rows = 14
    public static let mediaRows = 5
    /// A row of films and series needs this many titles to be worth a line of the screen.
    public static let minTitles = 6
    /// A curated shelf needs this many titles to stand on Home.
    public static let shelfTitles = 12

    /// How many category rows Home shows when they are picked for the profile: the room left of fourteen once
    /// what's fixed is counted, two at least. Categories picked by hand in Customize all show.
    /// `spotlight`: the source has films and series (Xtream), so Home has its hero, Top 10 and media rows.
    public static func categoryRoom(continueWatching: Bool, favorites: Bool, playlists: Int, teamsOn: Bool, sportsOn: Bool, spotlight: Bool) -> Int {
        let fixed = (spotlight && continueWatching ? 1 : 0) + (favorites ? 1 : 0) + playlists
            + (teamsOn ? 1 : 0) + (sportsOn ? 1 : 0) + (spotlight ? 1 + mediaRows : 0)
        return max(2, rows - fixed)
    }
}
