import SwiftUI
import LumenCore

// Live sports on the Apple TV (public/sports.js): match tiles, crests, the Home rows, hero slides and the team alert.

/// Team crests from TheSportsDB, looked up a few a minute and kept for good (server.js does this for the web).
/// Initials in a coloured circle until then, or when there's none.
@MainActor
final class CrestStore: ObservableObject {
    static let shared = CrestStore()
    struct Hit: Codable { var u: String?; var at: Double }
    @Published private(set) var hits: [String: Hit] = [:]
    private var queue: [String] = []
    private var busy = false
    private var pauseUntil = Date.distantPast
    private let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("crests.json")
    private var saveTask: Task<Void, Never>?

    init() { hits = (try? JSONDecoder().decode([String: Hit].self, from: Data(contentsOf: file))) ?? [:] }

    func url(_ name: String) -> URL? {
        let k = Sports.badgeKey(name)
        if let h = hits[k], h.u != nil || Sports.nowMs() - h.at < 30 * 864e5 { return h.u.flatMap { URL(string: $0 + "/small") } }
        if !queue.contains(name) { queue.append(name); pump() }
        return nil
    }

    private func pump() {
        guard !busy else { return }
        busy = true
        Task {
            while let name = queue.first {
                let wait = pauseUntil.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
                var found: String?, limited = false
                for q in Sports.crestQueries(name) {
                    var c = URLComponents(string: "https://www.thesportsdb.com/api/v1/json/123/searchteams.php")!
                    c.queryItems = [URLQueryItem(name: "t", value: q)]
                    var req = URLRequest(url: c.url!, timeoutInterval: 12)
                    req.setValue("Lumen", forHTTPHeaderField: "User-Agent")
                    guard let (d, r) = try? await URLSession.shared.data(for: req) else { break }
                    let text = String(decoding: d, as: UTF8.self)
                    if (r as? HTTPURLResponse)?.statusCode != 200 || !text.hasPrefix("{") { limited = true; break }
                    let teams = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["teams"] as? [[String: Any]] ?? []
                    found = Sports.pickBadge(name, teams)
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    if found != nil { break }
                }
                if limited { pauseUntil = Date().addingTimeInterval(65); continue }
                queue.removeFirst()
                hits[Sports.badgeKey(name)] = Hit(u: found, at: Sports.nowMs())
                save()
            }
            busy = false
        }
    }
    private func save() {
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(nanoseconds: 2_000_000_000); if !Task.isCancelled, let d = try? JSONEncoder().encode(hits) { try? d.write(to: file, options: .atomic) } }
    }
}

struct Crest: View {
    let team: String
    var size: CGFloat = 64
    @ObservedObject private var store = CrestStore.shared
    var body: some View {
        let _ = Perf.hit("Crest") // PERF
        let h = Double(Catalog.hue(Catalog.norm(team))) / 360
        ZStack {
            if let u = store.url(team) {
                RemoteImage(u, mode: .fit).id(u).padding(size * 0.08)
            } else {
                Circle().fill(Color(hue: h, saturation: 0.45, brightness: 0.42))
                Text(Sports.initials(team)).font(.system(size: size * 0.34, weight: .bold)).foregroundStyle(Theme.text)
            }
        }
        .frame(width: size, height: size)
    }
}

struct LiveDot: View {
    var body: some View { Circle().fill(Theme.live).frame(width: 12, height: 12) }
}

