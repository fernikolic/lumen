import SwiftUI
import LumenCore

import AVKit

/// Trailers: tvOS has no web view for the YouTube player the web and Android embed. Lumen plays Apple's own
/// preview of the film inside the app when the store has it, and hands anything else to the YouTube app.
@MainActor
func openTrailer(_ item: MediaItem, model: AppModel) async {
    let key = await model.loadTrailer(item)
    if item.kind == .movie {
        let m = model.meta(item)
        let title = m.t?.title.isEmpty == false ? m.t!.title : item.name
        let year = m.t.flatMap { Int($0.date.prefix(4)) } ?? item.year
        if let u = await AppleTrailer.find(title: title, year: year) { playNative(u); return }
    }
    guard !key.isEmpty, let u = URL(string: "youtube://www.youtube.com/watch?v=\(key)") else { model.toast("No trailer found for \(item.name)", .error); return }
    UIApplication.shared.open(u) { ok in if !ok { Task { @MainActor in model.toast("Install YouTube to watch trailers", .error) } } }
}

/// The system player, full screen; Menu closes it.
@MainActor
func playNative(_ url: URL) {
    guard var top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
    while let p = top.presentedViewController { top = p }
    let vc = AVPlayerViewController()
    let p = AVPlayer(url: url)
    vc.player = p
    top.present(vc, animated: true) { p.play() }
}

extension DateFormatter {
    static let ymd: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()
    static let dmy: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMMM yyyy"; return f }()
}

struct Face: View {
    let person: TMDBRules.Person
    var size: CGFloat = 150
    /// The button this face is on has focus (FocusLift says so): the face takes the ivory edge and the amber glow itself.
    @Environment(\.lampLit) private var lit
    var body: some View {
        let _ = Perf.hit("Face") // PERF
        ZStack {
            Circle().fill(Color(hue: Double(Catalog.hue(person.name)) / 360, saturation: 0.35, brightness: 0.3))
            Text(Catalog.initials(person.name)).font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(Theme.text)
            RemoteImage(tmdbImage(person.photo, .w185)).clipShape(Circle())
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(Theme.text, lineWidth: lit ? Theme.Focus.edge : 0))
        .shadow(color: lit ? Theme.Focus.glow : .clear, radius: lit ? Theme.Focus.glowRadius : 0, x: 0, y: lit ? Theme.Focus.glowY : 0)
        .animation(Theme.Motion.ease(Theme.Motion.focus), value: lit)
    }
}

// MARK: a title's page (paintDetail, factRows and loadMore in media.js; .dh, .dsec, .drow, .ecard and .dfacts in pages.css)

/// One thing known about a title, for the page's About section: a label over a value, with a smaller line under it
/// (how many votes, "Still running"), names that open the person's page, or a network's logo.
struct Fact: Identifiable {
    var id: String { label }
    var label: String
    var value = ""
    var sub = ""
    var star = false
    var people: [TMDBRules.Person] = []
    var logo: URL?
}

/// Where the page's About section starts, kept where the page's scroll behaviour can read it.
final class AboutMark: @unchecked Sendable { var top = CGFloat.infinity }

/// About is the last section and what it holds mostly can't take focus, so tvOS would stop with the name it
/// has focused just inside the screen and the facts under it out of sight. With focus anywhere in About the
/// page goes to its end, which shows the whole section. Everywhere else tvOS scrolls as it likes.
struct DetailScroll: ScrollTargetBehavior {
    let about: AboutMark
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard context.axes.contains(.vertical), target.anchor == nil else { return }
        let content = context.contentSize, container = context.containerSize
        let inAbout = MainActor.assumeIsolated {
            guard let seen = FocusProbe.focused(content: content, container: container), !seen.filler else { return false }
            return seen.frame.minY >= about.top - 1
        }
        guard inAbout else { return }
        target.rect = CGRect(x: target.rect.minX, y: max(0, content.height - container.height), width: target.rect.width, height: container.height)
        target.anchor = .top
    }
}

