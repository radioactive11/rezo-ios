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
// Each line is drawn as braccato draws it (see KaraokeRenderer): words sit at 30% white until
// they're sung, then light up letter by letter in time with the singing, glow, stretch a little, and
// lift each letter as the light reaches it. The sung line is full size, the others 95%. All of it
// is worked out from the song's time on every frame and only drawn, so a line wraps the same
// whether it's being sung or not.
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
            LyricLineButton(
                index: line,
                karaoke: karaoke[line],
                text: texts[line],
                words: lines[line].text,
                stopMs: stops[line],
                live: isLive(line, ms: ms),
                reduceMotion: reduceMotion,
                track: player.track,
                lyrics: lines,
                jump: jump(toLine:)
            )
            .equatable()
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

    // CSS "ease", "ease-in-out" and "ease-out".
    static let ease = CubicBezier(0.25, 0.1, 0.25, 1)
    static let easeInOut = CubicBezier(0.42, 0, 0.58, 1)
    static let easeOut = CubicBezier(0, 0, 0.58, 1)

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

// A line: tap to play from it, long-press for its menu (Share card, Copy, Play from here). Redrawn
// only when what it shows changes, not every frame the list does.
private struct LyricLineButton: View, Equatable {
    let index: Int
    let karaoke: KaraokeLine
    let text: Text
    // The line's words, for the menu and VoiceOver.
    let words: String
    let stopMs: Double
    let live: Bool
    let reduceMotion: Bool
    let track: Track?
    // The song's lyrics (the same for every line of a song, so not compared), for Share card.
    let lyrics: [LyricLine]
    let jump: (Int) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.index == b.index && a.karaoke == b.karaoke && a.stopMs == b.stopMs && a.live == b.live
            && a.reduceMotion == b.reduceMotion && a.words == b.words && a.track?.id == b.track?.id
    }

    var body: some View {
        let button = Button {
            jump(index)
        } label: {
            LyricLineView(line: karaoke, text: text, stopMs: stopMs, live: live, reduceMotion: reduceMotion)
                .equatable()
        }
        .buttonStyle(.plain)

        Group {
            if let track {
                button.itemMenu(.lyric(LyricMenuLine(text: words, track: track, startMs: lyrics[index].startMs, lyrics: lyrics) { jump(index) }))
            } else {
                button
            }
        }
        .accessibilityLabel(words)
        .accessibilityHint("Plays from this line")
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
            return KaraokeRenderer(
                line: line, ms: nil, exited: false, fade: 0, scale: reduceMotion ? 1 : Self.restingScale,
                reduceMotion: reduceMotion, fontSize: Self.fontSize
            )
        }
        let at = songMs + line.leadMs
        let entered = CubicBezier.ease(clamp((at - line.startMs) / Self.scaleMs))
        let left = CubicBezier.ease(clamp((at - stopMs) / Self.scaleMs))
        let scale = reduceMotion ? 1 : Self.restingScale + (1 - Self.restingScale) * entered * (1 - left)
        let fade = 1 - CubicBezier.ease(clamp((at - stopMs) / Self.fadeOutMs))
        return KaraokeRenderer(
            line: line, ms: at, exited: at >= stopMs, fade: fade, scale: scale,
            reduceMotion: reduceMotion, fontSize: Self.fontSize
        )
    }

    private func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}

// Draws a line of lyrics the way braccato (Better Lyrics' lyrics engine, which rezo-web's desktop
// player and pop-out use, in its default look) draws it, worked out from the song's time on every
// frame. Resting, every letter sits at 30% white. Once the line starts, each timed word:
// - lights up letter by letter behind a soft edge that keeps pace with the word's own timing;
// - glows, the glow shrinking away over 1.2× the word (at least 1.2s);
// - stretches a little and settles (a word sung in syllables stretches as one);
// - and lifts each letter as the light reaches it, cresting the moment that letter is fully lit,
//   then settling slightly raised. A word held over 1.5s also swells as its letters rise.
// A word with no timing of its own fades in, already lit. The whole line is drawn at its size (95%
// unless sung). Only the drawing changes; the text's layout never does.
private struct KaraokeRenderer: TextRenderer {
    let line: KaraokeLine
    // The song's time (with the highlight's lead), or nil for a resting line.
    let ms: Double?
    // The line is no longer the sung one: its light is fading out.
    let exited: Bool
    // How much of the sung look is left as a finished line fades back to dim, 0–1.
    let fade: Double
    let scale: CGFloat
    let reduceMotion: Bool
    let fontSize: CGFloat

