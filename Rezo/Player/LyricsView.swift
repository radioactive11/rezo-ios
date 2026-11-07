import SwiftUI

// Time-synced lyrics over the Now Playing cover, animated the way Better Lyrics (braccato, the
// lyrics engine rezo-web's desktop player uses) does it: words and syllables, not letters. Each sits
// at 30% white until it's sung, then a soft-edged white sweep crosses it over its own duration,
// with a glow that blooms and fades, a small stretch-and-settle, and a wave lifting through its
// letters. Each line is laid out as plain text, exactly as written; the animation is only drawn
// over it, so a line wraps the same whether it's being sung or not.
// The sung line is full size and the others 95%; a line fades back to dim half a second after it
// ends. The sung line stays about a third of the way down. When the song moves on, each line
// glides to its new place on its own, the ones further down a touch later, so the lyrics flow up
// rather than jump as a block; lines due within 0.54s of each other move together, in one glide.
// Tapping a line jumps to it. Scrolling pauses the following; it picks up again 3.5s after the
// scrolling stops, or on "Back to now".
struct LyricsView: View {
    let lines: [LyricLine]
    private let karaoke: [KaraokeLine]
    private let rows: [LyricRow]
    // For each line, the first line of the group it scrolls with.
    private let groupStart: [Int]

    @Environment(Player.self) private var player

    // Better Lyrics: lines starting within this long of the first in a group move with it.
    private static let groupWithinMs = 540.0

    init(lines: [LyricLine]) {
        self.lines = lines
        karaoke = lines.map(KaraokeLine.init)
        rows = LyricRow.rows(of: lines)
        var starts: [Int] = []
        for (i, line) in lines.enumerated() {
            if let first = starts.last, line.startMs - lines[first].startMs <= Self.groupWithinMs {
                starts.append(first)
            } else {
                starts.append(i)
            }
        }
        groupStart = starts
    }

    var body: some View {
        // Which line is current changes a few times a second at most, so the list checks 20 times
        // a second. The sung line redraws itself every frame (LiveLine). `elapsedSec` catches a
        // seek while paused.
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !player.isPlaying)) { _ in
            let ms = (player.isPlaying ? player.currentTime() : player.elapsedSec) * 1000
            LyricsList(lines: lines, karaoke: karaoke, rows: rows, groupStart: groupStart, ms: ms) { seconds in
                Haptics.tap()
                player.seek(to: seconds)
            }
        }
    }
}

private struct LyricsList: View {
    let lines: [LyricLine]
    let karaoke: [KaraokeLine]
    let rows: [LyricRow]
    let groupStart: [Int]
    let ms: Double
    let onSeek: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var following = true
    @State private var resumeTask: Task<Void, Never>?
    // Where each row's top sits in the list, to work out how far the lines move.
    @State private var rowTops: [LyricRow: CGFloat] = [:]
    // How far every line is held back from its new place while it glides there.
    @State private var shift: CGFloat = 0
    // The row the lines are gliding towards; the ones below it start later.
    @State private var glideTarget = 0

    private static let lineGap: CGFloat = 28
    // The sung line's top stays this far down the frame.
    private static let anchor = UnitPoint(x: 0, y: 0.35)
    private static let resumeAfter: Duration = .milliseconds(3500)
    // How each line glides to its new place, and how much later each line below starts.
    private static let glide = Animation.spring(duration: 0.75, bounce: 0.1)
    private static let stagger = 0.035
    // Further than this and the list just scrolls (after a seek), rather than every line gliding.
    private static let longestGlide: CGFloat = 900

