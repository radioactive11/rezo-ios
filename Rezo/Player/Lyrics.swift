import Foundation

// GET /api/v1/tracks/lyrics?am_id=… returns the lines ([] when a song has no lyrics). Times are
// milliseconds from the start of the song.
nonisolated struct LyricLine: Decodable {
    let text: String
    let startMs: Double
    let endMs: Double
    // Per-word timing; often missing (line-level only).
    let words: [LyricWord]?
}

nonisolated struct LyricWord: Decodable {
    let text: String
    let startMs: Double
    let endMs: Double
}

enum LyricsState {
    case loading
    // The song has none, or they couldn't load.
    case unavailable
    case ready([LyricLine])
}

// Loads a song's lyrics, once per song per session (rezo-web's useLyrics).
enum LyricsLoader {
    private static var cache: [String: [LyricLine]] = [:]

    static func load(_ amId: String) async -> LyricsState {
        if let lines = cache[amId] { return state(lines) }
        do {
            let lines: [LyricLine]? = try await API.get(
                "/api/v1/tracks/lyrics",
                query: [URLQueryItem(name: "am_id", value: amId)]
            )
            let found = (lines ?? []).filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            cache[amId] = found
            return state(found)
        } catch {
            return .unavailable
        }
    }

    private static func state(_ lines: [LyricLine]) -> LyricsState {
        lines.isEmpty ? .unavailable : .ready(lines)
    }
}

// Where the song is within the lyrics (rezo-web's lib/player/lyrics.ts). Lines are known by their
// index (choruses repeat the same text). A line is sung while startMs <= t < endMs.
nonisolated enum LyricMoment: Equatable {
    case none
    // Instrumental: a long intro before the first line, or a long pause between lines.
    case gap(progress: Double, nextIndex: Int)
    case line(index: Int, phase: Phase, progress: Double)

    enum Phase {
        // Before the first line, after a short intro: on screen, not filling yet.
        case upcoming
        // Being sung: fills with `progress`.
        case active
        // Over, with the next line coming soon: stays up, fully filled.
        case held
        // The last line is over.
        case ended
    }

    // Pauses at least this long show the break dots; shorter ones keep the previous line up.
    static let gapMinMs = 3000.0

    static func at(_ ms: Double, in lines: [LyricLine]) -> LyricMoment {
        guard let first = lines.first else { return .none }
        if ms < first.startMs {
            return first.startMs >= gapMinMs
                ? .gap(progress: clamp(ms / first.startMs), nextIndex: 0)
                : .line(index: 0, phase: .upcoming, progress: 0)
        }

        // The last line that has started.
        let index = lines.lastIndex { $0.startMs <= ms } ?? 0
        let line = lines[index]
        if ms < line.endMs {
            return .line(index: index, phase: .active, progress: spanProgress(line.startMs, line.endMs, ms))
        }

        // The line is over (or had no length).
        guard index + 1 < lines.count else { return .line(index: index, phase: .ended, progress: 1) }
        let next = lines[index + 1]
        let pauseFrom = max(line.startMs, line.endMs)
        let pause = next.startMs - pauseFrom
        if pause >= gapMinMs {
            return .gap(progress: clamp((ms - pauseFrom) / pause), nextIndex: index + 1)
        }
        return .line(index: index, phase: .held, progress: 1)
    }

    // How much of a timed span has been sung, 0–1. A span with no length counts as sung the moment
    // it starts.
    static func spanProgress(_ start: Double, _ end: Double, _ ms: Double) -> Double {
        if ms < start { return 0 }
        return end > start ? clamp((ms - start) / (end - start)) : 1
    }

    private static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}
