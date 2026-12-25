import SwiftUI
import LumenCore

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var router = Router()
    /// What was typed into the playlist prompt; until then the field shows the prompt's own text (the name being renamed).
    @State private var typed: String?

    var body: some View {
        let _ = Perf.hit("RootView") // PERF
        // promptName() in app.js: an existing playlist gets "Rename playlist", its name filled in, and Save.
        let renaming = router.namePlaylist?.renameId != nil
        let playlistName = Binding(get: { typed ?? router.namePlaylist?.initial ?? "" }, set: { typed = $0 })
        ZStack {
            Theme.bg.ignoresSafeArea()
            if model.showPicker || model.pid == nil {
                ProfilePicker()
            } else if !model.hasSource {
                SignInView(first: true)
            } else {
                tabs
                    .disabled(!router.layers.isEmpty || router.playing != nil)
                // Whatever opened last is on top, and only the top one takes the remote: a page under another
                // could still be focused (and closed) from behind it.
                ForEach(Array(router.layers.enumerated()), id: \.element.id) { i, l in
                    layer(l).disabled(i < router.layers.count - 1 || router.playing != nil).transition(.opacity).zIndex(Double(i + 1))
                }
                // A poster's copy growing into the page it opened: over that page while it fades in, under the player.
                GrowLayer(stage: router.stage).zIndex(Double(router.layers.count) + 0.5)
                // The player is the top page. As a layer here (a full-screen cover closes on Menu before the player hears of it),
                // Menu steps back inside it first: subtitle page, panel, controls, then out.
                if let req = router.playing {
                    Group {
                        if let c = req.channel { LivePlayerView(live: model.live, channel: c, zap: req.zap) }
                        else { PlayerView(request: req) }
                    }
                    .id(req.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.ignoresSafeArea())
                    .transition(.opacity).zIndex(50)
                }
            }
            ToastStack().zIndex(100)
            // Over a film nothing listens for Play/Pause, so there the alert only tells (the live player does listen).
            TeamAlertView(live: model.live, action: router.playing == nil || router.playing?.channel != nil).zIndex(101)
        }
        .environmentObject(router)
        .onPlayPauseCommand { if let m = model.live.teamAlert, router.playing == nil { model.live.watch(m, router: router) } }
        .animation(Theme.Motion.ease(Theme.Motion.page), value: router.layers.map(\.id))
        .animation(Theme.Motion.ease(Theme.Motion.panel), value: router.playing?.id)
        .alert(renaming ? "Rename playlist" : "New playlist", isPresented: Binding(get: { router.namePlaylist != nil }, set: { if !$0 { router.namePlaylist = nil; typed = nil } })) {
            TextField(renaming ? "" : "Sunday football, Late news…", text: playlistName)
            Button(renaming ? "Save" : "Create") {
                let n = playlistName.wrappedValue.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty, let p = router.namePlaylist {
                    if let id = p.renameId { model.renamePlaylist(id, n) } else { model.newPlaylist(n, with: p.key) }
                }
                typed = nil; router.namePlaylist = nil
            }
            Button("Cancel", role: .cancel) { typed = nil; router.namePlaylist = nil }
        } message: { Text(router.namePlaylist?.sub ?? "") }
        #if DEBUG
        // Screenshots in the simulator, which has no remote here: -lumenTab live, -lumenOpen detail|person|picker.
        .task {
            let d = UserDefaults.standard
            // The profile picker as a household with several profiles gets it at launch.
            if d.string(forKey: "lumenOpen") == "picker" { model.showPicker = true; return }
            // The group first: Live TV opened without one starts on Favorites.
            if let g = d.string(forKey: "lumenGroup") { router.liveGroup = g }
            if let t = d.string(forKey: "lumenTab") { router.tab = ["live": .live, "films": .films, "series": .series, "mine": .mine, "search": .search, "me": .me][t] ?? .home }
            if let u = d.string(forKey: "lumenM3U") { NSLog("Lumen m3u: \(await model.signInM3U(url: u) ?? "connected")"); router.tab = .live }
            if d.string(forKey: "lumenM3UClean") != nil { for r in model.db.house.sources where r.isM3U { model.removeSource(r.id) } }
            guard let open = d.string(forKey: "lumenOpen") else { return }
            while model.picks.isEmpty { try? await Task.sleep(nanoseconds: 500_000_000) }
            let items = model.picks.compactMap { model.item($0.key) }
            switch open {
            case "detail": router.detail = items.first { $0.kind == .series } ?? items[0]
            case "testplay": router.playing = PlayRequest(movie: items.first { $0.kind == .movie } ?? items[0], testURL: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8"))
            case "trailer": if let u = await AppleTrailer.find(title: "Dune: Part Two", year: 2024) { playNative(u) } else { NSLog("Lumen trailer: none") }
            case "person": router.person = PersonRequest(name: d.string(forKey: "lumenPerson") ?? "Bryan Cranston", tmdbId: nil)
            default: break
            }
        }
        #endif
        // The half-hourly refresh of event channel names waits while something plays (refreshEventNames in sports.js).
        .onChange(of: router.playing?.id) { _, id in model.live.watching = id != nil }
        // A new profile starts on Home.
        // A new profile: Home, and Live TV starts over (on that profile's Favorites the next time it's opened).
        .onChange(of: model.pid) { _, _ in router.tab = .home; router.closeAll(); router.liveGroup = nil; router.liveAsked = false; router.liveSettled = false }
    }

    @ViewBuilder func layer(_ l: Layer) -> some View {
        switch l.kind {
        case .detail(let d): DetailView(item: d, meta: model.meta(d))
        case .person(let p): PersonView(req: p)
        case .shelf(let s): ShelfView(req: s)
        }
    }

    /// Tabs are built the first time they're opened (TabView on tvOS builds every tab at launch:
    /// Live TV's 1,500 channels, both libraries' rows and Settings, which froze the TV for seconds after start).
    @State private var opened: Set<Router.Tab> = [.home]
    @ViewBuilder func lazy<V: View>(_ t: Router.Tab, _ v: () -> V) -> some View {
        if opened.contains(t) || router.tab == t { v() } else { Color.clear }
    }

    var tabs: some View {
        TabView(selection: $router.tab) {
            HomeView(live: model.live).tabItem { Text("Home") }.tag(Router.Tab.home)
            lazy(.live) { LiveView(live: model.live) }.tabItem { Text("Live TV") }.tag(Router.Tab.live)
            lazy(.films) { MediaPage(kind: .movie) }.tabItem { Text("Films") }.tag(Router.Tab.films)
            lazy(.series) { MediaPage(kind: .series) }.tabItem { Text("Series") }.tag(Router.Tab.series)
            lazy(.mine) { MyListView(live: model.live) }.tabItem { Text("My List") }.tag(Router.Tab.mine)
            lazy(.search) { SearchView(live: model.live) }.tabItem { Image(systemName: "magnifyingglass") }.tag(Router.Tab.search)
            lazy(.me) { SettingsView(live: model.live) }.tabItem { Label(model.profile?.name ?? "Me", systemImage: "person.crop.circle") }.tag(Router.Tab.me)
        }
        .onChange(of: router.tab) { _, t in
            opened.insert(t)
            // The first visit of the session opens on Favorites; a link that asked for a category keeps it; after
            // that Live TV stays where it was left.
            if t == .live { if router.liveAsked { router.liveAsked = false } else if !router.liveSettled { router.liveDefault = true } }
        }
    }
}

