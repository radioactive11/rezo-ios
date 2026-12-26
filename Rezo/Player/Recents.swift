import Foundation

// What you played lately on this phone, for the Jump back in widget (rezo-srv keeps no listening
// history): albums, playlists, artists' top songs, and songs played from charts and searches.
enum Recents {
    private static let limit = 12

    // `track`, from the queue's list, has started. Songs you queued yourself and autoplay's similar
    // songs don't count: they aren't part of what you were listening to. True if the widget looks
    // different now.
    static func played(_ track: Track, in queue: PlayQueue) -> Bool {
        guard queue.contextTracks.contains(where: { $0.id == track.id }) else { return false }
        let new: RecentItem
        if let source = queue.contextSource {
            new = RecentItem(
                kind: source.kind,
                itemId: source.id,
                title: source.title,
                image: source.image.nonEmpty ?? queue.contextTracks.first?.image ?? track.image,
                songId: track.id,
                playedAt: .now
            )
        } else {
            new = RecentItem(
                kind: .song,
                itemId: track.id,
                title: track.title,
                image: track.image,
                list: queue.contextTracks.count > 1 ? queue.contextName : nil,
                playedAt: .now
            )
        }
        var items = load()
        let before = items
        items.removeAll { $0.id == new.id || ($0.list != nil && $0.list == new.list) }
        items.insert(new, at: 0)
        SharedStore.write(Array(items.prefix(limit)), to: .recents)
        return !zip(items, before).prefix(RecentItem.shown).allSatisfy { $0.looksLike($1) } || items.count != before.count
    }

    // The list played to its end: next time it starts from the top.
    static func finished(_ source: PlaySource) {
        var items = load()
        guard let index = items.firstIndex(where: { $0.kind == source.kind && $0.itemId == source.id }) else { return }
        items[index].songId = nil
        SharedStore.write(items, to: .recents)
    }

    // The song you left this album, playlist or artist at.
    static func song(of source: PlaySource) -> String? {
        load().first { $0.kind == source.kind && $0.itemId == source.id }?.songId
    }

    // It's gone (a deleted playlist, say).
    static func forget(_ kind: RecentItem.Kind, _ id: String) {
        var items = load()
        items.removeAll { $0.kind == kind && $0.itemId == id }
        SharedStore.write(items, to: .recents)
    }

    private static func load() -> [RecentItem] {
        SharedStore.read(.recents) ?? []
    }
}
