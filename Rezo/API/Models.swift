import Foundation

// Shapes from the Rezo music service API (/api/v1), as rezo-web's lib/api types describe them.
// Only the fields the app uses so far.

// An artist: GET /api/v1/artists/following and /artists/similar (one item each), and
// GET /api/v1/artists?am_id=…, which also carries the About details and, once the backend has
// them cached, the editorial media.
nonisolated struct Artist: Decodable, Identifiable, Hashable {
    // Apple Music artist id: the identifier used throughout.
    let amId: String
    let title: String
    // Artwork URL. Empty or missing for some artists.
    let image: String?
    var genreNames: [String]?
    // Plain text, paragraphs separated by "\n\n".
    var bio: String?
    // Hometown, or where a band formed ("West Reading, PA, United States").
    var origin: String?
    // Ready to show: a person's birth date ("13 December 1989"), a group's year ("2012").
    var bornOrFormed: String?
    // True for bands and duos.
    var isGroup: Bool?
    // Apple's editorial media: a looping HLS video, the name as a logo, a wide background image.
    var editorialVideo: String?
    var editorialArtwork: String?
    var editorialHero: String?

    var id: String { amId }
}

// One artist in POST /api/v1/artists/follow's body: only the documented fields.
nonisolated struct FollowRequest: Encodable {
    let amId: String
    let title: String
    let image: String?
    let genreNames: [String]?

    init(_ artist: Artist) {
        amId = artist.amId
        title = artist.title
        image = artist.image
        genreNames = artist.genreNames
    }
}

// GET /api/v1/artists/editorial?am_id=… Every field is optional.
nonisolated struct ArtistEditorial: Decodable {
    let editorialVideo: String?
    let editorialArtwork: String?
    let editorialHero: String?
}

// POST /api/v1/artists/follow. Empty lists can arrive as null.
nonisolated struct FollowResult: Decodable {
    let followed: [Artist]?
    // Artists the backend couldn't match to its catalogue.
    let skipped: [Artist]?
}

// One of an artist's releases (GET /api/v1/artists/albums, one item).
nonisolated struct ArtistAlbum: Decodable {
    let amId: String
    // Apple's title, with " - EP" or " - Single" on the end for those.
    let title: String
    let image: String
    // "YYYY-MM-DD", or just "YYYY".
    let releaseDate: String?
    let trackCount: Int?
    let isSingle: Bool?
    let recordLabel: String?
    let genreNames: [String]?
}

