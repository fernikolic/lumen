import Foundation

// What the Films and Series pages carry, and how Browse files every row there is. Port of pageRows, rowGroup,
// HUB and collName in public/media.js; the lists, patterns and numbers must stay identical on both apps.

public enum PageRows {
    /// The page shows this many rows at most (MEDIA_ROWS). The rest is one press away in Browse.
    public static let max = 14
    /// A row needs six titles to be worth a line of the page.
    public static let minTitles = 6
    /// The Collections row needs three collections, each of two films or more.
    public static let minCollections = 3

    /// Where a row belongs in Browse (rowGroup).
    public enum Group: String, Sendable { case yours, curated, genres, collections, places, provider }
    /// Browse's headings, in order (HUB). "Yours" (Continue watching, My List, Recently added) isn't filed there.
    public static let hub: [(group: Group, title: String)] = [
        (.curated, "Curated"), (.genres, "Genres"), (.collections, "Collections"), (.places, "Countries and eras"), (.provider, "From your provider"),
    ]

    /// One row there is: its id ("mine", "new", "sh:oscars", "c:<category>"), its cleaned label and how many titles it holds.
    public struct Row: Sendable, Equatable {
        public var id: String; public var label: String; public var count: Int
        public init(id: String, label: String, count: Int) { self.id = id; self.label = label; self.count = count }
    }

    static let shelfPlaces = #"^sh:(europe|asia|us\d0s|french|italian|japanese|kothrill|kdrama|nordic|ukcrime|berlin|paris|nyc|london|la|rome|tokyo)$"#
    static let catCollection = #"\bcollection$|\bsagas?\b|trilog|^marvel\b|^dc\b"#
    static let catPlace = #"korea|portug|ital|turk|brazil|india|nordic|ex-yu|united kingdom|german|spain|spanish|french|france|arab|iran|فارسی|دوبله|\((?:es|it|pt|de|fr|tr)\)$"#
    static let catGenre = #"^(action|adventure|animation|anime|comedy|crime|documentar(?:y|ies|ios)?|drama|family|fantasy|horror|kids|music|mystery|romance|sci-?fi|science fiction|thriller|war|western|reality)\b[^()]*$"#

    /// A curated shelf is "places" when it is a country, an era or a city, else "curated". A provider category goes
    /// by its cleaned label: a collection, then a place, then a genre, else the provider's own.
    public static func group(id: String, label: String) -> Group {
        if id == "cont" || id == "mine" || id == "new" || id == "collections" { return .yours }
        if id.hasPrefix("sh:") { return jsTest(id, shelfPlaces) ? .places : .curated }
        if jsTest(label, catCollection, ignoreCase: true) { return .collections }
        if jsTest(label, catPlace, ignoreCase: true) { return .places }
        if jsTest(label, catGenre, ignoreCase: true) { return .genres }
        return .provider
    }
    public static func group(_ r: Row) -> Group { group(id: r.id, label: r.label) }

    /// A collection's name without its trailing "Collection" (collName).
    public static func collName(_ label: String) -> String { jsReplace(label, #"\s+collection$"#, ignoreCase: true) }

    public struct Page: Sendable, Equatable {
        /// The page's rows by id, in order; "collections" stands for the Collections row.
        public var rows: [String]
        /// The collections of two films or more, by id: the Collections row's tiles (shown when there are three or more).
        public var collections: [String]
    }

    /// pageRows(): yours (My List, Recently added; Continue watching leads them when there is any and takes one
    /// of the fourteen places), the curated shelves, one row of collections, two shelves of places and eras that
    /// change with the day, the first three genres, then the provider's own categories until the page is full.
    public static func page(_ all: [Row], continuing: Bool = false, now: Date = Date()) -> Page {
        func of(_ g: Group) -> [Row] { all.filter { group($0) == g } }
        func full(_ r: Row) -> Bool { r.count >= minTitles }
        let day = Int((now.timeIntervalSince1970 * 1000 / 86_400_000).rounded(.down))
        let places = of(.places).filter { $0.id.hasPrefix("sh:") && full($0) }
        var two = places
        if places.count > 2 {
            let a = places[day % places.count], b = places[(day + 7) % places.count]
            two = a.id == b.id ? [a] : [a, b]
        }
        let colls = of(.collections).filter { $0.count > 1 }
        var rows = all.filter { $0.id == "mine" || $0.id == "new" }.map(\.id) + of(.curated).filter(full).map(\.id)
        if colls.count >= minCollections { rows.append("collections") }
        rows += two.map(\.id) + of(.genres).filter(full).prefix(3).map(\.id) + of(.provider).filter(full).map(\.id)
        return Page(rows: Array(rows.prefix(max - (continuing ? 1 : 0))), collections: colls.map(\.id))
    }

    /// Browse (shelfIndexHTML): every row there is, under its heading. Collections of one film are left out,
    /// and a heading with nothing under it isn't shown.
    public static func browse(_ all: [Row]) -> [(title: String, rows: [Row])] {
        hub.compactMap { g, title in
            let list = all.filter { group($0) == g && (g != .collections || $0.count > 1) }
            return list.isEmpty ? nil : (title, list)
        }
    }
    /// The name Browse and a shelf's own page show: a collection drops its trailing "Collection".
    public static func name(_ r: Row) -> String { group(r) == .collections ? collName(r.label) : r.label }
}
