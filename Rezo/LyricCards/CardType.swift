import CoreText
import SwiftUI

// How the cards set their lyrics (handoff 40 "Fit rule — zero overflow"): each block starts at its
// biggest size and shrinks in 0.5pt steps until it fits its box. Lines are broken here, with
// CoreText, and drawn one by one, each in a line box `lineHeight` × the size tall (the way the web's
// line-height works), so what's measured is exactly what's drawn. The block has 0.1em of room
// above and below, so letters reaching past a tight line height don't count as overflow. Text is
// never cut short with "…"; a word too long for the box makes the text smaller instead.

// The letter spacing everything has unless a block sets its own (the card's -0.005em at 15pt).
let cardBaseTracking: CGFloat = -0.075

// One paragraph, broken into lines at one size.
nonisolated struct SetText {
    var lines: [String]
    var widths: [CGFloat]
    // A word is wider than the box: it would stick out.
    var tooWide: Bool
    var rightToLeft: Bool

    var width: CGFloat { widths.max() ?? 0 }
}

nonisolated enum Typesetter {
    static func set(_ text: String, face: CardFace, size: CGFloat, tracking: CGFloat, width: CGFloat) -> SetText {
        let font = face.ctFont(size)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        let ns = text as NSString
        var lines: [String] = []
        var widths: [CGFloat] = []
        var start = 0
        while start < ns.length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(max(width, 1))))
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
            let lineWidth = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
            lines.append(ns.substring(with: NSRange(location: start, length: count)).trimmingCharacters(in: .whitespaces))
            widths.append(CGFloat(lineWidth))
            start += count
        }
        // CoreText splits a word that's too long; the cards shrink the text instead.
        let tooWide = text.split(whereSeparator: \.isWhitespace).contains { word in
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(word), attributes: attributes))
            return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) > width + 0.5
        }
        return SetText(lines: lines.isEmpty ? [""] : lines, widths: widths.isEmpty ? [0] : widths, tooWide: tooWide, rightToLeft: isRightToLeft(text))
    }

    // Starts with a letter from a right-to-left script (Arabic, Hebrew, Urdu…), like dir="auto".
    static func isRightToLeft(_ text: String) -> Bool {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
            default: return false
            }
        }
        return false
    }

    // The biggest size from `max` down to `min`, in 0.5pt steps, whose layout fits; `min` when
    // none does. Smaller text never takes more room, so it's found by halving.
    static func fit<Laid>(max: CGFloat, min: CGFloat, _ lay: (CGFloat) -> (Laid, fits: Bool)) -> (size: CGFloat, laid: Laid) {
        let steps = Swift.max(0, Int(((max - min) * 2).rounded()))
        let sizeAt = { (step: Int) in max - CGFloat(step) * 0.5 }
        var low = 0
        var high = steps
        while low < high {
            let middle = (low + high) / 2
            if lay(sizeAt(middle)).fits { high = middle } else { low = middle + 1 }
        }
        let size = sizeAt(low)
        return (size, lay(size).0)
    }
}

// A line of text in its line box, never wrapped or cut short.
struct SetLine: View {
    let text: String
    let face: CardFace
    let size: CGFloat
    let tracking: CGFloat
    let lineHeight: CGFloat

    var body: some View {
        Text(text)
            .font(face.font(size))
            .tracking(tracking)
            .lineLimit(1)
            .fixedSize()
            .frame(height: lineHeight * size)
    }
}

// A paragraph of a Fit block.
struct FitParagraph {
    let text: String
    var opacity: Double = 1
    var blur: CGFloat = 0
    // Extra room above it, in em (Synced's gap where it skips lines).
    var extraTop: CGFloat = 0
}

// Lines that fill a box at the biggest size that fits.
struct FitLines: View {
    let paragraphs: [FitParagraph]
    let face: CardFace
    let max: CGFloat
    let min: CGFloat
    let lineHeight: CGFloat
    // In em; nil keeps the card's base spacing.
    var tracking: CGFloat?
    // Between paragraphs, in em.
    var gap: CGFloat = 0.35
    var uppercase = false
    var vertical: VerticalAlignment = .center
    // The box's own padding.
    var insets = EdgeInsets()

