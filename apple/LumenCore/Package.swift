// swift-tools-version: 6.0
// Lumen's logic without UI: the Xtream client, titles, episodes, intro learning and audio labels.
// The Apple TV app uses it; `swift run lumencheck` checks it on the Mac without Xcode.
import PackageDescription

let package = Package(
    name: "LumenCore",
    platforms: [.tvOS(.v17), .macOS(.v14), .iOS(.v17)],
    products: [.library(name: "LumenCore", targets: ["LumenCore"])],
    targets: [
        .target(name: "LumenCore"),
        // Swift Testing doesn't work with the Command Line Tools alone, so the checks run as a program:
        // `swift run lumencheck`. Same scenarios as the web app; see CLAUDE.md.
        .executableTarget(name: "lumencheck", dependencies: ["LumenCore"]),
    ]
)
