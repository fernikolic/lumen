// Generated from public/covers.json by tools/covers.mjs. Don't edit this file: change covers.json and run `node tools/covers.mjs`.

/// Lumen's own cover picks (curatedFor() in media.js): a TMDB poster path per title, chosen by eye.
/// A viewer's own choice in Choose a cover wins; then this list; then TMDB's default; then the provider's art.
public enum CuratedCovers {
    /// "movie:<tmdb id>" or "tv:<tmdb id>" to a poster path.
    public static let picks: [String: String] = [
        "movie:11798": "/ok65dQMsf2fWTBYPNyVTymjYtYI.jpg", // This Is England
        "movie:1339713": "/s6tr2Pe5ThHWpR97paieQHrH6z2.jpg", // Obsession
        "movie:1368337": "/kRVe3KHo7cAZaWx8mAi8uVeW2on.jpg", // The Odyssey
        "movie:1381273": "/mTG2XjRZFyStswKd3E6A3Dg2aFZ.jpg", // Paper Tiger
        "movie:1423191": "/guq5cJ43v0qcMtLqrYHe5P9fgFM.jpg", // Resident Evil
        "movie:1437511": "/8sMzu56Nok5WlEXCRdflEgshYQO.jpg", // How to Rob a Bank
        "movie:1456349": "/AsigTfIK70d4KqyUK1NftNoL264.jpg", // It Was Just an Accident
        "movie:1458099": "/kMJjwFSKqCIf1RxUvOZbLjmQK1b.jpg", // The Only Living Pickpocket in New York
        "movie:1515392": "/7IuTeIAqC3MF4EWFsA7gqmyihNL.jpg", // Bad Day
        "movie:1536008": "/wdapRy5pZGjt7P0TO2aQv1I8Jmb.jpg", // Confessions of a Shaman
        "movie:1765072": "/vzAa3LYFQv3swpc2N0LSk2qIteh.jpg", // You Can See Everything
        "movie:28": "/yhjv7V36Uwvs2KuE9DhvK4lsR6v.jpg", // Apocalypse Now
        "movie:406": "/vt4gh4S0RKwxT1tiHDmnGNEwJSY.jpg", // La Haine
        "movie:791523": "/feyEk59rpGXZHKqej9HkUHOnIg2.jpg", // Wildwood
        "tv:256726": "/yABxxATncLZstHBS0KTsrARE9M1.jpg", // Tantara
        "tv:273247": "/w1FVDG996PUlq5i5BHQsPksc5o7.jpg", // The Lowdown
        "tv:283220": "/bxXkZhCj5CVLgkEP1Mh4mdy8wM6.jpg", // Quiztopia
        "tv:64840": "/c6x7ijSymT4kVMqlywwVnmaqyNP.jpg", // Signal
    ]
    /// The pick for a title, or nil when the default stands.
    public static func poster(type: String, id: Int) -> String? { picks["\(type):\(id)"] }
}
