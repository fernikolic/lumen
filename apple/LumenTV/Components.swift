import SwiftUI
import LumenCore
import ImageIO

// MARK: navigation layers (tv.js focus layers: menu, modal, person, picker, detail, watching)

struct PlaylistPrompt: Identifiable, Equatable { let id = UUID(); var key: String?; var sub: String; var renameId: String? = nil; var initial = "" }
struct PersonRequest: Identifiable, Equatable { let id = UUID(); var name: String; var tmdbId: Int? }
/// A shelf opened as a page of its own (openShelf in media.js): a row of the Films or Series library, by its id.
struct ShelfRequest: Identifiable, Equatable { let id = UUID(); var kind: MediaKind; var row: String; var title: String }

/// What a tile, episode or channel asks the player to play.
struct PlayRequest: Identifiable {
    let id = UUID()
    var movie: MediaItem?
    var episode: Episode?
    var channel: Channel?
    var zap: [Channel] = []
    /// Where a film or an episode starts, in seconds. Nil: where the profile left it (the resume lookup in
    /// playMedia). Zero: the beginning, whatever is saved (the menu's "Play from the start").
    var from: Double?
    /// DEBUG only: a public test stream in place of the provider's (simulator checks without using a provider connection).
    var testURL: URL?
}

/// One page stacked over the tabs: a title's page, a person's page or a shelf opened as a page.
struct Layer: Identifiable, Equatable {
    enum Kind: Equatable { case detail(MediaItem), person(PersonRequest), shelf(ShelfRequest) }
    let id = UUID()
    var kind: Kind
    /// The control that had focus when this opened; it takes focus back when this closes.
    var origin: String?
}

@MainActor
final class Router: ObservableObject {
    /// Whatever opened last is on top, and Menu closes them one at a time (tvLayer and tvBack in tv.js).
    @Published private(set) var layers: [Layer] = []
    /// Asks the control with this token to take focus back (tvRestore in tv.js).
    @Published var restore: String?
    /// The control that last had focus: where a layer opened now hands focus back to.
    var lastFocus: String?
    /// Where the layer closed in this same turn was going back to, for the one replacing it (Pull → Details).
    private var handover: String?
    /// The series whose episodes are being fetched for Play.
    @Published var starting: String?
    /// The player. It sits on top of every layer while it is set (RootView), so Menu reaches it like any other page.
    @Published var playing: PlayRequest? {
        didSet {
            if playing != nil, oldValue == nil { playOrigin = handover ?? lastFocus }
            else if playing == nil, oldValue != nil, let o = playOrigin { playOrigin = nil; restore = o }
        }
    }
    /// The control that started the player; it takes focus back when the player closes.
    private var playOrigin: String?
    @Published var tab: Tab = .home
    /// What Live TV shows: nil all, "@fav", "@sports", "@reg:<country>" for a whole country, or a category's name.
    @Published var liveGroup: String? {
        didSet { if liveDefault { liveDefault = false }; if tab != .live { liveAsked = true }; liveSettled = true }
    }
    /// Live TV has been opened in this session (S.chipSet in app.js): from then on it stays on whatever was
    /// picked last, All channels included. A new profile starts over.
    var liveSettled = false
    /// A link elsewhere (See all, a search result) asked for that Live TV category, so the tab keeps it.
    var liveAsked = false
    /// Live TV was opened from the tab bar for the first time in this session: it starts on Favorites when there
    /// are any, else on All channels (goPage in app.js). Settled by LiveView once the channels are in.
    @Published var liveDefault = false
    @Published var namePlaylist: PlaylistPrompt?
    enum Tab: Hashable { case home, live, films, series, mine, search, me }

    // Setting one opens it on top; nil closes the topmost one of that kind.
    var detail: MediaItem? {
        get { for l in layers.reversed() { if case .detail(let d) = l.kind { return d } }; return nil }
        set { if let v = newValue { open(.detail(v)) } else { close { if case .detail = $0 { return true }; return false } } }
    }
    var person: PersonRequest? {
        get { for l in layers.reversed() { if case .person(let p) = l.kind { return p } }; return nil }
        set { if let v = newValue { open(.person(v)) } else { close { if case .person = $0 { return true }; return false } } }
    }

    /// A poster's copy growing into the page it opened. Held apart from the router's own state: only the layer
    /// that draws the copy watches it.
    let stage = GrowStage()
    /// Select on a poster: its page opens, and a copy of the poster's picture grows from where the tile is on
    /// screen (the control with focus is the tile that was pressed). With no picture to copy (none has loaded,
    /// or Reduce Motion is on) the page fades in alone (fxGrow in media.js).
    func open(_ item: MediaItem, growing art: UIImage?) {
        if let art, let f = FocusProbe.focusedOnScreen() {
            // tvOS gives the tile's frame as it is laid out; on screen the focused card is lifted about its centre.
            let k = Lamp.cardLift(f.size) - 1
            stage.now = Grow(art: art, frame: f.insetBy(dx: -f.width * k / 2, dy: -f.height * k / 2))
        }
        detail = item
    }

    func open(_ kind: Layer.Kind) {
        let origin = handover ?? lastFocus
        handover = nil
        if restore != nil { restore = nil }
        layers.append(Layer(kind: kind, origin: origin))
    }
    /// Menu: the top layer goes, and the control that opened it gets focus back.
    func closeTop() { if !layers.isEmpty { remove(layers.count - 1) } }
    /// Leaving for another tab or profile: nothing to go back to.
    func closeAll() {
        handover = nil
        if restore != nil { restore = nil }
        if !layers.isEmpty { layers = [] }
    }
    private func close(_ match: (Layer.Kind) -> Bool) {
        if let i = layers.lastIndex(where: { match($0.kind) }) { remove(i) }
    }
    private func remove(_ i: Int) {
        let top = i == layers.count - 1
        let l = layers.remove(at: i)
        guard top else { return }
        handover = l.origin
        restore = l.origin
        DispatchQueue.main.async { [weak self] in self?.handover = nil }
    }

    /// A control has focus: the next layer remembers it, and a hand-back to it is done.
    func landed(_ token: String) {
        lastFocus = token
        if restore == token { restore = nil }
    }
    /// Give focus back to a control. tvOS drops a request made in the same update that enables the target
    /// (the page under a closing layer), so it's asked again until it lands.
    func handBack(_ token: String, take: @escaping () -> Void) {
        take()
        for d in [0.0, 0.15, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in if self?.restore == token { take() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in if self?.restore == token { self?.restore = nil } }
    }

    /// Play a film or a series where the profile left it: a film at its saved place, a series on its saved
    /// episode (detailPlay in media.js), else from the first. `over` starts at the beginning whatever is saved (the
    /// menu's "Play from the start"). A series' episode list has to come first: the button shows it's working
    /// (PlayLabel) and a second press doesn't start a second player. `then` runs just before the player opens.
    func play(_ item: MediaItem, model: AppModel, over: Bool = false, then: (() -> Void)? = nil) {
        if item.kind == .movie { then?(); playing = PlayRequest(movie: item, from: over ? 0 : nil); return }
        guard starting == nil else { return }
        starting = item.key
        Task {
            let info = try? await model.seriesInfo(item)
            starting = nil
            guard let i = info, let s = i.seasons.first, let first = i.bySeason[s]?.first else {
                model.toast("This series has no episodes on your provider", .error); return
            }
            let saved = over ? nil : model.progress(item)?.ep.flatMap { i.episode(id: $0) }
            then?()
            playing = PlayRequest(episode: saved ?? first, from: over ? 0 : nil)
        }
    }
    func watch(_ c: Channel, zap: [Channel]) { playing = PlayRequest(channel: c, zap: zap) }
}

/// A row's head with buttons at its right end (Edit, See all). A short row has no card under those buttons, so Up
/// from its cards finds some other row and the buttons can't be reached. In a short row the head becomes a focus
/// section as wide as the row, and so do its cards: Up from any card goes to the buttons, Down from them comes back.
/// A long row keeps the plain head, where the cards under the buttons lead up to them (tvMove in tv.js has the same rule).
struct ShortRowHead: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.focusSection() } else { content }
    }
}

// MARK: billboard (bbFollow, bbShow and bbHide in tv.js)

/// What the billboard describes: the tile that has focus in a row of Home, Films or Series.
enum BillboardSubject {
    case media(MediaItem), channel(Channel), match(Match)
    /// A collection's tile in the Collections row: its row id, the row's title as the library has it (its hue is
    /// the collection's colour), its name and its films.
    case collection(id: String, title: String, name: String, films: [MediaItem])
    var id: String {
        switch self {
        case .media(let i): return "m:" + i.key
        case .channel(let c): return "c:" + c.key
        case .match(let m): return "s:" + m.key
        case .collection(let id, _, _, _): return "k:" + id
        }
    }
}

/// Where each row of a billboard page is, in the page's own coordinates, as the rows report it. Kept where the
/// page's scroll target behaviour can read it (that is asked on the main thread, outside the main actor's checks).
final class RowMap: @unchecked Sendable {
    private var frames: [String: (top: CGFloat, height: CGFloat, seq: Int)] = [:]
    private var seq = 0
    /// How far below its row's top a tile of a given height starts (a poster under its heading, a match card
    /// under a heading with buttons), learned from the rows already seen.
    private var leads: [Int: CGFloat] = [:]
    /// A row's place: how far the page has scrolled when the row's top sits just under the billboard. The page
    /// starts with the scroll view's reach above the screen (BillboardLead), which is counted out.
    private func rest(top: CGFloat) -> CGFloat { top - Lamp.billboardReach - Lamp.billboard - Lamp.billboardGap }
    func top(_ row: String) -> CGFloat? { frames[row]?.top }
    func set(_ row: String, top: CGFloat, height: CGFloat) { seq += 1; frames[row] = (top, height, seq) }
    /// The top of the row furthest down the page.
    var lastTop: CGFloat { frames.values.map(\.top).max() ?? 0 }
    /// Where the page should rest for a control with this frame on the page. In a row: the row's top just under
    /// the billboard. Above every row (the hero's buttons, the page's own bar): the page's top. Below the rows
    /// heard from so far: tvOS can focus a tile in a row that is built but not yet on screen, and that row says
    /// where it is only once it shows, so its top is worked out from the tile (the page's own move puts it
    /// exactly once the row is up). A row that has left the page may still be on the books where another has
    /// moved up: the one heard from last counts.
    func rest(for f: CGRect) -> CGFloat? {
        var hit: (top: CGFloat, seq: Int)?, first = CGFloat.infinity
        for r in frames.values {
            first = min(first, r.top)
            if f.midY >= r.top, f.midY < r.top + r.height, r.seq > (hit?.seq ?? -1) { hit = (r.top, r.seq) }
        }
        let kind = Int(f.height.rounded())
        if let hit { leads[kind] = f.minY - hit.top; return rest(top: hit.top) }
        guard first.isFinite else { return nil }
        return f.midY < first ? 0 : rest(top: f.minY - (leads[kind] ?? Lamp.rowHead))
    }
    /// The place of the row this frame lies in, for a frame that is no tile: the stand-in the focus sits on
    /// while a row builds the tiles further along it. Nil outside every row on the books.
    func rest(inRowAt f: CGRect) -> CGFloat? {
        var hit: (top: CGFloat, seq: Int)?
        for r in frames.values where f.midY >= r.top && f.midY < r.top + r.height && r.seq > (hit?.seq ?? -1) { hit = (r.top, r.seq) }
        return hit.map { rest(top: $0.top) }
    }
}

/// One per page that has a billboard. The tiles in its rows write here when focus lands on them; the billboard
/// reads it a moment later, and the page keeps that row just under the billboard. The page's own view doesn't
/// watch it, so moving the remote redraws the billboard and nothing else.
@MainActor
final class Billboard: ObservableObject {
    /// What is drawn. It follows the focus 300 ms behind, so fast scrolling stays calm.
    @Published private(set) var shown: BillboardSubject?
    /// Counts what has been drawn: a new title is laid over the one before it.
    @Published private(set) var turn = 0
    /// A tile in the rows (or a row's own button) has focus: the billboard is up.
    @Published private(set) var on = false
    /// The row with focus: its heading goes just under the billboard.
    private(set) var row: String?
    /// Where the page should go: back to its top (focus is on the hero's buttons), a row to its place under the
    /// billboard, or to a control that sits elsewhere (an error's Try again). One value with a count, so when the
    /// remote moves faster than the screen redraws the page follows the last move and not the order they're read in.
    enum Place: Equatable { case top, row(String), spot(String) }
    @Published private(set) var move: (turn: Int, to: Place) = (0, .top)
    /// The top of the last row on the page: the page ends one screenful under that row's place (BillboardTail).
    @Published private(set) var lastTop: CGFloat = 0
    /// The control at the top of the page that takes focus when Menu is pressed in a row (Router.restore's token).
    let home: String
    nonisolated let rows = RowMap()
    private var want: String?
    private var wait: Task<Void, Never>?
    private var wipe: Task<Void, Never>?
    init(home: String) { self.home = home }