// MARK: My List

struct MyListView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    @State private var sel: String? // nil = Favorites + My List, else a playlist id
    @State private var deleting: Playlist?

    var body: some View {
        let _ = Perf.hit("MyListView") // PERF
        let pl = model.playlists.first { $0.id == sel }
        let media = (pl?.keys ?? model.myList).filter { $0.hasPrefix("m:") || $0.hasPrefix("s:") }.compactMap { model.item($0) }
        let chans = pl.map { $0.keys.compactMap { live.channel($0) } } ?? live.favorites
        GeometryReader { g in
        // Six posters and five channels across, sized to the room between the gutters (fixed widths ran past the edge).
        let room = g.size.width - 2 * Theme.gutter
        let pw = Fit.width(Theme.tileW, count: 6, spacing: 36, in: room), cw = Fit.width(Theme.channelW, count: 5, spacing: 36, in: room)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 30) {
                HStack(spacing: 24) {
                    Text(pl?.name ?? "My List").font(.lumenSerif(Theme.Size.page))
                    Text(Catalog.number(media.count + chans.count)).font(.system(size: Theme.Size.label)).foregroundStyle(Theme.faint)
                    Spacer()
                    if let pl {
                        Button("Rename") { router.namePlaylist = PlaylistPrompt(key: nil, sub: "", renameId: pl.id, initial: pl.name) }.buttonStyle(.lamp())
                        // deletePlaylist() in app.js asks first.
                        Button("Delete", role: .destructive) { deleting = pl }.buttonStyle(.lamp(danger: true))
                    }
                }
                .confirmationDialog("Delete “\(deleting?.name ?? "")”? The channels stay, only the playlist goes.", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { if let d = deleting { model.deletePlaylist(d.id); sel = nil }; deleting = nil }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        // The list showing is the chip that's lit amber.
                        Button("Favorites \(live.favorites.count + model.myList.count)") { sel = nil }.buttonStyle(.lamp(.chip(on: sel == nil)))
                        ForEach(model.playlists) { p in Button("\(p.name) \(p.keys.count)") { sel = p.id }.buttonStyle(.lamp(.chip(on: sel == p.id))) }
                        Button { router.namePlaylist = PlaylistPrompt(key: nil, sub: "Only you see it.") } label: { Label("New playlist", systemImage: "plus") }.buttonStyle(.lamp())
                    }
                    .padding(.vertical, 20)
                }
                .scrollClipDisabled()
                .focusSection()
                if media.isEmpty && chans.isEmpty {
                    if pl != nil { EmptyState(icon: "text.badge.plus", title: "This playlist is empty", message: "Long-press any channel, film or series to add it here.") }
                    else { EmptyState(icon: "star", title: "No favorites yet", message: "Long-press a channel to add it to favorites, and any film or series to add it to My List.") }
                }
                if !media.isEmpty {
                    Text("Films and series").font(.system(size: Theme.Size.row, weight: .bold))
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(pw), spacing: 36), count: 6), alignment: .leading, spacing: 40) {
                        ForEach(media, id: \.key) { PosterTile(item: $0, width: pw) }
                    }
                }
                if !chans.isEmpty {
                    if !media.isEmpty { Text("Channels").font(.system(size: Theme.Size.row, weight: .bold)) }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(cw), spacing: 36), count: 5), alignment: .leading, spacing: 40) {
                        ForEach(chans, id: \.key) { c in ChannelTile(live: live, channel: c, zap: chans, width: cw) }
                    }
                }
            }
            .padding(.horizontal, Theme.gutter).padding(.vertical, 40)
        }
        }
        // The page's margin is the gutter alone (it was the gutter on top of the safe area: 160).
        .ignoresSafeArea(edges: .horizontal)
        .onAppear { model.loadAll(); live.load() }
    }
}