/// One surface for a film or a series. The picture behind the top, the words at the left, then a row a section:
/// episodes, cast, more like this, and what is known about it. It is drawn again as the credits, the facts and
/// the More like this list arrive; whatever has focus keeps it.
struct DetailView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let item: MediaItem
    @ObservedObject var meta: ItemMeta
    @State private var info: TitleInfo?
    @State private var series: SeriesInfo?
    @State private var season: Int?
    @State private var coverPicker = false
    /// Why the episode list didn't load (it used to spin for good), and whether Play is waiting for it.
    @State private var seriesError: String?
    @State private var pending = false
    @State private var about = AboutMark()
    @FocusState private var focus: String?
    /// About has focus as a whole (a title with no names to open in it): its heading is lit.
    @FocusState private var aboutLit: Bool
    @Namespace private var scope
    static let space = "detail:page"

    var body: some View {
        let _ = Perf.hit("DetailView") // PERF
        ZStack(alignment: .topLeading) {
            Theme.bg.ignoresSafeArea()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    hero
                    if item.kind == .series { episodes }
                    cast
                    moreLike
                    aboutSection
                }
                // The picture is the top of the page and leaves with it (.d-bg: 88% of the screen, fading out over
                // its lower half), so the rows further down stand on the plain ground.
                .background(alignment: .top) { backdrop }
                .coordinateSpace(.named(Self.space))
            }
            .scrollTargetBehavior(DetailScroll(about: about))
            // The page is its own margins: the hero starts at the screen's top, the rows run to its edges.
            .ignoresSafeArea()
        }
        .focusScope(scope)
        .onExitCommand { router.closeTop() }
        .onAppear {
            // Play takes the remote. tvOS drops a request made in the update that adds the button, so it's asked again.
            focus = "play"
            DispatchQueue.main.async { if focus == nil { focus = "play" } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if focus == nil { focus = "play" } }
        }
        .onDisappear { pending = false }
        .sheet(isPresented: $coverPicker) { CoverPicker(item: item).lampSheet() }
        .task {
            await model.lookup(item, prio: true)
            async let logo: () = model.loadLogo(item)
            async let full: () = model.loadFull(item)
            async let more: () = model.loadMore(item)
            if item.kind == .series {
                await loadSeries()
            } else if let src = model.source {
                info = try? await XtreamClient(src).vodInfo(item)
            }
            _ = await (logo, full)
            if meta.credits == nil, let t = meta.t, let c = await model.tmdb?.credits(t) { meta.credits = TMDBRules.credits(c, tv: item.kind == .series) }
            _ = await model.loadTrailer(item, provider: info?.trailer ?? "")
            _ = await more
        }
    }

    /// The seasons and episodes. A Play pressed while they were on their way goes ahead once they're here.
    func loadSeries() async {
        seriesError = nil
        do {
            let s = try await model.seriesInfo(item)
            // The season the profile is in opens first (paintDetail), else the first.
            series = s; info = s.info; season = season ?? model.progress(item)?.season.flatMap { s.seasons.contains($0) ? $0 : nil } ?? s.seasons.first
            if pending { pending = false; play() }
        } catch {
            if Task.isCancelled { return }   // the page closed
            seriesError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if pending { pending = false; model.toast("Couldn’t load the episodes for this series", .error) }
        }
    }

    /// .d-bg and .d-scrim: the backdrop at three quarters strength under the left and bottom scrims.
    var backdrop: some View {
        ZStack {
            RemoteImage(chain: [model.backdropURL(item), info.flatMap { URL(string: $0.backdrop) }]).opacity(0.75)
            Scrim.pageAcross
            Scrim.pageUp
        }
        .frame(maxWidth: .infinity).frame(height: 950).clipped()
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
    }

    // MARK: the hero

    /// The words at the left, their foot 45 above the first section: what it is and its certificate, the title
    /// art or the name, one line of facts, three lines of plot, then Play, Trailer, My List and More.
    var hero: some View {
        let tv = item.kind == .series
        let cert = meta.full.map { TMDBRules.cert($0, tv: tv) } ?? ""
        let plot = meta.t?.overview.isEmpty == false ? meta.t!.overview : (info?.plot.isEmpty == false ? info!.plot : item.plot)
        // The header's score: TMDB's once it has 20 votes, nothing under that. A title TMDB doesn't know at
        // all keeps the provider's own figure, as before.
        let vote = meta.t.map { $0.score } ?? item.rating
        let inList = model.inMyList(item.key)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 15) {
                Text(tv ? "Series" : "Film")
                if !cert.isEmpty {
                    Text(cert).fontWeight(.medium).padding(.horizontal, 9).padding(.vertical, 3)
                        .overlay(RoundedRectangle(cornerRadius: Lamp.badge).strokeBorder(Theme.text.opacity(0.4)))
                }
            }
            .font(.system(size: Theme.Size.caption, weight: .bold)).foregroundStyle(Theme.text2)
            TitleArt(item: item, meta: meta, maxW: 720, maxH: 225).padding(.top, 21)
            HStack(spacing: 12) {
                ForEach(Array(bits.enumerated()), id: \.offset) { i, b in
                    if i > 0 { Text("·").foregroundStyle(Theme.text.opacity(0.5)) }
                    Text(b).lineLimit(1)
                }
                if vote > 0 {
                    if !bits.isEmpty { Text("·").foregroundStyle(Theme.text.opacity(0.5)) }
                    Text("\(Image(systemName: "star.fill")) \(String(format: "%.1f", vote))").lineLimit(1).fixedSize()
                }
            }
            .font(.system(size: Theme.Size.label, weight: .medium)).foregroundStyle(Theme.text.opacity(0.82)).padding(.top, 27)
            if !plot.isEmpty {
                Text(plot).font(.system(size: Theme.Size.label)).lineSpacing(10).foregroundStyle(Theme.text2).lineLimit(3).multilineTextAlignment(.leading).padding(.top, 21)
            }
            HStack(spacing: 22) {
                Button { play() } label: {
                    // "Resume · 1:15:00 left" for a film the profile is part-way through, "Resume S1:E3" for a series.
                    let label = Watch.playLabel(model.progress(item), kind: item.kind)
                    if pending { HStack(spacing: 14) { ProgressView().tint(Theme.accentInk); Text(label) } }
                    else { Label(label, systemImage: "play.fill") }
                }
                .buttonStyle(.lamp(.primary))
                .focused($focus, equals: "play").prefersDefaultFocus(true, in: scope)
                if let k = meta.trailer, !k.isEmpty { Button { Task { await openTrailer(item, model: model) } } label: { Label("Trailer", systemImage: "play.rectangle") }.buttonStyle(.lamp()) }
                Button { model.toggleMyList(item) } label: { Label("My List", systemImage: inList ? "checkmark" : "plus") }.buttonStyle(.lamp())
                    .accessibilityValue(inList ? "In My List" : "")
                // Playlists, the cover, starting over: the title menu, as the page has it (openMediaMenu's detail option).
                Menu { MediaMenu(item: item, cover: { coverPicker = true }) } label: { Label("More", systemImage: "ellipsis") }.buttonStyle(.lamp())
            }
            .padding(.top, 33)
            if !model.hasTmdb {
                Button("Add a TMDB key for ratings and covers") { router.closeAll(); router.tab = .me }.buttonStyle(.lamp(compact: true)).padding(.top, 24)
            }
        }
        .frame(maxWidth: 990, alignment: .leading)
        // 74% of the screen at least (.dh on a TV), so the first section's heading shows under it.
        .frame(maxWidth: .infinity, minHeight: 799 - 108 - 45, alignment: .bottomLeading)
        .padding(.horizontal, Theme.gutter).padding(.top, 108).padding(.bottom, 45)
        .focusSection()
    }

    /// The hero's line of facts: the year, the runtime or how many seasons, and up to two genres.
    var bits: [String] {
        var p: [String] = []
        if let y = item.year ?? meta.t.flatMap({ Titles.year(in: $0.date) }) { p.append(String(y)) }
        if let s = series, !s.seasons.isEmpty { p.append("\(s.seasons.count) season\(s.seasons.count == 1 ? "" : "s")") }
        else if item.kind == .movie, let i = info {
            let rt = i.durationSecs > 0 ? Titles.runtime(minutes: i.durationSecs / 60) : Titles.runtime(minutes: Double(Int(i.runtime) ?? 0))
            if !rt.isEmpty { p.append(rt) }
        }
        let own = meta.full?.genres?.map(\.name) ?? []
        let g = own.isEmpty ? Catalog.cleanGenres(info?.genre.isEmpty == false ? info!.genre : item.genre) : own
        if !g.isEmpty { p.append(g.prefix(2).joined(separator: ", ")) }
        return p
    }

    // MARK: sections

    /// A section (.dsec): its heading at row size in the second ink, what sits beside it, and its row.
    func section<Beside: View, Row: View>(_ title: String, lit: Bool = false, @ViewBuilder beside: () -> Beside = { EmptyView() }, @ViewBuilder row: () -> Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 27) {
                Text(title).font(.system(size: Theme.Size.row, weight: .bold)).foregroundStyle(lit ? Theme.text : Theme.text2)
                beside()
            }
            .padding(.horizontal, Theme.gutter).padding(.bottom, 15)
            row()
        }
        .padding(.top, 33).padding(.bottom, 6)
    }

    @ViewBuilder var episodes: some View {
        if let s = series {
            // What an episode without a still shows: this page's backdrop, else the series cover.
            let stills = [model.backdropURL(item), info.flatMap { URL(string: $0.backdrop) }, model.posterURL(item, .w500)]
            let cur = season ?? s.seasons.first ?? 1
            section("Episodes") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(s.seasons, id: \.self) { n in
                            // The season showing is the chip that's lit amber.
                            Button { season = n } label: {
                                HStack(spacing: 10) { Text("Season \(n)"); Text("\(s.bySeason[n]?.count ?? 0)").foregroundStyle(.secondary) }
                            }
                            .buttonStyle(.lamp(.chip(on: n == cur), compact: true))
                        }
                    }
                    .padding(.vertical, 12).padding(.horizontal, 8)
                }
                .scrollClipDisabled()
                .focusSection()
            } row: {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 27) {
                        ForEach(s.bySeason[cur] ?? []) { e in
                            Button { router.detail = nil; router.playing = PlayRequest(episode: e) } label: {
                                EpisodeCard(ep: e, fallback: stills, mark: model.episodeMark(e.key))
                            }
                            .buttonStyle(FocusLift())
                        }
                    }
                    .padding(.horizontal, Theme.gutter).padding(.top, 15).padding(.bottom, 27)
                }
                .scrollClipDisabled()
                // Another season starts at its first episode.
                .id(cur)
                .focusSection()
            }
        } else if let why = seriesError {
            // The fetch failed: say so and offer another go (the spinner used to stay for good).
            section("Episodes") {
                VStack(alignment: .leading, spacing: 16) {
                    Label("Couldn’t load the episodes for this series", systemImage: "exclamationmark.circle").foregroundStyle(Theme.liveText)
                    Text(why).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).lineLimit(3).frame(maxWidth: 1000, alignment: .leading)
                    Button("Try again") { Task { await loadSeries() } }.buttonStyle(.lamp(.primary))
                }
                .padding(.horizontal, Theme.gutter)
                .focusSection()
            }
        } else {
            // Episodes on their way: cards of their shape.
            section("Episodes") {
                HStack(spacing: 27) { ForEach(0..<3, id: \.self) { _ in Skeleton().frame(width: Lamp.episode, height: (Lamp.episode * 9 / 16).rounded()) } }
                    .padding(.horizontal, Theme.gutter).padding(.top, 15).padding(.bottom, 27)
            }
        }
    }

    /// TMDB's cast, each with a face and a role. With none, the provider's own names as initials.
    var people: [TMDBRules.Person] {
        if let c = meta.credits?.cast, !c.isEmpty { return c }
        let own = info?.cast.isEmpty == false ? info!.cast : item.cast
        return Catalog.splitNames(own).prefix(12).map { TMDBRules.Person(name: $0) }
    }

    @ViewBuilder var cast: some View {
        let l = people
        if !l.isEmpty {
            section("Cast") {
                ScrollView(.horizontal, showsIndicators: false) {
                    // A plain stack (18 people at most): a lazy one with clipping off lost its items at the far end on tvOS.
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(l, id: \.self) { p in
                            Button { router.person = PersonRequest(name: p.name, tmdbId: p.id) } label: {
                                VStack(spacing: 10) {
                                    Face(person: p)
                                    // Two lines for the name, so a first and last name both show at this size.
                                    Text(p.name).font(.system(size: Theme.Size.body, weight: .medium)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
                                    if !p.role.isEmpty { Text(p.role).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).lineLimit(1) }
                                }
                                .frame(width: 200)
                            }
                            .buttonStyle(FocusLift())
                            .returnsFocus()
                        }
                    }
                    .padding(.horizontal, Theme.gutter).padding(.top, 24).padding(.bottom, 27)
                }
                .scrollClipDisabled()
                .focusSection()
            }
        }
    }

    /// More like this: left out until TMDB has answered, and when fewer than four of its picks are in the library.
    @ViewBuilder var moreLike: some View {
        if let l = meta.more, !l.isEmpty {
            section("More like this") {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 27) {
                        ForEach(l, id: \.key) { PosterTile(item: $0, width: Lamp.morePoster) }
                    }
                    .padding(.horizontal, Theme.gutter).padding(.top, 24).padding(.bottom, 44)
                }
                .scrollClipDisabled()
                .focusSection()
            }
        }
    }

    /// About: the tagline, then what is known in three columns. Names open the person's page. With no name in
    /// it the section takes focus as a whole, so Down still brings it on screen.
    var aboutSection: some View {
        let rows = facts
        let named = rows.contains { !$0.people.isEmpty }
        return section("About", lit: aboutLit) {
            VStack(alignment: .leading, spacing: 0) {
                if let t = meta.full?.tagline, !t.isEmpty {
                    Text(t).font(.lumenSerif(Theme.Size.label, weight: .regular).italic()).foregroundStyle(Theme.text2).padding(.bottom, 21)
                }
                // Three to a line, as plain rows: a lazy grid builds its cells only on screen, and the names in them
                // are what Down from the row above has to find.
                VStack(alignment: .leading, spacing: 27) {
                    ForEach(Array(stride(from: 0, to: rows.count, by: 3)), id: \.self) { i in
                        HStack(alignment: .top, spacing: 54) {
                            ForEach(0..<3, id: \.self) { j in
                                if i + j < rows.count { FactCell(fact: rows[i + j]) { p in router.person = PersonRequest(name: p.name, tmdbId: p.id) } }
                                else { Color.clear.frame(maxWidth: .infinity).frame(height: 1) }
                            }
                        }
                    }
                }
                .padding(.top, 9)
            }
            .padding(.horizontal, Theme.gutter)
        }
        .padding(.bottom, 102)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).minY } action: { about.top = $0 }
        .modifier(FocusableWhole(on: !named))
        .focused($aboutLit)
        .focusSection()
    }

    /// factRows(): label and value pairs, in the web's order.
    var facts: [Fact] {
        var r: [Fact] = []
        let f = meta.full, t = meta.t, tv = item.kind == .series
        if let t, t.vote > 0 { r.append(Fact(label: "Rating", value: String(format: "%.1f", t.vote), sub: "\(Catalog.number(t.votes)) votes on TMDB", star: true)) }
        else if item.rating > 0 { r.append(Fact(label: "Rating", value: String(format: "%.1f", item.rating), sub: "from your provider", star: true)) }
        if tv {
            if let f, let a = Titles.year(in: f.firstAirDate) {
                let b = Titles.year(in: f.lastAirDate)
                var v = String(a)
                if let b, b != a { v += "–\(b)" } else if f.status == "Returning Series" { v += "–" }
                let st = ["Ended": "Ended", "Canceled": "Cancelled", "Returning Series": "Still running", "In Production": "In production"][f.status ?? ""] ?? (f.status ?? "")
                r.append(Fact(label: "Aired", value: v, sub: st))
            } else if let y = item.year { r.append(Fact(label: "Aired", value: String(y))) }
            if let n = f?.numberOfSeasons, n > 0 {
                let rt = f?.episodeRunTime?.first ?? f?.lastEpisodeToAir?.runtime ?? 0
                r.append(Fact(label: "Seasons", value: "\(n) season\(n == 1 ? "" : "s"), \(Catalog.number(f?.numberOfEpisodes ?? 0)) episodes", sub: rt > 0 ? "About \(Titles.runtime(minutes: Double(rt))) each" : ""))
            }
        } else {
            if let d = f?.releaseDate ?? t?.date, let date = DateFormatter.ymd.date(from: String(d.prefix(10))) { r.append(Fact(label: "Released", value: DateFormatter.dmy.string(from: date))) }
            else if let y = item.year { r.append(Fact(label: "Released", value: String(y))) }
            if let rt = f?.runtime, rt > 0 { r.append(Fact(label: "Runtime", value: Titles.runtime(minutes: Double(rt)))) }
        }
        let own = f?.genres?.map(\.name) ?? []
        let g = own.isEmpty ? Catalog.cleanGenres(item.genre) : own
        if !g.isEmpty { r.append(Fact(label: "Genres", value: g.joined(separator: ", "))) }
        if tv, let c = f?.createdBy, !c.isEmpty { r.append(Fact(label: c.count > 1 ? "Created by" : "Creator", people: c.map { TMDBRules.Person(id: $0.id, name: $0.name) })) }
        if !tv {
            // Director(s), then Writer(s), from TMDB; with no credits, the provider's own director.
            for l in TMDBRules.crewLines(meta.credits?.crew ?? []) { r.append(Fact(label: l.job, people: l.people)) }
            if meta.credits == nil {
                let d = Catalog.splitNames(info?.director.isEmpty == false ? info!.director : item.director)
                if !d.isEmpty { r.append(Fact(label: "Director", people: d.map { TMDBRules.Person(name: $0) })) }
            }
        }
        if tv, let n = f?.networks?.first { r.append(Fact(label: "Network", value: n.name, logo: tmdbImage(n.logoPath, .w154))) }
        else if !tv, let c = f?.productionCompanies, !c.isEmpty { r.append(Fact(label: "Studio", value: c.prefix(2).map(\.name).joined(separator: ", "))) }
        if let l = f?.originalLanguage, let name = Locale(identifier: "en").localizedString(forLanguageCode: l) { r.append(Fact(label: "Language", value: name)) }
        if let c = f?.productionCountries, !c.isEmpty {
            r.append(Fact(label: "Country", value: c.prefix(3).map { $0.name == "United States of America" ? "United States" : $0.name == "United Kingdom of Great Britain and Northern Ireland" ? "United Kingdom" : $0.name }.joined(separator: ", ")))
        }
        r.append(Fact(label: "Shelf", value: Catalog.catLabel(item.category)))
        return r
    }

    /// Play closes the page as the player opens (closeDetail() in playMedia). A series waits for its episode list.
    func play() {
        if item.kind == .movie { router.detail = nil; router.playing = PlayRequest(movie: item); return }
        guard let s = series else {
            if pending { return }
            pending = true
            if seriesError != nil { Task { await loadSeries() } }
            return
        }
        guard let f = s.seasons.first, let first = s.bySeason[f]?.first else { model.toast("This series has no episodes on your provider", .error); return }
        // detailPlay(): the episode the profile is on, else the first.
        let saved = model.progress(item)?.ep.flatMap { s.episode(id: $0) }
        router.detail = nil
        router.playing = PlayRequest(episode: saved ?? first)
    }
}

