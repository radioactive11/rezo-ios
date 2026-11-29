import SwiftUI

// The ten lyric card styles (design handoff 40a–40j), at preview size (360 × 640 points). The
// saved image is this same view drawn at 3×, so the preview and the image always match. Sizes,
// colours and fonts are the handoff's (and rezo-web's components/lyricCards/Cards.tsx).
struct LyricCardView: View {
    let style: CardStyle
    let song: CardSong
    // 1–4 lines, in song order.
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        Group {
            if picked.isEmpty {
                Color.black
            } else {
                switch style {
                case .blur: BlurCard(song: song, picked: picked)
                case .synced: SyncedCard(song: song, picked: picked, tone: tone)
                case .poster: PosterCard(song: song, picked: picked, tone: tone)
                case .quote: QuoteCard(song: song, picked: picked, tone: tone)
                case .polaroid: PolaroidCard(song: song, picked: picked, tone: tone)
                case .timecode: TimecodeCard(song: song, picked: picked, tone: tone)
                case .wave: WaveCard(song: song, picked: picked, tone: tone)
                case .halftone: HalftoneCard(song: song, picked: picked, tone: tone)
                case .bubbles: BubblesCard(song: song, picked: picked, tone: tone)
                case .stack: StackCard(song: song, picked: picked, tone: tone)
                }
            }
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .clipped()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private let W = LyricCards.width
private let H = LyricCards.height

private func paragraphs(_ lines: [CardLine]) -> [FitParagraph] {
    lines.map { FitParagraph(text: $0.text) }
}

// The song and the Rezo footer on one row, pushed apart.
private struct CreditRow: View {
    let song: CardSong
    var size: CGFloat = 12
    var alignment: VerticalAlignment = .center

    var body: some View {
        HStack(alignment: alignment, spacing: 0) {
            CardCredit(song: song, size: size)
            Spacer(minLength: 12)
            CardFoot()
        }
    }
}

// MARK: - 40a Blur

// The cover, blurred full bleed; the lines big and bold.
private struct BlurCard: View {
    let song: CardSong
    let picked: [CardLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                CardArt(image: song.art, size: 52, radius: 8)
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 10)
                CardCredit(song: song)
            }
            FitLines(paragraphs: paragraphs(picked), face: .sans(700), max: 34, min: 14, lineHeight: 1.12, tracking: -0.025)
                .padding(.vertical, 24)
            CardFoot()
        }
        .padding(EdgeInsets(top: 44, leading: 30, bottom: 30, trailing: 30))
        .frame(width: W, height: H, alignment: .topLeading)
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Color.black
                // Bigger than the card by 80 all round, so the blur's soft edge falls outside it.
                CardCover(image: song.art)
                    .frame(width: W + 160, height: H + 160)
                    .clipped()
                    .blur(radius: 50)
                    .saturation(1.5)
                    .overlay(Color.black.opacity(0.45))
                    .offset(x: -80, y: -80)
            }
            .frame(width: W, height: H, alignment: .topLeading)
        }
    }
}

// MARK: - 40b Synced

// At most this many unpicked lines show between two picks (the ones next to each pick), so picks
// far apart still fit.
private let maxBetween = 2

// Rezo's lyrics view frozen on the picked lines, with the song around them faded.
private struct SyncedCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    private var rows: [FitParagraph] {
        let first = picked[0].i
        let last = picked[picked.count - 1].i
        let on = Set(picked.map(\.i))
        let faded = { (line: CardLine) in FitParagraph(text: line.text, opacity: 0.22, blur: 0.6) }
        var rows = song.lines[max(0, first - 2)..<min(first, song.lines.count)].map(faded)
        for (k, line) in picked.enumerated() {
            rows.append(FitParagraph(text: line.text))
            guard k + 1 < picked.count else { continue }
            let between = Array(song.lines[(line.i + 1)..<picked[k + 1].i])
            if between.count <= maxBetween {
                rows += between.map { FitParagraph(text: $0.text, opacity: on.contains($0.i) ? 1 : 0.28) }
            } else if let next = between.first, let previous = between.last {
                rows.append(FitParagraph(text: next.text, opacity: 0.28))
                rows.append(FitParagraph(text: previous.text, opacity: 0.28, extraTop: 0.45))
            }
        }
        rows += song.lines[min(last + 1, song.lines.count)..<min(last + 3, song.lines.count)].map(faded)
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                CardArt(image: song.art, size: 36, radius: 6)
                CardCredit(song: song, size: 12)
            }
            FitLines(paragraphs: rows, face: .sans(700), max: 27, min: 12, lineHeight: 1.18, tracking: -0.02, gap: 0.45)
                .padding(.vertical, 18)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.2))
                RoundedRectangle(cornerRadius: 3).fill(.white)
                    .frame(width: (W - 56) * min(0.96, song.through(picked[0].ms)))
            }
            .frame(height: 3)
            HStack(spacing: 12) {
                Text(CardText.timestamp(picked[0].ms))
                    .font(CardFace.mono(400).font(10.5))
                    .opacity(0.7)
                Spacer(minLength: 0)
                CardFoot()
            }
            .padding(.top, 10)
        }
        .padding(EdgeInsets(top: 40, leading: 28, bottom: 28, trailing: 28))
        .frame(width: W, height: H, alignment: .topLeading)
        .background(LinearGradient(colors: [tone(0.32, 0.1), tone(0.16, 0.06)], startPoint: .top, endPoint: .bottom))
    }
}