// MARK: Search (the palette)

enum SearchScore {
    /// score(lc, q, toks) in app.js.
    static func score(_ lc: String, _ q: String, _ toks: [String]) -> Double {
        if lc == q { return 2000 }
        let n = Double(lc.count)
        if lc.hasPrefix(q) { return 1500 - 0.5 * n }
        if let w = wordStart(lc, q) { return 1100 - 2 * Double(w) - 0.5 * n }
        if toks.count > 1 && toks.allSatisfy({ wordStart(lc, $0) != nil }) { return 700 - 0.5 * n }
        if q.count >= 4, let r = lc.range(of: q) { return 400 - Double(lc.distance(from: lc.startIndex, to: r.lowerBound)) - 0.5 * n }
        return -1
    }
    static func wordStart(_ s: String, _ q: String) -> Int? {
        var from = s.startIndex
        while let r = s.range(of: q, range: from..<s.endIndex) {
            if r.lowerBound == s.startIndex || !(s[s.index(before: r.lowerBound)].isLetter || s[s.index(before: r.lowerBound)].isNumber) { return s.distance(from: s.startIndex, to: r.lowerBound) }
            from = s.index(after: r.lowerBound)
        }
        return nil
    }
}

struct SearchView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    @State private var query = ""

    var body: some View {
        let _ = Perf.hit("SearchView") // PERF
        let q = Catalog.norm(query.trimmingCharacters(in: .whitespaces))
        let toks = q.split(whereSeparator: \.isWhitespace).map(String.init)
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 34) {
                // Gutter to gutter, as on the web: at 1100 wide the field ended before the row's last posters, and Up from
                // those went past it to the tab bar.
                LampField("Teams, channels, films, series", text: $query).frame(maxWidth: .infinity).padding(.horizontal, Theme.gutter)
                if q.isEmpty {
                    let liveNow = Array(live.sports.live.filter(\.isTeams).prefix(5))
                    if !liveNow.isEmpty { MatchRow(live: live, title: "Live sport now", dot: true, matches: liveNow) { EmptyView() } }
                    if !live.favorites.isEmpty { ChannelRowView(live: live, title: "Favorites", channels: Array(live.favorites.prefix(6))) }
                    let pop = model.picks.prefix(6).compactMap { model.item($0.key) }
                    if !pop.isEmpty { MediaRowView(title: "Popular this week", items: pop) }
                    if live.favorites.isEmpty && pop.isEmpty { Text("Search channels, films, series and matches").font(.system(size: Theme.Size.body)).foregroundStyle(Theme.muted).padding(.horizontal, Theme.gutter) }
                } else {
                    let blocks = results(q, toks)
                    if blocks.allSatisfy({ $0.isEmpty }) { EmptyState(icon: "magnifyingglass", title: "Nothing for “\(query)”.", message: "Try a team, a channel or a title.") }
                    ForEach(blocks.indices, id: \.self) { i in blocks[i].view }
                }
            }
            .padding(.vertical, 40)
        }
        .ignoresSafeArea(edges: .horizontal)
        .onAppear { model.loadAll(); live.load() }
    }

    struct Block { var score: Double; var view: AnyView; var isEmpty: Bool }

    func results(_ q: String, _ toks: [String]) -> [Block] {
        var blocks: [Block] = []
        let now = Sports.nowMs()
        // Matches: by team (any spelling) or competition.
        if q.count >= 2, live.guideState == .ready {
            var hits: [(Double, Match)] = []
            let cq = Sports.clubKey(q)
            for m in live.sports.all where m.end > now {
                let names = m.home.map { [$0, m.away ?? ""] } ?? [m.event ?? ""]
                var best = -1.0
                for n in names { best = max(best, SearchScore.score(Sports.nameKey(n), q, toks)) }
                if m.isTeams, q.count >= 3, cq.count >= 3, names.contains(where: { Sports.teamId($0).hasPrefix(cq) }) { best = max(best, 1300) }
                if best < 0, !m.comp.isEmpty { let c = SearchScore.score(Catalog.norm(m.comp), q, toks); if c >= 700 { best = c - 300 } }
                if best >= 0 { hits.append((best + (m.start <= now ? 200 : 0) - (m.start - now) / 36e5, m)) }
            }
            hits.sort { $0.0 > $1.0 }
            if let top = hits.first {
                blocks.append(Block(score: top.0 + 100, view: AnyView(MatchRow(live: live, title: "Matches", matches: hits.prefix(6).map(\.1)) { EmptyView() }), isEmpty: false))
            }
        }
        // Programmes on now, from the full guide.
        if q.count >= 3, let g = live.guide {
            var progs: [(Double, Channel, GuideProg)] = []
            var seen = Set<String>()
            for c in LiveRules.collapseVariants(live.visibleChannels) {
                guard let p = g.now(c, at: now) else { continue }
                let sc = SearchScore.score(Catalog.norm(p.title), q, toks)
                if sc >= 700 { progs.append((sc, c, p)) }
            }
            progs.sort { $0.0 > $1.0 }
            let uniq = progs.filter { seen.insert(Catalog.norm($0.2.title)).inserted }.prefix(5)
            if let top = uniq.first {
                blocks.append(Block(score: top.0 - 150, view: AnyView(VStack(alignment: .leading, spacing: 14) {
                    Text("On now").font(.system(size: Theme.Size.row, weight: .bold)).padding(.horizontal, Theme.gutter)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 30) {
                            ForEach(Array(uniq), id: \.1.key) { _, c, p in
                                Button { router.watch(c, zap: uniq.map(\.1)) } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(p.title).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(2, reservesSpace: true)
                                        Text("\(LiveRules.cleanName(c.name)) · \(LiveRules.leftText((p.end - now) / 1000))").font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .frame(width: 420, alignment: .leading)
                                }
                                .buttonStyle(LitRow(rest: Theme.surface, padH: 24, padV: 20))
                                .returnsFocus()
                            }
                        }
                        .padding(.horizontal, Theme.gutter).padding(.vertical, 20)
                    }
                }.focusSection()), isEmpty: false))
            }
        }
        // Channels: best version per name, favorites lifted.
        let favs = Set(model.data.favorites ?? [])
        let ch = LiveRules.collapseVariants(live.visibleChannels).compactMap { c -> (Channel, Double)? in
            let s = max(SearchScore.score(Catalog.norm(LiveRules.cleanName(c.name)), q, toks), SearchScore.score(c.lc, q, toks) - 300)
            return s < 0 ? nil : (c, s + (favs.contains(c.key) ? 150 : 0))
        }.sorted { $0.1 > $1.1 }.prefix(30)
        if !ch.isEmpty { blocks.append(Block(score: ch.first!.1, view: AnyView(ChannelRowView(live: live, title: "Channels", channels: ch.map(\.0))), isEmpty: false)) }
        for (kind, title) in [(MediaKind.movie, "Films"), (.series, "Series")] {
            var best: [String: (MediaItem, Double)] = [:]
            for x in model.library(kind).items {
                var s = SearchScore.score(Catalog.norm(x.name), q, toks)
                if s < 0, q.count >= 3 { let hay = Catalog.norm(x.genre + " " + Catalog.catLabel(x.category)); if toks.allSatisfy({ hay.contains($0) }) { s = 60 } }
                if s < 0 { continue }
                let t = model.meta(x).t
                s += min(120, 35 * log10(Double(t?.votes ?? 0) + 1)) + ((t?.poster != nil || !x.poster.isEmpty) ? 20 : 0)
                let k = Catalog.titleKey(x.name, x.year)
                if best[k].map({ $0.1 < s }) ?? true { best[k] = (x, s) }
            }
            let top = best.values.sorted { $0.1 > $1.1 }.prefix(20)
            if !top.isEmpty { blocks.append(Block(score: top.first!.1, view: AnyView(MediaRowView(title: title, items: top.map(\.0))), isEmpty: false)) }
        }
        blocks.sort { $0.score > $1.score }
        // Categories go last.
        let cats = live.visibleGroups.filter { SearchScore.score(Catalog.norm($0), q, toks) >= 700 }.prefix(4)
        if !cats.isEmpty {
            blocks.append(Block(score: 0, view: AnyView(VStack(alignment: .leading, spacing: 14) {
                Text("Categories").font(.system(size: Theme.Size.row, weight: .bold))
                HStack(spacing: 20) { ForEach(Array(cats), id: \.self) { g in Button { router.liveGroup = g; router.tab = .live } label: { VStack(alignment: .leading) { Text(Regions.groupLabel(g)).font(.system(size: Theme.Size.body, weight: .medium)); Text("\(live.groupList(g).count) channels").font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary) } }.buttonStyle(LitRow(rest: Theme.surface, padH: 24, padV: 16)) } }
            }.padding(.horizontal, Theme.gutter).focusSection()), isEmpty: false))
        }
        return blocks
    }
}

