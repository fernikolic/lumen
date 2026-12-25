import Foundation

/// The colour wash under the billboard: a faint glow in the focused title's own colour, on the ground behind the
/// rows. The numbers are shared with the web (.fx-wash in tv.css, washSet in tv.js and posterTint in media.js).
public enum Wash {
    /// The colour's strength at the glow's centre.
    public static let strength = 0.22
    /// The glow's centre: this far across the screen and this far down it, so it pools behind the row of tiles.
    /// Its ellipse reaches this share of the screen's width and of its height each way, and the colour has gone
    /// clear `clearAt` of the way out, which is the billboard's bottom edge (0.70 − 0.34 × 0.70 = 0.46 of the
    /// height): the wash is at nothing where the billboard ends, so no line shows there.
    public static let centerX = 0.78, centerY = 0.70, reachX = 0.70, reachY = 0.34, clearAt = 0.70
    /// A poster's colour is read off a copy this small.
    public static let sampleW = 16, sampleH = 24
    /// A poster's mean colour keeps its hue. Its saturation is capped and its lightness is set, so a loud poster
    /// and a pale one both sit in the room.
    public static let maxSat = 0.60, light = 0.32
    /// With no picture to read (a channel, a match, a poster that hasn't loaded): the subject's own hue at this saturation.
    public static let hueSat = 0.45

    /// A colour as hue (degrees), saturation and lightness (0 to 1).
    public struct Tone: Equatable, Sendable {
        public var h: Double, s: Double, l: Double
        public init(h: Double, s: Double, l: Double) { self.h = h; self.s = s; self.l = l }
    }

    /// The mean colour of a picture's pixels, as a canvas reads them: every pixel counts the same, a see-through
    /// one with its own colour and a clear one as black. The bytes are RGBA with the colour already multiplied by
    /// its alpha (how a bitmap context holds them), so each is divided back first.
    public static func mean(premultiplied px: [UInt8]) -> (r: Double, g: Double, b: Double) {
        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        var i = 0
        while i + 3 < px.count {
            let a = Double(px[i + 3])
            if a > 0 { let k = 255 / a; r += min(255, Double(px[i]) * k); g += min(255, Double(px[i + 1]) * k); b += min(255, Double(px[i + 2]) * k) }
            n += 1; i += 4
        }
        guard n > 0 else { return (0, 0, 0) }
        return (r / n, g / n, b / n)
    }

    /// The wash for a picture whose mean colour is r, g, b (0 to 255): that colour's hue, its saturation up to
    /// the cap, the set lightness. Whole degrees and whole percents, as the web writes them into hsla().
    public static func tone(r: Double, g: Double, b: Double) -> Tone {
        let c = hsl(r: r, g: g, b: b)
        return Tone(h: c.h.rounded().truncatingRemainder(dividingBy: 360), s: min(maxSat * 100, c.s * 100).rounded() / 100, l: light)
    }
    /// The wash for a subject with a hue of its own and no picture.
    public static func tone(hue: Int) -> Tone { Tone(h: Double(hue), s: hueSat, l: light) }

    /// rgbToHsl: r, g, b in 0 to 255; hue in degrees, saturation and lightness 0 to 1.
    public static func hsl(r: Double, g: Double, b: Double) -> Tone {
        let r = r / 255, g = g / 255, b = b / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        let l = (mx + mn) / 2
        guard d > 0 else { return Tone(h: 0, s: 0, l: l) }
        let s = d / (1 - abs(2 * l - 1))
        var h: Double
        if mx == r { h = (g - b) / d + (g < b ? 6 : 0) } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h *= 60
        return Tone(h: h, s: min(1, s), l: l)
    }
}