// MARK: - 40c Poster

// The cover on top, the lines in heavy condensed caps on the cover's tone.
private struct PosterCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        let background = tone(0.2, 0.07)
        ZStack(alignment: .topLeading) {
            background
            CardCover(image: song.art)
                .frame(width: W, height: W)
                .clipped()
            LinearGradient(colors: [background.opacity(0), background], startPoint: .top, endPoint: .bottom)
                .frame(width: W, height: 90)
                .offset(y: W - 90)
            VStack(spacing: 0) {
                FitLines(
                    paragraphs: paragraphs(picked), face: .anton, max: 46, min: 16, lineHeight: 1.02, tracking: 0.005,
                    gap: 0.12, uppercase: true, vertical: .top, insets: EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0)
                )
                CreditRow(song: song, alignment: .bottom)
                    .padding(.top, 14)
            }
            .frame(width: W - 48, height: H - (W - 40) - 26)
            .offset(x: 24, y: W - 40)
        }
        .frame(width: W, height: H, alignment: .topLeading)
    }
}

// MARK: - 40d Quote

// Paper, a large serif quote, the cover as a small stamp.
private struct QuoteCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        let ink = tone(0.25, 0.08)
        VStack(alignment: .leading, spacing: 0) {
            // 120pt in a 72pt line box (line-height 0.6), in a 50pt tall row it spills out of.
            Text("\u{201C}")
                .font(CardFace.serif.font(120))
                .foregroundStyle(tone(0.6, 0.14))
                .fixedSize()
                .frame(height: 72)
                .frame(height: 50, alignment: .top)
            FitLines(paragraphs: paragraphs(picked), face: .serifItalic, max: 36, min: 14, lineHeight: 1.14, gap: 0.2)
                .padding(.top, 10)
                .padding(.bottom, 20)
            Rectangle()
                .fill(ink)
                .opacity(0.25)
                .frame(height: 1)
                .padding(.bottom, 16)
            HStack(spacing: 12) {
                CardArt(image: song.art, size: 44, radius: 4)
                CardCredit(song: song, color: ink, size: 12.5)
                Spacer(minLength: 0)
            }
            CardFoot(color: ink, dark: true)
                .padding(.top, 14)
        }
        .foregroundStyle(ink)
        .padding(EdgeInsets(top: 46, leading: 30, bottom: 30, trailing: 30))
        .frame(width: W, height: H, alignment: .topLeading)
        .background(Color(hex: 0xF3EFE6))
    }
}

// MARK: - 40e Polaroid

