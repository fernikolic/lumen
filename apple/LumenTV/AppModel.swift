import SwiftUI
import LumenCore

enum LoadState: Equatable, Sendable { case idle, loading, ready, failed(String) }

struct Library: Sendable {
    var state: LoadState = .idle
    var items: [MediaItem] = []
    var categories: [String] = []
    var byCategory: [String: [MediaItem]] = [:]
    var byKey: [String: MediaItem] = [:]
}

/// TMDB answers for one title, filled as they arrive (the `_t`, `_full`, `_logo`, `_credits`, `_trailer` caches in media.js).
@MainActor
final class ItemMeta: ObservableObject {
    @Published var t: TMDBSummary?
    @Published var looked = false
    @Published var full: TMDBFull?
    @Published var logo: String?
    @Published var credits: (cast: [TMDBRules.Person], crew: [TMDBRules.Person])?
    @Published var trailer: String?
    /// More like this: nil until TMDB has been asked, then the titles (none when fewer than four are in the library).
    @Published var more: [MediaItem]?
    var trend = false
}

struct Toast: Identifiable, Equatable {
    enum Kind { case plain, ok, star, error }
    let id = UUID()
    var text: String
    var kind: Kind = .plain
}

/// What the whole app shares. Same document and rules as the web app (see CLAUDE.md, PARITY.md).
@MainActor
final class AppModel: ObservableObject {
    /// The store. Every change goes through mutate(), which tells the views unless it is asked to keep quiet.
    private(set) var db: LumenDB
    @Published var pid: String?
    @Published var films = Library()
    @Published var series = Library()
    @Published var picks: [Spotlight.Pick] = []
    @Published var shelfKeys: [MediaKind: [String: [String]]] = [:]
    /// Toasts live in their own object: a toast used to redraw the whole app twice (in and out).
    let toastCenter = ToastCenter()
    // Rows rebuilt only when what they're made of changes (they were rebuilt on every redraw, from the full library).
    private var rowsMemo: [MediaKind: (String, [MediaRow])] = [:]
    private var layoutMemo: [MediaKind: (String, MediaLayout)] = [:]
    private var rowsBuilding: [MediaKind: String] = [:]
    private var homeMemo: (String, [Spotlight.Row])?
    private(set) var metaVersion = 0
    @Published var showPicker = false
    /// When the app started: the picker's first showing waits for the launch to clear before it opens out.
    let born = Date()
    let intro: IntroLearner
    let live = LiveModel()
    private(set) var tmdb: TMDB?
    private var meta: [String: ItemMeta] = [:]
    private var lookups: [String: Task<Void, Never>] = [:]
    private var seriesCache: [String: SeriesInfo] = [:]
    private var saveTask: Task<Void, Never>?
    /// Debug builds, `-lumenEmpty 1`: a run with no source, to see the first-run screens. It starts empty,
    /// lives in memory and saves nothing; the saved store is neither read nor written.
    private static let scratch: Bool = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "lumenEmpty") != nil
        #else
        return false
        #endif
    }()
    private static let dbKey = scratch ? "lumen.db.scratch" : "lumen.db"
    let awards: Awards? = Bundle.main.url(forResource: "awards", withExtension: "json").flatMap { try? JSONDecoder().decode(Awards.self, from: Data(contentsOf: $0)) }
    static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]

    init() {
        let tInit = CACurrentMediaTime() // PERF
        defer { NSLog("Lumen init %.0f ms", (CACurrentMediaTime() - tInit) * 1000) } // PERF
        let d = UserDefaults.standard
        // A scratch run starts empty every time: no saved store, no seed, no older login.
        if Self.scratch { d.removeObject(forKey: Self.dbKey) }
        var db = d.data(forKey: Self.dbKey).flatMap { try? JSONDecoder().decode(LumenDB.self, from: $0) }
            ?? (Self.scratch ? nil : Self.devSeed()) ?? LumenDB.fresh()
        // `-lumenEmpty tmdb`: the same empty run, carrying the seed's TMDB key and nothing else, so a stand-in provider
        // (tools/fake-provider.mjs) shows posters and scores without the owner's source being read.
        if Self.scratch, d.string(forKey: "lumenEmpty") == "tmdb", let seed = Self.devSeed() { db.house.tmdbKey = seed.house.tmdbKey }
        // Older TV builds kept a single login under "source".
        if !Self.scratch, db.house.sources.isEmpty, let data = d.data(forKey: "source"), let s = try? JSONDecoder().decode(XtreamSource.self, from: data) {
            db.house.sources = [SourceRec(s)]; db.house.active = s.id
        }
        if db.profiles.isEmpty { let f = LumenDB.fresh(); db.profiles = f.profiles; db.data = f.data }
        self.db = db
        intro = IntroLearner(marks: db.house.intros ?? [:])
        intro.onChange = { [weak self] m in self?.mutate { $0.house.intros = m } }
        makeTMDB()
        // Launch rule: one profile without a PIN goes straight in; otherwise "Who's watching?".
        if db.profiles.count == 1, db.profiles[0].pin == nil { pid = db.profiles[0].id } else { showPicker = true }
        live.model = self
        URLCache.shared = URLCache(memoryCapacity: 80 << 20, diskCapacity: 600 << 20)
        #if DEBUG
        // `-lumenEmpty tmdb -lumenServer http://127.0.0.1:8765`: the empty run signs in to a stand-in provider
        // (tools/fake-provider.mjs) at launch, so every screen can be looked at with no real provider involved.
        if Self.scratch, let server = d.string(forKey: "lumenServer") {
            Task { @MainActor in _ = await self.signIn(server: server, username: "u", password: "p", name: "Stand-in") }
        }
        #endif
    }

    /// A private install starts from the desktop app's data/lumen.json (apple/tools/dev-source.py), like the
    /// Android personal flavor. The file is gitignored and never part of anything uploaded.
    private static func devSeed() -> LumenDB? {
        guard let url = Bundle.main.url(forResource: "DevSource", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LumenDB.self, from: data)
    }

    // MARK: store

    /// `quiet`: kept and written to disk, with no view told. For the player's save every five seconds, which
    /// nothing on screen shows (the pages under the player would each be drawn again for it).
    func mutate(quiet: Bool = false, _ f: (inout LumenDB) -> Void) {
        if !quiet { objectWillChange.send() }
        f(&db)
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard let self, !Task.isCancelled, !Self.scratch else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(self.db), forKey: Self.dbKey)
        }
    }
    /// Written now, where a change is waiting its 350 ms: the app is leaving the screen.
    func flush() {
        guard let t = saveTask, !t.isCancelled else { return }
        t.cancel(); saveTask = nil
        if !Self.scratch { UserDefaults.standard.set(try? JSONEncoder().encode(db), forKey: Self.dbKey) }
    }
    var profile: Profile? { db.profiles.first { $0.id == pid } }
    var data: ProfileData { pid.flatMap { db.data[$0] } ?? ProfileData() }
    func mutateProfile(quiet: Bool = false, _ f: (inout ProfileData) -> Void) {
        guard let pid else { return }
        mutate(quiet: quiet) { var d = $0.data[pid] ?? ProfileData(); f(&d); $0.data[pid] = d }
    }

    var source: XtreamSource? { db.activeSource }
    /// The source in use, Xtream or M3U playlist (films and series need Xtream).
    var rec: SourceRec? { db.activeRec }
    var hasSource: Bool { db.activeRec != nil }
    // MARK: subtitles (subs.js)

    /// OpenSubtitles key: a private install reads it from DevSource.json each launch (lumen.config.json on the laptop),
    /// like the Android personal flavor. Without it, search says it isn't included, as on Android.
    lazy var subsClient: Subs.Client? = {
        guard let url = Bundle.main.url(forResource: "DevSource", withExtension: "json"), let d = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let k = (o["openSubtitlesKey"] as? String)?.trimmingCharacters(in: .whitespaces), !k.isEmpty else { return nil }
        return Subs.Client(key: k, cacheDir: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("subs"))
    }()
    var subPrefs: SubPrefs { data.prefs?.subs ?? SubPrefs() }
    func setSubPrefs(_ f: (inout SubPrefs) -> Void) {
        mutateProfile { d in var p = d.prefs ?? Prefs(); var x = p.subs ?? SubPrefs(); f(&x); p.subs = x; d.prefs = p }
    }
    /// subQuery(): the film or episode, by its TMDB id when Lumen knows it.
    func subQuery(movie: MediaItem?, episode: Episode?) async -> (Subs.Query, String)? {
        if let e = episode {
            var id: Int?
            if let show = item(e.seriesKey) { await lookup(show); id = meta(show).t?.id }
            return (.episode(tmdb: id, query: e.seriesName, season: e.season, episode: e.num), "\(e.seriesName) S\(e.season):E\(e.num)")
        }
        guard let m = movie else { return nil }
        await lookup(m)
        return (.movie(tmdb: meta(m).t?.id, query: m.name, year: m.year), m.name)
    }

    var hasTmdb: Bool { !(db.house.tmdbKey ?? "").isEmpty }
    var audioLang: String {
        get { data.prefs?.audioLang ?? "" }
        set { mutateProfile { var p = $0.prefs ?? Prefs(); p.audioLang = newValue; $0.prefs = p } }
    }

    func toast(_ text: String, _ kind: Toast.Kind = .plain) {
        let t = Toast(text: text, kind: kind)
        let c = toastCenter
        c.toasts.append(t); if c.toasts.count > 3 { c.toasts.removeFirst() }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: kind == .error ? 4_200_000_000 : 2_200_000_000)
            c.toasts.removeAll { $0.id == t.id }
        }
    }

    // MARK: profiles

    func enter(_ p: Profile) {
        let switching = pid != nil && pid != p.id
        pid = p.id; showPicker = false
        if !Self.scratch { UserDefaults.standard.set(p.id, forKey: "lumen:profile") }
        if switching { toast("Switched to \(p.name)") }
    }
    func saveProfile(id: String?, name: String, hue: Int, pinHash: String?) {
        if let id {
            mutate { db in if let i = db.profiles.firstIndex(where: { $0.id == id }) { db.profiles[i].name = name; db.profiles[i].hue = hue; db.profiles[i].pin = pinHash } }
            toast("Profile saved", .ok)
        } else {
            let p = Profile(id: Profiles.uid(), name: name, hue: hue, pin: pinHash)
            mutate { $0.profiles.append(p); $0.data[p.id] = ProfileData() }
            toast("Added \(name)", .ok)
        }
    }
    func deleteProfile(_ id: String) {
        mutate { $0.profiles.removeAll { $0.id == id }; $0.data[id] = nil }
        if pid == id { pid = nil; showPicker = true }
    }

    // MARK: sources

    func signIn(server: String, username: String, password: String, name: String = "") async -> String? {
        var s = server.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return "Enter the server address your provider gave you" }
        if username.isEmpty || password.isEmpty { return "Enter your username and password" }
        if s.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) == nil { s = "http://" + s }
        s = s.replacingOccurrences(of: #"/(player_api|get|xmltv|panel_api)\.php$"#, with: "", options: [.regularExpression, .caseInsensitive])
        while s.hasSuffix("/") { s.removeLast() }
        let src = XtreamSource(id: Profiles.uid(), name: name.isEmpty ? (URL(string: s)?.host ?? "Provider") : name, server: s, username: username, password: password)
        if let err = await XtreamClient(src).authenticate() { return err }
        mutate { $0.house.sources.append(SourceRec(src)); $0.house.active = src.id }
        resetLibraries(); reload()
        toast("Connected", .ok)
        return nil
    }
    /// Playlist link (app.js m3u tab): a get.php link with a login is tried as Xtream first, then as a playlist.
    func signInM3U(url raw: String, name: String = "") async -> String? {
        var url = raw.trimmingCharacters(in: .whitespaces)
        if url.isEmpty { return "Paste your playlist URL" }
        if url.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) == nil { url = "http://" + url }
        guard let u = URL(string: url) else { return "Paste your playlist URL" }
        let label = name.isEmpty ? (u.host ?? "Playlist") : name
        if let c = URLComponents(string: url), c.path.range(of: #"/(get|player_api)\.php$"#, options: [.regularExpression, .caseInsensitive]) != nil,
           let user = c.queryItems?.first(where: { $0.name == "username" })?.value, let pass = c.queryItems?.first(where: { $0.name == "password" })?.value {
            var base = c; base.query = nil; base.path = base.path.replacingOccurrences(of: #"/(get|player_api)\.php$"#, with: "", options: [.regularExpression, .caseInsensitive])
            if await signIn(server: base.string ?? url, username: user, password: pass, name: label) == nil { return nil }
        }
        let id = Profiles.uid()
        do {
            let n = try M3U.parse(try await M3U.fetch(u), sourceId: id).channels.count
            mutate { $0.house.sources.append(SourceRec(m3u: url, id: id, name: label)); $0.house.active = id }
            resetLibraries(); reload()
            toast("Connected · \(Catalog.number(n)) channels", .ok)
            return nil
        } catch { return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    }
    /// "Try with demo channels", the link under Connect: the built-in playlist becomes a source named "Demo
    /// channels" and Home opens on it. Nothing is fetched to add it. One that is already there is used again.
    func signInDemo() -> String? {
        if let have = db.house.sources.first(where: { Demo.isDemo($0) }) { use(have.id); return nil }
        let id = Profiles.uid()
        guard let n = try? M3U.parse(Demo.m3u, sourceId: id).channels.count else { return "The demo playlist could not be read" }
        mutate { $0.house.sources.append(SourceRec(m3u: Demo.url, id: id, name: Demo.name)); $0.house.active = id }
        resetLibraries(); reload()
        toast("Connected · \(Catalog.number(n)) channels", .ok)
        return nil
    }
    func use(_ id: String) { mutate { $0.house.active = id }; resetLibraries(); reload() }
    func removeSource(_ id: String) {
        mutate { db in db.house.sources.removeAll { $0.id == id }; if db.house.active == id { db.house.active = db.house.sources.first?.id } }
        resetLibraries(); reload()
    }
    func refresh() { resetLibraries(); reload() }
    /// Bumped on every reset; a load or build that started before it drops its result (as LiveModel does).
    private var libGen = 0
    private func resetLibraries() {
        libGen += 1
        films = Library(); series = Library(); seriesCache = [:]; picks = []; shelfKeys = [:]
        // The spotlight and shelves are built once per source: without this they stayed empty until the app
        // was relaunched after Refresh, a source switch, a new source or Reset.
        built = false; spotlightBuilt = false
        rowsMemo = [:]; rowsBuilding = [:]; homeMemo = nil; layoutMemo = [:]; libIndex = nil
        live.reset()
    }
    /// The page in front only asks for its data when it appears, so a refresh from Settings asks here.
    private func reload() { loadAll(); live.load() }
    func reset() {
        UserDefaults.standard.removeObject(forKey: Self.dbKey)
        UserDefaults.standard.removeObject(forKey: "source")
        objectWillChange.send()
        db = LumenDB.fresh(); pid = db.profiles[0].id
        resetLibraries()
    }

    // MARK: TMDB key

    private func makeTMDB() {
        let k = db.house.tmdbKey ?? ""
        tmdb = k.isEmpty ? nil : TMDB(key: k, cacheDir: Self.caches.appendingPathComponent("tmdb"))
    }
    /// Settings: empty removes; else check with /configuration.
    func setTmdbKey(_ key: String) async -> String {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if k.isEmpty { mutate { $0.house.tmdbKey = "" }; makeTMDB(); return "Removed." }
        if let e = await TMDB.validate(k) { return e.errorDescription ?? "Could not reach TMDB." }
        mutate { $0.house.tmdbKey = k }
        makeTMDB(); meta = [:]; lookups = [:]
        toast("TMDB connected", .ok)
        return "Connected. Posters and ratings load as you browse."
    }

    // MARK: libraries

    func library(_ kind: MediaKind) -> Library { kind == .movie ? films : series }
    func item(_ key: String) -> MediaItem? { films.byKey[key] ?? series.byKey[key] }

    func load(_ kind: MediaKind) {
        guard let src = source else { return }
        let cur = library(kind)
        if cur.state == .loading || cur.state == .ready { return }
        set(kind, Library(state: .loading))
        let gen = libGen
        Task {
            do {
                let r = try await XtreamClient(src).library(kind)
                guard gen == libGen else { return }
                perfTime("library \(kind) \(r.items.count)") { // PERF
                var by: [String: [MediaItem]] = [:]
                for x in r.items { by[x.category, default: []].append(x) }
                set(kind, Library(state: .ready, items: r.items, categories: r.categories, byCategory: by,
                                  byKey: Dictionary(r.items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })))
                } // PERF
                libraryReady()
            } catch {
                guard gen == libGen else { return }
                set(kind, Library(state: .failed(LoadFailure.message(error))))
            }
        }
    }
    func refreshLibrary(_ kind: MediaKind) { set(kind, Library()); load(kind) }
    private func set(_ kind: MediaKind, _ l: Library) { if kind == .movie { films = l } else { series = l } }
    func loadAll() { load(.movie); load(.series) }

    private var built = false
    /// The spotlight has been picked for this source (Home shows its skeleton until then, and not after).
    @Published private(set) var spotlightBuilt = false
    private func libraryReady() {
        guard films.state == .ready, series.state == .ready, !built else { return }
        built = true
        let gen = libGen
        Task { await buildSpotlight(); if gen == libGen { spotlightBuilt = true } }
        Task { await buildShelves() }
    }

    func seriesInfo(_ item: MediaItem) async throws -> SeriesInfo {
        if let s = seriesCache[item.key] { return s }
        guard let src = source else { throw XtreamError.badResponse }
        let s = try await XtreamClient(src).seriesInfo(item)
        seriesCache[item.key] = s
        return s
    }
    func cachedSeries(_ key: String) -> SeriesInfo? { seriesCache[key] }

    // MARK: per-title TMDB

    func meta(_ item: MediaItem) -> ItemMeta {
        if let m = meta[item.key] { return m }
        let m = ItemMeta(); meta[item.key] = m; return m
    }
    /// tmdbFor(): one lookup per title, memoised.
    func lookup(_ item: MediaItem, prio: Bool = false) async {
        let m = meta(item)
        if m.looked { return }
        if let t = lookups[item.key] { await t.value; return }
        guard let tmdb else { m.looked = true; return }
        let task = Task { @MainActor in
            let r = await tmdb.match(item, prio: prio)
            m.t = r; m.looked = true; self.metaVersion += 1
        }
        lookups[item.key] = task
        await task.value
    }
    func loadLogo(_ item: MediaItem) async {
        let m = meta(item)
        if m.logo != nil { return }
        await lookup(item, prio: true)
        guard let t = m.t, let tmdb else { m.logo = ""; return }
        m.logo = await tmdb.logo(t)
    }
    func loadFull(_ item: MediaItem) async {
        let m = meta(item)
        if m.full != nil { return }
        await lookup(item, prio: true)
        guard let t = m.t, let tmdb, let f = await tmdb.full(t) else { return }
        m.full = f
        if m.credits == nil, let c = item.kind == .series ? f.aggregateCredits : f.credits {
            m.credits = TMDBRules.credits(c, tv: item.kind == .series)
        }
    }
    /// Both libraries by TMDB id and by title, built once per source (libIndex in shelves.js).
    private var libIndex: LibIndex?
    /// loadMore(): TMDB's recommendations for the title (then its similar list), kept to what the library has.
    func loadMore(_ item: MediaItem) async {
        let m = meta(item)
        if m.more != nil { return }
        await lookup(item, prio: true)
        guard let t = m.t, let tmdb, films.state == .ready, series.state == .ready else { return }
        let all = films.items + series.items
        let idx: LibIndex
        if let i = libIndex { idx = i } else { idx = await Task.detached(priority: .userInitiated) { LibIndex(all) }.value; libIndex = idx }
        let list = await tmdb.moreLike(t, itemKey: item.key, index: idx)
        if m.more == nil { m.more = list }
    }
    func loadTrailer(_ item: MediaItem, provider: String = "") async -> String {
        let m = meta(item)
        if let t = m.trailer { return t }
        await lookup(item, prio: true)
        if TMDBRules.isYouTubeKey(provider.trimmingCharacters(in: .whitespaces)) { m.trailer = provider.trimmingCharacters(in: .whitespaces); return m.trailer! }
        guard let t = m.t, let tmdb else { m.trailer = ""; return "" }
        let k = await tmdb.trailer(t, provider: provider)
        m.trailer = k
        return k
    }

    /// posterFor(): the profile's cover pick, then Lumen's own pick (CuratedCovers, from public/covers.json), then TMDB, then the provider.
    func posterURL(_ item: MediaItem, _ size: TMDBImageSize = .w342) -> URL? {
        let m = meta[item.key]
        if let c = data.covers?[item.key], !c.isEmpty {
            if c == "provider" { return URL(string: item.poster) }
            if c.hasPrefix("http") { return URL(string: c) }
            return tmdbImage(c, size)
        }
        if let t = m?.t, let p = CuratedCovers.poster(type: t.type, id: t.id) { return tmdbImage(p, size) }
        if let p = m?.t?.poster { return tmdbImage(p, size) }
        return item.poster.isEmpty ? nil : URL(string: item.poster)
    }
    /// The addresses a poster tile tries, in order: the cover chosen or curated for the title, TMDB's, the provider's.
    func posterChain(_ item: MediaItem, _ size: TMDBImageSize = .w342) -> [URL?] {
        [posterURL(item, size), tmdbImage(meta[item.key]?.t?.poster, .w342), URL(string: item.poster)]
    }
    /// The picture the title's poster tile has up, when one has loaded.
    func posterShown(_ item: MediaItem) -> UIImage? {
        posterChain(item).lazy.compactMap { $0.flatMap { ImageCache.shared.cached($0) } }.first
    }
    func backdropURL(_ item: MediaItem) -> URL? {
        if let b = meta[item.key]?.t?.backdrop { return tmdbImage(b, .w1280) }
        return item.backdrop.isEmpty ? nil : URL(string: item.backdrop)
    }
    /// The best-known film of a set: the one with the most TMDB votes among those TMDB has answered for, the
    /// first of the list when none has (collHTML and bbCollHTML sort by votes and take the first).
    func mostVoted(_ items: [MediaItem], backdrop: Bool = false) -> MediaItem? {
        var best: MediaItem?, votes = -1
        for x in items {
            if backdrop, backdropURL(x) == nil { continue }
            let v = meta[x.key]?.t?.votes ?? 0
            if v > votes { best = x; votes = v }
        }
        return best
    }
    func setCover(_ item: MediaItem, _ value: String) {
        mutateProfile { var c = $0.covers ?? [:]; c[item.key] = value.isEmpty ? nil : value; $0.covers = c }
        toast("Cover updated", .ok)
    }

    // MARK: My List and playlists

    var myList: [String] { data.mlist ?? [] }
    func inMyList(_ key: String) -> Bool { myList.contains(key) }
    func toggleMyList(_ item: MediaItem) {
        let on = inMyList(item.key)
        mutateProfile { var l = $0.mlist ?? []; if on { l.removeAll { $0 == item.key } } else { l.insert(item.key, at: 0) }; $0.mlist = l }
        toast(on ? "Removed \(item.name) from My List" : "Added \(item.name) to My List", on ? .plain : .ok)
    }
    var playlists: [Playlist] { data.playlists ?? [] }
    func togglePlaylist(_ id: String, key: String) {
        guard let pl = playlists.first(where: { $0.id == id }) else { return }
        let on = pl.keys.contains(key)
        mutateProfile { d in
            var ls = d.playlists ?? []
            if let i = ls.firstIndex(where: { $0.id == id }) { if on { ls[i].keys.removeAll { $0 == key } } else { ls[i].keys.append(key) } }
            d.playlists = ls
        }
        toast(on ? "Removed from \(pl.name)" : "Added to \(pl.name)", on ? .plain : .ok)
    }
    @discardableResult
    func newPlaylist(_ name: String, with key: String?) -> Playlist {
        let pl = Playlist(id: Profiles.uid(), name: String(name.prefix(40)), keys: key.map { [$0] } ?? [])
        mutateProfile { $0.playlists = ($0.playlists ?? []) + [pl] }
        toast(key == nil ? "Created \(pl.name)" : "Added to \(pl.name)", .ok)
        return pl
    }
    func renamePlaylist(_ id: String, _ name: String) {
        mutateProfile { d in var ls = d.playlists ?? []; if let i = ls.firstIndex(where: { $0.id == id }) { ls[i].name = String(name.prefix(40)) }; d.playlists = ls }
    }
    func deletePlaylist(_ id: String) {
        let n = playlists.first { $0.id == id }?.name ?? ""
        mutateProfile { $0.playlists = ($0.playlists ?? []).filter { $0.id != id } }
        toast("Deleted \(n)")
    }

    // MARK: watch history (progressAll, saveProgress, continueList and forgetProgress in media.js; rules in Watch)

    /// Where this profile is in a film or a series, if anywhere.
    func progress(_ item: MediaItem) -> WatchEntry? { data.progress?[item.key] }
    func progress(_ key: String) -> WatchEntry? { data.progress?[key] }
    /// How far into one episode this profile got (the bar on its row).
    func episodeMark(_ key: String) -> EpisodeMark? { data.eps?[key] }
    /// The player says where it is. `quiet` for the save every five seconds; a pause, the end of a seek and the
    /// player closing say it aloud, so Continue watching and the Resume labels are right when the page is back.
    func saveProgress(_ p: Watch.Playing, t: Double, d: Double, quiet: Bool) {
        mutateProfile(quiet: quiet) { data in
            var pr = data.progress ?? [:], eps = data.eps ?? [:]
            Watch.save(p, t: t, d: d, now: Date().timeIntervalSince1970 * 1000, progress: &pr, eps: &eps)
            data.progress = pr; data.eps = eps
        }
    }
    /// "Remove from Continue watching" in a title's menu.
    func forgetProgress(_ item: MediaItem) {
        guard progress(item) != nil else { return }
        mutateProfile { $0.progress?[item.key] = nil }
        toast("Removed from Continue watching")
    }
    /// Continue watching: one kind for Films and for Series, both for Home (twenty at most), most recent first.
    func continuing(_ kind: MediaKind?) -> [(item: MediaItem, entry: WatchEntry)] {
        guard let pr = data.progress, !pr.isEmpty else { return [] }
        return Watch.continuing(pr, kind: kind) { item($0) != nil }.compactMap { x in item(x.key).map { ($0, x.entry) } }
    }

    // MARK: spotlight (Home)

    private struct SpotCache: Codable { var src: String; var at: Date; var items: [Spotlight.Pick] }
    private var spotFile: URL { Self.caches.appendingPathComponent("spot.json") }

    func buildSpotlight() async {
        guard let src = source else { return }
        let gen = libGen
        if let d = try? Data(contentsOf: spotFile), let c = try? JSONDecoder().decode(SpotCache.self, from: d),
           c.src == src.id, Date().timeIntervalSince(c.at) <= Spotlight.keepFor {
            let ok = c.items.filter { item($0.key) != nil }
            for p in ok { if let x = item(p.key) { let m = meta(x); if m.t == nil, let t = p.t { m.t = t; m.looked = true }; if let l = p.logo { m.logo = l }; m.trend = p.trend } }
            picks = ok
            if Date().timeIntervalSince(c.at) < Spotlight.freshFor { return }
        }
        let idx = LibIndex(films.items + series.items)
        var out: [Spotlight.Pick] = []
        if let tmdb {
            for (x, t) in Spotlight.trending(await tmdb.trending(), index: idx) {
                let m = meta(x)
                if m.t == nil { m.t = t; m.looked = true }
                m.trend = true
                out.append(.init(key: x.key, t: m.t, logo: m.logo, trend: true))
            }
        }
        if out.count < 12 {
            let fresh = (films.items + series.items).filter { $0.added > 0 }.sorted { $0.added > $1.added }.prefix(80)
            var seen = Set(out.map(\.key)), titles = Set(out.compactMap { item($0.key).map { Catalog.titleKey($0.name) } })
            for chunk in stride(from: 0, to: fresh.count, by: 12) where out.count < 20 {
                let batch = Array(fresh[fresh.index(fresh.startIndex, offsetBy: chunk)..<fresh.index(fresh.startIndex, offsetBy: min(chunk + 12, fresh.count))])
                await withTaskGroup(of: Void.self) { g in for x in batch { g.addTask { await self.lookup(x, prio: true) } } }
                for x in batch where out.count < 20 && !seen.contains(x.key) && !titles.contains(Catalog.titleKey(x.name)) {
                    if Spotlight.freshOK(x, meta(x).t, hasTmdb: hasTmdb) {
                        seen.insert(x.key); titles.insert(Catalog.titleKey(x.name))
                        out.append(.init(key: x.key, t: meta(x).t, logo: meta(x).logo, trend: false))
                    }
                }
            }
        }
        // The source changed while this was being picked: these belong to the old one.
        guard gen == libGen else { return }
        if !out.isEmpty || picks.isEmpty { picks = out }
        // Logos for the first slides, then save.
        for p in Spotlight.slides(picks) { if let x = item(p.key) { await loadLogo(x) } }
        guard gen == libGen else { return }
        let save = picks.prefix(20).map { p in Spotlight.Pick(key: p.key, t: item(p.key).flatMap { meta($0).t } ?? p.t, logo: item(p.key).flatMap { meta($0).logo }, trend: p.trend) }
        try? JSONEncoder().encode(SpotCache(src: src.id, at: Date(), items: Array(save))).write(to: spotFile)
    }

    var homeRows: [Spotlight.Row] {
        // The Films page's curated shelves: two of them stand on Home, a different pair each day.
        let shelves = mediaRows(.movie).filter { $0.id.hasPrefix("sh:") }
        let key = "\(picks.map(\.key).joined(separator: ","))|\(films.items.count)|\(series.items.count)|\(metaVersion)|\(Int(Date().timeIntervalSince1970 / 3600))|\(shelves.map { "\($0.id):\($0.items.count)" }.joined(separator: ","))"
        if let h = homeMemo, h.0 == key { return h.1 }
        var m: [String: TMDBSummary] = [:]
        for (k, v) in meta { if let t = v.t { m[k] = t } }
        let sh = shelves.map { Spotlight.Shelf(id: $0.id, title: $0.title, keys: $0.items.map(\.key)) }
        let rows = perfTime("homeRows") { Spotlight.homeRows(picks: picks, films: films.items, series: series.items, meta: m, shelves: sh) } // PERF
        homeMemo = (key, rows)
        return rows
    }

    // MARK: curated shelves

    private struct ShelfCache: Codable { var v: Int; var src: String; var at: Date; var aw: String; var ids: [String: [String]] }
    private func shelfFile(_ k: MediaKind) -> URL { Self.caches.appendingPathComponent("shelves.\(k.rawValue).json") }

    func buildShelves() async {
        guard let src = source else { return }
        let gen = libGen
        let idx = LibIndex(films.items + series.items)
        for k in [MediaKind.movie, .series] {
            if let d = try? Data(contentsOf: shelfFile(k)), let c = try? JSONDecoder().decode(ShelfCache.self, from: d),
               c.v == Shelves.version, c.src == src.id {
                shelfKeys[k] = c.ids
                if Date().timeIntervalSince(c.at) < Shelves.ttl, c.aw == awards?.updated { continue }
            }
            let ids = await Shelves.build(k, index: idx, awards: awards, tmdb: tmdb)
            guard gen == libGen else { return }
            shelfKeys[k] = ids
            try? JSONEncoder().encode(ShelfCache(v: Shelves.version, src: src.id, at: Date(), aw: awards?.updated ?? "", ids: ids)).write(to: shelfFile(k))
        }
    }

    struct MediaRow: Identifiable, Sendable { var id: String; var title: String; var items: [MediaItem]; var ranked = false }

    /// buildMediaRows(kind): My List, Recently added, shelves, provider categories.
    func mediaRows(_ kind: MediaKind) -> [MediaRow] {
        let lib = library(kind)
        let sk = shelfKeys[kind]
        let key = "\(lib.items.count)|\(lib.categories.count)|\(myList.joined(separator: ","))|\(sk?.count ?? -1)|\(sk?.values.reduce(0) { $0 + $1.count } ?? 0)"
        if let r = rowsMemo[kind], r.0 == key { return r.1 }
        // Built off the main thread (200+ ms on the TV); the page keeps the last rows until the new ones land.
        if rowsBuilding[kind] != key {
            rowsBuilding[kind] = key
            let mine = myList, sk2 = sk ?? [:]
            Task {
                let rows = await Task.detached(priority: .userInitiated) { Self.buildRows(kind, lib, mine: mine, shelfKeys: sk2) }.value
                guard rowsBuilding[kind] == key else { return }
                rowsMemo[kind] = (key, rows)
                objectWillChange.send()
            }
        }
        return rowsMemo[kind]?.1 ?? []
    }

    /// What the Films or the Series page carries, and what Browse lists (pageRows and shelfIndexHTML in media.js;
    /// the rules are PageRows'). `rows`: fourteen at most, in order, the Collections row among them as a row with
    /// the id "collections" and no titles of its own. `collections`: its tiles. `browse`: every row there is,
    /// under Browse's headings.
    struct MediaLayout: Sendable {
        var rows: [MediaRow] = []
        var collections: [MediaRow] = []
        var browse: [(title: String, rows: [MediaRow])] = []
    }
    /// `continuing`: Continue watching leads the page and takes one of its fourteen places.
    func mediaLayout(_ kind: MediaKind, continuing: Bool) -> MediaLayout {
        let all = mediaRows(kind)
        // The two shelves of places and eras change with the day.
        let key = "\(rowsMemo[kind]?.0 ?? "")|\(continuing)|\(Int(Date().timeIntervalSince1970 / 86400))"
        if let m = layoutMemo[kind], m.0 == key { return m.1 }
        let by = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let filed = all.map { PageRows.Row(id: $0.id, label: $0.title, count: $0.items.count) }
        let page = PageRows.page(filed, continuing: continuing)
        let layout = MediaLayout(
            rows: page.rows.compactMap { $0 == "collections" ? MediaRow(id: "collections", title: "Collections", items: []) : by[$0] },
            collections: page.collections.compactMap { by[$0] },
            browse: PageRows.browse(filed).map { g in (g.title, g.rows.compactMap { by[$0.id] }) })
        layoutMemo[kind] = (key, layout)
        return layout
    }
    nonisolated private static func buildRows(_ kind: MediaKind, _ lib: Library, mine myList: [String], shelfKeys sk: [String: [String]]) -> [MediaRow] {
        var rows: [MediaRow] = []
        let mine = myList.compactMap { lib.byKey[$0] }
        if !mine.isEmpty { rows.append(MediaRow(id: "mine", title: "My List", items: mine)) }
        let recent = Array(lib.items.filter { $0.added > 0 }.sorted { $0.added > $1.added }.prefix(40))
        if recent.count > 4 { rows.append(MediaRow(id: "new", title: "Recently added", items: recent)) }
        var hide: [@Sendable (String) -> Bool] = []
        for sh in Shelves.list(kind) {
            let list: [MediaItem]
            if case .genre(let test) = sh.source { list = Shelves.genreList(lib.items, test) }
            else { list = (sk[sh.id] ?? []).compactMap { lib.byKey[$0] } }
            if let h = sh.hidesCategory { hide.append(h) }
            if list.count >= Shelves.minTitles { rows.append(MediaRow(id: "sh:" + sh.id, title: sh.title, items: list)) }
        }
        for c in lib.categories where !hide.contains(where: { $0(c) }) {
            rows.append(MediaRow(id: "c:" + c, title: Catalog.catLabel(c), items: lib.byCategory[c] ?? []))
        }
        return rows
    }
}
