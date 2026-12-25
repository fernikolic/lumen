import SwiftUI
import LumenCore

/// Home for an Xtream source: the films/series spotlight, Top 10, media rows, then Favorites, playlists and
/// the category rows picked for this profile (app.js renderHome + media.js spotlight).
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    @State private var customize = false
    /// The billboard's focus: held, not watched (BillboardView and BillboardScroller watch it).
    @State private var board = Billboard(home: "hero:0")

    /// The matches on now go first (sportSlides: up to 3 with two teams), then the films and series.
    var slides: [Slide] {
        let sport = (model.data.home?.heroSports ?? true) && live.guideState == .ready
            ? live.sports.live.filter(\.isTeams).prefix(3).map { Slide.sport($0) } : []
        let media = Spotlight.slides(model.picks).compactMap { p in model.item(p.key).map { Slide.media($0, p) } }
        return sport + media
    }

    var body: some View {
        let _ = Perf.hit("HomeView") // PERF
        let slides = slides
        // The billboard belongs to the page with the hero: Up from the first row leads to the hero's buttons, and
        // that is where it steps down. A playlist's Home (channels only, no hero) keeps its rows as they were.
        let hasBoard = !slides.isEmpty
        ZStack(alignment: .top) {
        // Behind the rows: the wash in the focused title's colour, while the billboard is up.
        if hasBoard { BillboardWash(board: board).ignoresSafeArea() }
        ScrollViewReader { proxy in
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 40) {
                // The first thing on the page is the mark the page scrolls back to. One child of the lazy stack with
                // one name, whatever it holds: the same name on each branch kept the skeleton up after the hero arrived.
                BillboardLead(on: hasBoard) {
                    VStack(alignment: .leading, spacing: 40) {
                        if !slides.isEmpty { SpotlightHero(live: live, slides: slides) }
                        else if heroLoading { HeroSkeleton(); RowSkeleton() }
                        // No hero: the first row starts below the tab bar (this page draws under it).
                        else { Color.clear.frame(height: 110) }
                    }
                }
                libraryErrors
                // A playlist has no films or series, so there's no hero to wait for: say what's loading instead.
                if model.source == nil, live.state == .idle || live.state == .loading {
                    ProgressView("Loading channels…").font(.system(size: Theme.Size.body)).frame(maxWidth: .infinity).padding(.vertical, 48)
                }
                // The recipe, top to bottom (renderHome in app.js): Continue watching, Favorites, My teams, Live sports,
                // the Top 10, up to five rows of films and series, the playlists, then the category rows.
                let cont = model.source == nil ? [] : model.continuing(nil)
                if !cont.isEmpty { ContinueRow(entries: cont) }
                favoritesRow
                SportRows(live: live, customize: $customize)
                ForEach(model.homeRows, id: \.id) { r in
                    // The two curated shelves (the "sh:" rows) speak in the serif, as on the Films page.
                    MediaRowView(title: r.title, items: r.keys.compactMap { model.item($0) }, ranked: r.ranked, curated: r.id.hasPrefix("sh:"), key: r.id)
                }
                liveRows(continuing: !cont.isEmpty)
                // Under a billboard the last row can still rise to sit below it (.rows padding-bottom in tv.css).
                if hasBoard { BillboardTail(board: board) }
            }
            .padding(.bottom, hasBoard ? 0 : 80)
            .coordinateSpace(.named(Billboard.space))
        }
        .billboardScroll(hasBoard ? board : nil)
        .background(BillboardScroller(board: board, proxy: proxy, reach: hasBoard ? Lamp.billboardReach : 0))
        }
        .ignoresSafeArea()
        BillboardView(board: board, live: live).ignoresSafeArea()
        }
        .environment(\.billboard, hasBoard ? board : nil)
        // Another tab, or no hero any more: nothing here has focus, so the billboard is down and the page at its top.
        .onChange(of: router.tab) { _, t in if t != .home { board.leave() } }
        .onChange(of: hasBoard) { _, has in if !has { board.leave(top: false) } }
        .onAppear { model.loadAll(); live.load(); live.refreshSports() }
        .sheet(isPresented: $customize) { CustomizeView(live: live, tab: 2).lampSheet() }
        #if DEBUG
        .task { if UserDefaults.standard.string(forKey: "lumenOpen") == "teams" { customize = true } }
        #endif
    }

    /// The skeleton stands in for the hero only while one is on its way: an Xtream source whose libraries are
    /// loading, or loaded with the spotlight still being picked. A playlist (no films or series) and a library
    /// that failed never get one, so it can't stay for good.
    var heroLoading: Bool {
        guard model.source != nil else { return false }
        let states = [model.films.state, model.series.state]
        if states.contains(where: { if case .failed = $0 { return true }; return false }) { return false }
        if states.contains(where: { $0 != .ready }) { return true }
        return !model.spotlightBuilt
    }

    /// A library that didn't load, with the same words and button as its own page (m-reload in media.js).
    @ViewBuilder var libraryErrors: some View {
        let failed = [MediaKind.movie, .series].compactMap { k -> (MediaKind, String)? in
            if case .failed(let msg) = model.library(k).state { return (k, msg) }
            return nil
        }
        if let first = failed.first {
            let what = failed.count == 2 ? "films and series" : first.0 == .movie ? "films" : "series"
            EmptyState(icon: "exclamationmark.triangle", title: "Couldn't load \(what)", message: first.1,
                       action: ("Try again", { for f in failed { model.refreshLibrary(f.0) } }))
        }
    }

    /// Favorites, right under Continue watching and above the sports rows.
    @ViewBuilder var favoritesRow: some View {
        if live.state == .ready, model.data.home?.favs ?? true, !live.favorites.isEmpty {
            ChannelRowView(live: live, title: "Favorites", channels: live.favorites, key: "fav")
        }
    }

    /// The playlists, then the category rows. Categories picked by hand in Customize all show; picked for the
    /// profile, they take what room is left of Home's fourteen rows, two at least (HomeRecipe).
    @ViewBuilder func liveRows(continuing: Bool) -> some View {
        let home = model.data.home ?? HomePrefs()
        if live.state == .ready {
            let lists: [(pl: Playlist, chans: [Channel])] = (home.lists ?? true) ? model.playlists.compactMap { pl in
                let chans = pl.keys.compactMap { live.channel($0) }
                return chans.isEmpty ? nil : (pl, chans)
            } : []
            ForEach(lists, id: \.pl.id) { x in ChannelRowView(live: live, title: x.pl.name, channels: x.chans, key: "pl:" + x.pl.id) }
            let room = HomeRecipe.categoryRoom(continueWatching: continuing, favorites: (home.favs ?? true) && !live.favorites.isEmpty, playlists: lists.count,
                                               teamsOn: home.teamsRow ?? true, sportsOn: home.sportsRow ?? true, spotlight: model.source != nil)
            let groups = home.rows != nil ? live.homeGroups : Array(live.homeGroups.prefix(room))
            ForEach(groups, id: \.self) { g in
                ChannelRowView(live: live, title: Regions.groupLabel(g), channels: LiveRules.collapseVariants(live.groupList(g)),
                               trailing: AnyView(HStack(spacing: 20) {
                                   Button("See all") { router.liveGroup = g; router.tab = .live }
                                   Button { live.removeHomeRow(g) } label: { Label("Remove from Home", systemImage: "eye.slash") }
                               }.buttonStyle(.lamp(compact: true))), key: "g:" + g)
            }
            if groups.isEmpty {
                Text("No category rows on Home. Pick some in Customize.").font(.system(size: Theme.Size.body)).foregroundStyle(Theme.muted).padding(.horizontal, Theme.gutter)
            }
        } else if case .failed(let msg) = live.state {
            EmptyState(icon: "exclamationmark.triangle", title: "Couldn't load channels", message: msg, action: ("Try again", { live.reset(); live.load() }))
        } else {
            // Channel rows on their way: their shape, where they'll be.
            RowSkeleton(width: Theme.channelW, ratio: 9.0 / 16)
        }
    }
}