    var body: some View {
        let moment = LyricMoment.at(ms + KaraokeLine.lineTimedLeadMs, in: lines)
        let current = LyricRow.current(moment)
        let target = scrollTarget(current)

        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: Self.lineGap) {
                    ForEach(Array(rows.enumerated()), id: \.element) { position, row in
                        rowView(row, moment: moment, current: current)
                            .offset(y: shift)
                            .animation(reduceMotion ? nil : Self.glide.delay(delay(position)), value: shift)
                            .onGeometryChange(for: CGFloat.self) { geometry in
                                geometry.frame(in: .named(LyricRow.space)).minY
                            } action: { top in
                                rowTops[row] = top
                            }
                            .id(row)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .coordinateSpace(.named(LyricRow.space))
                // Room to bring the first and last lines to the anchor.
                .padding(.vertical, 220)
            }
            .scrollIndicators(.hidden)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.14),
                        .init(color: .black, location: 0.8),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    following = false
                    resumeTask?.cancel()
                    // Under a finger, the lines sit in their real places.
                    if shift != 0 { withTransaction(Self.instant) { shift = 0 } }
                } else if phase == .idle, !following {
                    resumeTask?.cancel()
                    resumeTask = Task {
                        try? await Task.sleep(for: Self.resumeAfter)
                        if !Task.isCancelled { following = true }
                    }
                }
            }
            .onChange(of: target, initial: true) { old, new in
                follow(from: old, to: new, scroller: scroller)
            }
            .onChange(of: following) { _, on in
                guard on, let target else { return }
                withAnimation(Self.glide) { scroller.scrollTo(target, anchor: Self.anchor) }
            }
            .overlay(alignment: .bottom) {
                if !following {
                    Button("Back to now") {
                        resumeTask?.cancel()
                        following = true
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .modifier(GlassCapsule())
                    .padding(.bottom, 4)
                    .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
            .animation(.rezo(0.24), value: following)
        }
    }

    @ViewBuilder
    private func rowView(_ row: LyricRow, moment: LyricMoment, current: LyricRow?) -> some View {
        switch row {
        case .line(let index):
            Button {
                onSeek(lines[index].startMs / 1000)
            } label: {
                LyricLineView(line: karaoke[index], state: state(of: index, moment: moment), reduceMotion: reduceMotion)
                    .equatable()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lines[index].text)
            .accessibilityHint("Plays from this line")
        case .gap(let nextIndex):
            BreakDots(progress: LyricRow.gapProgress(moment, nextIndex: nextIndex))
                .opacity(current == row ? 1 : 0)
                .animation(.easeOut(duration: 0.3), value: current == row)
        }
    }

    // Moves the lines along to `new`. The list itself jumps there at once, with every line held
    // back where it was by `shift`; then each line springs into its new place, the ones further down
    // a little later. So the lyrics flow up line by line, while the list underneath is already
    // where a finger would expect it.
    private func follow(from old: LyricRow?, to new: LyricRow?, scroller: ScrollViewProxy) {
        guard following, let new else { return }
        guard !reduceMotion, let old, let from = rowTops[old], let to = rowTops[new], abs(to - from) < Self.longestGlide else {
            // Opening the lyrics starts at the right line; a long jump (a seek) scrolls there.
            withAnimation(reduceMotion || old == nil ? nil : Self.glide) { scroller.scrollTo(new, anchor: Self.anchor) }
            return
        }
        withTransaction(Self.instant) {
            scroller.scrollTo(new, anchor: Self.anchor)
            shift = to - from
            glideTarget = rows.firstIndex(of: new) ?? 0
        }
        // On the next turn, so the held-back positions show first; each line's own spring takes it
        // from there.
        DispatchQueue.main.async { shift = 0 }
    }

    // Lines above the target move at once; from the target down, each starts a little later.
    private func delay(_ position: Int) -> Double {
        Double(min(max(position - glideTarget + 1, 0), 8)) * Self.stagger
    }

    // Where the list scrolls to: the current row, or, for a line in a group, the group's first
    // line (the group moved together when it started).
    private func scrollTarget(_ current: LyricRow?) -> LyricRow? {
        guard case .line(let index)? = current else { return current }
        return .line(groupStart[index])
    }

    // The line being sung (and one fading after it) redraws itself every frame; every other line
    // simply rests at 30% white.
    private func state(of index: Int, moment: LyricMoment) -> LyricLineView.State {
        let lead = karaoke[index].leadMs
        switch moment {
        case .line(let current, _, _) where current == index:
            return .live(leadMs: lead, stoppedAt: nil)
        case .line(let current, _, _) where index < current:
            return fading(index, leadMs: lead)
        case .gap(_, let next) where index < next:
            return fading(index, leadMs: lead)
        default:
            return .resting
        }
    }

    // A finished line stays live for the half second it takes to fade back to dim.
    private func fading(_ index: Int, leadMs: Double) -> LyricLineView.State {
        let stopped = stoppedAt(index)
        return ms + leadMs - stopped < LyricLineView.fadeOutMs ? .live(leadMs: leadMs, stoppedAt: stopped) : .resting
    }

    // When a line stops being the sung one: when the next starts, or, before an instrumental
    // break, when it ends.
    private func stoppedAt(_ index: Int) -> Double {
        let line = lines[index]
        let pauseFrom = max(line.startMs, line.endMs)
        guard index + 1 < lines.count else { return pauseFrom }
        let next = lines[index + 1].startMs
        return next - pauseFrom >= LyricMoment.gapMinMs ? pauseFrom : next
    }

    private static var instant: Transaction {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return transaction
    }
}