    // braccato's numbers (its variables.css and engine.js). Sizes are in em.
    private static let restingOpacity = 0.3
    // A word with no timing of its own fades in over this long.
    private static let fadeInMs = 330.0
    // The glow: 0.8rem at braccato's 3rem type, shrinking to nothing over 1.2× the word, at least 1.2s.
    private static let glowRadius = 0.8 / 3
    private static let glowRatio = 1.2
    private static let glowMinMs = 1200.0
    // The light's soft edge, as a share of the word. Its leading edge runs this far behind the
    // word's time, so the soft edge ends right where the word's time has got to.
    private static let softEdge = 0.1
    // Each letter's float: up 0.05em 40% of the way through, then down to rest 0.02em up.
    private static let floatMs = 900.0
    private static let crest = 0.4
    private static let floatHeight = -0.05
    private static let restHeight = -0.02
    // Words held longer than this swell as their letters float.
    private static let longWordMs = 1500.0
    private static let swell = 1.11
    // The word's stretch-and-settle.
    private static let wobbleMs = 1000.0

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
        let runs = layout.flatMap { $0 }
        let parts = line.parts
        var resting = context
        resting.opacity = Self.restingOpacity
        // Nothing moves before the line starts (braccato starts a line's animations as it starts).
        guard let ms, ms >= line.startMs else {
            for run in runs { resting.draw(run) }
            return
        }
        // How many letters each word has, and the box of each word on screen (which can be
        // several timed syllables).
        var letters = [Int](repeating: 0, count: parts.count)
        var words = [CGRect](repeating: .null, count: line.groupCount)
        for run in runs {
            guard let index = run[LyricPartAttribute.self]?.index, parts.indices.contains(index) else { continue }
            letters[index] += run.count
            words[parts[index].group] = words[parts[index].group].union(run.typographicBounds.rect)
        }
        // Letters already drawn of each word, in case a word is split over runs.
        var drawn = [Int](repeating: 0, count: parts.count)
        for run in runs {
            guard let index = run[LyricPartAttribute.self]?.index, parts.indices.contains(index) else {
                resting.draw(run)
                continue
            }
            let part = parts[index]
            drawSung(run, part: part, first: drawn[index], letters: letters[index], word: words[part.group], ms: ms, in: context)
            drawn[index] += run.count
        }
    }

    // `first` is the run's first letter within its word, of `letters`.
    private func drawSung(
        _ run: Text.Layout.Run, part: KaraokeLine.Part, first: Int, letters: Int, word: CGRect, ms: Double,
        in context: GraphicsContext
    ) {
        // Since the word started.
        let t = ms - part.startMs
        let length = part.durationMs
        let count = max(letters, 1)

        var piece = context
        if !reduceMotion {
            let wobble = Self.wobble(ms - part.groupStartMs)
            piece.translateBy(x: word.midX + wobble.dx * fontSize, y: word.midY)
            piece.scaleBy(x: wobble.scale, y: 1)
            piece.translateBy(x: -word.midX, y: -word.midY)
        }
        let floats = (0..<run.count).map { i in
            reduceMotion ? (lift: 0.0, swell: 1.0) : Self.float(letter: first + i, of: count, length: length, at: t)
        }

        var dim = piece
        dim.opacity = Self.restingOpacity
        for (i, letter) in run.enumerated() {
            place(letter, floats[i], in: dim).draw(letter)
        }

        // The light: a timed word's shows the moment it starts; an untimed one fades in.
        guard t >= 0 else { return }
        let timed = length > 0
        let shown = (timed ? 1 : CubicBezier.ease(t / Self.fadeInMs)) * fade
        guard shown > 0.001 else { return }
        // How far the light's leading edge has got, counted in the word's letters. Untimed words, and
        // every word once the line is over, are lit through.
        let reach = timed && !exited ? Double(count) * min(max(t / length - Self.softEdge, -0.2), 1.4) : .infinity
        let edge = Self.softEdge * Double(count)
        let glowFor = timed ? max(length * Self.glowRatio, Self.glowMinMs) : Self.glowMinMs
        let glow = exited ? 0 : 1 - CubicBezier.ease(t / glowFor)
        let glowing = glow > 0.001
        let sweeping = reach > Double(first) - edge && reach < Double(first + run.count)

        var lit = piece
        lit.opacity = shown
        if glowing {
            lit.addFilter(.shadow(color: .white.opacity(0.5), radius: Self.glowRadius * glow * fontSize))
        }
        // Glowing or part-lit, the word is drawn as one layer (one glow around it all); otherwise straight.
        if glowing || sweeping {
            lit.drawLayer { layer in
                drawLit(run, floats: floats, first: first, reach: reach, edge: edge, in: layer)
            }
        } else {
            drawLit(run, floats: floats, first: first, reach: reach, edge: edge, in: lit)
        }
    }

    // The run's letters in white, each lit as far as the light has reached it, behind its soft edge.
    private func drawLit(
        _ run: Text.Layout.Run, floats: [(lift: Double, swell: Double)], first: Int, reach: Double, edge: Double,
        in context: GraphicsContext
    ) {
        for (i, letter) in run.enumerated() {
            // How much of the letter is lit, in its own widths: from not reached yet (-edge) to all of it (1).
            let lit = min(max(reach - Double(first + i), -edge), 1)
            guard lit > -edge else { continue }
            let placed = place(letter, floats[i], in: context)
            guard lit < 1 else {
                placed.draw(letter)
                continue
            }
            let box = letter.typographicBounds.rect
            placed.drawLayer { layer in
                layer.draw(letter)
                layer.blendMode = .destinationIn
                layer.fill(
                    Path(box.insetBy(dx: -fontSize, dy: -fontSize)),
                    with: .linearGradient(
                        Gradient(colors: [.white, .clear]),
                        startPoint: CGPoint(x: box.minX + lit * box.width, y: box.midY),
                        endPoint: CGPoint(x: box.minX + (lit + edge) * box.width, y: box.midY)
                    )
                )
            }
        }
    }

    // A letter moved to where its float has it. The float eases back to rest as a finished line
    // fades, so the letters land back on the line without a snap.
    private func place(_ letter: Text.Layout.RunSlice, _ float: (lift: Double, swell: Double), in context: GraphicsContext) -> GraphicsContext {
        guard float.lift != 0 || float.swell != 1 else { return context }
        var placed = context
        placed.translateBy(x: 0, y: float.lift * fade * fontSize)
        let swell = 1 + (float.swell - 1) * fade
        if swell != 1 {
            // From the letter's middle.
            let box = letter.typographicBounds.rect
            placed.translateBy(x: box.midX, y: box.midY)
            placed.scaleBy(x: swell, y: swell)
            placed.translateBy(x: -box.midX, y: -box.midY)
        }
        return placed
    }

    // Where letter `index` of a word's `count` is in its float, `t` ms into the word (braccato's
    // planLetterWave). Each letter crests the moment the light has lit all of it. When the light
    // crosses a letter quicker than the float takes to rise, the letter starts rising before the
    // light gets there (on a short word, before the word itself starts); when slower, it starts as
    // the light touches it and rises more slowly. A word with no timing floats all its letters at once.
    static func float(letter index: Int, of count: Int, length: Double, at t: Double) -> (lift: Double, swell: Double) {
        let rise = floatMs * crest
        var start = 0.0
        var duration = floatMs
        if length > 0 {
            let touched = length * Double(index) / Double(count)
            let lit = touched + max(length * (1 / Double(count) + softEdge), 1)
            if lit - rise > touched {
                start = touched
                duration = (lit - touched) / crest
            } else {
                start = lit - rise
            }
        }
        let progress = (t - start) / duration
        guard progress > 0 else { return (0, 1) }
        let peak = length > longWordMs ? swell : 1
        if progress < crest {
            let k = CubicBezier.easeInOut(progress / crest)
            return (floatHeight * k, 1 + (peak - 1) * k)
        }
        if progress < 1 {
            let k = CubicBezier.easeOut((progress - crest) / (1 - crest))
            return (floatHeight + (restHeight - floatHeight) * k, peak + (1 - peak) * k)
        }
        return (restHeight, 1)
    }

    // braccato's word wobble over 1s (on an "ease" clock): a 2.5% stretch and a 0.05em nudge,
    // peaking an eighth of the way through, settled by three quarters.
    static func wobble(_ t: Double) -> (scale: Double, dx: Double) {
        guard t > 0 else { return (1, 0) }
        let clock = CubicBezier.ease(min(t / wobbleMs, 1))
        let k: Double
        if clock < 0.125 {
            k = clock / 0.125
        } else if clock < 0.75 {
            k = 1 - CubicBezier.easeInOut((clock - 0.125) / 0.625)
        } else {
            k = 0
        }
        return (1 + 0.025 * k, 0.05 * k)
    }
}