/// Takes focus as one thing, or leaves focus to what is inside it. (`.focusable(false)` on a container is no
/// way to say the second: it kept the buttons inside from being reached.)
struct FocusableWhole: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.focusable() } else { content }
    }
}

/// One fact of the About section (.dfacts div): the label, and under it the value.
struct FactCell: View {
    let fact: Fact
    let open: (TMDBRules.Person) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(fact.label).font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.muted)
            if !fact.people.isEmpty {
                Flow(spacing: 14) {
                    ForEach(fact.people, id: \.self) { p in Button(p.name) { open(p) }.buttonStyle(.lamp(compact: true)).returnsFocus() }
                }
            } else if fact.logo != nil {
                NetLogo(url: fact.logo, name: fact.value)
            } else {
                // The rating's star is a symbol, like everywhere else.
                (fact.star ? Text("\(Image(systemName: "star.fill")) \(fact.value)").fontWeight(.bold) : Text(fact.value))
                    .font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text).lineLimit(3).multilineTextAlignment(.leading)
            }
            if !fact.sub.isEmpty { Text(fact.sub).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A line of buttons that goes on to the next line when it runs out of width (several directors or writers).
struct Flow: Layout {
    var spacing: CGFloat = 12
    func place(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, at: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0, at: [CGPoint] = []
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            at.append(CGPoint(x: x, y: y))
            x += s.width + spacing; line = max(line, s.height); widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + line), at)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? .infinity).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let at = place(subviews, width: bounds.width).at
        for (v, p) in zip(subviews, at) { v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
}

