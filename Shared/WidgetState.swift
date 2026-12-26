import Foundation

// What the app tells its widgets.

// The widgets, by the name iOS knows each one by.
nonisolated enum WidgetKind: String, CaseIterable {
    case nowPlaying
    case trending
    case lyric
    case newRelease
    case jumpBackIn
    case shuffleLiked
}

// The song that's on, or the one you stopped at.
nonisolated struct NowPlayingState: Codable, Equatable {
    let songId: String
    let title: String
    let artist: String
    // Cover link (see Artwork).
    let image: String
    // Playing, or about to be (its audio is still loading).
    let isPlaying: Bool
    // The audio is running, so the time moves on by itself.
    let isMoving: Bool
    // How far in it was at `savedAt`, and how long it is (0 when not known yet).
    let elapsedSec: Double
    let durationSec: Double
    let savedAt: Date

    // When the song would have started, and will end, if it keeps running.
    var startedAt: Date { savedAt.addingTimeInterval(-elapsedSec) }
    var endsAt: Date { startedAt.addingTimeInterval(durationSec) }

    // Moving by itself: playing, with a known length.
    var runs: Bool { isMoving && durationSec > 0 && endsAt > startedAt }

    var progress: Double { durationSec > 0 ? min(max(elapsedSec / durationSec, 0), 1) : 0 }

    // The same song, stopped at `elapsedSec`.
    func stopped(at elapsedSec: Double, on date: Date) -> NowPlayingState {
        NowPlayingState(
            songId: songId, title: title, artist: artist, image: image, isPlaying: false, isMoving: false,
            elapsedSec: elapsedSec, durationSec: durationSec, savedAt: date
        )
    }

    // Whether a widget showing `other` already shows this. Two readings of a running song are the
    // same when they agree, within a second and a half, on when it started.
    func looksLike(_ other: NowPlayingState?) -> Bool {
        guard let other, songId == other.songId, isPlaying == other.isPlaying, isMoving == other.isMoving,
              abs(durationSec - other.durationSec) < 1
        else { return false }
        return isMoving
            ? abs(startedAt.timeIntervalSince(other.startedAt)) < 1.5
            : abs(elapsedSec - other.elapsedSec) < 1
    }
}

// The song in the Lyric widget, and its words.
nonisolated struct LyricLineState: Codable, Equatable {
    let songId: String
    let title: String
    let artist: String
    let image: String
    // One line that reads well on its own, for when none is being sung. Nil when the song has no lyrics.
    let line: String?
    // All of them, to follow the song by. Nil when it has none, or they came without times.
    var lines: [TimedLine]?
    // Still being looked up.
    var waiting = false

    private enum CodingKeys: String, CodingKey {
        case songId, title, artist, image, line, lines
    }
}

// Something you played lately, for Jump back in. Rezo's server keeps no listening history, so this
// is what was played on this phone.
nonisolated struct RecentItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case album
        case playlist
        case artist
        case song

        // Under its name in the widget.
        var label: String { rawValue.capitalized }
    }

    let kind: Kind
    // The album's, artist's or song's Apple Music id, or the playlist's id.
    let itemId: String
    let title: String
    let image: String
    // The song you left it at, to carry on from. Nil once it has played to the end.
    var songId: String?
    // For a song played from a chart or a search: the list's name. The next song from that list
    // takes its place, so one chart can't fill the widget.
    var list: String?
    var playedAt: Date

    var id: String { "\(kind.rawValue):\(itemId)" }

    // How many the widget has room for.
    static let shown = 5

    // Whether the widget draws both the same.
    func looksLike(_ other: RecentItem) -> Bool {
        id == other.id && title == other.title && image == other.image
    }

    var source: PlaySource { PlaySource(kind: kind, id: itemId, title: title, image: image) }

    // Its page in the app (see AppLink); a song opens its album.
    var link: URL {
        URL(string: "\(AppConfig.linkScheme)://\(kind == .song ? "track" : kind.rawValue)/\(itemId)")!
    }
}

// An artist you follow, for New release.
nonisolated struct FollowedArtist: Codable, Hashable {
    let id: String
    let name: String
    let image: String?
}