    /// The names the page scrolls to, and the space its rows measure themselves in.
    static let topMark = "bb:top", space = "bb:page"
    static func mark(_ row: String) -> String { "bb:row:" + row }
    /// The billboard and the gap under it: where a row's top sits.
    static let above = Lamp.billboard + Lamp.billboardGap
    /// The screen's height and the scroll view's reach past its foot (Lamp.billboardReach), as the scroller
    /// measures them. The page's foot is sized from it.
    @Published var reach: CGFloat = UIScreen.main.bounds.height

    /// Focus is on a tile of this row.
    func land(_ s: BillboardSubject, row: String) {
        wipe?.cancel()
        place(row)
        if want == s.id, on { return }
        want = s.id
        wait?.cancel()
        // The first one shows at once: nothing is on screen yet to thrash.
        if !on || shown == nil { show(s); on = true; return }
        wait = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Lamp.billboardWait * 1e9))
            if !Task.isCancelled { self?.show(s) }
        }
    }
    private func show(_ s: BillboardSubject) {
        if shown?.id == s.id { return }
        shown = s; turn += 1
    }
    private func place(_ row: String) {
        if self.row != row { self.row = row; go(.row(row)) }
    }
    /// The page's foot has been measured. If the row with focus is the last one, it asked for its place before
    /// the page was long enough to give it: it goes there now. (Only the last row: rows being built further
    /// down change the foot too, and sending the page back to the row with focus then undid a move in progress.)
    func settle() {
        guard on, let row, let top = rows.top(row), abs(top - rows.lastTop) < 1 else { return }
        go(.row(row))
    }
    private func go(_ to: Place) { move = (move.turn + 1, to) }
    /// Focus is on one of the row's own buttons (Edit, See all): the billboard keeps what it shows. Coming to
    /// the row by that button (Down from the hero, in a short row), it shows the row's first tile.
    func hold(row: String, first: BillboardSubject?) {
        guard on else { if let first { land(first, row: row) }; return }
        wait?.cancel(); want = shown?.id
        place(row)
    }
    /// A row says where it is on the page. If it's the row with focus and it has moved (rows arrived above it),
    /// it's put back in its place.
    func note(_ row: String, frame f: CGRect) {
        let was = rows.top(row)
        rows.set(row, top: f.minY, height: f.height)
        let last = rows.lastTop
        if abs(last - lastTop) > 0.5 { lastTop = last }
        if self.row == row, on, let was, abs(was - f.minY) > 1 { go(.row(row)) }
    }
    /// Focus has left the rows. From the hero's buttons and the page's own controls the page goes back to its top.
    func leave(top: Bool = true) {
        wait?.cancel(); want = nil
        row = nil
        if top { go(.top) }
        guard on else { return }
        on = false
        wipe?.cancel()
        wipe = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((Theme.Motion.panel + 0.06) * 1e9))
            if !Task.isCancelled { self?.shown = nil }
        }
    }
    /// Focus is on a control that is neither in a row nor at the page's top: the billboard goes and the page shows it.
    func reveal(_ id: String) {
        leave(top: false)
        go(.spot(id))
    }
    /// Menu, pressed in a row: back to the top of the page first, with focus on the hero's Play. From there Menu
    /// goes on to the tab bar as it always did.
    func menu(_ router: Router) {
        leave()
        router.restore = home
    }
}

/// On a page with a billboard tvOS still scrolls to follow the focus, but to the page's place for it. Left alone
/// it puts the focused tile where it likes (a poster in the first row of Films ends with its heading behind the
/// billboard), and the page's own move then ran against it: whichever was asked for last decided where the row
/// stopped. So tvOS is given the destination: the row of the control it has just focused, just under the
/// billboard; the page's top for the hero's buttons and the page's own bar. The page's own scrollTo (a target
/// with an anchor) passes through as it is, and goes to the same place.
struct BillboardScroll: ScrollTargetBehavior {
    let rows: RowMap?
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard let rows, context.axes.contains(.vertical), target.anchor == nil else { return }
        let content = context.contentSize, container = context.containerSize
        let rest: CGFloat? = MainActor.assumeIsolated {
            guard let seen = FocusProbe.focused(content: content, container: container) else { return nil }
            // Down pressed faster than rows are built: for each row not built yet SwiftUI gives the focus to a
            // stand-in where that row will be, and tvOS scrolls to it, which is what gets the row built and a
            // real tile under the focus. That scroll is left exactly as tvOS proposes it. (Holding the page at
            // the row before it left the stand-in's row unbuilt: quick presses moved nothing.)
            // Right or Left pressed faster than a row builds its tiles: the stand-in is inside a row the page
            // knows, and the page stays at that row's place. (Left to tvOS, the page rose by the height of the
            // row's heading and the heading ended behind the billboard.)
            if seen.filler { return rows.rest(inRowAt: seen.frame) }
            return rows.rest(for: seen.frame)
        }
        guard let rest else { return }
        // The target is a rect to bring on screen, moving as little as it takes. The scroll view is taller than
        // the screen (billboardScroll), so a screenful is already "on screen" wherever it is: the whole of what
        // the scroll view should show is named, lined up by its top, and there is one place that satisfies it.
        let y = min(max(0, rest), max(0, content.height - container.height))
        target.rect = CGRect(x: target.rect.minX, y: y, width: target.rect.width, height: container.height)
        target.anchor = .top
    }
}

/// The control the remote is on, as tvOS has it at this instant: where it is on the page (in the page's own
/// scroll view, found by its sizes among the control's ancestors: nil when the focus is somewhere else, a
/// sheet over the page), and whether it is one of the stand-ins SwiftUI gives the focus when a scroll view
/// has more to show but nothing there to focus.
@MainActor
enum FocusProbe {
    static var system: UIFocusSystem? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first.flatMap { UIFocusSystem.focusSystem(for: $0) }
    }
    static func isFiller(_ item: UIFocusItem) -> Bool { String(describing: type(of: item)).contains("Filler") }
    /// Where the control with focus sits on screen at this instant, as it is laid out (before its lift).
    static func focusedOnScreen() -> CGRect? {
        guard let item = system?.focusedItem, !isFiller(item),
              let space = item.parentFocusEnvironment?.focusItemContainer?.coordinateSpace,
              let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return nil }
        let r = space.convert(item.frame, to: w.coordinateSpace)
        return r.width > 1 && r.height > 1 ? r : nil
    }
    static func focused(content: CGSize, container: CGSize) -> (frame: CGRect, filler: Bool)? {
        guard let item = system?.focusedItem else { return nil }
        var page: UIScrollView?, up: UIFocusEnvironment? = item.parentFocusEnvironment
        while let e = up, page == nil {
            if let s = e as? UIScrollView, abs(s.bounds.height - container.height) < 1, abs(s.contentSize.height - content.height) < 1 { page = s }
            up = e.parentFocusEnvironment
        }
        guard let page else { return nil }
        let filler = isFiller(item)
        if let v = item as? UIView { return (v.convert(v.bounds, to: page), filler) }
        guard let space = item.parentFocusEnvironment?.focusItemContainer?.coordinateSpace else { return nil }
        return (space.convert(item.frame, to: page), filler)
    }
}

private struct BillboardKey: EnvironmentKey { static let defaultValue: Billboard? = nil }
private struct BillboardRowKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    /// The page's billboard: on Home, Films and Series while they show their hero and rows. Nil everywhere else.
    var billboard: Billboard? { get { self[BillboardKey.self] } set { self[BillboardKey.self] = newValue } }
    /// The row a tile sits in, on a page with a billboard. The tile tells the billboard when it has focus, and a
    /// poster leaves its caption out, since the billboard says it. Nil in grids and on pages without one.
    var billboardRow: String? { get { self[BillboardRowKey.self] } set { self[BillboardRowKey.self] = newValue } }
}

/// A row on a page with a billboard: its tiles learn the row's key, the row says where it is on the page, a mark
/// at its top is what the page scrolls into place, and Menu inside it goes back to the top of the page.
struct BillboardRow: ViewModifier {
    let key: String
    @Environment(\.billboard) private var board
    @EnvironmentObject private var router: Router
    func body(content: Content) -> some View {
        content
            .environment(\.billboardRow, board == nil ? nil : key)
            // Behind the row and no taller than a line: laid over it and reaching down the screen, the mark covered
            // the top of the next row's cards, and tvOS won't give the focus to a control that something covers.
            .background(alignment: .top) { if board != nil { Color.clear.frame(height: 1).id(Billboard.mark(key)) } }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Billboard.space)) } action: { f in board?.note(key, frame: f) }
            .onExitCommand(perform: board == nil ? nil : { board?.menu(router) })
    }
}
/// A row's own button (Edit, See all, Remove from Home): the billboard stays up with what it last showed.
struct BillboardHold: ViewModifier {
    /// The row's first tile: what the billboard shows when focus comes to the row by this button.
    var first: BillboardSubject?
    @Environment(\.billboard) private var board
    @Environment(\.billboardRow) private var row
    func body(content: Content) -> some View { content.onFocus { if let row { board?.hold(row: row, first: first) } } }
}
/// A control of the page that isn't in a row (the hero's buttons report themselves; this is for the rest): with
/// focus on it the billboard goes. One at the page's top takes the page back there. One further down (an
/// error's Try again) gives its own name, and the page shows it where it is.
struct BillboardOff: ViewModifier {
    var spot: String?
    @Environment(\.billboard) private var board
    func body(content: Content) -> some View {
        if let spot { content.id(spot).onFocus { board?.reveal(spot) } }
        else { content.onFocus { board?.leave() } }
    }
}
extension View {
    func billboardRow(_ key: String) -> some View { modifier(BillboardRow(key: key)) }
    func billboardOff(spot: String? = nil) -> some View { modifier(BillboardOff(spot: spot)) }
    /// The page's scroll view, on a page with a billboard (nil where it has none: the scroll is tvOS's own).
    /// It reaches past the screen's head and foot, out of sight. A lazy stack builds only the rows inside its
    /// scroll view, so with the scroll view ending at the screen's edges the row after next didn't exist yet: two
    /// quick presses of Down (or Up) found one real row and then a stand-in, and landed short. With the reach,
    /// the rows either side are real before they're on screen and every press finds its row. The page's
    /// first child (BillboardLead) is as tall as the reach above, so the page still starts at the screen's top.
    func billboardScroll(_ board: Billboard?) -> some View {
        scrollTargetBehavior(BillboardScroll(rows: board?.rows))
            .padding(.vertical, board == nil ? 0 : -Lamp.billboardReach)
    }
}

/// The foot of a billboard page: room under the last row for it to rise to its place under the billboard, and
/// no more. The page ends exactly one screen under that place, whatever sits between the row and this (a note,
/// rows on their way). With more than that below it, the page had something left to show with nothing in it to
/// focus, so Down on the last row took the focus off its tile and slid the page on.
struct BillboardTail: View {
    @ObservedObject var board: Billboard
    @State private var top: CGFloat = 0
    var body: some View {
        let height = max(0, (board.lastTop + board.reach - Billboard.above - top).rounded(.up))
        Color.clear.frame(height: height)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Billboard.space)).minY } action: { top = $0 }
            // The last row asked for its place before this was measured: it's asked for again.
            .onChange(of: height) { _, _ in board.settle() }
            .accessibilityHidden(true)
    }
}

/// The head of a billboard page: the page's first child, with the mark the page scrolls back to. On a page with
/// a billboard it starts with empty room as tall as the scroll view's reach above the screen, so what follows
/// (the hero) begins at the screen's top when the page is at its start.
struct BillboardLead<Content: View>: View {
    var on: Bool
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: on ? Lamp.billboardReach : 0)
            content
        }
        .id(Billboard.topMark)
    }
}

