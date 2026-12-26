import SwiftUI
import WidgetKit

// Now playing: on the Home Screen (small, medium), and on the Lock Screen as the song with its
// progress, or a round play button. The app says when anything changes (WidgetBridge).
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.nowPlaying.rawValue, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now playing")
        .description("The song that’s on, with play and pause.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let state: NowPlayingState?
    var art = NowPlayingArt()
}

struct NowPlayingProvider: TimelineProvider {
    // If the song's end passes without a word from the app, the app was closed.
    private static let grace: TimeInterval = 20
    // As long as a song may take to start.
    private static let loadingLimit: TimeInterval = 90

    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: .now, state: Samples.nowPlaying)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (NowPlayingEntry) -> Void) {
        let family = context.family, size = context.displaySize, preview = context.isPreview
        Task {
            let state = Self.settled(SharedStore.read(.nowPlaying))
            if let state {
                completion(NowPlayingEntry(date: .now, state: state, art: await Self.art(state, family, size)))
            } else if preview {
                completion(NowPlayingEntry(date: .now, state: Samples.nowPlaying, art: Self.art(Samples.cover(0), family, size)))
            } else {
                completion(NowPlayingEntry(date: .now, state: nil))
            }
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<NowPlayingEntry>) -> Void) {
        let family = context.family, size = context.displaySize
        Task {
            guard let state = Self.settled(SharedStore.read(.nowPlaying)) else {
                completion(Timeline(entries: [NowPlayingEntry(date: .now, state: nil)], policy: .never))
                return
            }
            let art = await Self.art(state, family, size)
            var entries = [NowPlayingEntry(date: .now, state: state, art: art)]
            if state.isPlaying {
                let over = Self.over(state)
                entries.append(NowPlayingEntry(date: over, state: state.stopped(at: state.elapsedSec, on: over), art: art))
            }
            // The app asks for a new one when something changes.
            completion(Timeline(entries: entries, policy: .never))
        }
    }

    // When a playing song must have stopped, unless the app says otherwise.
    static func over(_ state: NowPlayingState) -> Date {
        state.runs ? state.endsAt.addingTimeInterval(grace) : state.savedAt.addingTimeInterval(loadingLimit)
    }

    // What the app last said, stopped if that was too long ago to still be playing.
    static func settled(_ state: NowPlayingState?) -> NowPlayingState? {
        guard let state, state.isPlaying, over(state) < .now else { return state }
        return state.stopped(at: state.elapsedSec, on: .now)
    }

    private static func art(_ state: NowPlayingState, _ family: WidgetFamily, _ size: CGSize) async -> NowPlayingArt {
        // The Lock Screen's have no cover.
        guard family == .systemSmall || family == .systemMedium else { return NowPlayingArt() }
        let url = Artwork.url(state.image, pixels: CoverStore.largePixels)
        return art(await CoverStore.picture(at: url, pixels: CoverStore.largePixels), family, size)
    }

    private static func art(_ cover: CGImage?, _ family: WidgetFamily, _ size: CGSize) -> NowPlayingArt {
        guard let cover, family == .systemSmall || family == .systemMedium else { return NowPlayingArt() }
        let unit = family == .systemSmall ? Unit(small: size) : Unit(wide: size)
        return NowPlayingArt(
            disc: Art.disc(cover, diameter: unit(family == .systemSmall ? 120 : 196), unit: unit.k),
            tint: Art.tint(cover, size: size, unit: unit.k)
        )
    }
}

private struct NowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowPlayingEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                LockSong(state: entry.state)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    LockPlay(state: entry.state)
                }
            case .systemMedium:
                NowPlayingMedium(state: entry.state, art: entry.art)
            default:
                NowPlayingSmall(state: entry.state, art: entry.art)
            }
        }
        .containerBackground(for: .widget) {
            NowPlayingBackground(playing: entry.state?.isPlaying == true, tint: entry.art.tint)
        }
        // Around the buttons, a tap opens Now Playing.
        .widgetURL(URL(string: "\(AppConfig.linkScheme)://nowplaying"))
    }
}

// Shuffle liked: one button on the Lock Screen.
struct ShuffleLikedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.shuffleLiked.rawValue, provider: StillProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                LockShuffleLiked()
            }
            .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Shuffle liked songs")
        .description("Starts your liked songs in a random order.")
        .supportedFamilies([.accessoryCircular])
        .contentMarginsDisabled()
    }
}

// For a widget that never changes.
struct StillEntry: TimelineEntry {
    let date: Date
}

struct StillProvider: TimelineProvider {
    func placeholder(in context: Context) -> StillEntry { StillEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (StillEntry) -> Void) {
        completion(StillEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<StillEntry>) -> Void) {
        completion(Timeline(entries: [StillEntry(date: .now)], policy: .never))
    }
}
