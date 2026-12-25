import SwiftUI
import LumenCore

/// Films or Series: the hero, Browse and the search field, then fourteen rows at most (pageRows in media.js):
/// Continue watching, My List, Recently added, the curated shelves, Collections, two shelves of places and eras
/// that change with the day, three genres and the provider's own categories. Everything else is in Browse.
struct MediaPage: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let kind: MediaKind
    @State private var query = ""
    @State private var browse = false
    /// The row a walk asked for (profiling only); its first tile takes focus and clears it.
    @State private var rowFocus: String?
    @State private var walking = false
    /// The billboard's focus: held, not watched (BillboardView and BillboardScroller watch it).
    @State private var board: Billboard

    init(kind: MediaKind) {
        self.kind = kind
        _board = State(initialValue: Billboard(home: MediaHeroBody.token(kind)))
    }

    var tab: Router.Tab { kind == .movie ? .films : .series }
    var title: String { kind == .movie ? "Films" : "Series" }
    var lower: String { kind == .movie ? "films" : "series" }

    var body: some View {
        let _ = Perf.hit("MediaPage") // PERF
        let lib = model.library(kind)
        Group {
            if model.source == nil {
                EmptyState(icon: "film", title: "\(title) need an Xtream Codes login", message: "M3U playlists only carry live channels. Add your provider’s Xtream login in Settings to see its \(lower).", action: ("Add source", { router.tab = .me }))
            } else {
                switch lib.state {
                case .idle, .loading: loading
                case .failed(let msg):
                    EmptyState(icon: "exclamationmark.triangle", title: "Couldn't load \(lower)", message: msg, action: ("Try again", { model.refreshLibrary(kind) }))
                case .ready:
                    if lib.items.isEmpty {
                        EmptyState(icon: "tray", title: "No \(lower) on this account", message: "Your provider didn’t return any. Some subscriptions only include live TV.")
                    } else { content(lib) }
                }
            }
        }
        // Both libraries, as Home asks: the curated shelves are matched against the two together, and a page
        // opened before Home has loaded them would never get its shelves.
        .onAppear { model.loadAll() }
    }

    var loading: some View {
        // The page's own shape while the library loads: the hero, then rows of posters.
        VStack(alignment: .leading, spacing: 36) {
            HeroSkeleton(height: 820, bottom: 50)
            RowSkeleton()
        }
        // From the top, like the page it stands in for (taller than the screen, it would centre itself).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }

    func content(_ lib: Library) -> some View {
        // Continue watching leads the page: what this profile is part-way through, most recent first.
        let cont = model.continuing(kind)
        let layout = model.mediaLayout(kind, continuing: !cont.isEmpty)
        let rows = layout.rows
        let q = Catalog.tokens(query)
        // A search puts its results at the top: the hero steps aside while there's a query (they sat below it).
        let hero = q.isEmpty
        let feature = hero ? cont.first?.item ?? featured(lib, rows) : nil
        // The billboard goes with the hero and the rows: a search keeps its captions.
        let hasBoard = feature != nil
        return ZStack(alignment: .top) {
        // Behind the rows: the wash in the focused title's colour, while the billboard is up.
        if hasBoard { BillboardWash(board: board).ignoresSafeArea() }
        ScrollViewReader { proxy in ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 36) {
                if let f = feature { BillboardLead(on: true) { MediaHero(item: f, kicker: model.progress(f) != nil ? "Continue watching" : model.inMyList(f.key) ? "From My List" : "Featured") } }
                HStack(spacing: 30) {
                    Text(title).font(.lumenSerif(Theme.Size.page))
                    // The page's own controls sit between the hero and the rows: with focus on them the page is at its top.
                    // A shelf opened from Browse hands focus back to Browse when it closes.
                    Button { browse = true } label: { Label("Browse", systemImage: "chevron.down") }.buttonStyle(.lamp()).returnsFocus().billboardOff()
                    LampField(kind == .movie ? "Filter films" : "Filter series", text: $query).frame(maxWidth: 700).billboardOff()
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.top, hero ? 0 : 150)
                if q.isEmpty {
                    if !cont.isEmpty { ContinueRow(entries: cont, count: true) }
                    ForEach(rows) { r in
                        if r.id == "collections" { CollectionRow(kind: kind, collections: layout.collections) }
                        // Curated shelves (the "sh:" rows) speak in the serif; the provider's categories and the lists stay sans.
                        else { MediaRowView(title: r.title, items: r.items, count: r.items.count, curated: r.id.hasPrefix("sh:"), jump: walking ? ($rowFocus, r.id) : nil, key: r.id).id("row:" + r.id) }
                    }
                } else {
                    let hits = filter(lib, model.mediaRows(kind), q)
                    if hits.isEmpty { EmptyState(icon: "magnifyingglass", title: "Nothing matches “\(query)”", message: "") }
                    else {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Theme.tileW), spacing: 36), count: 6), alignment: .leading, spacing: 64) {
                            ForEach(hits, id: \.key) { PosterTile(item: $0) }
                        }
                        .padding(.horizontal, Theme.gutter)
                    }
                }
                // Under a billboard the last row can still rise to sit below it (.rows padding-bottom in tv.css).
                if hasBoard { BillboardTail(board: board) }
            }
            .padding(.bottom, hasBoard ? 0 : 80)
            .coordinateSpace(.named(Billboard.space))
        }
        .billboardScroll(hasBoard ? board : nil)
        .background(BillboardScroller(board: board, proxy: proxy, reach: hasBoard ? Lamp.billboardReach : 0))
        .ignoresSafeArea()
        // Browse: every shelf and category there is, under its heading; picking one opens it as a page of its own.
        .sheet(isPresented: $browse) {
            BrowseHub(title: "Browse \(lower)", groups: layout.browse) { r in
                browse = false
                router.open(.shelf(ShelfRequest(kind: kind, row: r.id, title: PageRows.name(PageRows.Row(id: r.id, label: r.title, count: r.items.count)))))
            }
            .lampSheet()
        }
        #if DEBUG
        // Profiling: walk focus down the rows like the remote would (-lumenWalk).
        .task {
            guard UserDefaults.standard.string(forKey: "lumenWalk") != nil else { return }
            while model.mediaLayout(kind, continuing: false).rows.count < 10 { try? await Task.sleep(nanoseconds: 500_000_000) }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            walking = true
            Perf.dump("before walk") // PERF
            let t0 = Date()
            let ids = model.mediaLayout(kind, continuing: false).rows.map(\.id).filter { $0 != "collections" }
            for id in ids { rowFocus = id; for _ in 0..<60 where rowFocus != nil { try? await Task.sleep(nanoseconds: 16_000_000) } }
            NSLog("Lumen walk: \(ids.count) rows in %.1f s", Date().timeIntervalSince(t0))
            Perf.dump("walk rows") // PERF
        }
        #endif
        }
        BillboardView(board: board, live: model.live).ignoresSafeArea()
        }
        .environment(\.billboard, hasBoard ? board : nil)
        // A search or another tab: nothing in the rows has focus, so the billboard is down.
        .onChange(of: hasBoard) { _, has in if !has { board.leave(top: false) } }
        .onChange(of: router.tab) { _, t in if t != tab { board.leave() } }
    }

    func featured(_ lib: Library, _ rows: [AppModel.MediaRow]) -> MediaItem? {
        rows.first { $0.id == "mine" }?.items.first ?? rows.first { $0.id == "new" }?.items.first ?? lib.items.first
    }

    /// Name hits, then (3+ letters) whole shelves whose title matches, then genre/category hits. 240 at most.
    func filter(_ lib: Library, _ rows: [AppModel.MediaRow], _ toks: [String]) -> [MediaItem] {
        var out = lib.items.filter { Catalog.matches($0, tokens: toks) }
        var seen = Set(out.map(\.key))
        if toks.joined(separator: " ").count >= 3 {
            for r in rows where r.id.hasPrefix("sh:") {
                let t = Catalog.norm(r.title)
                if toks.allSatisfy({ t.contains($0) || t.contains(jsTrimPlural($0)) }) {
                    for x in r.items where seen.insert(x.key).inserted { out.append(x) }
                }
            }
            for x in lib.items where !seen.contains(x.key) {
                let hay = Catalog.norm(x.genre + " " + Catalog.catLabel(x.category))
                if toks.allSatisfy({ hay.contains($0) }) { seen.insert(x.key); out.append(x) }
            }
        }
        return Array(out.prefix(240))
    }
    func jsTrimPlural(_ s: String) -> String { s.hasSuffix("es") ? String(s.dropLast(2)) : s.hasSuffix("s") ? String(s.dropLast()) : s }
}