/// mtHTML(): competition, both sides with crests, kick-off or "v", the channel, time left and progress.
struct MatchTile: View {
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    let m: Match
    @Environment(\.billboard) private var board
    @Environment(\.billboardRow) private var boardRow
    var body: some View {
        let _ = Perf.hit("MatchTile") // PERF
        let now = Sports.nowMs(), on = m.onAir(now)
        let when = Sports.whenText(m.start, now: now)
        let day = when.hasPrefix("In ") ? "Today" : String(when.split(separator: " ").first ?? "")
        Button { live.watch(m, router: router) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(m.comp.isEmpty ? LiveRules.cleanName(m.ch.name) : m.comp).lineLimit(1).foregroundStyle(Theme.muted)
                    Spacer()
                    if on { HStack(spacing: 8) { LiveDot(); Text("Live").fontWeight(.bold).foregroundStyle(Theme.liveText) } }
                    else if !m.mine.isEmpty { Image(systemName: "star.fill").foregroundStyle(Theme.star).accessibilityLabel("Your team") }
                }
                .font(.system(size: Theme.Size.caption, weight: .medium))
                // The middle takes the room between the head and the foot and sits centred in it, so a card with
                // one-line names has even air above and below in place of a dead band over the foot.
                VStack(alignment: .leading, spacing: 14) {
                if let h = m.home, let a = m.away {
                    HStack(alignment: .top, spacing: 8) {
                        side(h)
                        VStack(spacing: 2) {
                            if on { Text("v").font(.system(size: Theme.Size.body, weight: .bold)).foregroundStyle(Theme.muted) }
                            else { Text(Sports.clock(Date(timeIntervalSince1970: m.start / 1000))).font(.system(size: Theme.Size.body, weight: .bold).monospacedDigit()); Text(day).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).lineLimit(1) }
                        }
                        .frame(width: 130, height: 92) // centred on the crests beside it
                        side(a)
                    }
                } else {
                    // No two sides (a fight night, a race): a picture block with the channel's logo, then the event's name.
                    MatchPic(channel: m.ch).frame(height: 80)
                    Text(m.event ?? m.title).font(.system(size: Theme.Size.body, weight: .bold)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                }
                }
                .frame(maxHeight: .infinity)
                // The foot. A game from the guide: the channel (with its logo), time left, and the bar under it.
                // An event channel's slot: its label ("Paramount+ 03") and the kick-off time its name gave, or "Today" when it gave none.
                HStack(spacing: 10) {
                    if m.isTeams, !m.ch.logoChain.isEmpty { LineLogo(chain: m.ch.logoChain, width: 36, height: 26) }
                    Text(m.slot ? Sports.slotLabel(m.ch.name) : LiveRules.cleanName(m.ch.name)).lineLimit(1)
                    Spacer()
                    if on { Text(m.untimed ? "Today" : m.slot ? Sports.clock(Date(timeIntervalSince1970: m.start / 1000)) : LiveRules.leftText((m.end - now) / 1000)).monospacedDigit() }
                }
                .font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.text2)
                if on && !m.slot { ProgressBar(value: m.progress(now)).frame(height: 5) }
            }
            .padding(22)
            // Wider and taller than it was (470 by 270): two lines of a team's name at the caption size need the room,
            // and so does an event card's picture block over a two-line name.
            .frame(width: 500, height: 316, alignment: .topLeading) // fits two-line team names and a two-line event title
            .background(RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(Theme.surface2))
            // A team you follow is lit amber. Live is said by the word and the dot: red is theirs alone, so no red edge.
            // Both edges are drawn inside the card, so the ivory edge of focus covers the amber one.
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).strokeBorder(!m.mine.isEmpty ? Theme.accent.opacity(Lamp.pickEdge) : .clear, lineWidth: Lamp.pickLine))
            .lampEdge()
        }
        .buttonStyle(.card)
        .lampGlow()
        .returnsFocus() // the player hands focus back here when it closes
        .onFocus { if let boardRow { board?.land(.match(m), row: boardRow) } }
    }
    func side(_ t: String) -> some View {
        VStack(spacing: 10) {
            Crest(team: t, size: 92) // the crests are the card's picture, as tall as the picture block of a card without sides
            Text(t).font(.system(size: Theme.Size.caption, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// .mt-pic: what a card without two sides shows: the channel's logo, or the channel's initials on a block in its
/// own hue when it has none (or the logo doesn't load).
struct MatchPic: View {
    let channel: Channel
    @State private var bare = false
    var body: some View {
        let none = bare || channel.logoChain.isEmpty
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(none ? Color.titleHue(Catalog.norm(channel.name)) : Theme.surface3)
            if none {
                Text(Sports.initials(LiveRules.cleanName(channel.name))).font(.system(size: Theme.Size.row, weight: .bold)).foregroundStyle(Theme.text2)
            } else {
                RemoteImage(chain: channel.logoChain, mode: .fit).onSettle { ok in if !ok { bare = true } }
                    .frame(maxWidth: 280, maxHeight: 62)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

struct MatchRow<Trailing: View>: View {
    @ObservedObject var live: LiveModel
    let title: String
    var dot = false
    let matches: [Match]
    @ViewBuilder var trailing: Trailing
    var body: some View {
        let _ = Perf.hit("MatchRow") // PERF
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                if dot { LiveDot() }
                Text(title).font(.system(size: Theme.Size.row, weight: .bold))
                Text(Catalog.number(matches.count)).font(.system(size: Theme.Size.caption).monospacedDigit()).foregroundStyle(Theme.faint)
                Spacer()
                trailing.buttonStyle(.lamp(compact: true)).modifier(BillboardHold(first: matches.first.map { .match($0) }))
            }
            .padding(.horizontal, Theme.gutter)
            .modifier(ShortRowHead(on: matches.count <= 3))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 36) { ForEach(matches) { MatchTile(live: live, m: $0) } }
                    .padding(.horizontal, Theme.gutter).padding(.vertical, 24)
            }
            // The focused card's glow falls past the row's own height, as it does on the poster and channel rows.
            .scrollClipDisabled()
            // In a short row the cards are a section of their own too, so Down from the head's buttons lands on them.
            .modifier(ShortRowHead(on: matches.count <= 3))
        }
        .focusSection()
        .billboardRow("s:" + title)
    }
}

/// paintSportRows(): My teams (or the Follow your teams card), then everything live.
struct SportRows: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    @Binding var customize: Bool
    var body: some View {
        let _ = Perf.hit("SportRows") // PERF
        let p = model.data.home ?? HomePrefs()
        let now = Sports.nowMs()
        if live.guideState == .ready {
            let mine = (p.teamsRow ?? true) ? Array(live.sports.teamMatches(now: now).prefix(20)) : []
            if !mine.isEmpty {
                MatchRow(live: live, title: "My teams", matches: mine) { Button("Edit") { customize = true } }
            } else if p.teamsRow ?? true, live.teams.isEmpty, live.sports.all.contains(where: \.isTeams) {
                Button { customize = true } label: {
                    HStack(spacing: 24) {
                        Image(systemName: "star").font(.system(size: Theme.Size.row))
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Follow your teams").font(.system(size: Theme.Size.body, weight: .bold))
                            Text("See their matches here and get a heads-up before kick-off.").font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .frame(maxWidth: 1100)
                }
                .buttonStyle(LitRow(rest: Theme.surface, padH: 30, padV: 22))
                // Not a row of tiles: with focus here the page is at its top and the billboard is down.
                .billboardOff()
                .padding(.horizontal, Theme.gutter)
                .focusSection()
            }
            if p.sportsRow ?? true, !live.sports.live.isEmpty {
                MatchRow(live: live, title: "Live sports", dot: true, matches: live.sports.live) {
                    Button("See all") { router.liveGroup = "@sports"; router.tab = .live }
                }
            }
        }
    }
}

/// A live match as a hero slide (sportSlideHTML).
struct SportSlideBody: View {
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    let m: Match
    let index: Int
    let count: Int
    let elapsed: HeroClock
    var focus: FocusState<Int?>.Binding
    var body: some View {
        let _ = Perf.hit("SportSlideBody") // PERF
        let now = Sports.nowMs()
        let h1 = Double(Catalog.hue(Catalog.norm(m.home ?? ""))) / 360, h2 = Double(Catalog.hue(Catalog.norm(m.away ?? ""))) / 360
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(hue: h1, saturation: 0.55, brightness: 0.32), Theme.bg, Color(hue: h2, saturation: 0.55, brightness: 0.32)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(height: 900)
                .overlay(alignment: .trailing) {
                    HStack(spacing: 50) {
                        Crest(team: m.home ?? "", size: 240)
                        Text("v").font(.system(size: Theme.Size.display, weight: .bold)).foregroundStyle(Theme.text.opacity(0.5))
                        Crest(team: m.away ?? "", size: 240)
                    }
                    .padding(.trailing, 160).padding(.bottom, 120)
                }
                .overlay(LinearGradient(colors: [.clear, Theme.bg], startPoint: .center, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 18) {
                    // The LIVE pill, as in the player: the red fill with ivory type.
                    Text("Live").fontWeight(.bold).foregroundStyle(Theme.text)
                        .padding(.horizontal, 12).padding(.vertical, 3).background(Theme.live, in: RoundedRectangle(cornerRadius: Lamp.badge))
                    Text(m.comp.isEmpty ? "Live sport" : m.comp)
                    if !m.mine.isEmpty { Label("Your team", systemImage: "star.fill").foregroundStyle(Theme.accent) }
                }
                .font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text2)
                // One text, so a long fixture wraps onto a second line where it used to be scaled down to fit one.
                Text("\(m.home ?? "") \(Text("v").font(.system(size: Theme.Size.page, weight: .bold)).foregroundStyle(Theme.muted)) \(m.away ?? "")")
                    .font(.system(size: Theme.Size.display, weight: .bold)).lineLimit(2).frame(maxWidth: 1300, alignment: .leading)
                HStack(spacing: 24) {
                    Text(LiveRules.cleanName(m.ch.name))
                    Text(LiveRules.leftText((m.end - now) / 1000))
                }
                .font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.text2)
                ProgressBar(value: m.progress(now)).frame(width: 600, height: 6)
                HStack(spacing: 24) {
                    Button { live.watch(m, router: router) } label: { Label("Watch live", systemImage: "play.fill") }
                        .buttonStyle(.lamp(.primary))
                        .focused(focus, equals: 0)
                        .returnsFocus()
                    Button("All live sports") { router.liveGroup = "@sports"; router.tab = .live }
                        .buttonStyle(.lamp())
                        .focused(focus, equals: 1)
                    Spacer().frame(width: 40)
                    SlideDots(count: count, index: index, elapsed: elapsed)
                }
                // The row spans the screen and is a place focus can move into from anywhere above or below, and it
                // starts on its first button: Down from any tab lands on Play, never past the hero on the search field.
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
                .defaultFocus(focus, 0, priority: router.restore == nil ? .userInitiated : .automatic) // a page that just closed hands focus back to its own button first
                .padding(.top, 10)
            }
            .padding(.horizontal, Theme.gutter).padding(.bottom, 70)
        }
        .frame(height: 900)
    }
}