// MARK: profiles

struct ProfilePicker: View {
    @EnvironmentObject var model: AppModel
    @State private var manage = false
    @State private var pinFor: Profile?
    @State private var editing: Profile?
    @State private var unlocked: Profile?
    @State private var adding = false
    /// The picker has been shown in this run (pickerSeen in app.js). Its first showing is the one that opens out.
    static var seen = false
    static let row = "profiles"
    /// This showing is the first: the cards come out of the middle of the row, one after the other from the left.
    @State private var opening = !ProfilePicker.seen
    @State private var out = false
    @Environment(\.accessibilityReduceMotion) private var still
    /// The first profile has the remote when the picker opens, wherever the cards are drawn at that instant.
    @FocusState private var focus: String?

    var body: some View {
        let _ = Perf.hit("ProfilePicker") // PERF
        VStack(spacing: 60) {
            Text("Lumen").font(.system(size: Theme.Size.row, weight: .bold)).foregroundStyle(Theme.muted)
            Text(manage ? "Manage profiles" : "Who’s watching?").font(.lumenSerif(Theme.Size.page))
            HStack(spacing: 50) {
                ForEach(Array(model.db.profiles.enumerated()), id: \.element.id) { i, p in
                    Button { pick(p) } label: {
                        VStack(spacing: 18) {
                            Avatar(name: p.name, hue: p.hue).overlay(alignment: .topTrailing) { if manage { Image(systemName: "pencil.circle.fill").font(.system(size: Theme.Size.row)).offset(x: 12, y: -12) } }
                            Text(p.name).font(.system(size: Theme.Size.body, weight: .medium))
                            Text(p.id == model.pid ? "Watching now" : p.pin != nil ? "PIN protected" : "Profile").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted)
                        }
                        .padding(20)
                        .lampEdge()
                    }
                    .buttonStyle(.card)
                    .focused($focus, equals: p.id)
                    .lampGlow()
                    .modifier(FromSplash(on: opening && !still, out: out, index: i))
                }
                if model.db.profiles.count < Profiles.max {
                    Button { adding = true } label: {
                        VStack(spacing: 18) {
                            RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(Theme.surface2).frame(width: 160, height: 160).overlay(Image(systemName: "plus").font(.system(size: Theme.Size.page)))
                            Text("Add profile").font(.system(size: Theme.Size.body, weight: .medium))
                            Text("New").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted)
                        }
                        .padding(20)
                        .lampEdge()
                    }
                    .buttonStyle(.card)
                    .lampGlow()
                    .modifier(FromSplash(on: opening && !still, out: out, index: model.db.profiles.count))
                }
            }
            .coordinateSpace(.named(Self.row))
            HStack(spacing: 30) {
                Button(manage ? "Done" : "Manage profiles") { manage.toggle() }
                if let p = model.profile, !manage { Button("Back to \(p.name)") { model.showPicker = false } }
            }
            .buttonStyle(.lamp())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .onExitCommand { if model.profile != nil { model.showPicker = false } }
        .defaultFocus($focus, model.db.profiles.first?.id)
        .onAppear {
            Self.seen = true
            // At launch tvOS fades the app in over its launch screen: the cards wait until the room is up
            // (the web waits for its splash to clear). Opened later, they come out at once.
            let hold = opening && !still && Date().timeIntervalSince(model.born) < 2 ? Lamp.launchHold : 0
            if hold > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + hold) { out = true } } else { out = true }
        }
        // The editor opens once the PIN's sheet is gone: tvOS shows one sheet at a time.
        .sheet(item: $pinFor, onDismiss: { if let p = unlocked { unlocked = nil; editing = p } }) { p in PinPrompt(profile: p) { if manage { unlocked = p } else { model.enter(p) } }.lampSheet() }
        .sheet(item: $editing) { p in ProfileEditor(profile: p).lampSheet() }
        .sheet(isPresented: $adding) { ProfileEditor(profile: nil).lampSheet() }
    }

    func pick(_ p: Profile) {
        // A locked profile asks for its PIN before it can be edited too: the editor removes PINs and deletes profiles.
        if p.pin != nil && p.id != model.pid { pinFor = p } else if manage { editing = p } else { model.enter(p) }
    }
}

