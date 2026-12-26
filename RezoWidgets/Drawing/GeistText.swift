import CoreText
import SwiftUI

// Text in Geist, Rezo's display typeface, drawn as shapes: the chart's big number and the lyric. Widgets
// are drawn by iOS, not by Rezo, and it doesn't have the font. Everyday text uses the system's.
struct GeistText: View {
    let text: String
    let layout: GeistLayout

    // `width`: how wide a line may be. Lines come out about the same length (CSS's text-wrap:
    // balance). If the text needs more than `lines` of them, it's set smaller, then cut short.
    // `tracking` and `leading` are parts of `size`, as in the design's CSS.
    init(_ text: String, size: CGFloat, weight: CGFloat, tracking: CGFloat, leading: CGFloat, width: CGFloat = .infinity, lines: Int = 1) {
        self.text = text
        var layout = GeistLayout(text, size: size, weight: weight, tracking: tracking, leading: leading, width: width)
        var smaller = size
        while layout.lines > lines, smaller > size * 0.62 {
            smaller *= 0.94
            layout = GeistLayout(text, size: smaller, weight: weight, tracking: tracking, leading: leading, width: width)
        }
        var short = text
        while layout.lines > lines, short.count > 8 {
            short = String(short.prefix(short.count * 9 / 10))
            // Back to the end of a word, if there is one.
            if let space = short.lastIndex(of: " ") { short = String(short[..<space]) }
            layout = GeistLayout(short + "…", size: smaller, weight: weight, tracking: tracking, leading: leading, width: width)
        }
        self.layout = layout
    }

    var body: some View {
        layout.path
            .fill()
            .frame(width: layout.size.width, height: layout.size.height)
            .accessibilityElement()
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isStaticText)
    }
}

// Lines of text as one shape, and how much room it takes.
nonisolated struct GeistLayout {
    let path: Path
    let size: CGSize
    let lines: Int

    init(_ text: String, size: CGFloat, weight: CGFloat, tracking: CGFloat, leading: CGFloat, width: CGFloat) {
        let font = Self.font(size: size, weight: weight)
        let string = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking * size,
        ])
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        let length = string.length

        func breaks(at width: CGFloat) -> [CFRange] {
            var ranges: [CFRange] = []
            var start = 0
            while start < length {
                let count = max(CTTypesetterSuggestLineBreak(typesetter, start, Double(width)), 1)
                ranges.append(CFRange(location: start, length: count))
                start += count
            }
            return ranges
        }

        var ranges = [CFRange(location: 0, length: length)]
        if width.isFinite {
            ranges = breaks(at: width)
            if ranges.count > 1 {
                // The narrowest width that still takes this many lines makes them even.
                var narrow = width / CGFloat(ranges.count), wide = width
                for _ in 0..<12 {
                    let middle = (narrow + wide) / 2
                    if breaks(at: middle).count > ranges.count { narrow = middle } else { wide = middle }
                }
                // Not if that would cut a word in two.
                let even = breaks(at: wide)
                if Self.wholeWords(even, in: text) || !Self.wholeWords(ranges, in: text) { ranges = even }
            }
        }

        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        let lineHeight = leading * size
        let shape = CGMutablePath()
        var widest: CGFloat = 0
        for (index, range) in ranges.enumerated() {
            let line = CTTypesetterCreateLine(typesetter, range)
            // Where CSS puts a line's letters: in the middle of its height.
            let baseline = CGFloat(index) * lineHeight + (lineHeight - ascent - descent) / 2 + ascent
            widest = max(widest, CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let attributes = CTRunGetAttributes(run) as! [CFString: Any]
                let runFont = attributes[kCTFontAttributeName] as! CTFont
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(), &glyphs)
                CTRunGetPositions(run, CFRange(), &positions)
                for (glyph, position) in zip(glyphs, positions) {
                    // Letters are drawn bottom up; turn them over.
                    let place = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: baseline - position.y)
                    if let letter = CTFontCreatePathForGlyph(runFont, glyph, nil) { shape.addPath(letter, transform: place) }
                }
            }
        }
        path = Path(shape)
        lines = ranges.count
        self.size = CGSize(width: max(widest, 0), height: lineHeight * CGFloat(ranges.count))
    }

    private static func wholeWords(_ ranges: [CFRange], in text: String) -> Bool {
        let units = text as NSString
        return ranges.dropLast().allSatisfy { range in
            let end = range.location + range.length
            guard end > 0, end < units.length else { return true }
            let last = units.character(at: end - 1), next = units.character(at: end)
            // Latin letters on both sides: the line ends inside a word. (Scripts without spaces may
            // break anywhere.)
            return !(isLatin(last) && isLatin(next))
        }
    }

    private static func isLatin(_ unit: unichar) -> Bool {
        unit < 0x250 && UnicodeScalar(unit).map(CharacterSet.alphanumerics.contains) == true
    }

    // The bundled font's weights run from 100 to 900 ("wght"). Letters it doesn't have (it's Latin
    // only) come from the system's fonts.
    private static func font(size: CGFloat, weight: CGFloat) -> CTFont {
        guard let descriptor else { return CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)! }
        let weighted = CTFontDescriptorCreateCopyWithAttributes(
            descriptor, [kCTFontVariationAttribute: [0x7767_6874: weight]] as CFDictionary
        )
        return CTFontCreateWithFontDescriptor(weighted, size, nil)
    }

    private static let descriptor: CTFontDescriptor? = {
        guard let url = Bundle.main.url(forResource: "Geist-Latin", withExtension: "woff2"),
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        return all.first
    }()
}