    private struct Laid {
        var sets: [SetText]
        var height: CGFloat
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width - insets.leading - insets.trailing
            let height = geometry.size.height - insets.top - insets.bottom
            let (size, laid) = Typesetter.fit(max: max, min: min) { lay(size: $0, width: width, height: height) }
            let spacing = trackingAt(size)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { k, paragraph in
                    let set = laid.sets[k]
                    VStack(alignment: set.rightToLeft ? .trailing : .leading, spacing: 0) {
                        ForEach(Array(set.lines.enumerated()), id: \.offset) { _, line in
                            SetLine(text: line, face: face, size: size, tracking: spacing, lineHeight: lineHeight)
                        }
                    }
                    .frame(width: width, alignment: set.rightToLeft ? .trailing : .leading)
                    .opacity(paragraph.opacity)
                    .blur(radius: paragraph.blur)
                    .padding(.top, k == 0 ? 0 : (gap + paragraph.extraTop) * size)
                }
            }
            .padding(.vertical, 0.1 * size)
            .frame(width: width, height: height, alignment: Alignment(horizontal: .leading, vertical: vertical))
            .clipped()
            .padding(insets)
        }
    }

    private func trackingAt(_ size: CGFloat) -> CGFloat {
        tracking.map { $0 * size } ?? cardBaseTracking
    }

    private func lay(size: CGFloat, width: CGFloat, height: CGFloat) -> (Laid, fits: Bool) {
        let spacing = trackingAt(size)
        let sets = paragraphs.map {
            Typesetter.set(uppercase ? $0.text.uppercased() : $0.text, face: face, size: size, tracking: spacing, width: width)
        }
        var total = 0.2 * size
        for (k, set) in sets.enumerated() {
            total += CGFloat(set.lines.count) * lineHeight * size
            if k > 0 { total += (gap + paragraphs[k].extraTop) * size }
        }
        let fits = total <= height + 0.5 && !sets.contains(where: \.tooWide)
        return (Laid(sets: sets, height: total), fits)
    }
}

// MARK: - Shared parts

// The cover, cropped to fill its frame, or a plain tile until it loads.
struct CardCover: View {
    let image: CGImage?

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
        } else {
            Color.white.opacity(0.1)
        }
    }
}

// The cover as a square.
struct CardArt: View {
    let image: CGImage?
    let size: CGFloat
    var radius: CGFloat = 8

    var body: some View {
        CardCover(image: image)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: radius))
    }
}

// The Rezo mark and REZONANCE.IN, in the card's ink (`dark`: the black mark, on paper).
struct CardFoot: View {
    var color: Color = .white
    var dark = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let mark = CardMark.image {
                    if dark {
                        Image(decorative: mark, scale: 1).resizable().renderingMode(.template).foregroundStyle(.black)
                    } else {
                        Image(decorative: mark, scale: 1).resizable()
                    }
                }
            }
            .frame(width: 13 * CardMark.aspect, height: 13)
            Text("REZONANCE.IN")
                .font(CardFace.mono(400).font(10))
                .tracking(1.6)
                .foregroundStyle(color)
                .opacity(0.75)
        }
        // The row is as tall as the text's line box (10pt × 1.45).
        .frame(height: 14.5)
        .fixedSize()
    }
}

// The song and artist, each wrapping (balanced) rather than cut short.
struct CardCredit: View {
    let song: CardSong
    var color: Color = .white
    var size: CGFloat = 13

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            BalancedText {
                Text(song.shortTitle).font(CardFace.sans(700).font(size))
            }
            BalancedText {
                Text(song.artist).font(CardFace.sans(400).font(size - 1.5)).opacity(0.7)
            }
        }
        .tracking(cardBaseTracking)
        .foregroundStyle(color)
        .multilineTextAlignment(.leading)
    }
}

// Text that wraps onto lines of about the same length (text-wrap: balance): the narrowest width
// that still takes the same number of lines.
struct BalancedText: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        return CGSize(width: balancedWidth(text, proposal.width), height: text.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        text.place(at: bounds.origin, proposal: ProposedViewSize(width: balancedWidth(text, bounds.width), height: nil))
    }

    private func balancedWidth(_ text: LayoutSubview, _ width: CGFloat?) -> CGFloat {
        let ideal = text.sizeThatFits(.unspecified)
        guard let width, width.isFinite, ideal.width > width else { return min(ideal.width, width ?? ideal.width) }
        let height = text.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        var narrow: CGFloat = 0
        var wide = width
        for _ in 0..<12 {
            let middle = (narrow + wide) / 2
            if text.sizeThatFits(ProposedViewSize(width: middle, height: nil)).height <= height + 0.5 { wide = middle } else { narrow = middle }
        }
        return ceil(wide)
    }
}

// A CSS linear-gradient(angle, …) across a box: 0° points up, 90° right, 180° down, and the line
// runs corner to corner the way the browser draws it.
func cssLinearGradient(_ colors: [Color], angle degrees: Double, size: CGSize = CGSize(width: LyricCards.width, height: LyricCards.height)) -> LinearGradient {
    let radians = degrees * .pi / 180
    let dx = sin(radians)
    let dy = -cos(radians)
    let half = (abs(size.width * sin(radians)) + abs(size.height * cos(radians))) / 2
    return LinearGradient(
        colors: colors,
        startPoint: UnitPoint(x: 0.5 - dx * half / size.width, y: 0.5 - dy * half / size.height),
        endPoint: UnitPoint(x: 0.5 + dx * half / size.width, y: 0.5 + dy * half / size.height)
    )
}