// The cover as a tilted instant photo, the lines handwritten on its frame.
private struct PolaroidCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        ZStack(alignment: .topLeading) {
            // radial-gradient(120% 80% at 30% 20%, …)
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(tone(0.18, 0.06)))
                context.translateBy(x: size.width * 0.3, y: size.height * 0.2)
                context.scaleBy(x: size.width * 1.2, y: size.height * 0.8)
                context.fill(
                    Path(CGRect(x: -2, y: -2, width: 4, height: 4)),
                    with: .radialGradient(Gradient(colors: [tone(0.42, 0.1), tone(0.18, 0.06)]), center: .zero, startRadius: 0, endRadius: 1)
                )
            }
            .frame(width: W, height: H)

            VStack(spacing: 0) {
                CardArt(image: song.art, size: 260, radius: 1)
                FitLines(
                    paragraphs: paragraphs(picked), face: .hand, max: 27, min: 12, lineHeight: 1.12, gap: 0.05,
                    insets: EdgeInsets(top: 8, leading: 4, bottom: 12, trailing: 4)
                )
                .foregroundStyle(Color(hex: 0x1B1B1B))
            }
            .padding(.top, 16)
            .padding(.horizontal, 16)
            .frame(width: 292, height: 452, alignment: .top)
            .background(Color(hex: 0xFBFAF6), in: .rect(cornerRadius: 3))
            .shadow(color: .black.opacity(0.45), radius: 30, y: 30)
            .rotationEffect(.degrees(-3))
            .offset(x: 34, y: 54)

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                CreditRow(song: song, alignment: .bottom)
            }
            .padding(28)
            .frame(width: W, height: H)
        }
        .frame(width: W, height: H, alignment: .topLeading)
    }
}

// MARK: - 40f Timecode

// Black and mono, each line with its time, like a lyrics file.
private struct TimecodeCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    private var header: String {
        var lines = ["[ti: \(song.shortTitle)]", "[ar: \(song.artist)]"]
        if song.durationMs > 0 { lines.append("[length: \(CardText.timestamp(song.durationMs))]") }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 10.5pt in 17.85pt lines (line-height 1.7).
            Text(header)
                .font(CardFace.mono(400).font(10.5))
                .tracking(1.47)
                .lineSpacing(10.5 * 1.7 - 10.5 * 1.3)
                .padding(.vertical, (10.5 * 1.7 - 10.5 * 1.3) / 2)
                .opacity(0.6)
                .fixedSize(horizontal: false, vertical: true)
            FitTimecode(picked: picked, stampColor: tone(0.72, 0.15))
                .padding(.vertical, 20)
            HStack(spacing: 12) {
                CardArt(image: song.art, size: 40, radius: 4)
                    .grayscale(1)
                    .contrast(1.1)
                Spacer(minLength: 0)
                CardFoot()
            }
        }
        .padding(EdgeInsets(top: 40, leading: 26, bottom: 28, trailing: 26))
        .frame(width: W, height: H, alignment: .topLeading)
        .background(Color(hex: 0x050505))
    }
}

// Each line as "[m:ss]  text", the text wrapping beside its time.
private struct FitTimecode: View {
    let picked: [CardLine]
    let stampColor: Color

    private let face = CardFace.mono(400)
    private let lineHeight: CGFloat = 1.35

    private struct Row {
        let stamp: String
        let set: SetText
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let (size, rows) = Typesetter.fit(max: 22, min: 10) { lay(size: $0, width: width, height: height) }
            VStack(alignment: .leading, spacing: 0.7 * size) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 0.7 * size) {
                        SetLine(text: row.stamp, face: face, size: size, tracking: cardBaseTracking, lineHeight: lineHeight)
                            .foregroundStyle(stampColor)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(row.set.lines.enumerated()), id: \.offset) { _, line in
                                SetLine(text: line, face: face, size: size, tracking: cardBaseTracking, lineHeight: lineHeight)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 0.1 * size)
            .frame(width: width, height: height, alignment: .leading)
            .clipped()
        }
    }

    private func lay(size: CGFloat, width: CGFloat, height: CGFloat) -> ([Row], fits: Bool) {
        var total = 0.2 * size
        var tooWide = false
        let rows = picked.enumerated().map { k, line in
            let stamp = "[\(CardText.timestamp(line.ms))]"
            let stampWidth = Typesetter.set(stamp, face: face, size: size, tracking: cardBaseTracking, width: .greatestFiniteMagnitude).width
            let set = Typesetter.set(line.text, face: face, size: size, tracking: cardBaseTracking, width: width - stampWidth - 0.7 * size)
            total += CGFloat(set.lines.count) * lineHeight * size + (k > 0 ? 0.7 * size : 0)
            tooWide = tooWide || set.tooWide
            return Row(stamp: stamp, set: set)
        }
        return (rows, total <= height + 0.5 && !tooWide)
    }
}

// MARK: - 40g Wave

private let bars = 46