/// A network's logo, drawn in ivory whatever its own colours (.pf-logo); its name until the logo is in, and when it has none.
struct NetLogo: View {
    let url: URL?
    let name: String
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image, image.size.width > 0, image.size.height > 0 {
                let k = min(180 / image.size.width, 45 / image.size.height)
                Image(uiImage: image).renderingMode(.template).resizable().frame(width: image.size.width * k, height: image.size.height * k).foregroundStyle(Theme.text.opacity(0.95))
            } else {
                Text(name).font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text)
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let i = ImageCache.shared.cached(url) { image = i; return }
            let i = await ImageCache.shared.load(url)
            if !Task.isCancelled { image = i }
        }
        .accessibilityLabel(name)
    }
}

/// An episode as a wide card (.ecard): its still at 16:9, or the series' own picture dimmed with the episode's
/// number over it; the amber bar along the still's foot when the profile is part-way through; then its number
/// and name, how long it runs, and two lines of what happens. The still takes the focus edge and glow.
struct EpisodeCard: View {
    let ep: Episode
    var fallback: [URL?] = []
    var mark: EpisodeMark?
    @State private var stillFailed = false
    @Environment(\.lampLit) private var lit
    var body: some View {
        let _ = Perf.hit("EpisodeCard") // PERF
        let w = Lamp.episode, h = (w * 9 / 16).rounded()
        VStack(alignment: .leading, spacing: 15) {
            ZStack(alignment: .bottom) {
                Theme.surface2
                if ep.still.isEmpty || stillFailed {
                    RemoteImage(chain: fallback).opacity(0.35)
                    Text("\(ep.num)").font(.system(size: Theme.Size.page, weight: .bold)).foregroundStyle(Theme.text.opacity(0.92)).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    RemoteImage(URL(string: ep.still)).onSettle { ok in if !ok { stillFailed = true } }
                }
                if let mark, mark.share > 0 { WatchBar(value: mark.share, track: Theme.text.opacity(0.3)).padding(12) }
            }
            .frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).strokeBorder(Theme.text, lineWidth: lit ? Theme.Focus.edge : 0))
            .shadow(color: lit ? Lamp.cardGlow : .clear, radius: lit ? Theme.Focus.glowRadius : 0, x: 0, y: lit ? Theme.Focus.glowY : 0)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(ep.num). \(ep.title)").font(.system(size: Theme.Size.body, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1)
                if ep.durationSecs > 0 { Text(Titles.runtime(minutes: ep.durationSecs / 60)).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted) }
                if !ep.plot.isEmpty {
                    Text(ep.plot).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.text2).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 6)
                }
            }
        }
        .frame(width: w, alignment: .leading)
        .animation(Theme.Motion.ease(Theme.Motion.focus), value: lit)
    }
}

