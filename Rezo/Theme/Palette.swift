import SwiftUI

// Rezo's colours, from the design system (rezo-web/app/globals.css). Dark theme only.
// Use them like built-in colours: .foregroundStyle(.gray400), Color.danger.
extension ShapeStyle where Self == Color {
    static var gray200: Color { Color(hex: 0xD6D6DB) }
    static var gray300: Color { Color(hex: 0xB8B8BF) }
    static var gray400: Color { Color(hex: 0x9B9BA3) }
    static var gray500: Color { Color(hex: 0x56565E) }

    // Pulse, the one brand accent (playing state, focus, live).
    static var pulse500: Color { Color(hex: 0xFF6A3D) }

    static var danger: Color { Color(hex: 0xFF4D5E) }
}

extension Color {
    // A colour in OKLCH, the way rezo-web writes its genre colours: lightness 0–1, chroma (how
    // vivid, about 0–0.4) and hue in degrees. Converted with Björn Ottosson's OKLab formulas.
    init(oklch lightness: Double, _ chroma: Double, _ hue: Double) {
        let radians = hue * .pi / 180
        let a = chroma * cos(radians)
        let b = chroma * sin(radians)

        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)

        let clamp = { (value: Double) in min(max(value, 0), 1) }
        self.init(
            .sRGBLinear,
            red: clamp(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            green: clamp(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            blue: clamp(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
        )
    }

    // A colour written the way the design files write it: Color(hex: 0xFF6A3D).
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
