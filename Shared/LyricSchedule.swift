import Foundation

// A line of the lyrics and when it's sung, in seconds from the start of the song.
nonisolated struct TimedLine: Codable, Equatable {
    let text: String
    let start: Double
    let end: Double
}

// Which line the Lyric widget shows when. A widget can't follow the music by itself: iOS is told
// ahead of time what to show at which moment. The widget plans the next few lines, and the app asks
// for more as the song goes on (WidgetBridge).
nonisolated enum LyricSchedule {
    struct Cue: Equatable {
        // Its place in the song: a chorus has the same words more than once.
        let id: Int
        // Nil: only music, no words.
        let line: String?
    }

    // What's on, and what comes after it. Nil: nothing does.
    struct Moment: Equatable {
        let now: Cue
        let next: Cue?
    }

    struct Step: Equatable {
        let date: Date
        let moment: Moment
    }

    struct Plan {
        // The first is for right now.
        let steps: [Step]
        // When to plan again, well before the steps run out. Nil: they reach the end of the song.
        let refresh: Date?
    }

    // Each step is a whole picture of the widget, so only so many at once.
    private static let most = 14
    // Planning again keeps iOS busy, which can hold up a line due just then. So it's done during the
    // longest of these steps, this many seconds in: that line is up, and the next is furthest off.
    private static let refreshDuring = 5...8
    private static let refreshAfter = 1.0
    // A line comes in early, as it takes a moment to fade in and iOS may be a little late with it.
    private static let lead = 0.4
    // Music without words shows as such from this long: before the first line, and after any other.
    private static let longIntro = 3.0
    private static let longPause = 6.0
    // Lines shorter than this would only flicker past.
    private static let shortest = 0.7

    static func plan(_ lines: [TimedLine], song: NowPlayingState, from now: Date) -> Plan {
        let cues = cues(lines, duration: song.durationSec)
        let elapsed = now.timeIntervalSince(song.startedAt)
        guard !cues.isEmpty else { return Plan(steps: [], refresh: nil) }
        let on = cues.lastIndex { $0.at - lead <= elapsed } ?? 0
        let coming = cues.indices[(on + 1)...]
        let steps = [Step(date: now, moment: moment(on, of: cues))] + coming.prefix(most - 1).map {
            Step(date: song.startedAt.addingTimeInterval(cues[$0].at - lead), moment: moment($0, of: cues))
        }
        return Plan(steps: steps, refresh: coming.count > most - 1 ? refresh(steps) : nil)
    }

    private static func refresh(_ steps: [Step]) -> Date? {
        func length(_ index: Int) -> Double { steps[index + 1].date.timeIntervalSince(steps[index].date) }
        guard let longest = refreshDuring.max(by: { length($0) < length($1) }) else { return nil }
        return steps[longest].date.addingTimeInterval(min(length(longest) / 2, refreshAfter))
    }

    // For a song that's stopped at `seconds`.
    static func moment(in lines: [TimedLine], at seconds: Double, duration: Double) -> Moment? {
        let cues = cues(lines, duration: duration)
        guard !cues.isEmpty else { return nil }
        return moment(cues.lastIndex { $0.at - lead <= seconds } ?? 0, of: cues)
    }

    private static func moment(_ index: Int, of cues: [(at: Double, line: String?)]) -> Moment {
        Moment(
            now: Cue(id: index, line: cues[index].line),
            next: index + 1 < cues.count ? Cue(id: index + 1, line: cues[index + 1].line) : nil
        )
    }

    // Every change in the song: from `at` seconds, this line (or none).
    private static func cues(_ lines: [TimedLine], duration: Double) -> [(at: Double, line: String?)] {
        guard let first = lines.first else { return [] }
        var cues: [(at: Double, line: String?)] = []
        if first.start > longIntro { cues.append((0, nil)) }
        for (index, line) in lines.enumerated() {
            let next = index + 1 < lines.count ? lines[index + 1].start : max(duration, line.end)
            if index + 1 < lines.count, next - line.start < shortest { continue }
            // The same words again need no new picture.
            if cues.last?.line != line.text { cues.append((cues.isEmpty ? 0 : line.start, line.text)) }
            let over = max(line.end, line.start + 2)
            if next - over >= longPause { cues.append((over + 1, nil)) }
        }
        return cues.filter { duration <= 0 || $0.at < duration }
    }
}