// A row of the lyrics: a line, or the instrumental break before line `Int`.
private enum LyricRow: Hashable {
    case line(Int)
    case gap(Int)

    // The list's own coordinates, for measuring where rows sit.
    static let space = "lyrics"

    // Every line, plus a row for each instrumental break (a long intro, or a long pause between
    // lines): the places LyricMoment reports a gap.
    static func rows(of lines: [LyricLine]) -> [LyricRow] {
        var rows: [LyricRow] = []
        for (i, line) in lines.enumerated() {
            let pauseFrom = i == 0 ? 0 : max(lines[i - 1].startMs, lines[i - 1].endMs)
            if line.startMs - pauseFrom >= LyricMoment.gapMinMs { rows.append(.gap(i)) }
            rows.append(.line(i))
        }
        return rows
    }

    static func current(_ moment: LyricMoment) -> LyricRow? {
        switch moment {
        case .none: nil
        case .gap(_, let nextIndex): .gap(nextIndex)
        case .line(let index, _, _): .line(index)
        }
    }

    static func gapProgress(_ moment: LyricMoment, nextIndex: Int) -> Double {
        if case .gap(let progress, let at) = moment, at == nextIndex { return progress }
        return 0
    }
}

// One line of lyrics: plain text, exactly as written, with the sung animation drawn over it by
// KaraokeRenderer. Equatable, so resting lines aren't redrawn at all as the song plays; a live
// line (being sung, or fading after) redraws itself every frame.
private struct LyricLineView: View, Equatable {
    enum State: Equatable {
        case resting
        // `leadMs`: how far ahead of the audio the highlight runs. `stoppedAt`: when the line
        // stopped being sung (nil while it's the one being sung).
        case live(leadMs: Double, stoppedAt: Double?)
    }

    let line: KaraokeLine
    let state: State
    let reduceMotion: Bool

    static let fontSize: CGFloat = 30
    // How long a finished line takes to fade back to dim.
    static let fadeOutMs = 500.0

    private var current: Bool { state == .live(leadMs: line.leadMs, stoppedAt: nil) }

    var body: some View {
        Group {
            switch state {
            case .resting:
                styled(KaraokeRenderer(parts: line.parts, ms: nil, fade: 0, reduceMotion: reduceMotion, fontSize: Self.fontSize))
            case .live(let leadMs, let stoppedAt):
                LiveLine { ms in
                    let at = ms + leadMs
                    let fade = stoppedAt.map { min(max(1 - (at - $0) / Self.fadeOutMs, 0), 1) } ?? 1
                    return styled(KaraokeRenderer(parts: line.parts, ms: at, fade: fade, reduceMotion: reduceMotion, fontSize: Self.fontSize))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Better Lyrics: the sung line full size, the others at 95%.
        .scaleEffect(current || reduceMotion ? 1 : 0.95, anchor: .leading)
        .animation(.easeOut(duration: 0.17), value: current)
        .contentShape(.rect)
    }

    private func styled(_ renderer: KaraokeRenderer) -> some View {
        line.text
            .font(.system(size: Self.fontSize, weight: .bold))
            .tracking(-0.75)
            .lineSpacing(5)
            .foregroundStyle(.white)
            .textRenderer(renderer)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// Redraws its content every frame while the music plays, with the song's time in milliseconds.
private struct LiveLine<Content: View>: View {
    @ViewBuilder let content: (Double) -> Content
    @Environment(Player.self) private var player

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !player.isPlaying)) { _ in
            content((player.isPlaying ? player.currentTime() : player.elapsedSec) * 1000)
        }
    }
}

// Draws a line of lyrics. Resting, every letter at 30% white. Sung, each timed piece (a word, or a
// syllable of one) gets Better Lyrics' animation, worked out from the song's time so it moves
// exactly with the music: a soft-edged white sweep across it over its own duration, a glow that
// blooms and fades, a 2.5% stretch-and-settle, and a wave lifting through its letters (a long-held
// piece's letters also swell). Only the drawing changes; the text's layout never does.
private struct KaraokeRenderer: TextRenderer {
    let parts: [KaraokeLine.Part]
    // The song's time (with the highlight's lead), or nil for a resting line.
    let ms: Double?
    // How much of the highlight is left as a finished line fades back to dim, 0–1.
    let fade: Double
    let reduceMotion: Bool
    let fontSize: CGFloat

    // Room around the text for the glow and the lifted letters.
    var displayPadding: EdgeInsets {
        EdgeInsets(top: fontSize * 0.5, leading: fontSize * 0.5, bottom: fontSize * 0.5, trailing: fontSize * 0.5)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let ms,
                      let index = run[LyricPartAttribute.self]?.index,
                      parts.indices.contains(index)
                else {
                    var dim = context
                    dim.opacity = 0.3
                    dim.draw(run)
                    continue
                }
                drawSung(run, part: parts[index], ms: ms, fade: fade, in: context)
            }
        }
    }