// The song's shape along the bottom, lit up where the lines are.
private struct WaveCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        let random = CardText.seededRandom(song.id)
        let heights = (0..<bars).map { k in
            max(0.14, (0.35 + 0.65 * sin((Double(k) + 0.5) / Double(bars) * .pi)) * (0.45 + 0.55 * random()))
        }
        let from = song.through(picked[0].ms)
        let to = song.through(picked[picked.count - 1].ms + 4000)
        VStack(alignment: .leading, spacing: 0) {
            CardArt(image: song.art, size: 86, radius: 10)
                .shadow(color: .black.opacity(0.35), radius: 17, y: 16)
            FitLines(paragraphs: paragraphs(picked), face: .sans(600), max: 32, min: 13, lineHeight: 1.14, tracking: -0.02)
                .padding(.vertical, 20)
            HStack(spacing: 2.4) {
                ForEach(0..<bars, id: \.self) { k in
                    let at = Double(k) / Double(bars)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(.white)
                        .opacity(at >= from && at <= to ? 1 : 0.3)
                        .frame(maxWidth: .infinity)
                        .frame(height: heights[k] * 52)
                }
            }
            .frame(height: 52)
            CreditRow(song: song)
                .padding(.top, 12)
        }
        .padding(EdgeInsets(top: 44, leading: 30, bottom: 28, trailing: 30))
        .frame(width: W, height: H, alignment: .topLeading)
        .background(cssLinearGradient([tone(0.5, 0.15), tone(0.22, 0.08)], angle: 160))
    }
}

// MARK: - 40h Halftone

// The cover screened into dots behind knocked-out type.
private struct HalftoneCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    // Dots on a 7pt grid, each about 42–46% of the way from a cell's centre to its corner.
    private static let dots: Path = {
        var path = Path()
        let radius = 0.44 * (3.5 * 2.0.squareRoot())
        var y: CGFloat = 3.5
        while y < H + 7 {
            var x: CGFloat = 3.5
            while x < W + 7 {
                path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                x += 7
            }
            y += 7
        }
        return path
    }()

    var body: some View {
        let background = tone(0.14, 0.05)
        ZStack(alignment: .topLeading) {
            background
            CardCover(image: song.art)
                .frame(width: W, height: H)
                .clipped()
                .contrast(1.3)
                .saturation(1.3)
                .mask {
                    Canvas { context, _ in context.fill(Self.dots, with: .color(.black)) }
                        .frame(width: W, height: H)
                }
                .opacity(0.9)
            LinearGradient(
                stops: [.init(color: background.opacity(0), location: 0.2), .init(color: background, location: 0.92)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: W, height: H)
            VStack(spacing: 0) {
                FitLines(paragraphs: paragraphs(picked), face: .anton, max: 48, min: 12, lineHeight: 1.08, gap: 0.14, uppercase: true, vertical: .bottom)
                CreditRow(song: song, alignment: .bottom)
                    .padding(.top, 16)
            }
            .frame(width: W - 52, height: H - 150 - 28)
            .offset(x: 26, y: 150)
        }
        .frame(width: W, height: H, alignment: .topLeading)
    }
}

// MARK: - 40i Bubbles

// Each line as a message, like someone sent you the song.
private struct BubblesCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        VStack(spacing: 0) {
            Text("Now playing · \(CardText.timestamp(picked[0].ms))")
                .font(CardFace.sans(400).font(11))
                .tracking(cardBaseTracking)
                .opacity(0.55)
                .frame(maxWidth: .infinity)
            FitBubbles(song: song, picked: picked, tone: tone)
                .padding(.vertical, 16)
            CardFoot()
                .frame(maxWidth: .infinity)
        }
        .padding(EdgeInsets(top: 40, leading: 22, bottom: 28, trailing: 22))
        .frame(width: W, height: H, alignment: .topLeading)
        .background(LinearGradient(colors: [tone(0.16, 0.05), Color(hex: 0x050505)], startPoint: .top, endPoint: .bottom))
    }
}

