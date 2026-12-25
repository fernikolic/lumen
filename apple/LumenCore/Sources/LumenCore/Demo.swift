import Foundation

/// The built-in demo playlist: "Try with demo channels" under Connect adds it as a source, so someone with no
/// provider (a new tester, a store reviewer) has something to open. Four public test streams in two categories.
/// The same words and the same playlist as the web (app.js `demoBtn`, public/demo.m3u).
public enum Demo {
    /// The link under the Connect button.
    public static let button = "Try with demo channels"
    /// The source's name, and how Settings describes it.
    public static let name = "Demo channels", note = "Built-in demo playlist"
    /// What the saved source points at: the web's own path to the file. A playlist whose address starts with a
    /// slash is the built-in one (app.js tells it the same way).
    public static let url = "/demo.m3u"
    public static func isDemo(_ r: SourceRec) -> Bool { r.isM3U && (r.url ?? "").hasPrefix("/") }
    /// public/demo.m3u, word for word: lumencheck compares the two, so they cannot drift.
    public static let m3u = """
    #EXTM3U
    #EXTINF:-1 tvg-id="demo.bbb" group-title="Films",Big Buck Bunny
    https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8
    #EXTINF:-1 tvg-id="demo.tos" group-title="Films",Tears of Steel
    https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8
    #EXTINF:-1 tvg-id="demo.bipbop" group-title="Test Patterns",Apple BipBop
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 tvg-id="demo.dead" group-title="Test Patterns",Broken Channel (error state)
    https://example.invalid/nothing.m3u8
    """
}
