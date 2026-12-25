import SwiftUI
import LumenCore

/// Live channels for the active source: groups, visibility, favorites, the short guide and zapping.
@MainActor
final class LiveModel: ObservableObject {
    weak var model: AppModel?
    @Published var state: LoadState = .idle
    @Published var channels: [Channel] = []
    @Published var groups: [String] = []
    @Published var account: XtreamClient.Account?
    /// Programmes per channel. Not published: each channel's views watch their own box, so one channel's guide
    /// arriving redraws that tile alone (it used to redraw every view that watches Live, once per channel).
    private(set) var epg: [String: [Programme]] = [:]
    private var boxes: [String: EPGBox] = [:]
    func box(_ c: Channel) -> EPGBox { if let b = boxes[c.key] { return b }; let b = EPGBox(); boxes[c.key] = b; return b }
    private func setEPG(_ key: String, _ items: [Programme]) { epg[key] = items; boxes[key]?.version += 1 }
    private var epgExpires: [String: Date] = [:]
    private var epgQueue: [Channel] = []
    private var epgActive = 0
    private var byKey: [String: Channel] = [:]

    // The provider's full guide file, and the matches read from it (public/sports.js).
    enum GuideState: Equatable { case idle, loading, ready, failed }
    @Published var guideState: GuideState = .idle
    private(set) var guide: Guide?
    @Published private(set) var sports = Sports.Index()
    @Published var teamAlert: Match?
    private var sportsKey = ""
    private var sportsBuilding = false
    private var ticker: Task<Void, Never>?
    private var namesTicker: Task<Void, Never>?
    /// The player is up (S.mode === 'watch'): the half-hourly name refresh waits, so the list isn't fetched while a stream plays.
    var watching = false

    /// Bumped on every reset; a load that started before it drops its result (switching sources mid-load).
    private var gen = 0
    func reset() {
        gen += 1
        state = .idle; channels = []; groups = []; account = nil; epg = [:]; boxes = [:]; playlistGuides = []; epgExpires = [:]; epgQueue = []; byKey = [:]
        guideState = .idle; guide = nil; sports = Sports.Index(); sportsKey = ""; teamAlert = nil; ticker?.cancel(); ticker = nil
        namesTicker?.cancel(); namesTicker = nil
    }

    /// Guide files an M3U playlist's header links to.
    private var playlistGuides: [URL] = []
    var isPlaylist: Bool { model?.rec?.isM3U ?? false }