/// Moves the page where the billboard needs it: the row with focus just under it, or the page at its top.
/// It sits behind the scroll view and is the one thing there that watches the billboard.
struct BillboardScroller: View {
    @ObservedObject var board: Billboard
    let proxy: ScrollViewProxy
    /// How far the scroll view reaches past the screen each way (billboardScroll), on a page with a billboard.
    var reach: CGFloat = 0
    var body: some View {
        GeometryReader { g in
            // scrollTo lines a point of the view up with the same point of the scroll view, counted down the
            // scroll view's whole height. That starts `reach` above the screen and ends `reach` below it, so
            // a place on the screen is counted from there.
            let screen = g.size.height, h = max(1, screen + 2 * reach)
            Color.clear
                .onChange(of: board.move.turn) { _, _ in
                    switch board.move.to {
                    case .top: go(Billboard.topMark, .top)
                    // The mark is a line at the row's top: it goes just under the billboard.
                    case .row(let r): go(Billboard.mark(r), UnitPoint(x: 0.5, y: (reach + Billboard.above) / h))
                    // The middle of the screen.
                    case .spot(let id): go(id, UnitPoint(x: 0.5, y: (reach + screen / 2) / h))
                    }
                }
                .onAppear { board.reach = screen + reach }
                .onChange(of: screen + reach) { _, v in board.reach = v }
        }
        .allowsHitTesting(false)
    }
    func go(_ id: String, _ anchor: UnitPoint) {
        withAnimation(Theme.Motion.ease(Theme.Motion.page)) { proxy.scrollTo(id, anchor: anchor) }
    }
}

// MARK: a poster grows into its page

/// The copy of a poster that grows into the page it opens: the picture, and where the tile stood on screen.
struct Grow: Identifiable {
    let id = UUID()
    var art: UIImage
    var frame: CGRect
}
@MainActor
final class GrowStage: ObservableObject { @Published var now: Grow? }

/// Drawn over the page a poster opens (.fx-grow sits above .detail on the web): the poster's picture starts
/// where the tile is, grows about its centre and fades while the page comes in under it. Page time, the one curve.
struct GrowLayer: View {
    @ObservedObject var stage: GrowStage
    var body: some View {
        GeometryReader { g in
            // The tile's place is in screen coordinates; this view's own start may sit inside the safe area.
            let o = g.frame(in: .global).origin
            if let grow = stage.now {
                GrowCopy(grow: grow, origin: o) { if stage.now?.id == grow.id { stage.now = nil } }.id(grow.id)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
struct GrowCopy: View {
    let grow: Grow
    let origin: CGPoint
    let done: () -> Void
    @State private var out = false
    var body: some View {
        Image(uiImage: grow.art).resizable().aspectRatio(contentMode: .fill)
            .frame(width: grow.frame.width, height: grow.frame.height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            .scaleEffect(out ? Lamp.grow : 1)
            .opacity(out ? 0 : 1)
            .position(x: grow.frame.midX - origin.x, y: grow.frame.midY - origin.y)
            .onAppear { withAnimation(Lamp.ease(Theme.Motion.page)) { out = true } }
            .task {
                try? await Task.sleep(nanoseconds: UInt64((Theme.Motion.page * Lamp.slow + 0.1) * 1e9))
                done()
            }
    }
}

/// A button that opens a layer: it says when it has focus, and takes focus back when that layer closes.
/// (Poster tiles and the Home hero do this themselves, with the focus state they already keep.)
struct ReturnFocus: ViewModifier {
    @EnvironmentObject var router: Router
    @FocusState private var focused: Bool
    @State private var token = UUID().uuidString
    func body(content: Content) -> some View {
        content.focused($focused)
            .onChange(of: focused) { _, f in if f { router.landed(token) } }
            .onChange(of: router.restore) { _, t in if t == token { router.handBack(token) { focused = true } } }
    }
}
extension View {
    func returnsFocus() -> some View { modifier(ReturnFocus()) }
}

/// Focus is light: the focused card wears the ivory edge and throws an amber glow below it, over the system's own
/// lift (--focus in tokens.css). The glow is drawn here, around the card. The edge is drawn by `.lampEdge()` on the
/// card's label, so it grows and tilts with the card; this tells the label when it's lit.
struct LampGlow: ViewModifier {
    /// A card's glow is quieter than a button's: at card size the full one read as a muddy box over the captions.
    var glow: Color = Lamp.cardGlow
    @FocusState private var lit: Bool
    func body(content: Content) -> some View {
        content.focused($lit)
            .environment(\.lampLit, lit)
            .shadow(color: lit ? glow : .clear, radius: lit ? Theme.Focus.glowRadius : 0, x: 0, y: lit ? Theme.Focus.glowY : 0)
            .animation(Theme.Motion.ease(Theme.Motion.focus), value: lit)
    }
}
struct OnFocus: ViewModifier {
    let act: () -> Void
    @FocusState private var on: Bool
    func body(content: Content) -> some View { content.focused($on).onChange(of: on) { _, v in if v { act() } } }
}
/// The ivory edge of focus, on the label of a card that has `.lampGlow()`: the card's own corner, the line drawn
/// inside the card's bounds so the card's clip can't thin it.
struct LampEdge: ViewModifier {
    var radius: CGFloat = Theme.Radius.tile
    @Environment(\.lampLit) private var lit
    func body(content: Content) -> some View {
        content.overlay {
            if lit { RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.text, lineWidth: Theme.Focus.edge).allowsHitTesting(false) }
        }
    }
}
extension View {
    func lampGlow(_ glow: Color = Lamp.cardGlow) -> some View { modifier(LampGlow(glow: glow)) }
    /// Says when the remote lands on this control (the guide's preview follows the focus).
    func onFocus(_ act: @escaping () -> Void) -> some View { modifier(OnFocus(act: act)) }
    func lampEdge(_ radius: CGFloat = Theme.Radius.tile) -> some View { modifier(LampEdge(radius: radius)) }
}

// MARK: Lamp: buttons, lit rows, switches, skeletons

/// Values the tokens don't name yet (tokens.json is where they belong).
enum Lamp {
    /// Badges and tags: the small corner the system allows.
    static let badge = Theme.Radius.badge
    /// The skeleton's slow pulse, in seconds.
    static let pulse = 1.1 // token? motion.pulse
    /// A list row lifts less than a button: at a button's 1.06 a rail row would run out of the rail.
    static let rowLift: CGFloat = 1.02 // token? focus.rowScale
    /// The Top 10 numerals, sized off the poster as on the web (.t10-n and .t10-track): the figure is 1.36 poster
    /// widths tall, each place in the row is 1.6 poster widths wide with the poster at its right, and the figure
    /// stands at the left behind the poster's edge. Its line drops `rankDrop` of its size so its foot is on the
    /// poster's bottom edge. `rankCaption` is the height of the caption under a poster in a row that has one.
    static let rankScale: CGFloat = 1.36, rankColumn: CGFloat = 1.6, rankDrop: CGFloat = 0.23, rankCaption: CGFloat = 84 // token? type.rank
    /// Two figures need a wider place: the tenth is this many posters wide (.t10-two), so "10" stands whole beside its poster.
    static let rankColumnTwo: CGFloat = 1.95 // token? type.rank
    /// A round button's side, and its compact size in row headers.
    static let round: CGFloat = 72, roundCompact: CGFloat = 54 // token? layout.button
    /// Second lines and counts on the ivory fill of focus: the ink at this strength (the system's second level is too faint there).
    static let quietInk = 0.7 // token? focus.quietInk
    /// The amber edge of what's picked or yours (a picked country, a followed team's match): its strength and width.
    static let pickEdge = 0.6, pickLine: CGFloat = 2 // token? focus.pick
    /// The glow under a focused card (poster, channel, match): a button keeps Theme.Focus.glow.
    static let cardGlow = Theme.accent.opacity(0.38) // token? focus.cardGlow
    /// The favorite star on a channel card.
    static let star: CGFloat = 20 // token? type.mark
    /// The captions under tiles are blocks of one height, so a row lines up whatever each tile has to say:
    /// under a poster two lines of name and the year line, under a channel its name and what's on.
    static let posterCaption = ceil(UIFont.systemFont(ofSize: Theme.Size.body, weight: .medium).lineHeight * 2 + 2 + UIFont.systemFont(ofSize: Theme.Size.caption).lineHeight)
    static let channelCaption = ceil(UIFont.systemFont(ofSize: Theme.Size.body, weight: .medium).lineHeight + 2 + UIFont.systemFont(ofSize: Theme.Size.caption).lineHeight)
    /// The guide's preview strip: a line of facts, the title, two lines of what it's about.
    static let preview: CGFloat = 146 // token? layout.preview
    /// The billboard: 46% of the screen's height (--bb-h in tv.css, 331px of 720), and how far under it the
    /// focused row's heading sits.
    static let billboard: CGFloat = 497, billboardGap: CGFloat = 21 // token? layout.billboard
    /// The billboard follows the focus this far behind, in seconds (BB_WAIT in tv.js).
    static let billboardWait = 0.3 // token? motion.settle
    /// How far past the screen's head and foot a billboard page's scroll view reaches, so the rows there are
    /// built: two poster rows and the start of a third, each way.
    static let billboardReach: CGFloat = 1100 // token? layout.billboardReach
    /// The player: its scrubber at rest and with the remote on it, the knob, and the top buttons (6, 10, 22 and
    /// 52px on the web). Arrow presses closer together than `heldKey` seconds come from a key that is held down.
    static let scrub: CGFloat = 9, scrubLit: CGFloat = 15, knob: CGFloat = 33, playerTop: CGFloat = 78, heldKey = 0.15 // token? layout.player
    /// An episode's card on a title's page (.ecard: 300px), and the posters in its More like this row.
    static let episode: CGFloat = 450, morePoster: CGFloat = 220 // token? layout.detail
    /// A collection's tile in the Collections row.
    static let collection: CGFloat = 220 // token? layout.collection
    /// Live TV's list: a line is 87 tall with its logo plate at 138 by 78 (58px, 92 by 52 on the web), lines 6
    /// apart; the preview beside it is 558 wide (372px).
    static let line: CGFloat = 87, linePlate = CGSize(width: 138, height: 78), lineGap: CGFloat = 6, livePreview: CGFloat = 558 // token? layout.liveList
    /// The Continue watching card: 21% of the screen's width (--uw in pages.css), and its caption block (two lines
    /// of name, one of what's left). The bar along a picture's foot is 6 tall (4px on the web).
    static let upNext: CGFloat = 403, watchBar: CGFloat = 6 // token? layout.upNext
    static let upNextCaption = ceil(UIFont.systemFont(ofSize: Theme.Size.body, weight: .medium).lineHeight * 2 + 2 + UIFont.systemFont(ofSize: Theme.Size.body).lineHeight)
    /// From a row's top to its tiles, for a row not yet measured: a heading, its gap and the room the focused
    /// card grows into (a poster row's own numbers).
    static let rowHead: CGFloat = 75
    /// A poster grows into its page: how large its copy gets while it fades.
    static let grow: CGFloat = 2.2 // token? motion.grow
    /// The system's lift of a focused card, as measured on screen: it adds 36 points to the card's longer side
    /// (a 250 by 375 poster grows 1.096 times, a 300 by 169 channel card 1.12 times).
    static func cardLift(_ size: CGSize) -> CGFloat { 1 + 36 / max(1, max(size.width, size.height)) }
    /// The profile picker's first showing: the size an avatar starts at in the middle of the row, and how long
    /// each waits after the one on its left, in seconds.
    static let fromSplash: CGFloat = 0.4, stagger = 0.05 // token? motion.stagger
    /// How long tvOS takes to fade a launching app in, in seconds: the picker's cards wait this long at launch.
    static let launchHold = 0.35 // token? motion.launchHold
    /// Theme's one curve for a given time. A debug build can stretch it (-lumenSlow 10) so a simulator
    /// screenshot catches a move part-way.
    static func ease(_ d: Double) -> Animation { Theme.Motion.ease(d * slow) }
    static let slow: Double = {
        #if DEBUG
        let s = UserDefaults.standard.double(forKey: "lumenSlow")
        return s > 0 ? s : 1
        #else
        return 1
        #endif
    }()
}

private struct LampLitKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The control this view is drawn inside has focus: for labels that light themselves (a person's face).
    var lampLit: Bool { get { self[LampLitKey.self] } set { self[LampLitKey.self] = newValue } }
}
private struct RowLitKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The lit row this view is drawn inside has focus, so it sits on the ivory fill.
    var rowLit: Bool { get { self[RowLitKey.self] } set { self[RowLitKey.self] = newValue } }
}
/// Inside a lit row, something with a colour of its own at rest (the amber tick of a picked country): on the ivory
/// fill of focus it takes the row's ink, where amber would not read.
struct RestTint: ViewModifier {
    var color: Color
    @Environment(\.rowLit) private var lit
    func body(content: Content) -> some View { content.foregroundStyle(lit ? Theme.accentInk : color) }
}
extension View {
    func restTint(_ color: Color) -> some View { modifier(RestTint(color: color)) }
}

/// Every button that isn't a tile or a list row. Primary (Play, Watch live, Save, Connect, Try again) is ivory with
/// ink, at rest and focused. Secondary sits on surface2 and turns ivory when the remote is on it. A chip is a tab:
/// amber while it's the one selected. Focus lifts the button and throws the amber glow below it; pressing sets it down.
struct LampButtonStyle: ButtonStyle {
    enum Kind: Equatable { case primary, secondary, chip(on: Bool) }
    var kind: Kind = .secondary
    /// A single icon: drawn in a circle.
    var round = false
    /// Row headers and inline actions: the caption size.
    var compact = false
    /// Remove, Delete, Reset: the label in liveText.
    var danger = false
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, kind: kind, round: round, compact: compact, danger: danger) }
    struct Look: View {
        let configuration: Configuration
        var kind: Kind, round: Bool, compact: Bool, danger: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var still
        var fill: Color {
            if focused { return Theme.text }
            switch kind { case .primary: return Theme.text; case .secondary: return Theme.surface2; case .chip(let on): return on ? Theme.accent : Theme.surface3 }
        }
        var ink: Color {
            if focused || kind == .primary || kind == .chip(on: true) { return Theme.accentInk }
            return danger ? Theme.liveText : Theme.text
        }
        var body: some View {
            let side = compact ? Lamp.roundCompact : Lamp.round
            configuration.label
                .font(.system(size: compact ? Theme.Size.caption : Theme.Size.label, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(ink)
                .tint(ink)
                .padding(.horizontal, round ? 0 : compact ? 22 : 30)
                .frame(minWidth: side, minHeight: side)
                .background { if round { Circle().fill(fill) } else { RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(fill) } }
                .scaleEffect(focused && !configuration.isPressed && !still ? Theme.Focus.scale : 1)
                .shadow(color: focused ? Theme.Focus.glow : .clear, radius: focused ? Theme.Focus.glowRadius : 0, x: 0, y: focused ? Theme.Focus.glowY : 0)
                .opacity(enabled ? 1 : 0.4)
                .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
                .animation(Theme.Motion.ease(Theme.Motion.focus), value: configuration.isPressed)
        }
    }
}
extension ButtonStyle where Self == LampButtonStyle {
    static func lamp(_ kind: LampButtonStyle.Kind = .secondary, round: Bool = false, compact: Bool = false, danger: Bool = false) -> LampButtonStyle {
        LampButtonStyle(kind: kind, round: round, compact: compact, danger: danger)
    }
}

/// A row in a list (the rail, the guide's channels, episodes, search results, menus and panels): focus is an ivory
/// fill with ink text, and the selected row that isn't focused sits on surface2 with ivory text. No stripes.
/// Quieter text inside a row (a second line, a count) uses `.secondary`, so it follows the fill it sits on: the
/// row sets that level itself, and on the ivory fill it is the ink at `Lamp.quietInk`.
struct LitRow: ButtonStyle {
    var on = false
    /// Picked in a checklist (a country): the raised surface with an amber edge. Ivory stays for focus alone.
    var picked = false
    /// The fill at rest, for rows that are cards of their own (a search result); clear inside a panel.
    var rest: Color = .clear
    var padH: CGFloat = 18, padV: CGFloat = 12
    /// Big rows with room around them (episodes) throw the glow too.
    var glow = false
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, on: on, picked: picked, rest: rest, padH: padH, padV: padV, glow: glow) }
    struct Look: View {
        let configuration: Configuration
        var on: Bool, picked: Bool, rest: Color, padH: CGFloat, padV: CGFloat, glow: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            let _ = Perf.hit("LitRow") // PERF
            configuration.label
                .padding(.horizontal, padH).padding(.vertical, padV)
                .foregroundStyle(focused ? AnyShapeStyle(Theme.accentInk) : AnyShapeStyle(Theme.text),
                                 focused ? AnyShapeStyle(Theme.accentInk.opacity(Lamp.quietInk)) : AnyShapeStyle(Theme.text.secondary))
                .tint(focused ? Theme.accentInk : Theme.text)
                .environment(\.rowLit, focused)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.tile).fill(focused ? Theme.text : on || picked ? Theme.surface2 : rest))
                .overlay { if picked && !focused { RoundedRectangle(cornerRadius: Theme.Radius.tile).strokeBorder(Theme.accent.opacity(Lamp.pickEdge), lineWidth: Lamp.pickLine) } }
                .scaleEffect(focused && !still ? Lamp.rowLift : 1)
                .shadow(color: glow && focused ? Theme.Focus.glow : .clear, radius: glow && focused ? Theme.Focus.glowRadius : 0, x: 0, y: glow && focused ? Theme.Focus.glowY : 0)
                .opacity(enabled ? 1 : 0.4)
                .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
        }
    }
}