/// The hero before it has a title: its ground, and blocks where the kicker, the title, the meta line, the plot and
/// the two buttons will be, so launch reads as a page arriving and never as a blank screen.
struct HeroSkeleton: View {
    var height: CGFloat = 900
    var bottom: CGFloat = 70
    var body: some View {
        let _ = Perf.hit("HeroSkeleton") // PERF
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Theme.surface, Theme.bg], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 20) {
                Skeleton(radius: Lamp.badge).frame(width: 300, height: Theme.Size.caption)
                Skeleton().frame(width: 640, height: 110)
                Skeleton(radius: Lamp.badge).frame(width: 420, height: Theme.Size.caption)
                // One line of plot, as the billboard shows.
                Skeleton(radius: Lamp.badge).frame(width: 860, height: Theme.Size.caption)
                HStack(spacing: 24) {
                    Skeleton().frame(width: 190, height: Lamp.round)
                    Skeleton().frame(width: 250, height: Lamp.round)
                }
                .padding(.top, 10)
            }
            .padding(.horizontal, Theme.gutter).padding(.bottom, bottom)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

enum Slide: Identifiable {
    case media(MediaItem, Spotlight.Pick)
    case sport(Match)
    var id: String { switch self { case .media(let i, _): return i.key; case .sport(let m): return "sport:" + m.key } }
}

