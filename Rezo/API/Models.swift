import Foundation

// Shapes from the Rezo music service API (/api/v1), as rezo-web's lib/api types describe them.
// Only the fields the app uses so far.

// GET /api/v1/artists/following (one item).
nonisolated struct Artist: Decodable, Identifiable, Hashable {
    // Apple Music artist id: the identifier used throughout.
    let amId: String
    let title: String
    // Artwork URL. Empty or missing for some artists.
    let image: String?

    var id: String { amId }
}

// GET /api/v1/trending. Empty lists can arrive as null.
nonisolated struct Trending: Decodable {
    let songsChartName: String?
    let songs: [TrendingSong]?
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
    // Album artwork.
    let image: String
    // Ready to play; no separate /tracks/stream call needed.
    let streamUrl: String?
    let durationMs: Int?
}

// GET /api/v1/genres (one item), sorted by name. `image` is the cover of the genre's #1 album; it's
// missing when the genre has no chart (as for "Music", the whole catalogue).
nonisolated struct Genre: Decodable, Identifiable {
    let id: String
    let name: String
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