// The message bubbles and, under them, a bubble with the song in it.
private struct FitBubbles: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    private let lineHeight: CGFloat = 1.3

    private struct Laid {
        var bubbles: [SetText]
        var title: SetText
        var artist: SetText
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let (size, laid) = Typesetter.fit(max: 21, min: 11) { lay(size: $0, width: width, height: height) }
            let small = 0.8 * size
            VStack(alignment: .leading, spacing: 0.5 * size) {
                ForEach(Array(laid.bubbles.enumerated()), id: \.offset) { k, set in
                    let round = 1.1 * size
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(set.lines.enumerated()), id: \.offset) { _, line in
                            SetLine(text: line, face: .sans(500), size: size, tracking: cardBaseTracking, lineHeight: lineHeight)
                        }
                    }
                    .padding(.vertical, 0.55 * size)
                    .padding(.horizontal, 0.85 * size)
                    .background(
                        UnevenRoundedRectangle(
                            topLeadingRadius: round,
                            bottomLeadingRadius: k == laid.bubbles.count - 1 ? 0.3 * size : round,
                            bottomTrailingRadius: round,
                            topTrailingRadius: round
                        )
                        .fill(k.isMultiple(of: 2) ? Color.white.opacity(0.14) : tone(0.42, 0.12))
                    )
                }
                HStack(spacing: 0.6 * small) {
                    CardArt(image: song.art, size: 42, radius: 8)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(laid.title.lines.enumerated()), id: \.offset) { _, line in
                            SetLine(text: line, face: .sans(700), size: small, tracking: cardBaseTracking, lineHeight: lineHeight)
                        }
                        ForEach(Array(laid.artist.lines.enumerated()), id: \.offset) { _, line in
                            SetLine(text: line, face: .sans(400), size: small, tracking: cardBaseTracking, lineHeight: lineHeight)
                                .opacity(0.65)
                        }
                    }
                }
                .padding(EdgeInsets(top: 0.45 * small, leading: 0.45 * small, bottom: 0.45 * small, trailing: 0.9 * small))
                .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 1.1 * small))
                .padding(.top, 0.3 * small)
            }
            .padding(.vertical, 0.1 * size)
            .frame(width: width, height: height, alignment: .leading)
            .clipped()
        }
    }

    private func lay(size: CGFloat, width: CGFloat, height: CGFloat) -> (Laid, fits: Bool) {
        let bubbleText = 0.86 * width - 1.7 * size
        let bubbles = picked.map { Typesetter.set($0.text, face: .sans(500), size: size, tracking: cardBaseTracking, width: bubbleText) }
        let small = 0.8 * size
        let songText = width - 1.35 * small - 42 - 0.6 * small
        let title = Typesetter.set(song.shortTitle, face: .sans(700), size: small, tracking: cardBaseTracking, width: songText)
        let artist = Typesetter.set(song.artist, face: .sans(400), size: small, tracking: cardBaseTracking, width: songText)
        var total = 0.2 * size
        for set in bubbles {
            total += CGFloat(set.lines.count) * lineHeight * size + 1.1 * size + 0.5 * size
        }
        total += max(42, CGFloat(title.lines.count + artist.lines.count) * lineHeight * small) + 0.9 * small + 0.3 * small
        let tooWide = bubbles.contains(where: \.tooWide) || title.tooWide || artist.tooWide
        return (Laid(bubbles: bubbles, title: title, artist: artist), total <= height + 0.5 && !tooWide)
    }
}

// MARK: - 40j Stack

// Every line on its own band, stepping through the cover's colour.
private struct StackCard: View {
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        let count = picked.count
        let top: CGFloat = 112
        let band = (H - top - 64) / CGFloat(count)
        ZStack(alignment: .topLeading) {
            tone(0.12, 0.04)
            HStack(spacing: 12) {
                CardArt(image: song.art, size: 48, radius: 8)
                CardCredit(song: song, size: 13)
            }
            .frame(width: W - 48, alignment: .leading)
            .offset(x: 24, y: 36)
            ForEach(Array(picked.enumerated()), id: \.offset) { k, line in
                ZStack {
                    tone(0.66 - Double(k) * (0.36 / Double(max(1, count - 1))), 0.14)
                    FitLines(
                        paragraphs: [FitParagraph(text: line.text)], face: .sans(800), max: count == 1 ? 44 : 30, min: 11,
                        lineHeight: 1.08, tracking: -0.03
                    )
                    .frame(width: W - 48, height: band - 20)
                    .foregroundStyle(Double(k) < Double(count) / 2 ? Color(hex: 0x111111) : .white)
                }
                .frame(width: W, height: band)
                .offset(y: top + CGFloat(k) * band)
            }
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    CardFoot()
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 22)
            .frame(width: W, height: H)
        }
        .frame(width: W, height: H, alignment: .topLeading)
    }
}