/// Browse (shelfIndexHTML): a page of groups, each a heading and its shelves four to a line, a name and a count.
struct BrowseHub: View {
    let title: String
    let groups: [(title: String, rows: [AppModel.MediaRow])]
    let pick: (AppModel.MediaRow) -> Void
    var body: some View {
        let _ = Perf.hit("BrowseHub") // PERF
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 39) {
                Text(title).font(.lumenSerif(Theme.Size.page))
                ForEach(groups, id: \.title) { g in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(g.title).font(.system(size: Theme.Size.label, weight: .bold)).foregroundStyle(Theme.text2).padding(.leading, 18)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 15), count: 4), alignment: .leading, spacing: 6) {
                            ForEach(g.rows) { r in
                                Button { pick(r) } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                                        Text(PageRows.name(PageRows.Row(id: r.id, label: r.title, count: r.items.count))).lineLimit(2).multilineTextAlignment(.leading)
                                        Spacer(minLength: 8)
                                        Text(Catalog.number(r.items.count)).font(.system(size: Theme.Size.caption).monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                    .font(.system(size: Theme.Size.body))
                                }
                                .buttonStyle(LitRow())
                            }
                        }
                    }
                    .focusSection()
                }
            }
            .padding(.horizontal, Theme.gutter).padding(.vertical, 60)
        }
    }
}

