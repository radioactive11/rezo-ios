import AppIntents
import SwiftUI
import WidgetKit

// Trending: the album chart's number one (small) or top five (large), for all genres or the one picked
// when the widget is added (touch and hold it, Edit Widget).
struct TrendingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.trending.rawValue, intent: TrendingIntent.self, provider: TrendingProvider()) { entry in
            TrendingWidgetView(entry: entry)
        }
        .configurationDisplayName("Trending")
        .description("The top albums right now, in every genre or just one.")
        .supportedFamilies([.systemSmall, .systemLarge])
        .contentMarginsDisabled()
    }
}

// The widget's one setting.
struct TrendingIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Trending"
    static let description = IntentDescription("The top albums right now.")

    @Parameter(title: "Genre") var genre: GenreChoice?
}

// A genre in the widget's settings.
struct GenreChoice: AppEntity {
    static let all = GenreChoice(id: "all", name: "All genres")

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Genre"
    static let defaultQuery = GenreQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct GenreQuery: EntityQuery {
    // The ones a widget was set to. By the list it last had, so no waiting for the server.
    func entities(for ids: [String]) async throws -> [GenreChoice] {
        var names: [GenreName] = SharedStore.read(.genres) ?? []
        if ids.contains(where: { id in id != GenreChoice.all.id && !names.contains { $0.id == id } }) {
            names = await GenreList.load()
        }
        return ids.compactMap { id in
            id == GenreChoice.all.id ? .all : names.first { $0.id == id }.map { GenreChoice(id: $0.id, name: $0.name) }
        }
    }

    func suggestedEntities() async throws -> [GenreChoice] {
        [.all] + (await GenreList.load()).map { GenreChoice(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> GenreChoice? { .all }
}

struct TrendingEntry: TimelineEntry {
    let date: Date
    let chart: TrendingChart?
    var art = TrendingArt()
}

struct TrendingProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TrendingEntry {
        TrendingEntry(date: .now, chart: Samples.chart)
    }

    func snapshot(for intent: TrendingIntent, in context: Context) async -> TrendingEntry {
        let family = context.family, size = context.displaySize
        if let found = await Self.chart(for: intent)?.chart {
            return TrendingEntry(date: .now, chart: found, art: await Self.art(found, family, size))
        }
        guard context.isPreview else { return TrendingEntry(date: .now, chart: nil) }
        return TrendingEntry(date: .now, chart: Samples.chart, art: Self.sampleArt(family, size))
    }

    func timeline(for intent: TrendingIntent, in context: Context) async -> Timeline<TrendingEntry> {
        let family = context.family, size = context.displaySize
        guard let (chart, current) = await Self.chart(for: intent) else {
            return Timeline(entries: [TrendingEntry(date: .now, chart: nil)], policy: .after(.now.addingTimeInterval(15 * 60)))
        }
        let entry = TrendingEntry(date: .now, chart: chart, art: await Self.art(chart, family, size))
        // The server gets new charts about every six hours.
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(current ? 3 * 3600 : 30 * 60)))
    }

    private static func chart(for intent: TrendingIntent) async -> (chart: TrendingChart, current: Bool)? {
        let genre = intent.genre.flatMap { $0.id == GenreChoice.all.id ? nil : $0 }
        return await Charts.load(genre: genre?.id, name: genre?.name ?? "Trending")
    }

    private static func art(_ chart: TrendingChart, _ family: WidgetFamily, _ size: CGSize) async -> TrendingArt {
        guard let top = chart.albums.first else { return TrendingArt() }
        let cover = await CoverStore.picture(at: Artwork.url(top.image, pixels: CoverStore.largePixels), pixels: CoverStore.largePixels)
        var art = TrendingArt(hero: hero(cover, family, size))
        guard family == .systemLarge else { return art }
        await withTaskGroup(of: (String, CGImage?).self) { group in
            for album in chart.albums.dropFirst() {
                group.addTask {
                    (album.id, await CoverStore.picture(at: Artwork.url(album.image, pixels: CoverStore.smallPixels), pixels: 120))
                }
            }
            for await (id, cover) in group { art.covers[id] = cover }
        }
        return art
    }

    private static func hero(_ cover: CGImage?, _ family: WidgetFamily, _ size: CGSize) -> CGImage? {
        guard let cover else { return nil }
        if family == .systemSmall { return Art.cover(cover, size: size, shade: TrendingSmall.shade) }
        let box = CGSize(width: size.width, height: Unit(wide: size)(TrendingLarge.heroHeight))
        return Art.cover(cover, size: box, focus: 0.45, shade: TrendingLarge.shade)
    }

    private static func sampleArt(_ family: WidgetFamily, _ size: CGSize) -> TrendingArt {
        var art = TrendingArt(hero: hero(Samples.cover(0), family, size))
        for (index, album) in Samples.chart.albums.enumerated().dropFirst() { art.covers[album.id] = Samples.cover(index) }
        return art
    }
}

private struct TrendingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TrendingEntry

    var body: some View {
        Group {
            if family == .systemLarge {
                TrendingLarge(chart: entry.chart, art: entry.art)
            } else {
                TrendingSmall(chart: entry.chart, art: entry.art)
            }
        }
        .containerBackground(for: .widget) { Color.widgetGround }
        .widgetURL(entry.chart?.albums.first?.link)
    }
}