/// The picker's first showing after launch (.profiles.from-splash and pfOpen in pages.css): a card starts in the
/// middle of the row at 40% of its size and clear, and goes to its place at full size and strength over the page
/// time, each 50 ms after the one on its left. The name is part of the card and comes with it.
struct FromSplash: ViewModifier {
    var on: Bool
    var out: Bool
    var index: Int
    func body(content: Content) -> some View {
        if on {
            content
                // Drawn clear, moved and small, and laid out as ever: a card hidden with the opacity modifier
                // can't take the remote, and the first profile has it from the start.
                .visualEffect { [out] c, g in
                    // The middle of the row, as this card sees it.
                    let me = g.size.width / 2
                    let mid = g.bounds(of: .named(ProfilePicker.row))?.midX ?? me
                    return c.opacity(out ? 1 : 0).scaleEffect(out ? 1 : Lamp.fromSplash).offset(x: out ? 0 : mid - me)
                }
                .animation(Lamp.ease(Theme.Motion.page).delay(Lamp.stagger * Double(index) * Lamp.slow), value: out)
        } else { content }
    }
}

struct PinPrompt: View {
    @Environment(\.dismiss) private var dismiss
    let profile: Profile
    let onOK: () -> Void
    @State private var pin = ""
    @State private var shake = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let _ = Perf.hit("PinPrompt") // PERF
        VStack(spacing: 30) {
            Avatar(name: profile.name, hue: profile.hue, size: 140)
            Text("\(profile.name) is locked").font(.lumenSerif(Theme.Size.page))
            Text("Enter the four-digit PIN.").foregroundStyle(Theme.muted)
            SecureField("PIN", text: $pin).fieldInk().keyboardType(.numberPad).frame(width: 400)
                .offset(x: shake ? 20 : 0)
                .onChange(of: pin) { _, v in
                    let d = v.filter(\.isNumber); if d != v { pin = d }
                    if d.count == 4 {
                        if Profiles.pinHash(id: profile.id, pin: d) == profile.pin { dismiss(); onOK() }
                        // A wrong PIN shakes the field (not under Reduce Motion) and clears it.
                        else { if !still { withAnimation(Theme.Motion.ease(Theme.Motion.focus).repeatCount(3, autoreverses: true)) { shake.toggle() } }; pin = "" }
                    }
                }
        }
        .padding(80)
    }
}