/// A switch as a lit row: the label, and a pill that is amber while it's on (off, it sits on surface3).
struct LitToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 24) {
                configuration.label.font(.system(size: Theme.Size.body))
                Spacer(minLength: 24)
                SwitchPill(on: configuration.isOn)
            }
        }
        .buttonStyle(LitRow(rest: Theme.surface))
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

/// The switch itself: amber while it's on, surface3 while it's off.
struct SwitchPill: View {
    var on: Bool
    var body: some View {
        Capsule().fill(on ? Theme.accent : Theme.surface3).frame(width: 76, height: 42)
            .overlay(alignment: on ? .trailing : .leading) { Circle().fill(on ? Theme.accentInk : Theme.text2).padding(5) }
            .animation(Theme.Motion.ease(Theme.Motion.focus), value: on)
            .accessibilityHidden(true)
    }
}

/// For a button whose label lights itself (a person's face, a colour dot): no platter, only the lift.
struct FocusLift: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration) }
    struct Look: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            configuration.label
                .environment(\.lampLit, focused)
                .scaleEffect(focused && !configuration.isPressed && !still ? Theme.Focus.scale : 1)
                .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
        }
    }
}

/// What's on its way: a block of surface2 at the real thing's size, pulsing slowly (still under Reduce Motion).
struct Skeleton: View {
    var radius: CGFloat = Theme.Radius.tile
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var dim = false
    var body: some View {
        RoundedRectangle(cornerRadius: radius).fill(Theme.surface2)
            .opacity(dim ? 0.5 : 1)
            .onAppear { if !still { withAnimation(.easeInOut(duration: Lamp.pulse).repeatForever(autoreverses: true)) { dim = true } } }
            .accessibilityHidden(true)
    }
}

/// A row that hasn't loaded: its title and tile-shaped blocks where the tiles will be.
struct RowSkeleton: View {
    /// Posters by default; channels are 16:9.
    var width: CGFloat = Theme.tileW
    var ratio: CGFloat = 1.5
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Skeleton(radius: Lamp.badge).frame(width: 320, height: Theme.Size.row).padding(.leading, Theme.gutter)
            HStack(spacing: 36) { ForEach(0..<8, id: \.self) { _ in Skeleton().frame(width: width, height: width * ratio) } }
                .padding(.leading, Theme.gutter).padding(.top, 26).padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading).clipped()
        }
    }
}

extension AnyTransition {
    /// Panels and toasts slide in; under Reduce Motion they fade.
    static func lampSlide(_ edge: Edge, still: Bool) -> AnyTransition { still ? .opacity : .move(edge: edge).combined(with: .opacity) }
}

/// A choice between a few (Channels | Guide, the stream format): a row of chips, where the system's segmented control
/// stood (it drew a darker rectangle behind its rounded shape and a grey selection). The one picked is amber, the
/// one the remote is on is ivory, and Select picks.
struct LampTabs<T: Hashable>: View {
    @Binding var selection: T
    let options: [(label: String, value: T)]
    /// Inside a row of a list: the caption size.
    var compact = false
    var body: some View {
        HStack(spacing: compact ? 12 : 16) {
            ForEach(options.indices, id: \.self) { i in
                let o = options[i]
                Button(o.label) { selection = o.value }
                    .buttonStyle(.lamp(.chip(on: selection == o.value), compact: compact))
                    .accessibilityAddTraits(selection == o.value ? .isSelected : [])
            }
        }
    }
}

/// A text field in Lamp: the second surface at the tile radius, a magnifier and the placeholder in muted, what's
/// typed in ivory, and focus as the ivory edge with the glow. The system's field stays where it was, to take the
/// focus and open the keyboard, but drawn almost clear: its own platter is a dark pill at rest and a white one in
/// focus, and the text on it was near invisible. What shows is drawn here, behind it.
struct LampField: View {
    let placeholder: String
    @Binding var text: String
    var icon: String? = "magnifyingglass"
    @FocusState private var focused: Bool
    init(_ placeholder: String, text: Binding<String>, icon: String? = "magnifyingglass") { self.placeholder = placeholder; _text = text; self.icon = icon }
    var body: some View {
        TextField(placeholder, text: $text)
            .focused($focused)
            // Above zero, so the focus engine still counts it as there.
            .opacity(0.02)
            .frame(maxWidth: .infinity).frame(height: Lamp.round)
            .background {
                HStack(spacing: 14) {
                    if let icon { Image(systemName: icon).foregroundStyle(Theme.muted) }
                    Text(text.isEmpty ? placeholder : text).foregroundStyle(text.isEmpty ? Theme.muted : Theme.text).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: Theme.Size.body))
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
                .overlay { if focused { RoundedRectangle(cornerRadius: Theme.Radius.tile).strokeBorder(Theme.text, lineWidth: Theme.Focus.edge) } }
                .shadow(color: focused ? Theme.Focus.glow : .clear, radius: focused ? Theme.Focus.glowRadius : 0, x: 0, y: focused ? Theme.Focus.glowY : 0)
                .accessibilityHidden(true)
            }
            .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
    }
}

/// The system's own field turns white in focus: what's typed on it turns dark with it, or it can't be read.
struct FieldInk: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View { content.focused($focused).foregroundStyle(focused ? Theme.accentInk : Theme.text) }
}
extension View { func fieldInk() -> some View { modifier(FieldInk()) } }

/// "Play" with a spinner in place of the icon while a series' episodes are fetched.
struct PlayLabel: View {
    @EnvironmentObject var router: Router
    @EnvironmentObject var model: AppModel
    let item: MediaItem
    var body: some View {
        // "Resume" once the profile has a place in it (the hero's and the pull-out's button on the web).
        let title = model.progress(item) != nil ? "Resume" : "Play"
        if router.starting == item.key { HStack(spacing: 14) { ProgressView().tint(Theme.accentInk); Text(title) } }
        else { Label(title, systemImage: "play.fill") }
    }
}