// Marks which timed piece of the line a stretch of text belongs to.
private struct LyricPartAttribute: TextAttribute {
    let index: Int
}

// A line of lyrics cut into words the way rezo-web hands it to braccato and braccato cuts it, as one
// text. With word timing, each timed word (or syllable) takes the spaces and punctuation after it
// (anything before the first goes with the first), and is then split at its spaces, its time shared
// by letter count. Without it, each word lights up 50ms after the one before, from the line's start.
// Syllables with no space between them ("al" "lll" "one") make one word on screen.
nonisolated struct KaraokeLine: Hashable {
    struct Piece: Hashable {
        let text: String
        // Which entry of `parts` it is; nil for spaces.
        let part: Int?
    }

    struct Part: Hashable {
        let startMs: Double
        // 0 for a word with no timing of its own.
        let durationMs: Double
        // Which word on screen it's in, and when that word starts.
        let group: Int
        let groupStartMs: Double
    }

    let pieces: [Piece]
    let parts: [Part]
    // How many words on screen.
    let groupCount: Int
    // When the line (or its first word, if earlier) starts.
    let startMs: Double
    // How far ahead of the audio the highlight runs, which reads as in time (Better Lyrics'
    // timing offsets): more for word-timed lines, less for line-timed ones.
    let leadMs: Double

    static let wordTimedLeadMs = 150.0
    static let lineTimedLeadMs = 115.0
    // braccato: without word timing, each word lights up this long after the one before.
    private static let wordStaggerMs = 50.0

    init(_ line: LyricLine) {
        let wordTimed = Self.wordTimed(line)
        leadMs = wordTimed == nil ? Self.lineTimedLeadMs : Self.wordTimedLeadMs

        var pieces: [Piece] = []
        var parts: [Part] = []
        // The word on screen being built, and when it started (nil between words).
        var group = 0
        var groupStart: Double?
        for span in wordTimed ?? Self.lineTimed(line) {
            let tokens = Self.tokens(span.text)
            // Letters as JavaScript counts them, so the times match the web's.
            let letters = tokens.filter { !$0.isSpace }.reduce(0) { $0 + $1.text.utf16.count }
            var cursor = 0
            for token in tokens {
                if token.isSpace {
                    pieces.append(Piece(text: token.text, part: nil))
                    if groupStart != nil {
                        group += 1
                        groupStart = nil
                    }
                    continue
                }
                let size = token.text.utf16.count
                let start = span.startMs + (span.durationMs * Double(cursor) / Double(letters)).rounded()
                let end = span.startMs + (span.durationMs * Double(cursor + size) / Double(letters)).rounded()
                cursor += size
                let wordStart = groupStart ?? start
                groupStart = wordStart
                pieces.append(Piece(text: token.text, part: parts.count))
                parts.append(Part(startMs: start, durationMs: end - start, group: group, groupStartMs: wordStart))
            }
        }
        self.pieces = pieces
        self.parts = parts
        groupCount = parts.last.map { $0.group + 1 } ?? 0
        startMs = min(line.startMs, parts.first?.startMs ?? line.startMs)
    }

    // The whole line as one text, each word marked with its part.
    @MainActor
    var text: Text {
        pieces.reduce(Text(verbatim: "")) { text, piece in
            let next = Text(verbatim: piece.text)
            guard let part = piece.part else { return Text("\(text)\(next)") }
            return Text("\(text)\(next.customAttribute(LyricPartAttribute(index: part)))")
        }
    }

    // A timed stretch of the line's text.
    private struct Span {
        var text: String
        let startMs: Double
        let durationMs: Double
    }

    private struct Token {
        var text: String
        let isSpace: Bool
    }

    // rezo-web's wordParts (lib/player/braccato.ts). Nil when the line has no word timing or the
    // words don't match its text.
    private static func wordTimed(_ line: LyricLine) -> [Span]? {
        let text = line.text
        guard let words = line.words?.filter({ !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }),
              !words.isEmpty
        else { return nil }

        var spans: [Span] = []
        var cursor = text.startIndex
        for word in words {
            let wordText = word.text.trimmingCharacters(in: .whitespaces)
            guard let found = text.range(of: wordText, range: cursor..<text.endIndex) else { return nil }
            let between = String(text[cursor..<found.lowerBound])
            let span = Span(text: wordText, startMs: word.startMs, durationMs: max(0, word.endMs - word.startMs))
            if spans.isEmpty {
                // Before the first word it goes with the first one.
                spans.append(Span(text: between + wordText, startMs: span.startMs, durationMs: span.durationMs))
            } else {
                spans[spans.count - 1].text += between
                spans.append(span)
            }
            cursor = found.upperBound
        }
        spans[spans.count - 1].text += text[cursor...]
        return spans
    }

    // braccato's buildLineSyncedParts: every word untimed, each 50ms after the one before.
    private static func lineTimed(_ line: LyricLine) -> [Span] {
        var index = 0
        return tokens(line.text).map { token in
            let span = Span(text: token.text, startMs: line.startMs + wordStaggerMs * Double(index), durationMs: 0)
            if !token.isSpace { index += 1 }
            return span
        }
    }

    // The text cut into runs of spaces and runs of everything else.
    private static func tokens(_ text: String) -> [Token] {
        var tokens: [Token] = []
        for character in text {
            let isSpace = character.isWhitespace
            if let last = tokens.last, last.isSpace == isSpace {
                tokens[tokens.count - 1].text.append(character)
            } else {
                tokens.append(Token(text: String(character), isSpace: isSpace))
            }
        }
        return tokens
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
