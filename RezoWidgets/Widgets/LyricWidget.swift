import SwiftUI
import WidgetKit

// The words of the song that's on, line by line: on the Home Screen (small, large) and the Lock
// Screen. The app gets them, because lyrics need your sign-in, and says when the song moves.
struct LyricWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.lyric.rawValue, provider: LyricProvider()) { entry in
            LyricWidgetView(entry: entry)
        }
        .configurationDisplayName("Lyric")
        .description("The words of the song you’re playing, line by line.")
        .supportedFamilies([.systemSmall, .systemLarge, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

struct LyricEntry: TimelineEntry {
    let date: Date
    let lyric: LyricLineState?
    var words = LyricWords.none
    var moment: LyricSchedule.Moment?
    var playing = false
    var art = LyricArt()
}

struct LyricProvider: TimelineProvider {
    private static let sample = LyricWords.line(Samples.lyric.line ?? "")

    func placeholder(in context: Context) -> LyricEntry {
        LyricEntry(date: .now, lyric: Samples.lyric, words: Self.sample, moment: Samples.lyricMoment)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (LyricEntry) -> Void) {
        let family = context.family, size = context.displaySize, preview = context.isPreview
        Task {
            if let entry = await Self.entries(family, size).entries.first, entry.lyric != nil {
                completion(entry)
            } else if preview {
                let art = Self.art(Samples.cover(0), family, size)
                completion(LyricEntry(date: .now, lyric: Samples.lyric, words: Self.sample, moment: Samples.lyricMoment, art: art))
            } else {
                completion(LyricEntry(date: .now, lyric: nil))
            }
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LyricEntry>) -> Void) {
        let family = context.family, size = context.displaySize
        Task {
            let (entries, more) = await Self.entries(family, size)
            // The app asks for the next lines before these run out; if it's late, this does.
            completion(Timeline(entries: entries, policy: more ? .atEnd : .never))
        }
    }

    // Now, and each line to come. `more`: the song goes on after them.
    private static func entries(_ family: WidgetFamily, _ size: CGSize) async -> (entries: [LyricEntry], more: Bool) {
        let song = NowPlayingProvider.settled(SharedStore.read(.nowPlaying))
        guard let lyric = words(for: song) else { return ([LyricEntry(date: .now, lyric: nil)], false) }
        var art = LyricArt()
        if family == .systemSmall || family == .systemLarge {
            let url = Artwork.url(lyric.image, pixels: CoverStore.largePixels)
            art = Self.art(await CoverStore.picture(at: url, pixels: CoverStore.largePixels), family, size)
        }
        func entry(_ date: Date, _ words: LyricWords, _ moment: LyricSchedule.Moment? = nil, playing: Bool) -> LyricEntry {
            LyricEntry(date: date, lyric: lyric, words: words, moment: moment, playing: playing, art: art)
        }

        guard let song, lyric.songId == song.songId else {
            return ([entry(.now, lyric.line.map(LyricWords.line) ?? .none, playing: song?.isPlaying == true)], false)
        }
        // Stopped: the line you stopped at.
        let here = lyric.lines.flatMap { LyricSchedule.moment(in: $0, at: song.elapsedSec, duration: song.durationSec) }
        let still = (here?.now.line ?? lyric.line).map(LyricWords.line) ?? (song.isPlaying && lyric.waiting ? .music : .none)
        guard song.isPlaying else { return ([entry(.now, still, here, playing: false)], false) }

        // If the app is closed meanwhile, its play button goes back to Play.
        let over = entry(NowPlayingProvider.over(song), still, here, playing: false)
        guard song.runs, let lines = lyric.lines else { return ([entry(.now, still, here, playing: true), over], false) }
        let plan = LyricSchedule.plan(lines, song: song, from: .now)
        let steps = plan.steps.map { step in
            entry(step.date, step.moment.now.line.map(LyricWords.line) ?? .music, step.moment, playing: true)
        }
        return plan.refresh == nil ? (steps + [over], false) : (steps, true)
    }

    // What the app left for the song that's on. If it's still looking for its words, the song without.
    private static func words(for song: NowPlayingState?) -> LyricLineState? {
        guard let lyric: LyricLineState = SharedStore.read(.lyric) else { return nil }
        guard let song, song.isPlaying, song.songId != lyric.songId else { return lyric }
        return LyricLineState(songId: song.songId, title: song.title, artist: song.artist, image: song.image, line: nil, waiting: true)
    }

    private static func art(_ cover: CGImage?, _ family: WidgetFamily, _ size: CGSize) -> LyricArt {
        guard let cover else { return LyricArt() }
        switch family {
        case .systemSmall:
            let unit = Unit(small: size)
            return LyricArt(
                tint: Art.tint(cover, size: size, unit: unit.k),
                cover: Art.cover(cover, size: CGSize(width: unit(30), height: unit(30)))
            )
        case .systemLarge:
            let unit = Unit(wide: size)
            let hero = CGSize(width: size.width, height: unit(LyricLarge.hero.height))
            // Dark enough for white words where they start, even over a white cover.
            return LyricArt(hero: Art.fading(cover, size: hero, focus: 0.62, from: 0.15, to: 0.8))
        default:
            return LyricArt()
        }
    }
}

private struct LyricWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LyricEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular: LockLyric(lyric: entry.lyric, words: entry.words)
            case .systemLarge: LyricLarge(lyric: entry.lyric, words: entry.words, moment: entry.moment, playing: entry.playing, art: entry.art)
            default: LyricSmall(lyric: entry.lyric, words: entry.words, art: entry.art)
            }
        }
        .containerBackground(for: .widget) {
            LyricBackground(tint: entry.art.tint, large: family == .systemLarge)
        }
        // Now Playing with its lyrics on.
        .widgetURL(URL(string: "\(AppConfig.linkScheme)://lyrics"))
    }
}
