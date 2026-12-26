import SwiftUI
import WidgetKit

// New from your artists: the newest release from anyone you follow, on the Home Screen (small) and in
// the line above the Lock Screen's clock.
struct NewReleaseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.newRelease.rawValue, provider: NewReleaseProvider()) { entry in
            NewReleaseWidgetView(entry: entry)
        }
        .configurationDisplayName("New from your artists")
        .description("The newest release from the artists you follow.")
        .supportedFamilies([.systemSmall, .accessoryInline])
        .contentMarginsDisabled()
    }
}

struct NewReleaseEntry: TimelineEntry {
    let date: Date
    let news: ReleaseNews
    var art = NewReleaseArt()
}

struct NewReleaseProvider: TimelineProvider {
    func placeholder(in context: Context) -> NewReleaseEntry {
        NewReleaseEntry(date: .now, news: .release(Samples.release))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (NewReleaseEntry) -> Void) {
        let family = context.family, size = context.displaySize, preview = context.isPreview
        Task {
            let news = NewReleases.known()
            if case .release(let release) = news {
                completion(NewReleaseEntry(date: .now, news: news, art: await Self.art(release, family, size)))
            } else if preview {
                completion(NewReleaseEntry(
                    date: .now, news: .release(Samples.release), art: Self.art(Samples.cover(3), Samples.cover(2), size)
                ))
            } else {
                completion(NewReleaseEntry(date: .now, news: news))
            }
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<NewReleaseEntry>) -> Void) {
        let family = context.family, size = context.displaySize
        Task {
            let (news, complete) = await NewReleases.latest()
            switch news {
            case .release(let release):
                let entry = NewReleaseEntry(date: .now, news: news, art: await Self.art(release, family, size))
                // Soon, if some artists are still to be asked about; and "New today" is only true today.
                let next = min(Date.now.addingTimeInterval(complete ? 6 * 3600 : 20 * 60), Day.next())
                completion(Timeline(entries: [entry], policy: .after(next)))
            case .followsNobody:
                // The app says when you follow someone.
                completion(Timeline(entries: [NewReleaseEntry(date: .now, news: news)], policy: .never))
            case .unavailable:
                completion(Timeline(entries: [NewReleaseEntry(date: .now, news: news)], policy: .after(.now.addingTimeInterval(30 * 60))))
            }
        }
    }

    private static func art(_ release: NewRelease, _ family: WidgetFamily, _ size: CGSize) async -> NewReleaseArt {
        guard family == .systemSmall else { return NewReleaseArt() }
        async let cover = CoverStore.picture(at: Artwork.url(release.image, pixels: CoverStore.largePixels), pixels: CoverStore.largePixels)
        async let face = CoverStore.picture(at: Artwork.url(release.artistImage, pixels: CoverStore.smallPixels), pixels: CoverStore.smallPixels)
        return art(await cover, await face, size)
    }

    private static func art(_ cover: CGImage?, _ face: CGImage?, _ size: CGSize) -> NewReleaseArt {
        let unit = Unit(small: size)
        let box = CGSize(width: size.width, height: size.height - unit(158 - NewReleaseSmall.coverHeight))
        return NewReleaseArt(
            cover: cover.flatMap { Art.cover($0, size: box, focus: 0.25) },
            artist: face.flatMap { Art.round($0, diameter: unit(NewReleaseSmall.faceSide), focus: 0.3) }
        )
    }
}

private struct NewReleaseWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NewReleaseEntry

    var body: some View {
        Group {
            if family == .accessoryInline {
                Label(inline, systemImage: "music.note")
            } else {
                NewReleaseSmall(news: entry.news, art: entry.art)
            }
        }
        .containerBackground(for: .widget) { Color.widgetGround }
        .widgetURL(link)
    }

    private var inline: String {
        guard case .release(let release) = entry.news else { return "Rezo" }
        return release.isNew ? "New from \(release.artist)" : "Latest from \(release.artist)"
    }

    private var link: URL? {
        guard case .release(let release) = entry.news else { return nil }
        return release.link
    }
}
