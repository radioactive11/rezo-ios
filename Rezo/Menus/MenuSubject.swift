import Foundation

// What a long-press menu is about (iOS context menus handoff 39b "Palette"). One menu per kind of
// thing, the same on every screen it shows on.
enum MenuSubject {
    case track(Track)
    case album(MenuAlbum)
    case artist(Artist)
    // Yours, one you joined, or Liked songs.
    case playlist(Playlist)
    // A line in the lyrics.
    case lyric(LyricMenuLine)
    // A song in Up next.
    case queueItem(PlayQueue.Item)
    // The mini player: the song that's on.
    case nowPlaying(Track)

    // The song whose heart the menu shows, if it has one.
    var likeableTrack: Track? {
        switch self {
        case .track(let track), .nowPlaying(let track): track
        case .queueItem(let item): item.track
        default: nil
        }
    }
}

// An album, from whichever list it showed in. `artistId` when that list knew it; otherwise Go to
// artist finds it from the album's songs.
nonisolated struct MenuAlbum: Hashable {
    let id: String
    let title: String
    let artist: String?
    var artistId: String?
    let image: String

    var shareURL: URL {
        AppConfig.siteURL.appending(path: "album/\(id)")
    }
}

extension MenuAlbum {
    init(_ album: TrendingAlbum) {
        self.init(id: album.amId, title: Release.plainTitle(album.name), artist: album.artistName, image: album.image)
    }

    init(_ album: AlbumResult) {
        self.init(id: album.amId, title: Release.plainTitle(album.title), artist: album.artistName, image: album.image)
    }

    // One of an artist's releases, on their page.
    init(_ release: Release, artist: String?, artistId: String) {
        self.init(id: release.id, title: release.title, artist: artist, artistId: artistId, image: release.image)
    }
}

// A line of the lyrics, the song it's from, and how to jump to it (the lyrics' own jump, which
// scrolls them there too). The song's lyrics and when the line starts, for Share card.
struct LyricMenuLine {
    let text: String
    let track: Track
    let startMs: Double
    let lyrics: [LyricLine]
    let playFromHere: () -> Void
}

extension Artist {
    var shareURL: URL {
        AppConfig.siteURL.appending(path: "artist/\(amId)")
    }
}

// Where a menu's songs come from, loaded when an action needs them (an album's songs, a
// playlist's, an artist's top songs).
enum SongSource {
    case tracks([Track])
    case album(String)
    case playlist(String)
    case artist(String)

    func load() async throws -> [Track] {
        switch self {
        case .tracks(let tracks):
            return tracks
        case .album(let id):
            return try await Tracklists.tracks(of: id)
        case .playlist(let id):
            return try await API.allSongs(in: id).map(\.track)
        case .artist(let id):
            let songs: [TopSong]? = try await API.get(
                "/api/v1/artists/top-songs",
                query: [URLQueryItem(name: "am_id", value: id)]
            )
            return (songs ?? []).map { Track($0, artistId: id) }
        }
    }
}

// Song radio and artist radio, from rezo-srv's similar songs and similar artists.
enum Radio {
    // Up to 8 songs like this one (GET /api/v1/tracks/similar), never the song itself.
    static func similar(to track: Track) async throws -> [Track] {
        let songs: [SongResult]? = try await API.get(
            "/api/v1/tracks/similar",
            query: [URLQueryItem(name: "am_id", value: track.id)]
        )
        return (songs ?? []).map(Track.init)
    }

    // A few of the artist's own top songs and a few each from four similar artists, mixed up.
    static func artist(_ id: String) async throws -> [Track] {
        async let own = SongSource.artist(id).load()
        async let found: [Artist]? = API.get("/api/v1/artists/similar", query: [URLQueryItem(name: "am_id", value: id)])
        let ownSongs = try await own
        var tracks = Array(ownSongs.shuffled().prefix(4))
        let others = (try? await found) ?? []
        await withTaskGroup(of: [Track].self) { group in
            for artist in others.shuffled().prefix(4) {
                let artistId = artist.amId
                group.addTask {
                    let songs = (try? await SongSource.artist(artistId).load()) ?? []
                    return Array(songs.shuffled().prefix(3))
                }
            }
            for await songs in group { tracks += songs }
        }
        return tracks.shuffled()
    }
}