// GET /api/v1/artists/albums?am_id=…&cursor=…: one page (up to 25) of an artist's releases, in
// Apple's order. `nextCursor` is missing on the last page. The old server sent a plain list.
nonisolated struct AlbumsPage: Decodable {
    let albums: [ArtistAlbum]
    let nextCursor: String?

    private enum CodingKeys: String, CodingKey {
        case albums, nextCursor
    }

    init(from decoder: Decoder) throws {
        // The old server's plain list, which can be null when empty.
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            albums = []
            nextCursor = nil
            return
        }
        if let list = try? single.decode([ArtistAlbum].self) {
            albums = list
            nextCursor = nil
            return
        }
        let page = try decoder.container(keyedBy: CodingKeys.self)
        albums = try page.decodeIfPresent([ArtistAlbum].self, forKey: .albums) ?? []
        nextCursor = try page.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

// GET /api/v1/albums/tracks?am_id=…: an album with its songs. Genre, release date and label
// aren't sent (yet); the artist's release list has them.
nonisolated struct AlbumWithTracks: Decodable {
    let amId: String
    // Apple's title, with " - EP" or " - Single" on the end for those.
    let title: String
    let artistName: String?
    let image: String
    // The moving cover: a looping HLS video.
    let animImage: String?
    let tracks: [AlbumTrack]?
    let releaseDate: String?
    let recordLabel: String?
    let isSingle: Bool?
}

nonisolated struct AlbumTrack: Decodable {
    let amId: String
    let name: String
    // Includes featured artists, as Apple writes it.
    let artistName: String?
    let artistId: String?
    let artistIds: [String]?
    let durationMs: Int?
    let trackNumber: Int?
    let discNumber: Int?
}

// GET /api/v1/trending: Apple's charts. Empty lists can arrive as null.
nonisolated struct Trending: Decodable {
    let songsChartName: String?
    let albumsChartName: String?
    let songs: [TrendingSong]?
    let albums: [TrendingAlbum]?
    let playlists: [TrendingPlaylist]?
}

// An album in a chart (the albums chart, a genre's chart).
nonisolated struct TrendingAlbum: Decodable, Identifiable {
    let amId: String
    let name: String
    let artistName: String
    let image: String

    var id: String { amId }
}

// One of Apple's top playlists.
nonisolated struct TrendingPlaylist: Decodable, Identifiable {
    let amId: String
    let name: String
    let curatorName: String?
    let image: String?

    var id: String { amId }
}

// GET /api/v1/genres/albums?genre_id=…: a genre's top albums, best first (up to 50). The backend
// copies the charts from Apple every 6 hours; a 404 means the genre is unknown or has none.
nonisolated struct GenreChart: Decodable {
    let id: String
    let name: String
    // When the backend made its copy (ISO 8601).
    let refreshedAt: String?
    let albums: [TrendingAlbum]?
}

// GET /api/v1/tracks/search?q=… (one item). Played through GET /api/v1/tracks/stream.
nonisolated struct SongResult: Decodable {
    let amId: String
    let albumId: String?
    let name: String
    let artistName: String
    let albumName: String?
    let image: String
    let artistId: String?
    let artistIds: [String]?
    let durationMs: Int?
    let previewUrl: String?
}

// GET /api/v1/albums/search?q=… (one item; no release year).
nonisolated struct AlbumResult: Decodable, Identifiable {
    let amId: String
    let title: String
    let artistName: String?
    let image: String

    var id: String { amId }
}

nonisolated struct TrendingSong: Decodable {
    let amId: String
    let name: String
    let artistName: String
    let artistId: String?
    let albumId: String?
    let image: String
    // Apple's 30-second preview; used if the full stream fails.
    let previewUrl: String?
    // Length in milliseconds, e.g. 217625.
    let durationMs: Int?
}

// GET /api/v1/artists/top-songs?am_id=… (one item).
nonisolated struct TopSong: Decodable {
    let amId: String
    let name: String
    let artistName: String
    let albumId: String?
    let albumName: String?
    // Album artwork.
    let image: String
    // Ready to play; no separate /tracks/stream call needed.
    let streamUrl: String?
    let durationMs: Int?
}

// GET /api/v1/genres (one item), sorted by name. `image` is the cover of the genre's #1 album; it's
// missing when the genre has no chart (as for "Music", the whole catalogue).
nonisolated struct Genre: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    // The genre it sits under ("Pop" under "Music"; K-Pop under "Pop").
    let parentId: String?
    let parentName: String?
    let image: String?
}

// A song in Home's lists, whichever list it came from, with its place in that list.
nonisolated struct RankedSong: Identifiable {
    let track: Track
    let rank: Int

    var id: String { track.id }
}

// Cover and artist images at a given size. Rezo media links (content.rezonance.in/i/<code>) take
// the size on the end; Apple's artwork links have it in the file name ("…/500x500bb.jpg"). Other
// links are used as they are. Same rules as rezo-web's artworkAt.
enum Artwork {
    private static let mediaLink = try! Regex(#"^(https://content\.rezonance\.in/i/[\w-]+)(?:/\d+)?$"#)
    private static let appleLink = try! Regex(#"^(https://[^/]*mzstatic\.com/.+/)\d+x\d+(bb\.(?:jpg|jpeg|png|webp))$"#)
        .ignoresCase()

    static func url(_ link: String?, pixels: Int) -> URL? {
        guard let link, !link.isEmpty else { return nil }
        if let match = try? mediaLink.wholeMatch(in: link), let base = match.output[1].substring {
            return URL(string: "\(base)/\(pixels)")
        }
        if let match = try? appleLink.wholeMatch(in: link),
           let base = match.output[1].substring,
           let suffix = match.output[2].substring {
            return URL(string: "\(base)\(pixels)x\(pixels)\(suffix)")
        }
        return URL(string: link)
    }
}