/// A player button says what it is while it has focus (.wbtn:focus::after in tv.css): a small chip under it,
/// ivory on near black. One at the screen's right edge keeps its chip inside the screen (`edge: .trailing`).
struct SaysWhat: ViewModifier {
    let label: String
    var edge: HorizontalAlignment = .center
    @FocusState private var lit: Bool
    static let height = ceil(UIFont.systemFont(ofSize: Theme.Size.caption, weight: .medium).lineHeight) + 16
    func body(content: Content) -> some View {
        content.focused($lit)
            .overlay(alignment: Alignment(horizontal: edge, vertical: .bottom)) {
                if lit {
                    Text(label).font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 15).padding(.vertical, 8)
                        .background(Theme.bg.opacity(0.86), in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
                        .fixedSize()
                        // 18 under the button (12px on the web): the chip's own height, and the gap.
                        .offset(y: Self.height + 18)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .animation(Theme.Motion.ease(Theme.Motion.focus), value: lit)
    }
}
extension View {
    func says(_ label: String, edge: HorizontalAlignment = .center) -> some View { modifier(SaysWhat(label: label, edge: edge)) }
}

/// The film's scrubber (.seek in the watch UI). At rest a thin bar, amber for the time gone. With the remote on
/// it the bar thickens, its knob shows (an ivory disc in the amber glow) and a bubble over the knob says the
/// position in the film.
struct Scrubber: View {
    /// The share gone, 0 to 1, and the position in seconds.
    var value: Double
    var time: Double
    var lit: Bool
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, x = w * min(1, max(0, value)), h = lit ? Lamp.scrubLit : Lamp.scrub
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.25)).frame(height: h)
                Capsule().fill(Theme.accent).frame(width: max(h, x), height: h).opacity(value > 0 ? 1 : 0)
                if lit {
                    Circle().fill(Theme.text).frame(width: Lamp.knob, height: Lamp.knob)
                        .overlay(Circle().stroke(Theme.accent.opacity(0.35), lineWidth: 6).padding(-3))
                        .shadow(color: Theme.accent.opacity(0.55), radius: 16, x: 0, y: 9)
                        .offset(x: min(max(0, x - Lamp.knob / 2), w - Lamp.knob))
                        .transition(.opacity)
                }
            }
            .frame(width: w, height: Lamp.knob)
            .overlay(alignment: .topLeading) {
                if lit {
                    Text(Titles.clock(seconds: time)).font(.system(size: Theme.Size.label, weight: .bold).monospacedDigit()).foregroundStyle(Theme.accentInk)
                        .padding(.horizontal, 15).padding(.vertical, 9)
                        .background(Theme.text, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
                        .fixedSize()
                        // Over the knob, and inside the screen at either end of the film.
                        .position(x: min(max(x, 70), w - 70), y: -36)
                        .transition(.opacity)
                }
            }
        }
        .frame(height: Lamp.knob)
        .animation(Theme.Motion.ease(Theme.Motion.focus), value: lit)
    }
}

/// The amber bar along a picture's foot: how far in the profile is (.prog in pages.css).
struct WatchBar: View {
    var value: Double
    /// What is left to watch: dark over a poster or a backdrop, light over an episode's still (.ecard-bar).
    var track: Color = .black.opacity(0.45)
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(Theme.accent).frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: Lamp.watchBar)
        .accessibilityHidden(true)
    }
}

/// The web's scrims (styles.css), so text sits on the same dark ground on both apps.
@MainActor
enum Scrim {
    /// Over a page's backdrop, in the page colour: dark on the left where the text is, clear by the right edge…
    static let pageAcross = LinearGradient(stops: [
        .init(color: Theme.bg.opacity(0.96), location: 0), .init(color: Theme.bg.opacity(0.92), location: 0.40), .init(color: Theme.bg.opacity(0.78), location: 0.62),
        .init(color: Theme.bg.opacity(0.40), location: 0.82), .init(color: Theme.bg.opacity(0), location: 0.96)], startPoint: .leading, endPoint: .trailing)
    /// …and dark again from the bottom up, under what scrolls over it.
    static let pageUp = LinearGradient(stops: [
        .init(color: Theme.bg.opacity(0.92), location: 0), .init(color: Theme.bg.opacity(0.55), location: 0.32), .init(color: Theme.bg.opacity(0), location: 0.60)],
        startPoint: .bottom, endPoint: .top)
    /// Behind the player's chrome, live and film: a shade at the top, clear over the picture, dark under the controls.
    /// From the sofa the words under the picture need a floor to stand on: the lower half goes to near black
    /// behind them (.watch-ui::before in tv.css).
    static let player = LinearGradient(stops: [
        .init(color: .black.opacity(0.60), location: 0), .init(color: .black.opacity(0), location: 0.18), .init(color: .black.opacity(0), location: 0.30),
        .init(color: .black.opacity(0.82), location: 0.54), .init(color: .black.opacity(0.95), location: 0.78), .init(color: .black.opacity(0.95), location: 1)], startPoint: .top, endPoint: .bottom)
}

enum Fit {
    /// The tile width that fits `count` across in `room`, never wider than the design's.
    static func width(_ ideal: CGFloat, count: Int, spacing: CGFloat, in room: CGFloat) -> CGFloat {
        guard room > 0 else { return ideal }
        return max(120, min(ideal, ((room - spacing * CGFloat(count - 1)) / CGFloat(count)).rounded(.down)))
    }
}

// MARK: images

final class ImageCache {
    static let shared = ImageCache()
    let mem = NSCache<NSURL, UIImage>()
    private var bad = Set<URL>()
    private let lock = NSLock()
    init() { mem.totalCostLimit = 200 << 20 }
    /// Decoded off the main thread and no larger than a full-screen backdrop: provider posters can be 3000 px tall,
    /// and drawing those at full size while scrolling is what made rows stutter.
    static func decode(_ d: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let src = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
            let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1920] as CFDictionary
            return CGImageSourceCreateThumbnailAtIndex(src, 0, opts).map { UIImage(cgImage: $0) }
        }.value
    }
    func failed(_ u: URL) -> Bool { lock.lock(); defer { lock.unlock() }; return bad.contains(u) }
    func markBad(_ u: URL) { lock.lock(); bad.insert(u); lock.unlock() }
    private var slow: [URL: Int] = [:]
    /// A second timeout on the same address in one run is taken as dead, so a tile doesn't wait 12 s for it every time.
    private func timedOutAgain(_ u: URL) -> Bool { lock.lock(); defer { lock.unlock() }; slow[u, default: 0] += 1; return slow[u]! >= 2 }
    /// Already decoded and in memory: no waiting, so no fade either.
    func cached(_ u: URL) -> UIImage? { mem.object(forKey: u as NSURL) }
    func load(_ u: URL) async -> UIImage? {
        if let i = mem.object(forKey: u as NSURL) { return i }
        if failed(u) { return nil }
        var req = URLRequest(url: u, timeoutInterval: 12)
        req.setValue("Mozilla/5.0 Lumen/1.0", forHTTPHeaderField: "User-Agent")
        let d: Data, r: URLResponse
        do { (d, r) = try await URLSession.shared.data(for: req) } catch {
            // A tile that scrolled away cancels its request, and a slow server times out. Neither says the picture
            // is bad (remembering them as bad left posters blank for the rest of the run): it's asked for again next time.
            switch (error as? URLError)?.code {
            case .cancelled?, .networkConnectionLost?, .notConnectedToInternet?: break
            case .timedOut?: if timedOutAgain(u) { markBad(u) }
            default: if !(error is CancellationError) { markBad(u) }
            }
            return nil
        }
        if let h = r as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            // Missing or refused stays bad; a busy server (408, 429, 5xx) gets another go.
            if (400..<500).contains(h.statusCode), h.statusCode != 408, h.statusCode != 429 { markBad(u) }
            return nil
        }
        guard d.count < 3_000_000, let ready = await Self.decode(d) else { markBad(u); return nil }
        mem.setObject(ready, forKey: u as NSURL, cost: ready.cgImage.map { $0.bytesPerRow * $0.height } ?? d.count)
        return ready
    }
}

/// One picture from a chain of addresses (the first that loads). When the chain changes for the same subject
/// (TMDB's cover replacing the provider's), the picture already up stays until the next one has decoded.

/// A channel's logo at the head of a line of text (a match card's foot, the billboard's channel line). It takes
/// its room only once the picture is there, so a line whose logo is missing or late starts at the text. A logo
/// that didn't come is looked for again: a slow one has often arrived by then (another card asked for the same
/// picture and got it), and it was the name alone that stayed on the billboard's line.
struct LineLogo: View {
    let chain: [URL?]
    var width: CGFloat, height: CGFloat
    @State private var image: UIImage?
    /// When it looks: at once, then this many seconds after each look that found nothing.
    static let looks: [Double] = [0, 4, 10, 30]
    init(chain: [URL?], width: CGFloat, height: CGFloat) {
        self.chain = chain; self.width = width; self.height = height
        // A logo already in memory is there from the first frame.
        _image = State(initialValue: chain.lazy.compactMap { $0.flatMap { ImageCache.shared.cached($0) } }.first)
    }
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: .fit).frame(width: width, height: height) }
        }
        .task(id: chain.compactMap { $0?.absoluteString }.joined(separator: "|")) {
            let urls = chain.compactMap { $0 }
            // Another channel's logo may be up from before the line changed.
            let have = urls.lazy.compactMap { ImageCache.shared.cached($0) }.first
            if image !== have { image = have }
            for wait in Self.looks {
                if image != nil { return }
                if wait > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
                    if Task.isCancelled { return }
                }
                // In memory by now, or asked for again. An address the cache has given up on answers at once.
                for u in urls {
                    let i = await ImageCache.shared.load(u)
                    if Task.isCancelled { return }
                    if let i { image = i; return }
                }
            }
        }
    }
}
/// Give it an `.id` where the subject itself can change under it.
struct RemoteImage: View {
    var urls: [URL?]
    var mode: ContentMode = .fill
    /// Told once the chain has been tried: true with a picture up, false when none loaded (or there was none to load).
    var settled: ((Bool) -> Void)?
    func onSettle(_ f: @escaping (Bool) -> Void) -> RemoteImage { var c = self; c.settled = f; return c }
    @State private var image: UIImage?
    init(_ url: URL?, mode: ContentMode = .fill) { self.init(chain: [url], mode: mode) }
    init(chain: [URL?], mode: ContentMode = .fill) {
        urls = chain; self.mode = mode
        _image = State(initialValue: chain.lazy.compactMap { $0.flatMap { ImageCache.shared.cached($0) } }.first)
    }
    var body: some View {
        let _ = Perf.hit("RemoteImage") // PERF
        ZStack {
            if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: mode).transition(.opacity) }
        }
        .task(id: urls.compactMap { $0?.absoluteString }.joined(separator: "|")) {
            for u in urls.compactMap({ $0 }) {
                if let i = ImageCache.shared.cached(u) { if image !== i { image = i }; settled?(true); return }
                let i = await ImageCache.shared.load(u)
                if Task.isCancelled { return }
                guard let i else { continue }
                if image == nil { withAnimation(Theme.Motion.ease(Theme.Motion.panel)) { image = i } } else { image = i }
                settled?(true)
                return
            }
            image = nil
            settled?(false)
        }
    }
}

// MARK: posters

struct PosterArt: View {
    @EnvironmentObject var model: AppModel
    let item: MediaItem
    @ObservedObject var meta: ItemMeta
    var size: TMDBImageSize = .w342
    var body: some View {
        let _ = Perf.hit("PosterArt") // PERF
        ZStack {
            Color(hue: Double(Catalog.hue(item.name)) / 360, saturation: 0.35, brightness: 0.22)
            Text(item.name).font(.system(size: Theme.Size.body, weight: .medium)).multilineTextAlignment(.center).foregroundStyle(Theme.text.opacity(0.85)).padding(14)
            RemoteImage(chain: model.posterChain(item, size))
        }
        .clipped()
    }
}

