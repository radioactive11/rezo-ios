import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// The cards' typefaces (handoff 40 "Type"), bundled so a card looks the same on every phone:
// Geist and Geist Mono (variable, any weight), Anton (Poster, Halftone), Instrument Serif (Quote)
// and Caveat semibold (Polaroid). Latin letters only, like rezo-web's; other scripts fall back to
// the system's fonts, glyph by glyph.
nonisolated enum CardFace: Hashable {
    case sans(CGFloat)
    case mono(CGFloat)
    case anton
    case serif
    case serifItalic
    case hand

    // What each face is called inside its file, and its weight for the variable ones.
    private var postScriptName: String {
        switch self {
        case .sans: "Geist-Regular"
        case .mono: "GeistMono-Regular"
        case .anton: "Anton-Regular"
        case .serif: "InstrumentSerif-Regular"
        case .serifItalic: "InstrumentSerif-Italic"
        case .hand: "Caveat-SemiBold"
        }
    }

    private var weight: CGFloat? {
        switch self {
        case .sans(let weight), .mono(let weight): weight
        default: nil
        }
    }

    // The variable fonts' weight axis ("wght").
    private static let weightAxis = 0x7767_6874

    // CoreText font objects, made once per face and size (fitting tries many sizes).
    private nonisolated(unsafe) static var made: [String: CTFont] = [:]
    private static let lock = NSLock()

    func ctFont(_ size: CGFloat) -> CTFont {
        let key = "\(postScriptName)|\(weight ?? 0)|\(size)"
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let font = Self.made[key] { return font }
        var attributes: [CFString: Any] = [kCTFontNameAttribute: postScriptName]
        if let weight { attributes[kCTFontVariationAttribute] = [Self.weightAxis: weight] }
        var font = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attributes as CFDictionary), size, nil)
        // A missing font comes back as some other one; use the system's instead.
        if !(CTFontCopyFamilyName(font) as String).hasPrefix(familyPrefix) {
            font = CTFontCreateUIFontForLanguage(.system, size, nil) ?? font
        }
        Self.made[key] = font
        return font
    }

    private var familyPrefix: String {
        switch self {
        case .sans: "Geist"
        case .mono: "Geist Mono"
        case .anton: "Anton"
        case .serif, .serifItalic: "Instrument Serif"
        case .hand: "Caveat"
        }
    }

    func font(_ size: CGFloat) -> Font {
        Font(ctFont(size))
    }
}

enum CardFonts {
    private static let files = [
        "GeistMono-Latin", "Anton-Latin", "InstrumentSerif-Latin", "InstrumentSerif-Italic-Latin", "Caveat-Latin",
    ]

    // Makes the cards' fonts available to the app (Geist itself is registered by Geist.register).
    // Call once at launch. `directory`: where the files are, when not in the app (previews in a
    // script on the Mac).
    static func register(from directory: URL? = nil) {
        for name in files {
            let url = directory.map { $0.appending(path: "\(name).woff2") }
                ?? Bundle.main.url(forResource: name, withExtension: "woff2")
            guard let url else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

// The Rezo mark (the white logo, 484 × 684). The black one, on Quote's paper, is the same shape
// filled black.
enum CardMark {
    nonisolated(unsafe) static var image: CGImage? = {
        #if canImport(UIKit)
        UIImage(named: "RezoLogo")?.cgImage
        #else
        nil
        #endif
    }()

    static let aspect: CGFloat = 484.0 / 684.0
}