struct EpisodeRow: View {
    let ep: Episode
    var current = false
    /// The series' own picture for an episode with no still, or one whose still doesn't load: its backdrop, else its cover.
    var fallback: [URL?] = []
    /// How far into it the profile got: the amber bar at the still's foot (.ep-still .prog).
    var mark: EpisodeMark?
    @State private var stillFailed = false
    var body: some View {
        let _ = Perf.hit("EpisodeRow") // PERF
        // A lit row (LitRow pads and fills it): the title takes the row's own colour, the quieter lines `.secondary`.
        HStack(alignment: .top, spacing: 30) {
            ZStack(alignment: .bottomLeading) {
                Theme.surface2
                if ep.still.isEmpty || stillFailed {
                    // .ep-still.no-still in styles.css: that picture at 42%, the episode number centred over it in bold ivory
                    // (30 px on the web's 220-wide thumbnail; the page size on this 320-wide one). It used to be an empty box.
                    RemoteImage(chain: fallback).opacity(0.42)
                    Text("\(ep.num)").font(.system(size: Theme.Size.page, weight: .bold)).foregroundStyle(Theme.text.opacity(0.92)).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    RemoteImage(URL(string: ep.still)).onSettle { ok in if !ok { stillFailed = true } }
                    Image(systemName: "play.circle.fill").font(.system(size: Theme.Size.page)).foregroundStyle(Theme.text.opacity(0.85)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    // The number stands clear of the bar when there is one.
                    Text("\(ep.num)").font(.system(size: Theme.Size.caption, weight: .bold)).foregroundStyle(Theme.text).padding(10).padding(.bottom, (mark?.share ?? 0) > 0.01 ? 14 : 0).shadow(color: .black.opacity(0.6), radius: 4)
                }
                if let mark, mark.share > 0.01 { WatchBar(value: mark.share).padding(12) }
            }
            .frame(width: 320, height: 180).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Text(ep.title).font(.system(size: Theme.Size.body, weight: .bold)).lineLimit(1)
                    // The one playing is the one that's lit: amber.
                    if current { Text("PLAYING").font(.system(size: Theme.Size.caption, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3).background(Theme.accent, in: RoundedRectangle(cornerRadius: Lamp.badge)).foregroundStyle(Theme.accentInk) }
                }
                if ep.durationSecs > 0 { Text(Titles.runtime(minutes: ep.durationSecs / 60)).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary) }
                if !ep.plot.isEmpty { Text(ep.plot).font(.system(size: Theme.Size.caption)).foregroundStyle(.secondary).lineLimit(3) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: cover picker

struct CoverPicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    @State private var posters: [TMDBImage]?

    var body: some View {
        let _ = Perf.hit("CoverPicker") // PERF
        let meta = model.meta(item)
        let current = model.data.covers?[item.key] ?? ""
        // With a cover of Lumen's own for this title, that one is what "no choice made" shows; TMDB's default stays on offer.
        let lumen = meta.t.flatMap { CuratedCovers.poster(type: $0.type, id: $0.id) }
        VStack(alignment: .leading, spacing: 20) {
            Text("Choose a cover").font(.lumenSerif(Theme.Size.page))
            Text("Only \(model.profile?.name ?? "you") sees this choice. Covers come from TMDB, the same pool Letterboxd uses.").foregroundStyle(Theme.muted)
            ScrollView(.vertical) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(220), spacing: 30), count: 6), spacing: 36) {
                    if let lumen {
                        option("Lumen’s pick", tmdbImage(lumen, .w342), on: current.isEmpty) { pick("") }
                        if let p = meta.t?.poster, p != lumen { option("TMDB default", tmdbImage(p, .w342), on: current == p) { pick(p) } }
                    } else if let p = meta.t?.poster { option("Default", tmdbImage(p, .w342), on: current.isEmpty) { pick("") } }
                    if !item.poster.isEmpty { option("From your provider", URL(string: item.poster), on: current == "provider") { pick("provider") } }
                    ForEach((posters ?? []).filter { $0.filePath != lumen && (lumen == nil || $0.filePath != meta.t?.poster) }, id: \.filePath) { im in
                        option(im.iso6391?.uppercased() ?? "No text", tmdbImage(im.filePath, .w342), on: current == im.filePath) { pick(im.filePath) }
                    }
                }
                .padding(30)
            }
            if !model.hasTmdb { Text("Add a free TMDB key in Settings to pick from every alternative cover.").foregroundStyle(Theme.muted) }
            else if posters?.isEmpty == true && meta.t?.poster == nil { Text("TMDB has no covers for this title. It may be listed under a different name.").foregroundStyle(Theme.muted) }
        }
        .padding(60)
        .task { if let t = meta.t, let tmdb = model.tmdb { posters = await tmdb.posters(t) } else { posters = [] } }
    }

    func option(_ label: String, _ url: URL?, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 8) {
                // The cover in use is the one that's lit: an amber edge. Focus lays its ivory edge over it.
                RemoteImage(url).frame(width: 220, height: 330).background(Theme.surface2).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile).strokeBorder(on ? Theme.accent : .clear, lineWidth: Theme.Focus.edge))
                    .lampEdge()
                Text(label).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted)
            }
        }
        .buttonStyle(.card)
        .lampGlow()
    }
    func pick(_ v: String) { model.setCover(item, v); dismiss() }
}

