import SwiftUI

// Time-synced lyrics over the Now Playing cover, moving the way Better Lyrics (braccato, the lyrics
// engine rezo-web's desktop player uses) moves them. The numbers come from its source.
//
// Scrolling: the lyrics start moving half a second before a line is due, so it has arrived by the
// time it's sung. The list jumps to its new place at once, with every line drawn held back where
// it was; then each line glides into place along one curve that starts slowly, rushes, and settles.
// Lines further from the sung one take a little longer, so the lyrics flow rather than move as a
// block. A move that starts before the last one has finished is added on top of it rather than
// replacing it, so nothing ever jumps. Lines due within 0.54s of each other move together, and the
// view aims at the middle of the lines being sung, 37% of the way down.
//
// Each line: words and syllables (not letters) sit at 30% white until they're sung, then a
// soft-edged white sweep crosses each one over its own duration, with a glow that blooms and fades,
// a small stretch-and-settle, and a wave lifting through its letters. The sung line is full size,
// the others 95%. All of it is worked out from the song's time on every frame and only drawn, so a
// line wraps the same whether it's being sung or not.
//
// Tapping a line jumps to it. Scrolling pauses the following; it picks up again 3.5s after the
// scrolling stops, or on "Back to now".
struct LyricsView: View {
    private let lines: [LyricLine]
    private let karaoke: [KaraokeLine]
    // Each line's text, built once.
    private let texts: [Text]
    private let rows: [LyricRow]
    private let times: RowTimes
    // When each line stops being the one sung.
    private let stops: [Double]
    // How far ahead of the audio the lyrics run, which reads as in time (Better Lyrics' timing
    // offset): more for word-timed songs.
    private let leadMs: Double

    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var position = ScrollPosition(edge: .top)
    @State private var scrolled = ScrolledTo()
    @State private var viewportHeight: CGFloat = 0
    // Where each row is laid out in the list (not where it's drawn mid-glide).
    @State private var rowFrames: [CGRect?]
    @State private var glides: [Glide] = []
    // The list has been scrolled to the right line for the first time.
    @State private var placed = false
    @State private var following = true
    @State private var resumeTask: Task<Void, Never>?

    private static let lineGap: CGFloat = 28
    // The lines being sung sit with their middle this far down the frame.
    private static let anchor = 0.37
    // The faded top and bottom edges, which a line being sung stays out of.
    private static let fadedTop = 0.14
    private static let fadedBottom = 0.2
    // Better Lyrics: the lyrics move this long before a line is due…
    private static let scrollEarlyMs = 500.0
    // …and a line this close to its end gives way to the ones coming.
    private static let endingMs = 500.0
    // A line starts redrawing every frame this long before it's sung, so it's never late.
    private static let liveEarlyMs = 300.0
    private static let resumeAfter: Duration = .milliseconds(3500)
    // Further than this many screens and the list scrolls there (after a seek) instead of gliding.
    private static let longestGlide = 1.5
    private static let longScroll = Animation.smooth(duration: 0.6)

    init(lines: [LyricLine]) {
        self.lines = lines
        karaoke = lines.map(KaraokeLine.init)
        texts = karaoke.map(\.text)
        rows = LyricRow.rows(of: lines)
        times = RowTimes(rows: rows, lines: lines)
        stops = Self.stops(of: lines)
        leadMs = karaoke.map(\.leadMs).max() ?? KaraokeLine.lineTimedLeadMs
        _rowFrames = State(initialValue: Array(repeating: nil, count: rows.count))
    }

    var body: some View {
        // Which line is due changes a few times a second at most, so the list checks 30 times a
        // second; while lines are gliding, every frame. A line being sung redraws itself every
        // frame (LyricLineView). `elapsedSec` catches a seek while paused.
        let gliding = !glides.isEmpty
        TimelineView(.animation(minimumInterval: gliding ? nil : 1.0 / 30, paused: !player.isPlaying && !gliding)) { context in
            list(ms: songMs, now: context.date.timeIntervalSinceReferenceDate)
        }
    }

    private var songMs: Double {
        (player.isPlaying ? player.currentTime() : player.elapsedSec) * 1000
    }