/// The carousel: 9 s per slide, held while you're on its buttons, crossfading backdrops.
struct SpotlightHero: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    let slides: [Slide]
    @State private var current: String?
    @State private var elapsed = HeroClock()   // held, not watched: only SlideDots watches it
    @FocusState private var focus: Int?
    @Environment(\.billboard) private var board

    /// The slide on screen stays when the list changes (a match starts or ends), like spotRefreshSports().
    var index: Int { slides.firstIndex { $0.id == current } ?? 0 }

    var body: some View {
        let _ = Perf.hit("SpotlightHero") // PERF
        let i = index
        Group {
            switch slides[i] {
            case .media(let item, let pick):
                SlideBody(item: item, pick: pick, index: i, count: slides.count, elapsed: elapsed, meta: model.meta(item), focus: $focus)
                    .task(id: item.key) {
                        async let a: () = model.loadFull(item)
                        async let b: () = model.loadLogo(item)
                        _ = await (a, b)
                    }
            case .sport(let m):
                SportSlideBody(live: live, m: m, index: i, count: slides.count, elapsed: elapsed, focus: $focus)
            }
        }
        .frame(height: 900)
        .focusSection()
        .onMoveCommand { dir in
            // Left from the first button goes to the previous slide; right past the last button, the next.
            let last: Int
            if case .sport = slides[i] { last = 1 } else { last = 2 }
            if dir == .left && focus == 0 { step(-1) } else if dir == .right && focus == last { step(1) }
        }
        .task {
            // Held while the person is on the hero's buttons, like hovering it on the web.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                // Held off Home too: the tab stays alive behind Films and Live TV. And held under the billboard,
                // which covers the hero while focus is in the rows.
                if focus != nil || router.tab != .home || !router.layers.isEmpty || router.playing != nil || board?.on == true { continue }
                elapsed.elapsed += 0.25
                if elapsed.elapsed >= 9 { step(1) }
            }
        }
        .animation(Theme.Motion.ease(Theme.Motion.page), value: current)
        // More info opens a page over Home; when it closes, focus comes back to the button that opened it.
        // With focus on its buttons the billboard is down and the page at its top.
        .onChange(of: focus) { _, f in if let f { router.landed("hero:\(f)"); board?.leave() } }
        .onChange(of: router.restore) { _, t in takeBack(t) }
        // Menu in a row far down the page asks for Play before the hero is back on screen: it answers as it arrives.
        .onAppear { takeBack(router.restore) }
    }

    func takeBack(_ t: String?) {
        guard let t, t.hasPrefix("hero:"), let n = Int(t.dropFirst(5)) else { return }
        router.handBack(t) { focus = n }
    }

    func step(_ d: Int) {
        elapsed.elapsed = 0
        current = slides[(index + d + slides.count) % slides.count].id
    }
}