    private func drawSung(_ run: Text.Layout.Run, part: KaraokeLine.Part, ms: Double, fade: Double, in context: GraphicsContext) {
        let bounds = run.typographicBounds.rect
        let length = max(part.endMs - part.startMs, 0)
        let started = ms >= part.startMs
        // Seconds since the piece started.
        let since = (ms - part.startMs) / 1000
        let progress = length > 0 ? min(max((ms - part.startMs) / length, 0), 1) : (started ? 1 : 0)
        // The sweep's soft edge: white up to `lead`, clear from `trail` (from just before the piece
        // to just past it).
        let lead = bounds.minX + bounds.width * (-0.2 + 1.6 * progress)
        let trail = bounds.minX + bounds.width * (-0.1 + 1.6 * progress)
        // The glow blooms as the piece starts and fades over 1.2s (longer for long pieces).
        let glow = started ? max(0, 1 - since / max(1.2, 1.2 * length / 1000)) : 0
        // The highlight fades in over a third of a second, and out with the line.
        let reveal = started ? min(1, since / 0.33) * fade : 0
        let wobble = reduceMotion ? (scale: 1.0, dx: 0.0) : Self.wobble(since)

        var piece = context
        piece.translateBy(x: bounds.midX + wobble.dx * fontSize, y: bounds.midY)
        piece.scaleBy(x: wobble.scale, y: 1)
        piece.translateBy(x: -bounds.midX, y: -bounds.midY)

        var dim = piece
        dim.opacity = 0.3
        drawLetters(run, part: part, ms: ms, in: &dim)

        guard reveal > 0 else { return }
        var lit = piece
        lit.opacity = reveal
        if glow > 0 {
            lit.addFilter(.shadow(color: .white.opacity(0.5 * glow), radius: fontSize * 0.27 * glow))
        }
        lit.drawLayer { layer in
            drawLetters(run, part: part, ms: ms, in: &layer)
            layer.blendMode = .destinationIn
            layer.fill(
                Path(bounds.insetBy(dx: -fontSize, dy: -fontSize)),
                with: .linearGradient(
                    Gradient(colors: [.white, .clear]),
                    startPoint: CGPoint(x: lead, y: bounds.midY),
                    endPoint: CGPoint(x: trail, y: bounds.midY)
                )
            )
        }
    }

    // The piece's letters, each rising a little after the one before as it's sung.
    private func drawLetters(_ run: Text.Layout.Run, part: KaraokeLine.Part, ms: Double, in context: inout GraphicsContext) {
        guard !reduceMotion else {
            context.draw(run)
            return
        }
        let length = max(part.endMs - part.startMs, 0)
        let long = length >= 900
        let count = Double(max(run.count, 1))
        for (i, letter) in run.enumerated() {
            let start = part.startMs + length * Double(i) / count
            let wave = Self.wave((ms - start) / 1000)
            var moved = context
            moved.translateBy(x: 0, y: wave.lift * fontSize)
            if long, wave.crest > 0 {
                let box = letter.typographicBounds.rect
                let swell = 1 + 0.11 * wave.crest
                moved.translateBy(x: box.midX, y: box.maxY)
                moved.scaleBy(x: swell, y: swell)
                moved.translateBy(x: -box.midX, y: -box.maxY)
            }
            moved.draw(letter)
        }
    }

    // Better Lyrics' word wobble over 1s: a 2.5% stretch and a 0.05em nudge, peaking at 12.5%,
    // settled by 75%.
    static func wobble(_ t: Double) -> (scale: Double, dx: Double) {
        guard t > 0, t < 0.75 else { return (1, 0) }
        let k = t < 0.125 ? easeInOut(t / 0.125) : 1 - easeOut((t - 0.125) / 0.625)
        return (1 + 0.025 * k, 0.05 * k)
    }

    // Better Lyrics' letter wave over 0.9s: up 0.05em, then easing most of the way back, resting
    // 0.02em up. `crest` (0–1–0) is how near the top it is.
    static func wave(_ t: Double) -> (lift: Double, crest: Double) {
        guard t > 0 else { return (0, 0) }
        if t < 0.36 {
            let k = easeInOut(t / 0.36)
            return (-0.05 * k, k)
        }
        if t < 0.9 {
            let k = easeOut((t - 0.36) / 0.54)
            return (-0.05 + 0.03 * k, 1 - k)
        }
        return (-0.02, 0)
    }