/// A shelf as a page of its own (openShelf): its name in the serif, how many it holds, then every title in a
/// grid, captions and all. No hero and no billboard. Menu goes back to what opened it: Browse, or the
/// collection's tile in the Collections row.
struct ShelfView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let req: ShelfRequest
    /// The first title takes focus as the page opens.
    @State private var first: String? = "shelf"
    var body: some View {
        let _ = Perf.hit("ShelfView") // PERF
        let items = model.mediaRows(req.kind).first { $0.id == req.row }?.items ?? []
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 40) {
                    HStack(alignment: .firstTextBaseline, spacing: 24) {
                        Text(req.title).font(.lumenSerif(Theme.Size.page)).lineLimit(1)
                        Text(Catalog.number(items.count)).font(.system(size: Theme.Size.body).monospacedDigit()).foregroundStyle(Theme.faint)
                    }
                    .padding(.horizontal, Theme.gutter)
                    if items.isEmpty { EmptyState(icon: "tray", title: "Nothing here yet", message: "") }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(Theme.tileW), spacing: 36), count: 6), alignment: .leading, spacing: 64) {
                        ForEach(Array(items.enumerated()), id: \.element.key) { i, x in PosterTile(item: x, jump: i == 0 ? ($first, "shelf") : nil) }
                    }
                    .padding(.horizontal, Theme.gutter)
                }
                // The heading starts 144 down (96px on the web's TV page), clear of the safe area.
                .padding(.top, 144).padding(.bottom, 80)
            }
            .ignoresSafeArea()
        }
        .onExitCommand { router.closeTop() }
    }
}

