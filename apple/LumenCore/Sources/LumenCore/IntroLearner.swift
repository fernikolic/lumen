import Foundation

/// Skip intro, learned per series. Port of public/intro.js; the constants and rules must stay identical.
/// The player feeds it time updates; it says when to show the button and where a skip lands.
public struct IntroMark: Codable, Equatable, Sendable {
    public var from: Int
    public var to: Int
    public init(from: Int, to: Int) { self.from = from; self.to = to }
}

public final class IntroLearner {
    public static let jump = 85.0          // first skip on an unknown show
    public static let early = 300.0        // unknown shows: button during the first five minutes
    public static let refineWindow = 25.0  // seconds after a skip in which seeks adjust the mark

    /// Series key → mark. The app persists this (household-wide).
    public private(set) var marks: [String: IntroMark]
    public var onChange: (([String: IntroMark]) -> Void)?

    private var done = ""
    private var lastT = 0.0
    private var lastKey = ""
    private var learn: (key: String, from: Double, at: Date)?
    private let now: () -> Date

    public init(marks: [String: IntroMark] = [:], now: @escaping () -> Date = Date.init) {
        self.marks = marks
        self.now = now
    }

    private func keep(_ seriesKey: String, _ from: Double, _ to: Double) {
        guard to > from else { return }
        marks[seriesKey] = IntroMark(from: Int(from.rounded()), to: Int(to.rounded()))
        onChange?(marks)
    }
    public func forget(_ seriesKey: String) { marks[seriesKey] = nil; onChange?(marks) }

    private func window(_ seriesKey: String) -> (Double, Double) {
        if let m = marks[seriesKey] { return (max(0, Double(m.from) - 2), Double(m.to) - 3) }
        return (8, Self.early)
    }

    /// Whether "Skip intro" should show right now.
    public func shouldShow(episodeKey: String, seriesKey: String, t: Double, playing: Bool) -> Bool {
        guard playing, done != episodeKey else { return false }
        let (a, z) = window(seriesKey)
        return t >= a && t < z
    }

    /// The user pressed Skip intro at `t`. Returns where to seek.
    public func skip(episodeKey: String, seriesKey: String, t: Double, duration: Double?) -> Double {
        let m = marks[seriesKey]
        let to = m.map { Double($0.to) } ?? t + Self.jump
        done = episodeKey
        learn = (episodeKey, m.map { Double($0.from) } ?? t, now())
        if m == nil { keep(seriesKey, t, to) }
        if let d = duration, d > 0 { return min(to, d - 1) }
        return to
    }

    /// Every time update from the player. Seeks show up as jumps between two updates.
    public func tick(episodeKey: String, seriesKey: String, t: Double) {
        if lastKey != episodeKey { lastKey = episodeKey; lastT = t; learn = nil; return }
        let from = lastT, jump = t - from
        lastT = t
        guard abs(jump) > 3, from > 1 else { return }
        if let L = learn, L.key == episodeKey, now().timeIntervalSince(L.at) < Self.refineWindow {
            keep(seriesKey, L.from, t)
            learn = (L.key, L.from, now())
        } else if marks[seriesKey] == nil, from < Self.early + 60, jump >= 30, jump <= 150 {
            keep(seriesKey, from, t)
            done = episodeKey
            learn = (episodeKey, from, now())
        }
    }

    /// A new title loaded (loadedmetadata in the web app).
    public func reset() { lastKey = "" }
}
