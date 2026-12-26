import SwiftUI
import WidgetKit

// Jump back in: what you played lately on this phone. The app writes the list as you play (Recents).
struct JumpBackInWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.jumpBackIn.rawValue, provider: JumpBackInProvider()) { entry in
            JumpBackInMedium(items: entry.items, art: entry.art)
                .containerBackground(for: .widget) { Color.widgetGround }
        }
        .configurationDisplayName("Jump back in")
        .description("What you played lately, from where you left it.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct JumpBackInEntry: TimelineEntry {
    let date: Date
    let items: [RecentItem]
    var art = JumpBackInArt()
}

struct JumpBackInProvider: TimelineProvider {
    func placeholder(in context: Context) -> JumpBackInEntry {
        JumpBackInEntry(date: .now, items: Samples.recents)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (JumpBackInEntry) -> Void) {
        let size = context.displaySize, preview = context.isPreview
        Task {
            let entry = await Self.current(size)
            completion(entry.items.isEmpty && preview ? Self.sample(size) : entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<JumpBackInEntry>) -> Void) {
        let size = context.displaySize
        Task { completion(Timeline(entries: [await Self.current(size)], policy: .never)) }
    }

    private static func current(_ size: CGSize) async -> JumpBackInEntry {
        let items = Array((SharedStore.read(.recents) ?? [RecentItem]()).prefix(RecentItem.shown))
        var art = JumpBackInArt()
        await withTaskGroup(of: (Int, CGImage?).self) { group in
            for (index, item) in items.enumerated() {
                group.addTask {
                    let pixels = index == 0 ? CoverStore.largePixels : CoverStore.smallPixels
                    return (index, await CoverStore.picture(at: Artwork.url(item.image, pixels: pixels), pixels: pixels))
                }
            }
            for await (index, cover) in group {
                if index == 0 { art.hero = hero(cover, size) } else { art.covers[items[index].id] = cover }
            }
        }
        return JumpBackInEntry(date: .now, items: items, art: art)
    }

    private static func hero(_ cover: CGImage?, _ size: CGSize) -> CGImage? {
        let box = CGSize(width: Unit(wide: size)(JumpBackInMedium.heroWidth), height: size.height)
        return cover.flatMap { Art.cover($0, size: box, shade: JumpBackInMedium.shade) }
    }

    private static func sample(_ size: CGSize) -> JumpBackInEntry {
        var art = JumpBackInArt(hero: hero(Samples.cover(2), size))
        for (index, item) in Samples.recents.enumerated().dropFirst() { art.covers[item.id] = Samples.cover(index + 2) }
        return JumpBackInEntry(date: .now, items: Samples.recents, art: art)
    }
}