struct SlideBody: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let item: MediaItem
    let pick: Spotlight.Pick
    let index: Int
    let count: Int
    let elapsed: HeroClock
    @ObservedObject var meta: ItemMeta
    var focus: FocusState<Int?>.Binding
    var body: some View {
        let _ = Perf.hit("SlideBody") // PERF
        let i = index
        ZStack(alignment: .bottomLeading) {
            ZStack {
                Theme.bg
                RemoteImage(model.backdropURL(item)).id(item.key).transition(.opacity)
            }
            .frame(height: 900).clipped()
            .overlay(LinearGradient(stops: [.init(color: Theme.bg.opacity(0.95), location: 0), .init(color: Theme.bg.opacity(0.55), location: 0.45), .init(color: .clear, location: 0.8)], startPoint: .leading, endPoint: .trailing))
            .overlay(LinearGradient(colors: [.clear, Theme.bg], startPoint: .center, endPoint: .bottom))

            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    if pick.trend {
                        Text("\(i + 1)").font(.system(size: Theme.Size.label, weight: .bold)).frame(width: 46, height: 46).background(Theme.surface3, in: RoundedRectangle(cornerRadius: Lamp.badge))
                        Text("Trending in your library")
                    } else { Text("New in your library") }
                }
                .font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text2)
                TitleArt(item: item, meta: meta)
                MetaLine(item: item, meta: meta)
                Text(meta.t?.overview.isEmpty == false ? meta.t!.overview : item.plot)
                    .font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text2).lineLimit(1).frame(maxWidth: 860, alignment: .leading)
                HStack(spacing: 24) {
                    Button { router.play(item, model: model) } label: { PlayLabel(item: item) }
                        .buttonStyle(.lamp(.primary))
                        .focused(focus, equals: 0)
                    Button { router.detail = item } label: { Label("More info", systemImage: "info.circle") }
                        .buttonStyle(.lamp())
                        .focused(focus, equals: 1)
                    Button { model.toggleMyList(item) } label: { Image(systemName: model.inMyList(item.key) ? "checkmark" : "plus") }
                        .buttonStyle(.lamp(round: true))
                        .accessibilityLabel(model.inMyList(item.key) ? "Remove from My List" : "Add to My List")
                        .focused(focus, equals: 2)
                    Spacer().frame(width: 40)
                    // One dot per slide; the current one fills as its time runs.
                    SlideDots(count: count, index: i, elapsed: elapsed)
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

// MARK: billboard (the .bb box in tv.css, bbMediaHTML, bbChannelHTML and bbMatchHTML in tv.js)

/// The billboard: pinned to the top of Home, Films and Series while a tile in the rows has focus, it says what
/// that tile is. It stands on the ground colour, so rows that scroll up go behind it. Nothing in it takes
/// focus, and a screen reader skips it: the focused tile already speaks.
struct BillboardView: View {
    @ObservedObject var board: Billboard
    let live: LiveModel
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let _ = Perf.hit("BillboardView") // PERF
        ZStack(alignment: .top) {
            if board.on, let s = board.shown {
                ZStack {
                    Theme.bg
                    // Each one is solid, and a new one fades in over the one before it (which stays until the new
                    // one is fully up), so two names never show through each other.
                    BillboardBody(subject: s, live: live)
                        .id(board.turn)
                        .zIndex(Double(board.turn))
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.linear(duration: 0.05).delay(Theme.Motion.page))))
                }
                .frame(maxWidth: .infinity).frame(height: Lamp.billboard)
                .clipped()
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Coming and going take the panel time; a change of title takes the page time. Reduce Motion swaps.
        .animation(still ? nil : Theme.Motion.ease(Theme.Motion.panel), value: board.on)
        .animation(still ? nil : Theme.Motion.ease(Theme.Motion.page), value: board.turn)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct BillboardBody: View {
    @EnvironmentObject var model: AppModel
    let subject: BillboardSubject
    let live: LiveModel
    var body: some View {
        Group {
            switch subject {
            case .media(let item): BillboardMedia(item: item, meta: model.meta(item))
            case .channel(let c): BillboardChannel(live: live, channel: c)
            case .match(let m): BillboardMatch(m: m)
            case .collection(_, _, let name, let films): BillboardCollection(name: name, films: films)
            }
        }
        .frame(maxWidth: .infinity).frame(height: Lamp.billboard)
        .background(Theme.bg)
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: the wash (.fx-wash in tv.css, washSet in tv.js, posterTint in media.js)

/// While the billboard shows, the ground behind the rows takes a faint glow in the focused title's colour, under
/// the billboard's picture. It changes when the billboard does (so it waits the same 300 ms behind the focus) and
/// one colour fades into the next over the page time; it comes and goes with the billboard over the panel time.
/// Under Reduce Motion it swaps. Nothing here is on the hero, or on any page without a billboard.
struct BillboardWash: View {
    @ObservedObject var board: Billboard
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let _ = Perf.hit("BillboardWash") // PERF
        ZStack {
            if board.on, let s = board.shown {
                glow(s).id(board.turn).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(still ? nil : Lamp.ease(Theme.Motion.panel), value: board.on)
        .animation(still ? nil : Lamp.ease(Theme.Motion.page), value: board.turn)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    /// A film or a series: its poster's own colour. A channel, a match and a collection have no one picture to
    /// read: the hue their own fallback uses (a match's is its home side's).
    func glow(_ s: BillboardSubject) -> WashGlow {
        switch s {
        case .media(let i): return WashGlow(posters: model.posterChain(i).compactMap { $0 }, hue: Catalog.hue(i.name))
        case .channel(let c): return WashGlow(hue: Catalog.hue(c.name))
        case .match(let m): return WashGlow(hue: Catalog.hue(Catalog.norm(m.home ?? m.title)))
        case .collection(_, let title, _, _): return WashGlow(hue: Catalog.hue(title))
        }
    }
}

/// One colour of the wash: an ellipse centred 78% across at the billboard's bottom edge, reaching 80% of the
/// screen's width and 70% of its height each way, the colour at 0.22 in the middle and clear 70% of the way out.
struct WashGlow: View {
    /// The poster to read the colour off, in the order the tile tries them. None: the hue is the colour.
    var posters: [URL] = []
    let hue: Int
    @State private var tone: Wash.Tone?
    @Environment(\.accessibilityReduceMotion) private var still
    init(posters: [URL] = [], hue: Int) {
        self.posters = posters; self.hue = hue
        // A poster already on screen is in memory: its colour is there from the first frame.
        _tone = State(initialValue: posters.isEmpty ? Wash.tone(hue: hue) : PosterTone.cached(posters))
    }
    var body: some View {
        GeometryReader { g in
            if let tone {
                let c = LogoTint.hsl(tone.h, tone.s, tone.l)
                EllipticalGradient(stops: [.init(color: c.opacity(Wash.strength), location: 0), .init(color: c.opacity(0), location: Wash.clearAt)],
                                   center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: g.size.width * Wash.reachX * 2, height: g.size.height * Wash.reachY * 2)
                    .position(x: g.size.width * Wash.centerX, y: g.size.height * Wash.centerY)
                    .transition(.opacity)
            }
        }
        // The poster hasn't been read yet: once it has, its colour fades in. One that can't be read (no
        // picture loads) leaves the title the hue of its name.
        .task {
            guard tone == nil else { return }
            var found: Wash.Tone?
            for u in posters {
                guard let i = await ImageCache.shared.load(u) else { continue }
                if Task.isCancelled { return }
                found = PosterTone.read(u, i)
                if found != nil { break }
            }
            withAnimation(still ? nil : Lamp.ease(Theme.Motion.page)) { tone = found ?? Wash.tone(hue: hue) }
        }
    }
}

/// A poster's own colour (posterTint in media.js): the mean of a 16 by 24 copy, put through the wash's rule. Kept per picture.
@MainActor
enum PosterTone {
    private static var known: [URL: Wash.Tone] = [:]
    /// The colour of the first of these that is in memory, as the tile shows it.
    static func cached(_ urls: [URL]) -> Wash.Tone? {
        for u in urls {
            if let t = known[u] { return t }
            if let i = ImageCache.shared.cached(u), let t = read(u, i) { return t }
        }
        return nil
    }
    static func read(_ u: URL, _ img: UIImage) -> Wash.Tone? {
        if let t = known[u] { return t }
        let w = Wash.sampleW, h = Wash.sampleH
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let cg = img.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let m = Wash.mean(premultiplied: px)
        let t = Wash.tone(r: m.r, g: m.g, b: m.b)
        if known.count > 4000 { known.removeAll() }
        known[u] = t
        return t
    }
}

/// What the billboard's parts share: where the words sit, the size of a title, the shade over the picture.
@MainActor
enum BillboardLook {
    /// The words: at the gutter, on the dark at the left, their foot 33 above the billboard's (22px in tv.css).
    static let wordsW: CGFloat = 840, foot: CGFloat = 33
    /// Under the kicker, the title; under the title, the facts; under those, the plot (12, 14 and 10px in tv.css).
    static let afterKicker: CGFloat = 18, afterTitle: CGFloat = 21, afterFacts: CGFloat = 15
    /// The picture keeps its own 16:9 shape, as tall as the billboard, at the right.
    static let pictureW = Lamp.billboard * 16 / 9
    /// The channel's plate at the right (.bb-logo: 300px wide).
    static let plate = CGSize(width: 450, height: 254)
    /// A name in type: display size up to 22 characters, page size when longer (.sf-title.long).
    static func titleSize(_ s: String) -> CGFloat { s.count <= 22 ? Theme.Size.display : Theme.Size.page }
    /// The foot of every billboard fades into the ground (the bottom 36%).
    static var footShade: LinearGradient { LinearGradient(stops: [.init(color: Theme.bg, location: 0), .init(color: .clear, location: 0.36)], startPoint: .bottom, endPoint: .top) }
    /// Over a picture or a wash: solid ground from the left edge to the picture's own left edge, then clearing
    /// across the picture (.sf-shade: 0.72 at 62% of the width, clear at 84%), so the picture has no hard edge.
    static func sideShade(in width: CGFloat) -> LinearGradient {
        let edge = min(0.6, max(0, 1 - pictureW / max(1, width)))
        return LinearGradient(stops: [.init(color: Theme.bg, location: 0), .init(color: Theme.bg, location: edge), .init(color: Theme.bg.opacity(0.72), location: 0.62), .init(color: .clear, location: 0.84)], startPoint: .leading, endPoint: .trailing)
    }
    /// .sf-bd.fallback: a glow in the title's or the channel's own hue, where there is no picture.
    static func wash(_ name: String) -> some View {
        EllipticalGradient(stops: [.init(color: LogoTint.hsl(Double(Catalog.hue(name)), 0.45, 0.32), location: 0), .init(color: Theme.bg, location: 0.75)],
                           center: UnitPoint(x: 0.7, y: 0.3), startRadiusFraction: 0, endRadiusFraction: 0.85)
    }
}

/// A film or a series: its backdrop at the right, and on the dark at the left what it is, its title art or
/// name, the hero's line of facts and two lines of plot. The name, year and rating are there at once; the
/// art, the runtime and the certificate come in as the details arrive.
struct BillboardMedia: View {
    @EnvironmentObject var model: AppModel
    let item: MediaItem
    @ObservedObject var meta: ItemMeta
    var body: some View {
        let _ = Perf.hit("BillboardMedia") // PERF
        let plot = meta.t?.overview.isEmpty == false ? meta.t!.overview : item.plot
        ZStack(alignment: .bottomLeading) {
            BillboardLook.wash(item.name)
            RemoteImage(model.backdropURL(item)).id(item.key)
                .frame(width: BillboardLook.pictureW, height: Lamp.billboard).clipped()
                .frame(maxWidth: .infinity, alignment: .trailing)
            GeometryReader { g in BillboardLook.sideShade(in: g.size.width) }
            BillboardLook.footShade
            VStack(alignment: .leading, spacing: 0) {
                Text(item.kind == .series ? "Series" : "Film").font(.system(size: Theme.Size.caption, weight: .bold)).foregroundStyle(Theme.text2)
                BillboardTitle(name: item.name, logo: meta.logo).padding(.top, BillboardLook.afterKicker)
                MetaLine(item: item, meta: meta).padding(.top, BillboardLook.afterTitle)
                if !plot.isEmpty {
                    Text(plot).font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text2).lineLimit(2).multilineTextAlignment(.leading).padding(.top, BillboardLook.afterFacts)
                }
            }
            .frame(maxWidth: BillboardLook.wordsW, alignment: .leading)
            .padding(.leading, Theme.gutter).padding(.bottom, BillboardLook.foot)
        }
        // Asked for once the focus has settled here, so a fast pass along a row costs no lookups.
        .task(id: item.key) { await model.lookup(item, prio: true); async let a: () = model.loadLogo(item); async let b: () = model.loadFull(item); _ = await (a, b) }
    }
}

/// A collection (bbCollHTML): the backdrop of its best-known film that has one, "Collection", its name, how many
/// films, and the first four by year.
struct BillboardCollection: View {
    @EnvironmentObject var model: AppModel
    let name: String
    let films: [MediaItem]
    var body: some View {
        let _ = Perf.hit("BillboardCollection") // PERF
        let names = films.sorted { ($0.year ?? 0) < ($1.year ?? 0) }.prefix(4).map(\.name).joined(separator: " · ")
        let top = model.mostVoted(films, backdrop: true)
        ZStack(alignment: .bottomLeading) {
            BillboardLook.wash(name)
            if let top {
                RemoteImage(model.backdropURL(top)).id(top.key)
                    .frame(width: BillboardLook.pictureW, height: Lamp.billboard).clipped()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            GeometryReader { g in BillboardLook.sideShade(in: g.size.width) }
            BillboardLook.footShade
            VStack(alignment: .leading, spacing: 0) {
                Text("Collection").font(.system(size: Theme.Size.caption, weight: .bold)).foregroundStyle(Theme.text2)
                Text(name).font(.system(size: BillboardLook.titleSize(name), weight: .bold)).lineLimit(2).multilineTextAlignment(.leading).padding(.top, BillboardLook.afterKicker)
                Text("\(Catalog.number(films.count)) films").font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text2).padding(.top, BillboardLook.afterTitle)
                Text(names).font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text2).lineLimit(2).multilineTextAlignment(.leading).padding(.top, BillboardLook.afterFacts)
            }
            .frame(maxWidth: BillboardLook.wordsW, alignment: .leading)
            .padding(.leading, Theme.gutter).padding(.bottom, BillboardLook.foot)
        }
    }
}

/// The title: its art once that has loaded (at most 630 by 168, its foot and left edge where the name's were),
/// the name in type until then, and for good when there is none.
struct BillboardTitle: View {
    let name: String
    let logo: String?
    @State private var art: UIImage?
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let art, art.size.width > 0, art.size.height > 0 {
                let k = min(630 / art.size.width, 168 / art.size.height)
                Image(uiImage: art).resizable().frame(width: art.size.width * k, height: art.size.height * k).transition(.opacity)
            } else {
                Text(name).font(.system(size: BillboardLook.titleSize(name), weight: .bold)).lineLimit(2).multilineTextAlignment(.leading).transition(.opacity)
            }
        }
        .task(id: logo ?? "") {
            guard let logo, !logo.isEmpty, let u = URL(string: logo) else { art = nil; return }
            if let i = ImageCache.shared.cached(u) { art = i; return }
            let i = await ImageCache.shared.load(u)
            if !Task.isCancelled, let i { withAnimation(Theme.Motion.ease(Theme.Motion.panel)) { art = i } }
        }
    }
}

/// A channel: what's on now, when it runs and how much is left, what's next, and the channel's logo on its
/// plate at the right. With no listings, the channel's own name and where it's filed.
struct BillboardChannel: View {
    let live: LiveModel
    let channel: Channel
    var body: some View {
        // The listings can arrive under it, and the time left moves on.
        EPGReader(box: live.box(channel)) {
            TimelineView(.periodic(from: .now, by: 30)) { t in content(t.date) }
        }
    }
    func content(_ now: Date) -> some View {
        let _ = Perf.hit("BillboardChannel") // PERF
        let nn = live.nowNext(channel)
        let cur = nn.cur
        let name = LiveRules.cleanName(channel.name)
        let title = cur?.title ?? name
        let filed = channel.group.isEmpty ? "" : Regions.groupLabel(channel.group)
        return ZStack(alignment: .bottomLeading) {
            BillboardLook.wash(channel.name)
            GeometryReader { g in BillboardLook.sideShade(in: g.size.width) }
            BillboardLook.footShade
            ChannelCard(channel: channel)
                .frame(width: BillboardLook.plate.width, height: BillboardLook.plate.height).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, Theme.gutter)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    // Red is live's alone: the pill, as in the player.
                    Text("Live").fontWeight(.bold).foregroundStyle(Theme.text).padding(.horizontal, 12).padding(.vertical, 3).background(Theme.live, in: RoundedRectangle(cornerRadius: Lamp.badge))
                    Text(cur != nil ? name : filed).lineLimit(1)
                }
                .font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text2)
                Text(title).font(.system(size: BillboardLook.titleSize(title), weight: .bold)).lineLimit(2).multilineTextAlignment(.leading).padding(.top, BillboardLook.afterKicker)
                if let cur {
                    HStack(spacing: 14) {
                        Text("\(Sports.clock(cur.start)) – \(Sports.clock(cur.end))")
                        Text("·").foregroundStyle(Theme.faint)
                        Text(LiveRules.leftText(cur.end.timeIntervalSince(now)))
                    }
                    .font(.system(size: Theme.Size.caption, weight: .medium).monospacedDigit()).foregroundStyle(Theme.text2).padding(.top, BillboardLook.afterTitle)
                    BillboardBar(value: now.timeIntervalSince(cur.start) / max(1, cur.end.timeIntervalSince(cur.start))).padding(.top, 18)
                }
                if let next = nn.next, next != cur {
                    Text("Next: \(next.title) at \(Sports.clock(next.start))").font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text2).lineLimit(1).padding(.top, BillboardLook.afterFacts)
                }
            }
            .frame(maxWidth: BillboardLook.wordsW, alignment: .leading)
            .padding(.leading, Theme.gutter).padding(.bottom, BillboardLook.foot)
        }
    }
}