/// ptileHTML(): poster, My List check, name and "year · ★ x.x".
struct PosterTile: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let item: MediaItem
    var rank: Int?
    var label: String?
    var width: CGFloat = Theme.tileW
    /// Browse moves focus to the first tile of the row it jumps to.
    var jump: (Binding<String?>, String)?
    @FocusState private var focused: Bool
    /// This tile's name for focus hand-back: the page it opens gives focus back here when it closes.
    @State private var token = UUID().uuidString
    @Environment(\.billboard) private var board
    /// In a row under a billboard: the billboard says the name, the year and the rating, so the caption stays out.
    @Environment(\.billboardRow) private var boardRow
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let _ = Perf.hit("PosterTile") // PERF
        let meta = model.meta(item)
        HStack(alignment: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                // Select opens the title's page (openDetail in media.js): one surface for a film or a series. A copy
                // of the poster grows out of the tile as the page comes in over it.
                Button { router.open(item, growing: still ? nil : model.posterShown(item)) } label: {
                    PosterArt(item: item, meta: meta)
                        .frame(width: width, height: width * 1.5)
                        .overlay(alignment: .topTrailing) {
                            if model.inMyList(item.key) {
                                Image(systemName: "checkmark").font(.system(size: Theme.Size.caption, weight: .bold)).padding(8)
                                    .background(Circle().fill(.black.opacity(0.6))).padding(10)
                            }
                        }
                        // A title the profile is part-way through carries its bar on every poster (ptileHTML).
                        .overlay(alignment: .bottom) {
                            let share = Watch.share(model.progress(item))
                            if share > 0.01 { WatchBar(value: share).padding(12) }
                        }
                        .lampEdge()
                }
                .buttonStyle(.card)
                .focused($focused)
                .lampGlow()
                .accessibilityLabel(item.name).accessibilityValue(model.inMyList(item.key) ? "In My List" : "")
                .contextMenu { MediaMenu(item: item) }
                if boardRow == nil {
                    // The focused card grows about 10%; the caption steps down with it so they never touch.
                    TileCaption(item: item, meta: meta, label: label).frame(width: width, alignment: .leading)
                        .offset(y: focused ? width * 1.5 * 0.06 + 8 : 0)
                        .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
                }
            }
        }
        // A Top 10 place: the poster at the right of a place 1.6 posters wide, the numeral behind it at the left.
        .frame(width: rank.map { width * ($0 > 9 ? Lamp.rankColumnTwo : Lamp.rankColumn) }, alignment: .trailing)
        .background(alignment: .bottomLeading) {
            if let rank {
                // The numeral in Lumen's own hand: the editorial serif, a solid figure on the third surface with no
                // outline. The focused poster's numeral is lit: amber, over the focus time, and back when focus leaves.
                let size = width * Lamp.rankScale
                Text("\(rank)").font(.lumenSerif(size))
                    // Two figures close up and start a little left of the place, as .t10:last-child does.
                    .kerning(rank > 9 ? -size * 0.08 : -size * 0.04)
                    .foregroundStyle(focused ? Theme.accent : Theme.surface3)
                    .animation(still ? nil : Lamp.ease(Theme.Motion.focus), value: focused)
                    .fixedSize()
                    .offset(x: rank > 9 ? -size * 0.04 : 0, y: size * Lamp.rankDrop - (boardRow == nil ? Lamp.rankCaption : 0))
                    .accessibilityHidden(true)
            }
        }
        .task { await model.lookup(item) }
        // A Browse request for this row: take focus (now, or once the lazy row draws this tile).
        .onChange(of: jump?.0.wrappedValue) { _, v in takeJump(v) }
        .onAppear { takeJump(jump?.0.wrappedValue) }
        .onChange(of: focused) { _, f in
            guard f else { return }
            router.landed(token)
            if let boardRow { board?.land(.media(item), row: boardRow) }
        }
        .onChange(of: router.restore) { _, t in if t == token { router.handBack(token) { focused = true } } }
    }
    func takeJump(_ v: String?) {
        guard let (b, id) = jump, v == id else { return }
        #if DEBUG
        NSLog("Lumen jump: tile \(item.name) asked")
        #endif
        focused = true
        DispatchQueue.main.async { if focused { b.wrappedValue = nil } else { focused = true } }
    }
}

struct TileCaption: View {
    let item: MediaItem
    @ObservedObject var meta: ItemMeta
    var label: String?
    var body: some View {
        let _ = Perf.hit("TileCaption") // PERF
        VStack(alignment: .leading, spacing: 2) {
            // The name takes one line or two, and the year and rating sit right under it. The block keeps the height
            // of its tallest case, so a row's tiles line up and a short name leaves no hole above the year.
            Text(item.name).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(2)
            (label.map { Text($0) } ?? sub).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).lineLimit(1)
        }
        .frame(height: Lamp.posterCaption, alignment: .topLeading)
    }
    /// "2021 · ★ 7.8", the star a symbol; the shelf's name when there's neither year nor rating.
    var sub: Text {
        let y = (item.year ?? meta.t.flatMap { Titles.year(in: $0.date) }).map(String.init)
        // The score shows once TMDB has 20 votes for the title (TMDBSummary.score).
        guard let v = meta.t?.score, v > 0 else { return Text(y ?? Catalog.catLabel(item.category)) }
        return Text("\(y.map { $0 + " · " } ?? "")\(Image(systemName: "star.fill")) \(String(format: "%.1f", v))")
    }
}

/// The title menu (openMediaMenu in media.js): the long-press menu on a film or series, and, with `cover`, the
/// More button on the title's own page. There it leaves out Play, More info and My List (the page has them) and
/// offers Change cover.
struct MediaMenu: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let item: MediaItem
    var playlistsOnly = false
    /// On the title's page: what Change cover does. Playing from there closes the page, as Play does.
    var cover: (() -> Void)?
    var body: some View {
        let _ = Perf.hit("MediaMenu") // PERF
        let part = model.progress(item) != nil
        if let cover {
            // Starting over: a film with a saved place, and a series always.
            if part || item.kind == .series {
                Button { router.play(item, model: model, over: true) { router.detail = nil } } label: { Label("Play from the start", systemImage: "play.fill") }
            }
            Button(action: cover) { Label("Change cover", systemImage: "square.grid.2x2") }
        } else {
            if !playlistsOnly {
                // The way to start over: Select resumes a title the profile is part-way through, this goes to its beginning.
                Button { router.play(item, model: model, over: true) } label: { Label(item.kind == .series || part ? "Play from the start" : "Play", systemImage: "play.fill") }
                Button { router.detail = item } label: { Label("More info", systemImage: "info.circle") }
            }
            Button { model.toggleMyList(item) } label: {
                Label(model.inMyList(item.key) ? "Remove from My List" : "Add to My List", systemImage: model.inMyList(item.key) ? "checkmark" : "plus")
            }
        }
        if part { Button { model.forgetProgress(item) } label: { Label("Remove from Continue watching", systemImage: "xmark") } }
        Section("Add to playlist") {
            ForEach(model.playlists) { pl in
                Button { model.togglePlaylist(pl.id, key: item.key) } label: {
                    Label(pl.name, systemImage: pl.keys.contains(item.key) ? "checkmark.circle.fill" : "circle")
                }
            }
            Button { router.namePlaylist = PlaylistPrompt(key: item.key, sub: "Starts with \(item.name).") } label: { Label("New playlist…", systemImage: "plus.rectangle.on.rectangle") }
        }
    }
}


struct MediaRowView: View {
    let title: String
    let items: [MediaItem]
    var count: Int?
    var ranked = false
    /// A curated shelf (Oscar winners, Nordic noir): its title speaks in the editorial serif.
    var curated = false
    var jump: (Binding<String?>, String)?
    /// The row's name for the billboard (its title, where the page gives none).
    var key: String?
    var body: some View {
        let _ = Perf.hit("MediaRowView") // PERF
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(title).font(curated ? .lumenSerif(Theme.Size.row) : .system(size: Theme.Size.row, weight: .bold))
                if let count { Text(Catalog.number(count)).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.faint) }
            }
            .padding(.leading, Theme.gutter)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: ranked ? 21 : 36) {
                    ForEach(Array(items.enumerated()), id: \.element.key) { i, x in
                        PosterTile(item: x, rank: ranked ? i + 1 : nil, jump: i == 0 ? jump : nil)
                    }
                }
                .padding(.horizontal, Theme.gutter).padding(.top, 26).padding(.bottom, 40)
            }
            .scrollClipDisabled()
        }
        .focusSection()
        .billboardRow("m:" + (key ?? title))
    }
}

// MARK: collections (collHTML and the Collections row of pageRows in media.js)

/// One collection as a tile: the poster of its best-known film (the one with the most TMDB votes), and under
/// it the collection's name and how many films it holds. The caption shows in a row under the billboard too:
/// a poster alone wouldn't say this is a set. Select opens the collection as a page.
struct CollectionTile: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let kind: MediaKind
    let row: AppModel.MediaRow
    /// Bumped as the films' TMDB answers arrive, so the tile settles on the best-known one.
    @State private var known = 0
    @FocusState private var focused: Bool
    @State private var token = UUID().uuidString
    @Environment(\.billboard) private var board
    @Environment(\.billboardRow) private var boardRow

    var body: some View {
        let _ = Perf.hit("CollectionTile") // PERF
        // Narrower than a poster tile: with its two lines of caption the tile then ends on the screen, under the billboard.
        let name = PageRows.collName(row.title), w = Lamp.collection
        let _ = known
        let top = model.mostVoted(row.items)
        VStack(alignment: .leading, spacing: 10) {
            Button { router.open(.shelf(ShelfRequest(kind: kind, row: row.id, title: name))) } label: {
                ZStack {
                    // .ctile .poster: the collection's own hue until a poster is up.
                    LogoTint.hsl(Double(Catalog.hue(row.title)), 0.24, 0.18)
                    if let top { PosterArt(item: top, meta: model.meta(top)).id(top.key) }
                }
                .frame(width: w, height: w * 1.5)
                .lampEdge()
            }
            .buttonStyle(.card)
            .focused($focused)
            .lampGlow()
            .accessibilityLabel("\(name), collection").accessibilityValue("\(Catalog.number(row.items.count)) films")
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(2)
                Text("\(Catalog.number(row.items.count)) films").font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .frame(width: w, height: Lamp.posterCaption, alignment: .topLeading)
            .offset(y: focused ? w * 1.5 * 0.06 + 8 : 0)
            .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
        }
        // Which film is best known isn't known until TMDB has answered for them: the first dozen are asked.
        .task(id: row.id) {
            for x in row.items.prefix(12) { await model.lookup(x) }
            known += 1
        }
        .onChange(of: focused) { _, f in
            guard f else { return }
            router.landed(token)
            if let boardRow { board?.land(.collection(id: row.id, title: row.title, name: name, films: row.items), row: boardRow) }
        }
        .onChange(of: router.restore) { _, t in if t == token { router.handBack(token) { focused = true } } }
    }
}

/// The Collections row: one tile per collection of two films or more.
struct CollectionRow: View {
    let kind: MediaKind
    let collections: [AppModel.MediaRow]
    var body: some View {
        let _ = Perf.hit("CollectionRow") // PERF
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("Collections").font(.system(size: Theme.Size.row, weight: .bold))
                Text(Catalog.number(collections.count)).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.faint)
            }
            .padding(.leading, Theme.gutter)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 36) {
                    ForEach(collections) { r in CollectionTile(kind: kind, row: r) }
                }
                .padding(.horizontal, Theme.gutter).padding(.top, 26).padding(.bottom, 40)
            }
            .scrollClipDisabled()
        }
        .focusSection()
        .billboardRow("k:collections")
    }
}

// MARK: Continue watching (upHTML, paintHomeUpNext and the 'cont' row of buildMediaRows in media.js)

/// The wide card: the title's backdrop at 16:9 with its title art (or its name) over the foot, the play glyph
/// while it has focus and the amber bar for how far in the profile is; under it the name, then what is left.
/// Select resumes at once. Under a billboard it keeps its caption: what is left is said nowhere else.
struct UpNextTile: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    let item: MediaItem
    let entry: WatchEntry
    @FocusState private var focused: Bool
    @State private var token = UUID().uuidString
    @Environment(\.billboard) private var board
    @Environment(\.billboardRow) private var boardRow

    var body: some View {
        let _ = Perf.hit("UpNextTile") // PERF
        let meta = model.meta(item)
        let w = Lamp.upNext, h = (w * 9 / 16).rounded()
        VStack(alignment: .leading, spacing: 18) {
            Button { router.play(item, model: model) } label: {
                UpNextArt(item: item, meta: meta, on: focused, busy: router.starting == item.key, share: Watch.share(entry))
                    .frame(width: w, height: h)
                    .lampEdge()
            }
            .buttonStyle(.card)
            .focused($focused)
            .lampGlow()
            .accessibilityLabel("Resume \(item.name)").accessibilityValue(Watch.cardLabel(entry))
            .contextMenu { MediaMenu(item: item) }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(2)
                Text(Watch.cardLabel(entry)).font(.system(size: Theme.Size.body)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .frame(width: w, height: Lamp.upNextCaption, alignment: .topLeading)
            // The focused card grows about 10%; the caption steps down with it so they never touch.
            .offset(y: focused ? h * 0.06 + 8 : 0)
            .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
        }
        // The backdrop and the title art come from TMDB once it answers (paintUpLogos).
        .task(id: item.key) { await model.loadLogo(item) }
        .onChange(of: focused) { _, f in
            guard f else { return }
            router.landed(token)
            if let boardRow { board?.land(.media(item), row: boardRow) }
        }
        .onChange(of: router.restore) { _, t in if t == token { router.handBack(token) { focused = true } } }
    }
}