// MARK: people

struct PersonView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let req: PersonRequest
    @State private var person: TMDBPerson?
    @State private var credits: [(MediaItem, [String], String, Double, Bool)]?
    @State private var total = 0
    @FocusState private var onBack: Bool
    @Namespace private var scope

    var body: some View {
        let _ = Perf.hit("PersonView") // PERF
        ZStack(alignment: .topLeading) {
            Theme.bg.ignoresSafeArea()
            GeometryReader { g in
            // Six across, sized to the room between the gutters (a fixed 250 ran past the edge).
            let tile = Fit.width(Theme.tileW, count: 6, spacing: 36, in: g.size.width - 2 * Theme.gutter)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 40) {
                    // The way out, and somewhere for the remote to rest: while the titles load, and when there are none,
                    // nothing else here takes focus, and Menu only reaches a page that has it (web: the Back arrow).
                    Button { router.closeTop() } label: { Label("Back", systemImage: "arrow.left") }
                        .buttonStyle(.lamp())
                        .focused($onBack).prefersDefaultFocus(true, in: scope)
                    HStack(alignment: .top, spacing: 50) {
                        ZStack {
                            RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(Color(hue: Double(Catalog.hue(req.name)) / 360, saturation: 0.35, brightness: 0.3))
                            Text(Catalog.initials(req.name)).font(.system(size: Theme.Size.display, weight: .bold))
                            RemoteImage(tmdbImage(person?.profilePath, .h632)).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                        }
                        .frame(width: 300, height: 450)
                        VStack(alignment: .leading, spacing: 16) {
                            Text(tag).font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.muted)
                            Text(req.name).font(.system(size: Theme.Size.page, weight: .bold))
                            if let b = born { Text(b).foregroundStyle(Theme.text2) }
                            if let bio = person?.biography, !bio.isEmpty {
                                Text(bio.components(separatedBy: "\n").first ?? bio).font(.system(size: Theme.Size.body)).foregroundStyle(Theme.text2).lineLimit(6).frame(maxWidth: 1100, alignment: .leading)
                            }
                            if let c = credits {
                                Text(c.isEmpty ? "Nothing with \(req.name) in your library yet" + (total > 0 ? ", out of \(total) credits" : "") + "."
                                     : "\(c.count) title\(c.count == 1 ? "" : "s") in your library" + (total > 0 ? " of \(total) credits" : ""))
                                    .font(.system(size: Theme.Size.body, weight: .medium))
                            }
                            if !model.hasTmdb { Text("Matched on your provider's cast lists. Add a TMDB key for photos and complete filmographies.").foregroundStyle(Theme.muted) }
                        }
                    }
                    if let c = credits {
                        section("Films", c.filter { $0.0.kind == .movie }, tile)
                        section("Series", c.filter { $0.0.kind == .series }, tile)
                    } else {
                        // The titles on their way: a row of their shape.
                        HStack(spacing: 36) { ForEach(0..<6, id: \.self) { _ in Skeleton().frame(width: tile, height: tile * 1.5) } }
                    }
                }
                .padding(.horizontal, Theme.gutter).padding(.vertical, Theme.safeY)
            }
            }
            // The page's margin is the gutter alone (the scroll view runs to the screen's edges).
            .ignoresSafeArea(edges: .horizontal)
        }
        .focusScope(scope)
        .onExitCommand { router.closeTop() }
        .onAppear {
            // tvOS drops a focus request made in the update that adds the button, so it's asked again.
            onBack = true
            DispatchQueue.main.async { if !onBack { onBack = true } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if !onBack { onBack = true } }
        }
        .task { await load() }
    }

    @ViewBuilder func section(_ title: String, _ l: [(MediaItem, [String], String, Double, Bool)], _ tile: CGFloat) -> some View {
        if !l.isEmpty {
            Text(title).font(.system(size: Theme.Size.row, weight: .bold))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: 36), count: 6), alignment: .leading, spacing: 40) {
                ForEach(l, id: \.0.key) { x in
                    PosterTile(item: x.0, label: [x.0.year.map(String.init), x.1.prefix(2).joined(separator: ", ")].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · "), width: tile)
                }
            }
        }
    }

    var tag: String {
        switch person?.knownForDepartment { case "Acting", nil: return "Actor"; case "Directing": return "Director"; case "Writing": return "Writer"; case let d?: return d }
    }
    var born: String? {
        guard let b = person?.birthday, let d = DateFormatter.ymd.date(from: b) else { return nil }
        let f = DateFormatter(); f.dateStyle = .long
        var s = "Born \(f.string(from: d))"
        if let p = person?.placeOfBirth { let parts = p.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }; s += ", " + parts.suffix(2).joined(separator: ", ") }
        if let dd = person?.deathday, let y = Titles.year(in: dd) { s += " · Died \(y)" }
        return s
    }

    func load() async {
        model.loadAll()
        while model.films.state == .loading || model.series.state == .loading { try? await Task.sleep(nanoseconds: 300_000_000) }
        let all = model.films.items + model.series.items
        var out: [String: (MediaItem, [String], String, Double, Bool)] = [:], order: [String] = []
        func add(_ x: MediaItem, _ role: String, _ date: String, _ pop: Double, _ acting: Bool) {
            if var e = out[x.key] {
                if !role.isEmpty && !e.1.contains(role) { e.1.append(role) }
                e.3 = max(e.3, pop); e.4 = e.4 || acting; out[x.key] = e
            } else { order.append(x.key); out[x.key] = (x, role.isEmpty ? [] : [role], date, pop, acting) }
        }
        if let tmdb = model.tmdb {
            let (p, c) = await tmdb.person(named: req.name, id: req.tmdbId)
            person = p
            let idx = LibIndex(all)
            for r in c?.cast ?? [] where r.mediaType == "movie" || r.mediaType == "tv" {
                if let x = idx.match(r, r.mediaType!) { add(x, r.character.map { "as " + ($0.components(separatedBy: "/").first ?? $0).trimmingCharacters(in: .whitespaces) } ?? "", r.date, r.popularity ?? 0, true) }
            }
            for r in c?.crew ?? [] where r.mediaType == "movie" || r.mediaType == "tv" {
                if let x = idx.match(r, r.mediaType!) { add(x, r.job ?? "", r.date, r.popularity ?? 0, false) }
            }
            total = Set(((c?.cast ?? []) + (c?.crew ?? [])).filter { $0.mediaType == "movie" || $0.mediaType == "tv" }.map { "\($0.mediaType!)\($0.id)" }).count
        } else {
            let n = Catalog.norm(req.name)
            for x in all {
                if Catalog.norm(x.cast).contains(n) { add(x, "", x.year.map(String.init) ?? "", 0, true) }
                else if Catalog.norm(x.director).contains(n) { add(x, "Director", x.year.map(String.init) ?? "", 0, false) }
            }
        }
        let actor = person?.knownForDepartment == "Acting" || person == nil
        credits = order.compactMap { out[$0] }.sorted { a, b in
            if a.4 != b.4 { return actor ? a.4 : !a.4 }
            if a.2 != b.2 { return a.2 > b.2 }
            return a.3 > b.3
        }
    }
}