/// A match card: the hero's sport slide without its buttons. The two sides' hues behind their crests at the
/// right, the competition, the fixture, the channel with the time left and the bar. A game that hasn't started
/// says when it does in place of the time left, and has no bar. A card without two sides has the event's name
/// and the channel's plate.
struct BillboardMatch: View {
    let m: Match
    var body: some View { TimelineView(.periodic(from: .now, by: 30)) { _ in content } }
    var content: some View {
        let _ = Perf.hit("BillboardMatch") // PERF
        let now = Sports.nowMs(), on = m.onAir(now)
        let h1 = Double(Catalog.hue(Catalog.norm(m.home ?? m.title))), h2 = Double(Catalog.hue(Catalog.norm(m.away ?? m.ch.name)))
        let event = m.event ?? m.title
        return ZStack(alignment: .bottomLeading) {
            // .sp-stage: each side's hue as a glow behind its crest.
            EllipticalGradient(colors: [LogoTint.hsl(h1, 0.55, 0.30).opacity(0.9), .clear], center: UnitPoint(x: 0.62, y: 0.5), startRadiusFraction: 0, endRadiusFraction: 0.42)
            EllipticalGradient(colors: [LogoTint.hsl(h2, 0.55, 0.30).opacity(0.9), .clear], center: UnitPoint(x: 0.92, y: 0.5), startRadiusFraction: 0, endRadiusFraction: 0.42)
            // .sp-shade
            LinearGradient(stops: [.init(color: Theme.bg.opacity(0.9), location: 0), .init(color: Theme.bg.opacity(0.4), location: 0.44), .init(color: .clear, location: 0.68)], startPoint: .leading, endPoint: .trailing)
            BillboardLook.footShade
            Group {
                if let h = m.home, let a = m.away {
                    HStack(spacing: 58) {
                        Crest(team: h, size: 288)
                        Text("v").font(.system(size: Theme.Size.page)).foregroundStyle(Theme.text.opacity(0.5))
                        Crest(team: a, size: 288)
                    }
                    .padding(.trailing, 38)
                } else {
                    ChannelCard(channel: m.ch).frame(width: BillboardLook.plate.width, height: BillboardLook.plate.height).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, Theme.gutter)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    if on { HStack(spacing: 8) { LiveDot(); Text("Live").fontWeight(.bold).foregroundStyle(Theme.liveText) } }
                    Text(m.comp.isEmpty ? "Sport" : m.comp).lineLimit(1)
                    if !m.mine.isEmpty { Label("Your team", systemImage: "star.fill").foregroundStyle(Theme.accent) }
                }
                .font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text2)
                Group {
                    if let h = m.home, let a = m.away {
                        // One text, as in the hero, so a long fixture wraps; a very long one steps down a size.
                        let long = h.count + a.count > 30
                        Text("\(h) \(Text("v").font(.system(size: long ? Theme.Size.row : Theme.Size.page, weight: .bold)).foregroundStyle(Theme.muted)) \(a)")
                            .font(.system(size: long ? Theme.Size.page : Theme.Size.display, weight: .bold))
                    } else {
                        Text(event).font(.system(size: BillboardLook.titleSize(event), weight: .bold))
                    }
                }
                .lineLimit(2).multilineTextAlignment(.leading).padding(.top, BillboardLook.afterKicker)
                HStack(spacing: 14) {
                    if !m.ch.logoChain.isEmpty { LineLogo(chain: m.ch.logoChain, width: 54, height: 36) }
                    Text(m.slot ? Sports.slotLabel(m.ch.name) : LiveRules.cleanName(m.ch.name)).lineLimit(1)
                    Text("·").foregroundStyle(Theme.faint)
                    Text(on ? (m.untimed ? "Today" : m.slot ? Sports.clock(Date(timeIntervalSince1970: m.start / 1000)) : LiveRules.leftText((m.end - now) / 1000)) : Sports.whenText(m.start, now: now))
                }
                .font(.system(size: Theme.Size.caption, weight: .medium).monospacedDigit()).foregroundStyle(Theme.text2).padding(.top, BillboardLook.afterTitle)
                if on && !m.slot { BillboardBar(value: m.progress(now)).padding(.top, 18) }
            }
            .frame(maxWidth: 880, alignment: .leading)
            .padding(.leading, Theme.gutter).padding(.bottom, BillboardLook.foot)
        }
    }
}

/// The billboard's progress bar: 480 by 5, amber for the time gone.
struct BillboardBar: View {
    var value: Double
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.text.opacity(0.25))
            Capsule().fill(Theme.accent).frame(width: 480 * min(1, max(0, value)))
        }
        .frame(width: 480, height: 5)
    }
}