    private static func easeInOut(_ x: Double) -> Double { x * x * (3 - 2 * x) }
    private static func easeOut(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
}

// Marks which timed piece of the line a stretch of text belongs to.
private struct LyricPartAttribute: TextAttribute {
    let index: Int
}

// A line of lyrics cut into its timed pieces, as one text. With word timing, the pieces are the
// lyrics' own words or syllables ("al" "lll" "one" stay one word on screen); anything between them
// (spaces, punctuation) goes with the piece before. Without it, the pieces are the line's words,
// sharing its time by their length.
nonisolated struct KaraokeLine: Hashable {
    struct Piece: Hashable {
        let text: String
        // Which entry of `parts` it belongs to.
        let part: Int
    }

    struct Part: Hashable {
        let startMs: Double
        let endMs: Double
    }

    let pieces: [Piece]
    let parts: [Part]
    // How far ahead of the audio the highlight runs, which reads as in time (Better Lyrics'
    // timing offsets): more for word-timed lines, less for line-timed ones.
    let leadMs: Double

    static let wordTimedLeadMs = 150.0
    static let lineTimedLeadMs = 115.0

    init(_ line: LyricLine) {
        if let timed = Self.wordTimed(line) {
            (pieces, parts) = timed
            leadMs = Self.wordTimedLeadMs
        } else {
            (pieces, parts) = Self.lineTimed(line)
            leadMs = Self.lineTimedLeadMs
        }
    }

    // The whole line as one text, each piece marked with its part.
    @MainActor
    var text: Text {
        pieces.reduce(Text(verbatim: "")) { text, piece in
            Text("\(text)\(Text(verbatim: piece.text).customAttribute(LyricPartAttribute(index: piece.part)))")
        }
    }

    // Nil when the line has no word timing or the words don't match its text.
    private static func wordTimed(_ line: LyricLine) -> ([Piece], [Part])? {
        let text = line.text
        guard let words = line.words?.filter({ !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }),
              !words.isEmpty
        else { return nil }

        var pieces: [Piece] = []
        var parts: [Part] = []
        var cursor = text.startIndex
        for word in words {
            let wordText = word.text.trimmingCharacters(in: .whitespaces)
            guard let found = text.range(of: wordText, range: cursor..<text.endIndex) else { return nil }
            if found.lowerBound > cursor {
                // Before the first piece it goes with the first one.
                pieces.append(Piece(text: String(text[cursor..<found.lowerBound]), part: max(parts.count - 1, 0)))
            }
            pieces.append(Piece(text: wordText, part: parts.count))
            parts.append(Part(startMs: word.startMs, endMs: word.endMs))
            cursor = found.upperBound
        }
        if cursor < text.endIndex {
            pieces.append(Piece(text: String(text[cursor...]), part: parts.count - 1))
        }
        return (pieces, parts)
    }

    private static func lineTimed(_ line: LyricLine) -> ([Piece], [Part]) {
        // Each word with the spaces after it.
        var words: [String] = []
        for character in line.text {
            if let last = words.last?.last, last.isWhitespace, !character.isWhitespace {
                // A letter after spaces starts the next word.
                words.append(String(character))
            } else if words.isEmpty {
                words.append(String(character))
            } else {
                // More of the same word, or the spaces after it.
                words[words.count - 1].append(character)
            }
        }
        let letters = Double(words.reduce(0) { $0 + $1.filter { !$0.isWhitespace }.count })
        let span = max(line.endMs - line.startMs, 0)
        var at = line.startMs
        var pieces: [Piece] = []
        var parts: [Part] = []
        for word in words {
            let length = letters > 0 ? span * Double(word.filter { !$0.isWhitespace }.count) / letters : 0
            pieces.append(Piece(text: word, part: parts.count))
            parts.append(Part(startMs: at, endMs: at + length))
            at += length
        }
        return (pieces, parts)
    }
}

// An instrumental break: three dots that light up one after another as the break goes by.
private struct BreakDots: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { i in
                let lit = min(max(progress * 3 - Double(i), 0), 1)
                Circle()
                    .fill(.white.opacity(0.3 + 0.7 * lit))
                    .frame(width: 12, height: 12)
                    .scaleEffect(0.85 + 0.15 * lit)
            }
        }
        .frame(height: 34)
        .accessibilityHidden(true)
    }
}