struct ProfileEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let profile: Profile?
    @State private var name = ""
    @State private var hue = 28
    @State private var pin = ""
    @State private var removePin = false
    @State private var confirmDelete = false

    var body: some View {
        let _ = Perf.hit("ProfileEditor") // PERF
        VStack(alignment: .leading, spacing: 26) {
            Text(profile == nil ? "Add a profile" : "Edit profile").font(.lumenSerif(Theme.Size.page))
            Text("Each profile keeps its own favorites, playlists and history. Provider logins are shared.").foregroundStyle(Theme.muted)
            HStack(spacing: 40) {
                Avatar(name: name.isEmpty ? "?" : name, hue: hue, size: 140)
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Who’s this for?", text: $name).fieldInk().frame(width: 700)
                    HStack(spacing: 14) {
                        ForEach(Profiles.hues, id: \.self) { h in
                            // The colour picked wears the amber ring; the one in focus lifts and glows.
                            Button { hue = h } label: { Circle().fill(Color(hue: Double(h) / 360, saturation: 0.35, brightness: 0.5)).frame(width: 54, height: 54).padding(5).overlay(Circle().stroke(Theme.accent, lineWidth: h == hue ? Theme.Focus.edge : 0)) }
                                .buttonStyle(FocusLift()).lampGlow(Theme.Focus.glow).accessibilityLabel("Colour \(h)")
                        }
                    }
                    SecureField(profile?.pin != nil ? "••••" : "No PIN", text: $pin).fieldInk().keyboardType(.numberPad).frame(width: 400)
                    Text(profile?.pin != nil ? "PIN set. Type a new one to change it" : "PIN, optional, 4 digits").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted)
                    if profile?.pin != nil { Toggle("Remove the PIN", isOn: $removePin).toggleStyle(LitToggle()).frame(width: 560) }
                }
            }
            HStack(spacing: 24) {
                if let p = profile, model.db.profiles.count > 1 { Button("Delete profile", role: .destructive) { confirmDelete = true }.buttonStyle(.lamp(danger: true)).confirmationDialog("Delete \(p.name)? Their favorites, playlists and history are deleted too.", isPresented: $confirmDelete) { Button("Delete", role: .destructive) { model.deleteProfile(p.id); dismiss() } } }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.lamp())
                Button(profile == nil ? "Add profile" : "Save") { save() }.buttonStyle(.lamp(.primary))
            }
            // Down from the PIN field reaches the buttons, which sit to its right.
            .focusSection()
        }
        .padding(80)
        .onAppear { if let p = profile { name = p.name; hue = p.hue } else { hue = Profiles.hues[model.db.profiles.count % 8] } }
    }

    func save() {
        let n = String(name.trimmingCharacters(in: .whitespaces).prefix(24))
        guard !n.isEmpty else { return }
        if !pin.isEmpty && pin.range(of: #"^\d{4}$"#, options: .regularExpression) == nil { model.toast("The PIN needs exactly 4 digits", .error); return }
        let id = profile?.id ?? Profiles.uid()
        var hash = profile?.pin
        if removePin { hash = nil }
        if !pin.isEmpty { hash = Profiles.pinHash(id: id, pin: pin) }
        if let p = profile { model.saveProfile(id: p.id, name: n, hue: hue, pinHash: hash) }
        else {
            // The hash includes the id, so a new profile's id is fixed before hashing.
            model.mutate { $0.profiles.append(Profile(id: id, name: n, hue: hue, pin: hash)); $0.data[id] = ProfileData() }
            model.toast("Added \(n)", .ok)
        }
        dismiss()
    }
}

