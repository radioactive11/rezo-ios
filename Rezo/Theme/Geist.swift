import CoreText
import SwiftUI
import UIKit

// Geist, Rezo's typeface, for display text such as the login headline. Everyday UI text uses SF Pro,
// like the rest of iOS. The bundled file is Geist's variable font (Latin letters only), so any weight
// from 100 to 900 works.
enum Geist {
    // The variable font's name. Its weight is picked separately.
    private static let fontName = "Geist-Thin"
    // The variable font's weight axis ("wght").
    private static let weightAxis = 0x7767_6874

    // Makes Geist available to the app. Call once at launch.
    static func register() {
        guard let url = Bundle.main.url(forResource: "Geist-Latin", withExtension: "woff2") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    // Geist at `size` points and `weight` (300 light, 400 regular, 600 semibold…). It stays the same
    // size whatever the text size setting, as display text should. Falls back to SF Pro if the font
    // didn't load.
    static func font(size: CGFloat, weight: CGFloat) -> Font {
        guard UIFont(name: fontName, size: size) != nil else {
            return .system(size: size, weight: weight >= 600 ? .semibold : weight <= 300 ? .light : .regular)
        }
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontNameAttribute: fontName,
            kCTFontVariationAttribute: [weightAxis: weight],
        ] as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }
}