    private func list(ms: Double, now: Double) -> some View {
        let moment = LyricMoment.at(ms + KaraokeLine.lineTimedLeadMs, in: lines)
        let scrollMs = ms + leadMs + Self.scrollEarlyMs
        let group = times.group(at: scrollMs)
        let measured = viewportHeight > 0 && !rowFrames.contains(nil)
        let settled = glides.allSatisfy { now - $0.start >= Glide.longest }

        return ScrollView {
            VStack(alignment: .leading, spacing: Self.lineGap) {
                ForEach(rows.indices, id: \.self) { index in
                    row(index, ms: ms, moment: moment)
                        .offset(y: glides.reduce(CGFloat(0)) { $0 + $1.offset(of: index, at: now) })
                        // A background stays where the row is laid out, whatever its offset.
                        .background {
                            Color.clear.onGeometryChange(for: CGRect.self) { geometry in
                                geometry.frame(in: .named(LyricRow.space))
                            } action: { frame in
                                if rowFrames.indices.contains(index) { rowFrames[index] = frame }
                            }
                        }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .coordinateSpace(.named(LyricRow.space))
            // Room to bring the first and last lines to the anchor.
            .padding(.top, viewportHeight * Self.anchor)
            .padding(.bottom, viewportHeight * (1 - Self.anchor))
        }
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: Self.fadedTop),
                    .init(color: .black, location: 1 - Self.fadedBottom),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .onScrollGeometryChange(for: ScrollMetrics.self) { geometry in
            ScrollMetrics(top: geometry.contentOffset.y + geometry.contentInsets.top, height: geometry.containerSize.height)
        } action: { _, metrics in
            scrolled.top = metrics.top
            if metrics.height != viewportHeight { viewportHeight = metrics.height }
        }
        .onScrollPhaseChange { _, phase in
            switch phase {
            case .interacting:
                following = false
                resumeTask?.cancel()
                // Under a finger, the lines sit in their real places.
                if !glides.isEmpty { withTransaction(Self.instant) { glides.removeAll() } }
            case .idle where !following:
                resumeTask?.cancel()
                resumeTask = Task {
                    try? await Task.sleep(for: Self.resumeAfter)
                    if !Task.isCancelled { resume() }
                }
            default:
                break
            }
        }
        // Opening the lyrics starts at the right line, without moving.
        .onChange(of: measured) { _, ready in
            guard ready, !placed, let target = target(at: scrollMs) else { return }
            placed = true
            move(to: target, glide: false)
        }
        .onChange(of: group) {
            follow(scrollMs: scrollMs)
        }
        .onChange(of: settled) { _, done in
            if done, !glides.isEmpty { glides.removeAll() }
        }
        .overlay(alignment: .bottom) {
            ZStack {
                if !following {
                    Button("Back to now", action: resume)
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
    private func row(_ index: Int, ms: Double, moment: LyricMoment) -> some View {
        switch rows[index] {
        case .line(let line):
            Button {
                jump(toLine: line)
            } label: {
                LyricLineView(
                    line: karaoke[line],
                    text: texts[line],
                    stopMs: stops[line],
                    live: isLive(line, ms: ms),
                    reduceMotion: reduceMotion
                )
                .equatable()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lines[line].text)
            .accessibilityHint("Plays from this line")
        case .gap(let nextIndex):
            let showing = LyricRow.current(moment) == rows[index]
            BreakDots(progress: LyricRow.gapProgress(moment, nextIndex: nextIndex))
                .opacity(showing ? 1 : 0)
                .animation(.easeOut(duration: 0.3), value: showing)
        }
    }

    // A line redraws every frame from just before it's sung until it has faded back to dim.
    private func isLive(_ line: Int, ms: Double) -> Bool {
        let at = ms + karaoke[line].leadMs
        return at >= karaoke[line].startMs - Self.liveEarlyMs && at < stops[line] + LyricLineView.fadeOutMs
    }

    // MARK: - Following the song

    private func follow(scrollMs: Double) {
        guard following, placed, let target = target(at: scrollMs) else { return }
        move(to: target, glide: true)
    }

    // The list jumps to `target` at once. Gliding, every line is held back where it was by the same
    // distance and lets go of it over the next second, on top of any glide still going.
    private func move(to target: Target, glide: Bool) {
        let delta = target.top - scrolled.top
        guard abs(delta) >= 0.5 else { return }
        scrolled.top = target.top
        if glide, abs(delta) > viewportHeight * Self.longestGlide {
            withAnimation(Self.longScroll) { position.scrollTo(y: target.top) }
            return
        }
        withTransaction(Self.instant) {
            position.scrollTo(y: target.top)
            if glide {
                let now = Date.now.timeIntervalSinceReferenceDate
                glides.removeAll { now - $0.start >= Glide.longest }
                glides.append(Glide(start: now, delta: delta, row: target.row, uniform: reduceMotion))
            }
        }
    }

    private func resume() {
        resumeTask?.cancel()
        following = true
        follow(scrollMs: songMs + leadMs + Self.scrollEarlyMs)
    }

    private func jump(toLine line: Int) {
        Haptics.tap()
        player.seek(to: lines[line].startMs / 1000)
        resumeTask?.cancel()
        following = true
        follow(scrollMs: lines[line].startMs + leadMs + Self.scrollEarlyMs)
    }

    // Where the list scrolls to (Better Lyrics' computeActiveLinesScrollTop): the middle of the lines
    // being sung at the anchor, keeping the line the singer is on, and the last one due, in view.
    private func target(at scrollMs: Double) -> Target? {
        let height = viewportHeight
        let active = times.active(at: scrollMs)
        guard height > 0, let last = active.last else { return nil }
        let sung = active.filter { $0 == last || scrollMs < times.end[$0] - Self.endingMs }
        let anchorRow = times.anchor(of: sung, at: scrollMs)
        // In the scroll view's own coordinates, padding included.
        let pad = height * Self.anchor
        let frames = sung.compactMap { frame(of: $0, pad: pad) }
        guard frames.count == sung.count,
              let first = frames.first, let lastFrame = frames.last,
              let anchor = frame(of: anchorRow, pad: pad)
        else { return nil }

        let top = height * Self.fadedTop
        let bottom = height * (1 - Self.fadedBottom)
        let middle = frames.reduce(0) { $0 + $1.midY } / CGFloat(frames.count)
        var y = middle - height * Self.anchor
        y = max(y, lastFrame.maxY - bottom)
        y = min(y, lastFrame.minY - top)
        y = min(y, first.minY - top)
        y = max(y, anchor.maxY - bottom)
        y = min(y, anchor.minY - top)
        // The list's own length is as far as it scrolls (the padding makes up the screen).
        let length = rowFrames.compactMap { $0?.maxY }.max() ?? 0
        return Target(top: min(max(y, 0), length), row: last)
    }

    private func frame(of row: Int, pad: CGFloat) -> CGRect? {
        guard rowFrames.indices.contains(row), let frame = rowFrames[row] else { return nil }
        return frame.offsetBy(dx: 0, dy: pad)
    }

    // When a line stops being the sung one: when the next starts, or, before an instrumental
    // break, when it ends.
    private static func stops(of lines: [LyricLine]) -> [Double] {
        lines.indices.map { index in
            let pauseFrom = max(lines[index].startMs, lines[index].endMs)
            guard index + 1 < lines.count else { return pauseFrom }
            let next = lines[index + 1].startMs
            return next - pauseFrom >= LyricMoment.gapMinMs ? pauseFrom : next
        }
    }

    private static var instant: Transaction {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return transaction
    }
}

// Where to scroll: the list's top, and the row the lyrics moved to (each line's glide takes
// longer the further it is from it).
private struct Target {
    let top: CGFloat
    let row: Int
}

// How far the list is scrolled. An object rather than state: it changes on every frame of a scroll
// and nothing on screen depends on it.
private final class ScrolledTo {
    var top: CGFloat = 0
}

private nonisolated struct ScrollMetrics: Equatable {
    let top: CGFloat
    let height: CGFloat
}

// One move of the lyrics, as Better Lyrics does it: each line starts `delta` points from its new
// place and lets go of it along the same curve, the ones further from `row` a little slower
// (750ms, plus a little for each line away). Several can run at once; a line is offset by their sum.
private nonisolated struct Glide {
    let start: Double
    let delta: CGFloat
    let row: Int
    // Reduce Motion: every line moves together.
    let uniform: Bool

    private static let curve = CubicBezier(0.86, 0, 0.2, 1)
    // Lines further than this are off screen; they finish with the furthest one on it.
    private static let furthest = 12
    static let longest = duration(furthest, ahead: true)

    func offset(of index: Int, at now: Double) -> CGFloat {
        let elapsed = now - start
        guard elapsed > 0 else { return delta }
        let distance = index - row
        // Lines the lyrics are moving towards ("below" in Better Lyrics) take longer than the
        // ones they leave behind.
        let ahead = distance == 0 || (distance > 0) == (delta > 0)
        let length = uniform ? Self.duration(0, ahead: true) : Self.duration(min(abs(distance), Self.furthest), ahead: ahead)
        guard elapsed < length else { return 0 }
        return delta * CGFloat(1 - Self.curve(elapsed / length))
    }

    // Seconds, from Better Lyrics' --blyrics-line-scroll-below-duration and -above-duration.
    private static func duration(_ distance: Int, ahead: Bool) -> Double {
        let lines = Double(distance)
        return ahead
            ? 0.75 + log(lines + 2) * 0.08 + (lines + 1) * 0.02
            : 0.75 + min(lines, 6) * 0.02
    }
}

// A CSS cubic-bezier() timing curve: how far along a motion is (0–1) at a point of its time (0–1).
nonisolated struct CubicBezier {
    private let ax, bx, cx, ay, by, cy: Double

    // CSS "ease".
    static let ease = CubicBezier(0.25, 0.1, 0.25, 1)

    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        cx = 3 * x1
        bx = 3 * (x2 - x1) - cx
        ax = 1 - cx - bx
        cy = 3 * y1
        by = 3 * (y2 - y1) - cy
        ay = 1 - cy - by
    }

    func callAsFunction(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        // Find the curve's own parameter for this point in time, then read how far along it is.
        var t = x
        for _ in 0..<8 {
            let error = sampleX(t) - x
            if abs(error) < 1e-6 { return sampleY(t) }
            let slope = (3 * ax * t + 2 * bx) * t + cx
            if abs(slope) < 1e-6 { break }
            t = min(max(t - error / slope, 0), 1)
        }
        var low = 0.0
        var high = 1.0
        t = x
        for _ in 0..<40 {
            let value = sampleX(t)
            if abs(value - x) < 1e-6 { break }
            if value < x { low = t } else { high = t }
            t = (low + high) / 2
        }
        return sampleY(t)
    }

    private func sampleX(_ t: Double) -> Double { ((ax * t + bx) * t + cx) * t }
    private func sampleY(_ t: Double) -> Double { ((ay * t + by) * t + cy) * t }
}

// A row of the lyrics: a line, or the instrumental break before line `Int`.
private nonisolated enum LyricRow: Hashable {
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

// When each row is sung, and which rows move together, for following the song.
private nonisolated struct RowTimes {
    let start: [Double]
    let end: [Double]
    // For each row, the first row of the group it moves with.
    let groupStart: [Int]

    // Better Lyrics: a row due within this long of another counts as being sung along with it.
    private static let lookAheadMs = 540.0

    init(rows: [LyricRow], lines: [LyricLine]) {
        var start: [Double] = []
        var end: [Double] = []
        for row in rows {
            switch row {
            case .line(let index):
                start.append(lines[index].startMs)
                end.append(max(lines[index].startMs, lines[index].endMs))
            case .gap(let next):
                // From the end of the line before (or the start of the song) to the next line.
                start.append(next == 0 ? 0 : max(lines[next - 1].startMs, lines[next - 1].endMs))
                end.append(lines[next].startMs)
            }
        }
        var groups: [Int] = []
        for index in start.indices {
            if let first = groups.last, start[index] - start[first] <= Self.lookAheadMs {
                groups.append(first)
            } else {
                groups.append(index)
            }
        }
        self.start = start
        self.end = end
        groupStart = groups
    }

    // The group whose move is due: the one with the latest row that's started (-1 before any).
    func group(at ms: Double) -> Int {
        guard let latest = start.lastIndex(where: { $0 <= ms }) else { return -1 }
        return groupStart[latest]
    }

    // The rows being sung: started, or due within the look-ahead, and not over yet (a row lasts
    // until the next one starts, or longer if it's still going).
    func active(at ms: Double) -> [Int] {
        var rows: [Int] = []
        for index in start.indices where ms >= start[index] - Self.lookAheadMs {
            let next = index + 1 < start.count ? start[index + 1] : .infinity
            if ms < next || ms < end[index] { rows.append(index) }
        }
        return rows.isEmpty ? [0] : rows
    }

    // The row the singer is on: the latest one still being sung, else the latest started.
    func anchor(of rows: [Int], at ms: Double) -> Int {
        rows.last { start[$0] <= ms && ms < end[$0] }
            ?? rows.last { start[$0] <= ms }
            ?? rows[0]
    }
}

// One line of lyrics: plain text, exactly as written, with the sung animation drawn over it by
// KaraokeRenderer. Equatable, so resting lines aren't redrawn at all as the song plays; a live line
// (just before, while and just after it's sung) redraws itself every frame from the song's time.
private struct LyricLineView: View, Equatable {
    let line: KaraokeLine
    let text: Text
    let stopMs: Double
    let live: Bool
    let reduceMotion: Bool

    @Environment(Player.self) private var player

    static let fontSize: CGFloat = 30
    // How long a finished line takes to fade back to dim.
    static let fadeOutMs = 500.0
    // Better Lyrics: the sung line grows to full size, and shrinks back, over 166ms.
    private static let scaleMs = 166.0
    private static let restingScale: CGFloat = 0.95

    static func == (a: Self, b: Self) -> Bool {
        a.line == b.line && a.stopMs == b.stopMs && a.live == b.live && a.reduceMotion == b.reduceMotion
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !live || !player.isPlaying)) { _ in
            text
                .font(.system(size: Self.fontSize, weight: .bold))
                .tracking(-0.75)
                .lineSpacing(5)
                .foregroundStyle(.white)
                .textRenderer(renderer(at: live ? songMs : nil))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private var songMs: Double {
        (player.isPlaying ? player.currentTime() : player.elapsedSec) * 1000
    }

    private func renderer(at songMs: Double?) -> KaraokeRenderer {
        guard let songMs else {
            return KaraokeRenderer(parts: line.parts, ms: nil, fade: 0, scale: reduceMotion ? 1 : Self.restingScale, reduceMotion: reduceMotion, fontSize: Self.fontSize)
        }
        let at = songMs + line.leadMs
        let entered = CubicBezier.ease(clamp((at - line.startMs) / Self.scaleMs))
        let left = CubicBezier.ease(clamp((at - stopMs) / Self.scaleMs))
        let scale = reduceMotion ? 1 : Self.restingScale + (1 - Self.restingScale) * entered * (1 - left)
        let fade = 1 - CubicBezier.ease(clamp((at - stopMs) / Self.fadeOutMs))
        return KaraokeRenderer(parts: line.parts, ms: at, fade: fade, scale: scale, reduceMotion: reduceMotion, fontSize: Self.fontSize)
    }

    private func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}

// Draws a line of lyrics. Resting, every letter at 30% white. Sung, each timed piece (a word, or a
// syllable of one) gets Better Lyrics' animation, worked out from the song's time so it moves
// exactly with the music: a soft-edged white sweep across it over its own duration, a glow that
// blooms and fades, a 2.5% stretch-and-settle, and a wave lifting through its letters (a long-held
// piece's letters also swell). The whole line is drawn at its size (95% unless sung). Only the
// drawing changes; the text's layout never does.
private struct KaraokeRenderer: TextRenderer {
    let parts: [KaraokeLine.Part]
    // The song's time (with the highlight's lead), or nil for a resting line.
    let ms: Double?
    // How much of the sung look is left as a finished line fades back to dim, 0–1.
    let fade: Double
    let scale: CGFloat
    let reduceMotion: Bool
    let fontSize: CGFloat

    // Better Lyrics: the highlight fades in over 0.33s; the glow lasts 1.2× the piece, at least 1.2s.
    private static let fadeIn = 0.33
    private static let glowRatio = 1.2
    private static let glowMin = 1.2

    // Room around the text for the glow and the lifted letters.
    var displayPadding: EdgeInsets {
        EdgeInsets(top: fontSize * 0.5, leading: fontSize * 0.5, bottom: fontSize * 0.5, trailing: fontSize * 0.5)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if scale != 1 {
            // From the left edge, halfway down.
            let middle = layout.reduce(CGRect.null) { $0.union($1.typographicBounds.rect) }.midY
            context.translateBy(x: 0, y: middle)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: 0, y: -middle)
        }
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
                drawSung(run, part: parts[index], ms: ms, in: context)
            }
        }
    }

    private func drawSung(_ run: Text.Layout.Run, part: KaraokeLine.Part, ms: Double, in context: GraphicsContext) {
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
        let glow = started ? 1 - CubicBezier.ease(since / max(Self.glowMin, Self.glowRatio * length / 1000)) : 0
        // The highlight fades in, and out with the line.
        let reveal = started ? CubicBezier.ease(since / Self.fadeIn) * fade : 0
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
        let sweeping = lead < bounds.maxX
        let glowing = glow > 0.001
        // Swept and no longer glowing: plain white, drawn straight (no layer to build each frame).
        guard sweeping || glowing else {
            drawLetters(run, part: part, ms: ms, in: &lit)
            return
        }
        if glowing {
            lit.addFilter(.shadow(color: .white.opacity(0.5 * glow), radius: fontSize * 0.27 * glow))
        }
        lit.drawLayer { layer in
            drawLetters(run, part: part, ms: ms, in: &layer)
            guard sweeping else { return }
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

    // The piece's letters, each rising a little after the one before as it's sung. The lift eases
    // away as the line fades, so the letters land back on the line without a snap.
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
            moved.translateBy(x: 0, y: wave.lift * fade * fontSize)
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
    // When the line (or its first word, if earlier) starts.
    let startMs: Double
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
        startMs = min(line.startMs, parts.first?.startMs ?? line.startMs)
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