/// The hero's slide timer. Only the dots watch it, so its ticks don't redraw the slide.
@MainActor
final class HeroClock: ObservableObject { @Published var elapsed = 0.0 }

struct SlideDots: View {
    let count: Int
    let index: Int
    @ObservedObject var elapsed: HeroClock
    var body: some View {
        let _ = Perf.hit("SlideDots") // PERF
        HStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { d in
                Capsule().fill(Theme.text.opacity(0.3)).frame(width: d == index ? 60 : 14, height: 6)
                    .overlay(alignment: .leading) { if d == index { Capsule().fill(Theme.accent).frame(width: 60 * min(1, elapsed.elapsed / 9)) } }
            }
        }
    }
}

/// alertMatch(): crests, the match, when and where. Play/Pause watches it.
struct TeamAlertView: View {
    @ObservedObject var live: LiveModel
    /// Over a film or a sheet nothing listens for Play/Pause, so the alert only tells.
    var action = true
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let _ = Perf.hit("TeamAlertView") // PERF
        VStack {
            if let m = live.teamAlert {
                HStack(spacing: 22) {
                    HStack(spacing: -14) { Crest(team: m.home ?? "", size: 56); Crest(team: m.away ?? "", size: 56) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m.name).font(.system(size: Theme.Size.body, weight: .bold))
                        Text("\(Sports.alertWhen(m)) on \(LiveRules.cleanName(m.ch.name))").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.text2)
                    }
                    if action {
                        Label("Play/Pause to watch", systemImage: "playpause.fill").font(.system(size: Theme.Size.caption, weight: .medium))
                            .padding(.horizontal, 16).padding(.vertical, 10).background(Theme.surface3, in: RoundedRectangle(cornerRadius: Lamp.badge))
                    }
                }
                .padding(.horizontal, 30).padding(.vertical, 20)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Theme.Radius.sheet))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.sheet).stroke(Theme.line2))
                .transition(.lampSlide(.top, still: still))
            }
            Spacer()
        }
        .padding(.top, 50)
        .animation(Theme.Motion.ease(Theme.Motion.panel), value: live.teamAlert?.id)
        .allowsHitTesting(false)
    }
}
