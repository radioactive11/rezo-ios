import Foundation

// What a list of songs is: an album, a playlist (Liked songs too) or an artist's top songs. Given to
// the player with the songs, so Jump back in (the widget) can show it and open it again. A widget's
// Play sends one too, which can also be a single song.
nonisolated struct PlaySource: Codable, Hashable {
    let kind: RecentItem.Kind
    let id: String
    let title: String
    // Cover or photo link. Nil: the cover of the list's first song.
    let image: String?

    func isSame(as other: PlaySource) -> Bool { kind == other.kind && id == other.id }

    static func album(_ id: String, title: String, image: String?) -> PlaySource {
        PlaySource(kind: .album, id: id, title: title, image: image)
    }

    static func playlist(_ id: String, title: String, image: String?) -> PlaySource {
        PlaySource(kind: .playlist, id: id, title: title, image: image)
    }

    static func artist(_ id: String, name: String, image: String?) -> PlaySource {
        PlaySource(kind: .artist, id: id, title: name, image: image)
    }
}