// MARK: sign in

struct SignInView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var first = false
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var name = ""
    @State private var error: String?
    @State private var busy = false
    @State private var playlist = false
    @State private var url = ""

    var body: some View {
        let _ = Perf.hit("SignInView") // PERF
        VStack(alignment: .leading, spacing: 26) {
            if first { Text("Your TV, beautifully.").font(.system(size: Theme.Size.label, weight: .medium)).foregroundStyle(Theme.muted) }
            Text(first ? "Sign in to your TV service" : "Add a TV service").font(.lumenSerif(Theme.Size.page))
            // The help lines wrap: cut to one line with an ellipsis they lost the half that says what to type.
            Text("Use the login your TV provider sent you. Most providers give a server address, a username and a password.").foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            // Same tabs as the web, less File: a TV has no files to pick (Android TV hides it too).
            LampTabs(selection: $playlist, options: [("Username & password", false), ("Playlist link", true)])
            if playlist {
            TextField("Link: http://…/get.php?username=…&password=…", text: $url).fieldInk().autocorrectionDisabled().textInputAutocapitalization(.never)
            Text("Paste the full link your provider sent you. It usually has m3u in it.").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
            } else {
            TextField("Username", text: $username).fieldInk().autocorrectionDisabled().textInputAutocapitalization(.never)
            SecureField("Password", text: $password).fieldInk()
            TextField("Server address, like line.provider.com:8080", text: $server).fieldInk().autocorrectionDisabled().textInputAutocapitalization(.never)
                .onChange(of: server) { _, v in splitLink(v) }
            Text("Your provider may call it DNS, Host, Portal or URL. If they sent one long link instead, paste it here and the rest fills in.").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
            }
            // No name field and no "saved on this device" note on a TV, as on the web's TV form (tv.css hides .cn-name and .note).
            if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(Theme.liveText) }
            HStack(spacing: 24) {
                if !first { Button("Cancel") { dismiss() }.buttonStyle(.lamp()) }
                Button(busy ? "Connecting…" : "Connect") {
                    busy = true; error = nil
                    Task {
                        error = playlist ? await model.signInM3U(url: url, name: name) : await model.signIn(server: server, username: username, password: password, name: name)
                        busy = false; if error == nil && !first { dismiss() }
                    }
                }
                .buttonStyle(.lamp(.primary))
                .disabled(busy)
            }
            // Under Connect, as on the web: a look around with no provider. A plain line of text that lights as a
            // row does; its words start at the column's edge.
            Button(Demo.button) { error = model.signInDemo(); if error == nil && !first { dismiss() } }
                .buttonStyle(LitRow())
                .padding(.leading, -18)
                .disabled(busy)
        }
        .frame(maxWidth: 1000)
        .padding(80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A pasted get.php / player_api.php link fills server, username and password.
    func splitLink(_ v: String) {
        let s = v.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) == nil ? "http://" + v : v
        guard let c = URLComponents(string: s), c.path.range(of: #"/(get|player_api)\.php$"#, options: [.regularExpression, .caseInsensitive]) != nil,
              let u = c.queryItems?.first(where: { $0.name == "username" })?.value, let p = c.queryItems?.first(where: { $0.name == "password" })?.value else { return }
        var base = c; base.query = nil; base.path = base.path.replacingOccurrences(of: #"/(get|player_api)\.php$"#, with: "", options: [.regularExpression, .caseInsensitive])
        server = base.string ?? v; username = u; password = p
    }
}
