import SwiftUI

// Generated from tokens.json by tools/tokens.mjs. Don't edit this file: change tokens.json and run `node tools/tokens.mjs`.
// The same values go to the web UI as public/tokens.css, so both apps look like one product.
enum Theme {
    /// The room: page ground on every screen
    static let bg = Color(hex: 0x100E0C)
    /// Tiles and cards at rest, dialogs
    static let surface = Color(hex: 0x1A1714)
    /// Raised or hovered surfaces, inputs, the selected item in a list
    static let surface2 = Color(hex: 0x25211D)
    /// Chips, switches that are off, pressed states
    static let surface3 = Color(hex: 0x312C27)
    /// Ivory: primary text, icons, the primary button's fill. Never pure white
    static let text = Color(hex: 0xF2EDE4)
    /// Secondary text: plots, meta lines, ratings
    static let text2 = Color(hex: 0xD2CBBF)
    /// Labels, counts, time left
    static let muted = Color(hex: 0xA39B8F)
    /// The quietest text that still passes AA on the ground
    static let faint = Color(hex: 0x8A8378)
    /// Amber, from the lamp mark. It means lit: the focused control, what is switched on or selected, and elapsed time
    static let accent = Color(hex: 0xF0AA50)
    /// Text and icons on amber or ivory fills
    static let accentInk = Color(hex: 0x1A1206)
    /// Live now: the LIVE pill, the live dot, the guide's now line. Nothing else is red
    static let live = Color(hex: 0xC43138)
    /// Red as text on the ground (the word Live, errors)
    static let liveText = Color(hex: 0xF2686C)
    /// Error banners, with ivory text
    static let dangerFill = Color(hex: 0xB92F34)
    /// Connected, ready, active
    static let ok = Color(hex: 0x5CC489)
    static let star = text2
    static let line = text.opacity(0.1)
    static let line2 = text.opacity(0.16)
    static let line3 = text.opacity(0.28)

    /// TV-distance margins: 5% of the screen.
    static let gutter: CGFloat = 80
    static let safeY: CGFloat = 60
    static let tileW: CGFloat = 250
    static let channelW: CGFloat = 300

    /// Type sizes in points. Caption is the floor: nothing on a TV is smaller.
    enum Size {
        /// Badges, counts, time left. The floor
        static let caption: CGFloat = 24
        /// Plots, list rows, tile labels
        static let body: CGFloat = 28
        /// Buttons, nav, menu items
        static let label: CGFloat = 30
        /// Row titles
        static let row: CGFloat = 36
        /// Page titles
        static let page: CGFloat = 54
        /// A title drawn in type when there is no title art
        static let display: CGFloat = 84
    }
    enum Radius {
        static let tile: CGFloat = 12
        static let sheet: CGFloat = 24
        static let badge: CGFloat = 6
    }
    static let space: [CGFloat] = [6, 12, 18, 24, 36, 48, 72, 96]

    /// Seconds, with the web's one ease-out curve.
    enum Motion {
        static let focus = 0.12
        static let panel = 0.24
        static let page = 0.4
        static func ease(_ d: Double) -> Animation { .timingCurve(0.22, 1, 0.36, 1, duration: d) }
    }
    /// Focus is light: an ivory edge and an amber glow that falls below the control.
    enum Focus {
        static let edge: CGFloat = 4.5
        static let glow = accent.opacity(0.55)
        static let glowRadius: CGFloat = 33
        static let glowY: CGFloat = 21
        static let scale: CGFloat = 1.06
    }
}

extension Font {
    /// The editorial voice (New York): page titles and curated shelf titles.
    static func lumenSerif(_ size: CGFloat, weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .serif) }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
    /// The web app's poster placeholder: a hue per title (hue() in app.js).
    static func titleHue(_ s: String) -> Color {
        var h: UInt32 = 0
        for u in s.unicodeScalars { h = h &* 31 &+ u.value }
        return Color(hue: Double(h % 360) / 360, saturation: 0.35, brightness: 0.22)
    }
}