struct UpNextArt: View {
    @EnvironmentObject var model: AppModel
    let item: MediaItem
    @ObservedObject var meta: ItemMeta
    var on: Bool
    var busy: Bool
    var share: Double
    var body: some View {
        let hue = Double(Catalog.hue(item.name))
        ZStack {
            // .u-art: the title's own hue until the picture is up, and for good when there is none.
            LinearGradient(colors: [LogoTint.hsl(hue, 0.30, 0.30), LogoTint.hsl(hue, 0.34, 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RemoteImage(chain: [tmdbImage(meta.t?.backdrop, .w780), URL(string: item.backdrop)]).id(item.key)
            // .u-art::before in tv.css: dark at the foot, under the title and the bar.
            LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0), .init(color: .black.opacity(0.18), location: 0.46), .init(color: .clear, location: 0.7)], startPoint: .bottom, endPoint: .top)
            GeometryReader { g in
                ZStack(alignment: .bottomLeading) {
                    Color.clear
                    Group {
                        if let l = meta.logo, !l.isEmpty, let u = URL(string: l) {
                            RemoteImage(u, mode: .fit).id(l).frame(maxWidth: g.size.width * 0.6 - 24, maxHeight: 81, alignment: .bottomLeading)
                        } else {
                            Text(item.name).font(.system(size: Theme.Size.row, weight: .bold)).lineLimit(2).multilineTextAlignment(.leading)
                                .foregroundStyle(Theme.text).shadow(color: .black.opacity(0.45), radius: 12, y: 1)
                                .frame(maxWidth: g.size.width * 0.6 - 24, alignment: .leading)
                        }
                    }
                    .padding(.leading, 24).padding(.bottom, 33)
                }
            }
            // .u-play: shown while the card has focus. A series fetching its episodes shows that it's working.
            ZStack {
                if busy { ProgressView().tint(Theme.text) }
                else { Image(systemName: "play.fill").font(.system(size: Theme.Size.label)).foregroundStyle(Theme.text).offset(x: 3) }
            }
            .frame(width: 81, height: 81).background(Theme.text.opacity(0.2), in: Circle()).background(.ultraThinMaterial, in: Circle())
            .opacity(on || busy ? 1 : 0)
            .animation(Theme.Motion.ease(Theme.Motion.panel), value: on)
            if share > 0.01 {
                WatchBar(value: share).padding(.horizontal, 24).padding(.bottom, 15).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .clipped()
    }
}

/// The Continue watching row: wide cards, most recent first.
struct ContinueRow: View {
    let entries: [(item: MediaItem, entry: WatchEntry)]
    /// Films and Series show how many; Home doesn't.
    var count = false
    var body: some View {
        let _ = Perf.hit("ContinueRow") // PERF
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("Continue watching").font(.system(size: Theme.Size.row, weight: .bold))
                if count { Text(Catalog.number(entries.count)).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.faint) }
            }
            .padding(.leading, Theme.gutter)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 30) {
                    ForEach(entries, id: \.item.key) { x in UpNextTile(item: x.item, entry: x.entry) }
                }
                .padding(.horizontal, Theme.gutter).padding(.top, 26).padding(.bottom, 40)
            }
            .scrollClipDisabled()
        }
        .focusSection()
        .billboardRow("m:cont")
    }
}

// MARK: channels

/// cardHTML(): the channel's logo on one plate, the name until a logo loads. Every card is the second surface. A
/// logo with a solid background of its own makes that colour the plate and fills the card; a colour logo with
/// dark lettering sits on warm paper; an all-dark one is drawn inverted. The rules are LogoTint's, and the web's.
struct ChannelCard: View {
    let channel: Channel
    @State private var image: UIImage?
    @State private var info: LogoTint.Info?
    init(channel: Channel) {
        self.channel = channel
        // A logo already in memory is there from the first frame, on its own plate: no name flashing up first, no fade.
        for u in channel.logoChain {
            if let i = ImageCache.shared.cached(u) {
                _image = State(initialValue: i); _info = State(initialValue: LogoTint.shared.info(u, i)); break
            }
        }
    }
    var body: some View {
        let _ = Perf.hit("ChannelCard") // PERF
        let chain = channel.logoChain
        ZStack {
            info?.plate ?? (info?.paper == true ? Theme.text2 : Theme.surface2)
            if let image {
                GeometryReader { g in logo(image, in: g.size) }
                    .transition(.opacity)
            } else {
                Text(LiveRules.cleanName(channel.name)).font(.system(size: Theme.Size.body, weight: .medium)).multilineTextAlignment(.center).lineLimit(2).padding(18)
                    .foregroundStyle(Theme.text2)
            }
        }
        .clipped()
        .task(id: chain.map(\.absoluteString).joined(separator: "|")) {
            // The logo already up stays until the next one has decoded (iptv-org's replacing the provider's).
            for u in chain {
                var i = ImageCache.shared.cached(u)
                let ready = i != nil
                if i == nil { i = await ImageCache.shared.load(u) }
                if Task.isCancelled { return }
                guard let i else { continue }
                info = LogoTint.shared.info(u, i)
                if ready || image != nil { if image !== i { image = i } } else { withAnimation(Theme.Motion.ease(Theme.Motion.page)) { image = i } }
                return
            }
            image = nil
        }
    }
    /// The logo in its box: 66% by 62% of the card (.card img), or 86% by 80% when the logo brings its own plate,
    /// so its background meets the card's. Empty margins are trimmed as logoZoom() does: the drawn part grows until
    /// it fills 92% of the box one way, centred.
    func logo(_ image: UIImage, in size: CGSize) -> some View {
        let own = info?.plate != nil
        let w = size.width * (own ? 0.86 : 0.66), h = size.height * (own ? 0.80 : 0.62)
        let z = info?.zoom(natural: image.size, box: CGSize(width: w, height: h))
        return Group {
            // .card img.inv: inverted, then the hue turned back round, so a dark logo reads light and keeps its colours.
            if info?.dark == true { Image(uiImage: image).resizable().colorInvert().hueRotation(.degrees(180)) }
            else { Image(uiImage: image).resizable() }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: w, height: h)
        // scale(z) translate(x, y) in pages.css: moved first, then enlarged about the box's centre.
        .offset(x: z?.dx ?? 0, y: z?.dy ?? 0)
        .scaleEffect(z?.scale ?? 1)
        .position(x: size.width / 2, y: size.height / 2)
    }
}

/// analyze(): what a logo needs from its card, read off a 24 by 24 copy. Kept per logo URL.
@MainActor
final class LogoTint {
    static let shared = LogoTint()
    /// The rule's version (v in app.js): an entry kept from an older rule is worked out again.
    static let rule = 5
    struct Info: Codable {
        /// All dark, so it can't be read on the card: drawn inverted.
        var d: Bool
        /// The logo has a solid background of its own (three of its four corners are opaque): their mean colour.
        var p: [Int]? = nil
        /// Colour with dark lettering (one drawn pixel in five is dark): the card turns to warm paper under it.
        var w: Bool? = nil
        /// Where the drawn part sits: its width and height as fractions of the image, and how far its centre is from the middle.
        var b: [Double]? = nil
        var v: Int? = nil
        var dark: Bool { d }
        var paper: Bool { w ?? false }
        var plate: Color? { p.flatMap { $0.count == 3 ? Color(.sRGB, red: Double($0[0]) / 255, green: Double($0[1]) / 255, blue: Double($0[2]) / 255) : nil } }
        /// logoZoom(): how far to move the fitted picture and how much to enlarge it, so its drawn part fills 92% of
        /// the box one way. Three times at most; nothing under 1.08, and nothing for a logo with its own plate.
        func zoom(natural: CGSize, box: CGSize) -> (scale: CGFloat, dx: CGFloat, dy: CGFloat)? {
            guard let b, b.count == 4, b[0] > 0, b[1] > 0, natural.width > 0, natural.height > 0, box.width > 0, box.height > 0 else { return nil }
            // The picture is fitted inside the box: how much of the box it covers each way.
            let k = (natural.width / natural.height) / (box.width / box.height)
            let fx = min(1, k), fy = min(1, 1 / k)
            let z = min(0.92 / (b[0] * fx), 0.92 / (b[1] * fy), 3)
            return z > 1.08 ? (z, b[2] * fx * box.width, b[3] * fy * box.height) : nil
        }
    }
    private var map: [String: Info]
    private var order: [String]
    private var saveTask: Task<Void, Never>?
    init() {
        let d = UserDefaults.standard.data(forKey: "lumen:tints")
        map = d.flatMap { try? JSONDecoder().decode([String: Info].self, from: $0) } ?? [:]
        order = Array(map.keys)
    }
    func peek(_ u: URL) -> Info? { map[u.absoluteString].flatMap { $0.v == Self.rule ? $0 : nil } }
    func info(_ u: URL, _ img: UIImage) -> Info {
        let k = u.absoluteString
        if let i = map[k], i.v == Self.rule { return i }
        let i = Self.analyze(img)
        if map[k] == nil { order.append(k) }
        map[k] = i
        if order.count > 3000 { map[order.removeFirst()] = nil }
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(nanoseconds: 1_500_000_000); if !Task.isCancelled, let d = try? JSONEncoder().encode(map) { UserDefaults.standard.set(d, forKey: "lumen:tints") } }
        return i
    }
    static func analyze(_ img: UIImage) -> Info {
        guard let cg = img.cgImage else { return Info(d: false, v: rule) }
        var px = [UInt8](repeating: 0, count: 24 * 24 * 4)
        guard let ctx = CGContext(data: &px, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Info(d: false, v: rule) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 24, height: 24))
        // Undo premultiplying so colours read like the canvas in the web app.
        func ch(_ i: Int, _ c: Int) -> Double { let a = Double(px[i + 3]); return a > 0 ? min(255, Double(px[i + c]) * 255 / a) : 0 }
        var n = 0.0, lum = 0.0, sat = 0.0, dk = 0.0
        var x0 = 24, y0 = 24, x1 = -1, y1 = -1
        for i in stride(from: 0, to: px.count, by: 4) {
            if px[i + 3] < 140 { continue }
            let x = (i / 4) % 24, y = i / 96
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            let r = ch(i, 0), g = ch(i, 1), b = ch(i, 2)
            let mx = max(r, g, b), mn = min(r, g, b)
            let s = mx > 0 ? (mx - mn) / mx : 0
            let l = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
            n += 1; lum += l; sat += s; if l < 0.2 { dk += 1 }
        }
        if n == 0 { return Info(d: false, v: rule) }
        lum /= n; sat /= n
        // 1. A logo with its own solid background would sit on the card like a sticker: the card takes the colour of
        //    its corners and the logo fills it.
        let cs = [0, 23, 23 * 24, 23 * 24 + 23].map { $0 * 4 }.filter { px[$0 + 3] >= 230 }
        let plate: [Int]? = cs.count >= 3 ? (0..<3).map { c in Int((cs.reduce(0.0) { $0 + ch($1, c) } / Double(cs.count)).rounded()) } : nil
        // 2. All dark: inverted. 3. Colour with dark lettering (a peacock over black letters): inverting would wreck
        //    the colours, so the card turns to paper. One in five drawn pixels dark is the line. 4. Else the flat plate.
        let dark = plate == nil && ((lum < 0.3 && sat < 0.3) || dk / n > 0.45)
        let paper = plate == nil && !dark && dk / n >= 0.2
        func r3(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
        let box: [Double]? = plate == nil ? [r3(Double(x1 - x0 + 1) / 24), r3(Double(y1 - y0 + 1) / 24), r3(0.5 - Double(x0 + x1 + 1) / 48), r3(0.5 - Double(y0 + y1 + 1) / 48)] : nil
        return Info(d: dark, p: plate, w: paper, b: box, v: rule)
    }
    /// hslToRgb() in app.js, as a colour.
    static func hsl(_ h: Double, _ s: Double, _ l: Double) -> Color {
        let a = s * min(l, 1 - l)
        func f(_ n: Double) -> Double { let k = (n + h / 30).truncatingRemainder(dividingBy: 12); return l - a * max(-1, min(k - 3, 9 - k, 1)) }
        return Color(.sRGB, red: f(0), green: f(8), blue: f(4))
    }
}