    func load() {
        guard let m = model, state == .idle else { return }
        if let r = m.rec, r.isM3U, let u = URL(string: r.url ?? "") {
            state = .loading
            let g = gen
            Task {
                do {
                    // The built-in demo playlist is part of the app: there is nothing to fetch.
                    let text = Demo.isDemo(r) ? Demo.m3u : try await M3U.fetch(u)
                    let p = try M3U.parse(text, sourceId: r.id)
                    guard g == gen else { return }
                    playlistGuides = M3U.guideURLs(text)
                    channels = p.channels.filter { !LiveRules.isDivider($0.name) }; groups = p.groups.filter { g in channels.contains { $0.group == g } }
                    byKey = Dictionary(channels.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
                    state = .ready
                    warmNames()
                    loadGuide()
                    enrichLogos()
                } catch {
                    guard g == gen else { return }
                    state = .failed(LoadFailure.message(error))
                    m.toast(LoadFailure.message(error), .error)
                }
            }
            return
        }
        guard let src = m.source else { return }
        state = .loading
        let g = gen
        Task {
            let c = XtreamClient(src)
            do {
                let acct = try await c.account()
                let r = try await c.channels()
                guard g == gen else { return }
                perfTime("live channels \(r.channels.count)") { // PERF
                account = acct
                channels = r.channels; groups = r.groups
                byKey = Dictionary(r.channels.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
                state = .ready
                } // PERF
                warmNames()
                loadGuide()
                enrichLogos()
                startNamesTicker()
            } catch {
                guard g == gen else { return }
                state = .failed(LoadFailure.message(error))
                m.toast(LoadFailure.message(error), .error)
            }
        }
    }
    func channel(_ key: String) -> Channel? { byKey[key] }
    /// Cleans every channel and group name once, off the main thread, so Home and Live TV draw from the cache.
    private func warmNames() {
        let cs = channels, gs = groups
        Task.detached(priority: .utility) { _ = LiveRules.collapseVariants(cs); _ = Regions.catalog(gs.map { ($0, 0) }) }
    }

    // MARK: visibility (per profile)

    var hiddenSet: Set<String> {
        guard let m = model, let sid = m.rec?.id else { return [] }
        return Set(m.data.hidden?[sid] ?? []).union(Regions.countryHidden(groups, countries: m.data.countries ?? [])).union(Regions.adultHidden(groups))
    }
    var visibleChannels: [Channel] { let h = hiddenSet; return channels.filter { !h.contains($0.group) } }
    var visibleGroups: [String] { let h = hiddenSet; return groups.filter { !h.contains($0) } }
    func groupList(_ g: String) -> [Channel] { channels.filter { $0.group == g } }
    /// regionList(): every channel of a country: its categories that are switched on, in the rail's order.
    func regionList(_ name: String) -> [Channel] {
        let hidden = hiddenSet
        guard let r = Regions.catalog(counts(groups)).first(where: { $0.name == name }) else { return [] }
        let order = r.groups.map(\.name).filter { !hidden.contains($0) }
        let by = Dictionary(grouping: channels.filter { order.contains($0.group) }, by: \.group)
        return order.flatMap { by[$0] ?? [] }
    }
    func counts(_ gs: [String]) -> [(String, Int)] {
        var n: [String: Int] = [:]; for c in channels { n[c.group, default: 0] += 1 }
        return gs.map { ($0, n[$0] ?? 0) }
    }
    func setHidden(_ group: String, _ hide: Bool) {
        guard let m = model, let sid = m.rec?.id else { return }
        m.mutateProfile { d in
            var h = d.hidden ?? [:]; var l = h[sid] ?? []
            if hide { if !l.contains(group) { l.append(group) } } else { l.removeAll { $0 == group } }
            h[sid] = l; d.hidden = h
        }
    }

    // MARK: favorites

    var favorites: [Channel] { (model?.data.favorites ?? []).compactMap { byKey[$0] } }
    func isFavorite(_ c: Channel) -> Bool { model?.data.favorites?.contains(c.key) ?? false }
    func toggleFavorite(_ c: Channel) {
        guard let m = model else { return }
        let on = isFavorite(c)
        m.mutateProfile { d in var f = d.favorites ?? []; if on { f.removeAll { $0 == c.key } } else { f.append(c.key) }; d.favorites = f }
        m.toast(on ? "Removed \(c.name) from favorites" : "Added \(c.name) to favorites", on ? .plain : .star)
    }

    // MARK: Home rows

    var homeGroups: [String] {
        guard let m = model else { return [] }
        let vis = visibleGroups
        if let rows = m.data.home?.rows { return rows.filter { vis.contains($0) } }
        var favBy: [String: Int] = [:]
        for c in favorites { favBy[c.group, default: 0] += 1 }
        return Regions.autoHomeGroups(counts(vis), favoritesPerGroup: favBy, countries: m.data.countries ?? [])
    }
    func removeHomeRow(_ g: String) {
        let rows = homeGroups.filter { $0 != g }
        model?.mutateProfile { d in var h = d.home ?? HomePrefs(); h.rows = rows; d.home = h }
        model?.toast("Removed “\(Regions.groupLabel(g))” from Home. It's still in Live TV.")
    }

    // MARK: short guide, 4 at a time

    func nowNext(_ c: Channel) -> (cur: Programme?, next: Programme?) {
        if epgExpires[c.key].map({ $0 < Date() }) ?? true { queue(c) }
        return LiveRules.nowNext(epg[c.key] ?? [])
    }
    func queue(_ c: Channel) {
        if epgExpires[c.key].map({ $0 > Date() }) ?? false { return }
        // The full guide first, like loadEPG(): it has every channel it lists without asking per channel.
        if let items = guide?.items(for: c), items.contains(where: { $0.end > Date() }) {
            epgExpires[c.key] = Date().addingTimeInterval(600)
            let clean = LiveRules.clean(items)
            DispatchQueue.main.async { self.setEPG(c.key, clean) }
            return
        }
        if epgQueue.contains(where: { $0.key == c.key }) { return }
        epgQueue.append(c); pump()
    }
    private func pump() {
        guard let src = model?.source else { return }
        while epgActive < 4, !epgQueue.isEmpty {
            let c = epgQueue.removeFirst()
            epgActive += 1
            epgExpires[c.key] = Date().addingTimeInterval(60)
            Task {
                let items = await XtreamClient(src).shortEPG(c.streamId)
                setEPG(c.key, items)
                epgExpires[c.key] = Date().addingTimeInterval(items.isEmpty ? 180 : 600)
                epgActive -= 1; pump()
            }
        }
    }

    // MARK: logos the provider didn't send (enrichLogos)

    func enrichLogos() {
        let names = Array(Set(channels.map(\.name)))
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0], gen0 = gen
        Task {
            let found = await Task.detached(priority: .utility) { () -> [String: String] in
                guard let idx = try? await Logos.index(cacheDir: dir) else { return [:] }
                var out: [String: String] = [:]
                for n in names { if let u = Logos.match(idx, n) { out[n] = u } }
                return out
            }.value
            guard !found.isEmpty, gen0 == gen else { return }
            perfTime("logos assign") { // PERF
            channels = channels.map { c in var x = c; if let a = found[c.name], a != c.logo { x.alt = a }; return x }
            byKey = Dictionary(channels.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            } // PERF
        }
    }

    // MARK: the full guide and sports

    var guideURL: URL? {
        if isPlaylist { return playlistGuides.first }
        guard let src = model?.source, var u = URLComponents(string: src.server.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/xmltv.php") else { return nil }
        u.queryItems = [URLQueryItem(name: "username", value: src.username), URLQueryItem(name: "password", value: src.password)]
        return u.url
    }
    static var cacheDir: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("guide") }

    /// ensureXMLTV(): read once per source, 3 hours cached, in the background.
    func loadGuide() {
        guard guideState == .idle, let url = guideURL else { return }
        guideState = .loading
        let dir = Self.cacheDir, gen0 = gen
        Task {
            let t0 = Date()
            let r = await Task.detached(priority: .utility) { () -> Result<Guide, Error> in
                do { return .success(try await GuideLoader.load(url: url, cacheDir: dir)) } catch { return .failure(error) }
            }.value
            guard guideState == .loading, gen0 == gen else { return }
            let g = try? r.get()
            #if DEBUG
            NSLog("Lumen guide: %@ in %.1f s", g.map { "\($0.count) programmes on \($0.progs.count) channels" } ?? "failed: \(r)", Date().timeIntervalSince(t0))
            #endif
            guard let g, g.count > 0 else { guideState = .failed; return }
            guide = g
            guideState = .ready
            // Re-ask for every row the per-channel guide left empty.
            for (k, v) in epg where !v.contains(where: { $0.end > Date() }) { epgExpires[k] = nil }
            for b in boxes.values { b.version += 1 }
            refreshSports(force: true)
            startTicker()
        }
    }

    var teams: [String] { model?.data.teams ?? [] }
    var alertsOn: Bool { model?.data.teamAlerts ?? true }

    /// Rebuilt when the guide, your categories, teams or favorites change, and once a minute.
    func refreshSports(force: Bool = false) {
        guard let g = guide, !sportsBuilding else { return }
        let hidden = hiddenSet, teams = teams, favs = Set(model?.data.favorites ?? [])
        let key = [String(g.at), String(channels.count), hidden.sorted().joined(separator: "|"), teams.joined(separator: "|"), String(favs.count)].joined(separator: "#")
        if !force && key == sportsKey && Sports.nowMs() - sports.at < 60e3 { return }
        sportsBuilding = true
        let chans = channels
        Task {
            let ix = await Task.detached(priority: .userInitiated) { Sports.build(guide: g, channels: chans, hidden: hidden, teams: teams, favorites: favs) }.value
            sportsBuilding = false
            sportsKey = key
            sports = ix
            checkTeamAlerts()
        }
    }
    /// refreshEventNames(): providers rename their event channels through the day ("Paramount+ 03 : Arsenal vs PSG @ 3:00 PM ET").
    /// For an Xtream source, and not while the player is up, the live list is fetched again; changed names are taken
    /// and the sports data rebuilt.
    func refreshEventNames() async {
        guard let src = model?.source, !watching, state == .ready else { return }
        let g = gen
        guard let names = try? await XtreamClient(src).liveNames(), g == gen else { return }
        var changed = 0
        let next = channels.map { c -> Channel in
            guard let n = names[c.key], n != c.name else { return c }
            var x = c; x.name = n; x.lc = Catalog.norm(n); changed += 1
            return x
        }
        guard changed > 0 else { return }
        channels = next
        byKey = Dictionary(next.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        sportsKey = ""
        refreshSports(force: true)
    }
    /// Every half hour (setInterval(refreshEventNames, 30 * 60e3)).
    private func startNamesTicker() {
        namesTicker?.cancel()
        namesTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30 * 60 * 1_000_000_000)
                if Task.isCancelled { return }
                await self?.refreshEventNames()
            }
        }
    }
    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                self?.refreshSports(force: true)
            }
        }
    }

    /// checkTeamAlerts(): 10 minutes before kick-off, and when a match is live. Shown for 20 s;
    /// Play/Pause on the remote watches it (the web has a Watch button).
    func checkTeamAlerts() {
        guard let m = model, !teams.isEmpty, alertsOn, let pid = m.pid else { return }
        var sent = UserDefaults.standard.dictionary(forKey: "lumen:teamSent") as? [String: Double] ?? [:]
        let due = Sports.due(sports, pid: pid, sent: &sent)
        UserDefaults.standard.set(sent, forKey: "lumen:teamSent")
        guard let first = due.first else { return }
        teamAlert = first
        Task { try? await Task.sleep(nanoseconds: 20_000_000_000); if teamAlert?.id == first.id { teamAlert = nil } }
    }

    // MARK: My teams (per profile)

    func follow(_ name: String) {
        let n = Sports.teamName(name)
        guard !n.isEmpty, !teams.contains(where: { Sports.sameTeam($0, n) }) else { return }
        model?.mutateProfile { d in d.teams = (d.teams ?? []) + [n] }
        refreshSports(force: true)
    }
    func unfollow(_ name: String) {
        model?.mutateProfile { d in d.teams = (d.teams ?? []).filter { $0 != name } }
        refreshSports(force: true)
    }
    func setAlerts(_ on: Bool) { model?.mutateProfile { $0.teamAlerts = on } }

    /// watchMatch(): kick-off not yet? Say when, then tune in anyway. Zapping moves through live sports.
    func watch(_ m: Match, router: Router) {
        if !m.onAir() {
            let w = Sports.whenText(m.start)
            model?.toast("Kick-off \(w.lowercased().hasPrefix("in ") ? w.lowercased() : w) on \(LiveRules.cleanName(m.ch.name)). Tuning in now.")
        }
        teamAlert = nil
        router.watch(m.ch, zap: sports.liveChannels)
    }

    // MARK: playback URLs: preferred format first, then the other (and only what the account allows)

    func attempts(_ c: Channel) -> [URL] {
        if !c.url.isEmpty { return M3U.attempts(c.url) }
        guard let m = model, let src = m.source else { return [] }
        let allowed = (account?.formats.isEmpty ?? true) ? ["m3u8", "ts"] : account!.formats
        var order = m.data.prefs?.format == "ts" ? ["ts", "m3u8"] : ["m3u8", "ts"]
        order = order.filter { allowed.contains($0) }
        if order.isEmpty { order = ["ts"] }
        return order.map { src.liveURL(streamId: c.streamId, format: $0) }
    }
    func setLast(_ c: Channel) { model?.mutateProfile { $0.last = c.key } }
    func limitMessage(_ err: String) -> String {
        guard let max = account?.maxConnections, max == 1 || max == 2,
              err.range(of: "Timed out|refused|connection limit|Access denied", options: [.regularExpression, .caseInsensitive]) != nil else { return err }
        return max == 1 ? "Your account plays on one screen at a time. If someone else is watching, stop it there and press Retry."
            : "Your account plays on \(max) screens at a time. If they're all in use, stop one and press Retry."
    }
}

/// One channel's guide changing; see LiveModel.epg.
final class EPGBox: ObservableObject { @Published var version = 0 }

/// Redraws its content when that channel's guide changes.
struct EPGReader<C: View>: View {
    @ObservedObject var box: EPGBox
    @ViewBuilder var content: () -> C
    var body: some View { content() }
}