extension MediaHeroBody {
    func takeBack(_ t: String?) {
        let mine = Self.token(item.kind)
        if t == mine { router.handBack(mine) { focus = 0 } }
    }
}

struct MediaHero: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let item: MediaItem
    let kicker: String
    var body: some View { MediaHeroBody(item: item, kicker: kicker, meta: model.meta(item)) }
}

struct MediaHeroBody: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let item: MediaItem
    let kicker: String
    @ObservedObject var meta: ItemMeta
    @FocusState private var focus: Int?
    @Environment(\.billboard) private var board
    /// Play's name for Router.restore: Menu in a row of this page hands focus back here.
    static func token(_ kind: MediaKind) -> String { kind == .movie ? "top:films" : "top:series" }
    var body: some View {
        let _ = Perf.hit("MediaHeroBody") // PERF
        ZStack(alignment: .bottomLeading) {
            ZStack {
                // No backdrop: a glow in the title's own hue (.sf-bd.fallback in styles.css), where it was a black void.
                EllipticalGradient(stops: [.init(color: LogoTint.hsl(Double(Catalog.hue(item.name)), 0.45, 0.32), location: 0), .init(color: Theme.bg, location: 0.75)],
                                   center: UnitPoint(x: 0.7, y: 0.3), startRadiusFraction: 0, endRadiusFraction: 0.85)
                RemoteImage(model.backdropURL(item)).id(item.key)
            }
            .frame(height: 820).clipped()
                .overlay(LinearGradient(stops: [.init(color: Theme.bg.opacity(0.95), location: 0), .init(color: Theme.bg.opacity(0.5), location: 0.45), .init(color: .clear, location: 0.8)], startPoint: .leading, endPoint: .trailing))
                .overlay(LinearGradient(colors: [.clear, Theme.bg], startPoint: .center, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 18) {
                Text(kicker).font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text2)
                TitleArt(item: item, meta: meta)
                MetaLine(item: item, meta: meta)
                Text(meta.t?.overview.isEmpty == false ? meta.t!.overview : item.plot).font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text2).lineLimit(1).frame(maxWidth: 860, alignment: .leading)
                HStack(spacing: 24) {
                    Button { router.play(item, model: model) } label: { PlayLabel(item: item) }
                        .buttonStyle(.lamp(.primary))
                        .returnsFocus()
                        .focused($focus, equals: 0)
                    Button { router.detail = item } label: { Label("More info", systemImage: "info.circle") }.buttonStyle(.lamp()).returnsFocus()
                        .focused($focus, equals: 1)
                    Button { model.toggleMyList(item) } label: { Image(systemName: model.inMyList(item.key) ? "checkmark" : "plus") }
                        .buttonStyle(.lamp(round: true))
                        .accessibilityLabel(model.inMyList(item.key) ? "Remove from My List" : "Add to My List")
                        .focused($focus, equals: 2)
                }
                // The row spans the screen and is a place focus can move into from anywhere above or below, and it
                // starts on its first button: Down from any tab lands on Play, never past the hero on the search field.
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
                .defaultFocus($focus, 0, priority: router.restore == nil ? .userInitiated : .automatic) // a page that just closed hands focus back to its own button first
                .padding(.top, 8)
            }
            .padding(.horizontal, Theme.gutter).padding(.bottom, 50)
        }
        .frame(height: 820)
        .focusSection()
        // With focus on its buttons the billboard is down and the page at its top.
        .onChange(of: focus) { _, f in if f != nil { board?.leave() } }
        .onChange(of: router.restore) { _, t in takeBack(t) }
        // Menu in a row far down the page asks for Play before the hero is back on screen: it answers as it arrives.
        .onAppear { takeBack(router.restore) }
        .task(id: item.key) { await model.lookup(item, prio: true); async let a: () = model.loadLogo(item); async let b: () = model.loadFull(item); _ = await (a, b) }
    }
}