/// Channel tile: card with now-programme progress and the favorite star, then the name, badges, what's on and the time left.
struct ChannelTile: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    let channel: Channel
    var zap: [Channel]
    var width: CGFloat = Theme.channelW
    @FocusState private var focused: Bool
    @Environment(\.billboard) private var board
    @Environment(\.billboardRow) private var boardRow
    var body: some View {
        EPGReader(box: live.box(channel)) { tile }
            .onChange(of: focused) { _, f in if f, let boardRow { board?.land(.channel(channel), row: boardRow) } }
    }
    var tile: some View {
        let nn = live.nowNext(channel)
        let height = width * 9 / 16
        return VStack(alignment: .leading, spacing: 10) {
            Button { router.watch(channel, zap: zap) } label: {
                ChannelCard(channel: channel)
                    .frame(width: width, height: height)
                    .overlay(alignment: .bottomLeading) {
                        if let c = nn.cur { ProgressBar(value: Date().timeIntervalSince(c.start) / c.end.timeIntervalSince(c.start)).frame(height: 5).padding(.horizontal, 0) }
                    }
                    // A favorite wears the star: small, top right, on a dark disc so it reads on any plate. (The web's
                    // 1 to 9 badges are for a keyboard's number keys; the remote has none.)
                    .overlay(alignment: .topTrailing) {
                        if live.isFavorite(channel) { Image(systemName: "star.fill").font(.system(size: Lamp.star)).foregroundStyle(Theme.star).padding(8).background(Circle().fill(.black.opacity(0.55))).padding(10) }
                    }
                    .lampEdge()
            }
            .buttonStyle(.card)
            .focused($focused)
            .lampGlow()
            .returnsFocus() // the player hands focus back here when it closes
            // The card may be only a logo: the channel's name is what a screen reader says.
            .accessibilityLabel(LiveRules.cleanName(channel.name)).accessibilityValue(live.isFavorite(channel) ? "Favorite" : "")
            .contextMenu { ChannelMenu(live: live, channel: channel, zap: zap) }
            // A block of one height, read from the top: the channel, then what's on with the time left at the line's
            // end. The title gives way (it truncates); the time never wraps.
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(LiveRules.cleanName(channel.name)).font(.system(size: Theme.Size.body, weight: .medium)).lineLimit(1)
                    if let b = LiveRules.badge(channel.name) { Text(b).font(.system(size: Theme.Size.caption, weight: .bold)).padding(.horizontal, 6).overlay(RoundedRectangle(cornerRadius: Lamp.badge).stroke(Theme.muted)).foregroundStyle(Theme.muted).fixedSize() }
                }
                if let c = nn.cur {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(c.title).foregroundStyle(Theme.muted).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(LiveRules.leftText(c.end.timeIntervalSinceNow)).monospacedDigit().foregroundStyle(Theme.faint).lineLimit(1).fixedSize().layoutPriority(1)
                    }
                    .font(.system(size: Theme.Size.caption))
                }
            }
            .frame(width: width, height: Lamp.channelCaption, alignment: .topLeading)
            // The focused card grows; the caption steps down with it so they never touch (as under a poster).
            .offset(y: focused ? height * 0.06 + 8 : 0)
            .animation(Theme.Motion.ease(Theme.Motion.focus), value: focused)
        }
    }
}

struct ChannelMenu: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @ObservedObject var live: LiveModel
    let channel: Channel
    var zap: [Channel]
    var body: some View {
        let _ = Perf.hit("ChannelMenu") // PERF
        Button { router.watch(channel, zap: zap) } label: { Label("Watch now", systemImage: "play.fill") }
        Button { live.toggleFavorite(channel) } label: {
            Label(live.isFavorite(channel) ? "Remove from favorites" : "Add to favorites", systemImage: live.isFavorite(channel) ? "star.slash" : "star")
        }
        Section("Add to playlist") {
            ForEach(model.playlists) { pl in
                Button { model.togglePlaylist(pl.id, key: channel.key) } label: { Label(pl.name, systemImage: pl.keys.contains(channel.key) ? "checkmark.circle.fill" : "circle") }
            }
            Button { router.namePlaylist = PlaylistPrompt(key: channel.key, sub: "Starts with \(LiveRules.cleanName(channel.name)).") } label: { Label("New playlist…", systemImage: "plus.rectangle.on.rectangle") }
        }
    }
}

struct ChannelRowView: View {
    @ObservedObject var live: LiveModel
    let title: String
    let channels: [Channel]
    var trailing: AnyView?
    /// The row's name for the billboard (its title, where the page gives none).
    var key: String?
    var body: some View {
        let _ = Perf.hit("ChannelRowView") // PERF
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(title).font(.system(size: Theme.Size.row, weight: .bold))
                Text(Catalog.number(channels.count)).font(.system(size: Theme.Size.caption)).foregroundStyle(Theme.faint)
                Spacer()
                if let trailing { trailing.modifier(BillboardHold(first: channels.first.map { .channel($0) })) }
            }
            .padding(.horizontal, Theme.gutter)
            .modifier(ShortRowHead(on: trailing != nil && channels.count <= 3))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 36) {
                    ForEach(channels, id: \.key) { c in ChannelTile(live: live, channel: c, zap: channels) }
                }
                .padding(.horizontal, Theme.gutter).padding(.top, 26).padding(.bottom, 40)
            }
            .scrollClipDisabled()
            .modifier(ShortRowHead(on: trailing != nil && channels.count <= 3))
        }
        .focusSection()
        .billboardRow("c:" + (key ?? title))
    }
}

// MARK: bits

struct Avatar: View {
    var name: String
    var hue: Int
    var size: CGFloat = 160
    var body: some View {
        let _ = Perf.hit("Avatar") // PERF
        let h = Double(hue)
        RoundedRectangle(cornerRadius: Theme.Radius.tile)
            .fill(RadialGradient(stops: [
                // The profile's own hue, held down (saturation to 0.35, brightness to 0.5) so it sits in the room.
                .init(color: Color(hue: h / 360, saturation: 0.35, brightness: 0.5), location: 0),
                .init(color: Color(hue: (h + 25).truncatingRemainder(dividingBy: 360) / 360, saturation: 0.33, brightness: 0.36), location: 0.6),
                .init(color: Color(hue: (h + 40).truncatingRemainder(dividingBy: 360) / 360, saturation: 0.3, brightness: 0.2), location: 1),
            ], center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: size * 1.3))
            .frame(width: size, height: size)
            .overlay(Text(name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Theme.text))
    }
}

@MainActor
final class ToastCenter: ObservableObject { @Published var toasts: [Toast] = [] }

struct ToastStack: View {
    @EnvironmentObject var model: AppModel
    var body: some View { Stack(center: model.toastCenter) }
    struct Stack: View {
    @ObservedObject var center: ToastCenter
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let _ = Perf.hit("Stack") // PERF
        VStack(spacing: 12) {
            Spacer()
            ForEach(center.toasts) { t in
                HStack(spacing: 14) {
                    Image(systemName: t.kind == .error ? "exclamationmark.circle.fill" : t.kind == .star ? "star.fill" : "checkmark.circle.fill")
                        .foregroundStyle(t.kind == .error ? Theme.liveText : t.kind == .star ? Theme.accent : Theme.ok)
                    Text(t.text).font(.system(size: Theme.Size.caption, weight: .medium))
                }
                .padding(.horizontal, 28).padding(.vertical, 16)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: Theme.Radius.sheet))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.sheet).stroke(Theme.line2))
                .transition(.lampSlide(.bottom, still: still))
            }
        }
        .padding(.bottom, Theme.safeY)
        .animation(Theme.Motion.ease(Theme.Motion.panel), value: center.toasts)
        .allowsHitTesting(false)
    }
    }
}

/// The player cover and the sheets sit above the root's toasts and team alert, so each draws its own:
/// "Subtitles on", the PIN error and a kick-off heads-up were hidden behind them.
struct ToastLayer: ViewModifier {
    @EnvironmentObject var model: AppModel
    /// Whether Play/Pause watches the match from here (only where something listens for it).
    var action = false
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { ZStack { ToastStack(); TeamAlertView(live: model.live, action: action) } }
            // A cover or a sheet starts its own tree: the app's ivory and body size are set again here.
            .foregroundStyle(Theme.text)
            .font(.system(size: Theme.Size.body))
            .tint(Theme.accent)
    }
}
extension View {
    func toastLayer(action: Bool = false) -> some View { modifier(ToastLayer(action: action)) }
    /// What every sheet shows: toasts on top and the Lamp surface behind, in place of the system's
    /// see-through panel, so the screen underneath stays out of the sheet's text (the web's sheets are solid too).
    func lampSheet() -> some View { toastLayer().presentationBackground(Theme.surface) }
}

struct EmptyState: View {
    var icon: String
    var title: String
    var message: String
    var action: (String, () -> Void)?
    var body: some View {
        let _ = Perf.hit("EmptyState") // PERF
        VStack(spacing: 18) {
            Image(systemName: icon).font(.system(size: Theme.Size.page)).foregroundStyle(Theme.faint)
            Text(title).font(.system(size: Theme.Size.row, weight: .bold))
            Text(message).font(.system(size: Theme.Size.body)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: 900)
            if let action { Button(action.0, action: action.1).buttonStyle(.lamp(.primary)).billboardOff(spot: "bb:spot:" + title).padding(.top, 10) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 120)
    }
}

/// Meta line under hero titles (spotMetaHTML).
struct MetaLine: View {
    let item: MediaItem
    @ObservedObject var meta: ItemMeta
    var body: some View {
        let _ = Perf.hit("MetaLine") // PERF
        HStack(spacing: 14) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Text("·").foregroundStyle(Theme.faint) }
                Text(p)
            }
            if let f = meta.full, case let c = TMDBRules.cert(f, tv: item.kind == .series), !c.isEmpty {
                Text(c).font(.system(size: Theme.Size.caption, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 2).overlay(RoundedRectangle(cornerRadius: Lamp.badge).stroke(Theme.text2.opacity(0.7)))
            }
            if let v = meta.t?.score, v > 0 { HStack(spacing: 6) { Image(systemName: "star.fill").foregroundStyle(Theme.star); Text(String(format: "%.1f", v)) } }
        }
        .font(.system(size: Theme.Size.caption, weight: .medium)).foregroundStyle(Theme.text2)
    }
    var parts: [String] {
        let genres = meta.full?.genres?.map(\.name) ?? Catalog.cleanGenres(item.genre)
        var p: [String] = []
        if !genres.isEmpty { p.append(genres.prefix(2).joined(separator: ", ")) }
        if let y = item.year ?? meta.t.flatMap({ Titles.year(in: $0.date) }) { p.append(String(y)) }
        if let f = meta.full {
            if item.kind == .series, let n = f.numberOfSeasons { p.append("\(n) season\(n == 1 ? "" : "s")") }
            else if let r = f.runtime, r > 0 { p.append(Titles.runtime(minutes: Double(r))) }
        } else { p.append(item.kind == .series ? "Series" : "Film") }
        return p
    }
}

/// Title art or the name.
struct TitleArt: View {
    let item: MediaItem
    @ObservedObject var meta: ItemMeta
    var maxW: CGFloat = 640
    var maxH: CGFloat = 220
    var font: CGFloat = Theme.Size.display
    var body: some View {
        let _ = Perf.hit("TitleArt") // PERF
        if let l = meta.logo, !l.isEmpty, let u = URL(string: l) {
            // Another title's art is another picture, never a stand-in while this one loads.
            RemoteImage(u, mode: .fit).id(l).frame(maxWidth: maxW, maxHeight: maxH, alignment: .leading)
        } else {
            // No title art: the name in display type, on up to three lines so it's never scaled down or cut short.
            Text(item.name).font(.system(size: font, weight: .bold)).lineLimit(3).frame(maxWidth: maxW * 1.4, alignment: .leading)
        }
    }
}
