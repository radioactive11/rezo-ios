import Foundation

// Something the player can play (rezo-web's Track). `streamURL` when the API already gave one
// (top songs); otherwise it's looked up when the song plays.
nonisolated struct Track: Identifiable, Hashable, Codable {
    // The song's Apple Music id (am_id).
    let id: String
    let title: String
    let artist: String
    // Cover link (see Artwork).
    let image: String
    // The main artist's Apple Music id, when known (autoplay finds similar music from it).
    var artistId: String?
    // The album's Apple Music id, when known: its moving cover comes from GET /api/v1/albums.
    var albumId: String?
    // The album's name, when known (the artist page shows it under the title).
    var album: String?
    var streamURL: URL?
    // Apple's 30-second preview, used if the full stream fails.
    var previewURL: URL?
    // Known up front for some lists; otherwise it comes from the audio once it loads.
    var durationSec: Double?
}

extension Track {
    init(_ song: TrendingSong) {
        self.init(
            id: song.amId,
            title: song.name,
            artist: song.artistName,
            image: song.image,
            artistId: song.artistId,
            albumId: song.albumId,
            previewURL: song.previewUrl.flatMap(URL.init(string:)),
            durationSec: song.durationMs.map { Double($0) / 1000 }
        )
    }

    // `artistId`: the artist whose top songs these are.
    init(_ song: TopSong, artistId: String) {
        self.init(
            id: song.amId,
            title: song.name,
            artist: song.artistName,
            image: song.image,
            artistId: artistId,
            albumId: song.albumId,
            album: song.albumName.flatMap { $0.isEmpty ? nil : $0 },
            streamURL: song.streamUrl.flatMap(URL.init(string:)),
            durationSec: song.durationMs.map { Double($0) / 1000 }
        )
    }

    // A song on an album (its cover, and its own artist when the album credits several).
    init(_ song: AlbumTrack, in album: AlbumWithTracks) {
        self.init(
            id: song.amId,
            title: song.name,
            artist: song.artistName.flatMap { $0.isEmpty ? nil : $0 } ?? album.artistName ?? "",
            image: album.image,
            artistId: song.artistId ?? song.artistIds?.first,
            albumId: album.amId,
            album: Release.plainTitle(album.title),
            durationSec: song.durationMs.map { Double($0) / 1000 }
        )
    }

    // A song from search.
    init(_ song: SongResult) {
        self.init(
            id: song.amId,
            title: song.name,
            artist: song.artistName,
            image: song.image,
            artistId: song.artistId ?? song.artistIds?.first,
            albumId: song.albumId,
            album: song.albumName.flatMap { $0.isEmpty ? nil : $0 },
            previewURL: song.previewUrl.flatMap(URL.init(string:)),
            durationSec: song.durationMs.map { Double($0) / 1000 }
        )
    }

    // The song's page on the website, for sharing.
    var shareURL: URL {
        AppConfig.siteURL.appending(path: "track/\(id)")
    }
}

// GET /api/v1/tracks/stream?am_id=…
nonisolated struct StreamResult: Decodable {
    let streamUrl: String?
}

extension API {
    // A playable audio link for the song. `fresh` skips the server's saved link, for when that
    // one failed to play (links run out after about 12 hours).
    static func streamURL(for amId: String, fresh: Bool = false) async throws -> URL {
        var query = [URLQueryItem(name: "am_id", value: amId)]
        if fresh { query.append(URLQueryItem(name: "fresh", value: "1")) }
        let result: StreamResult = try await get("/api/v1/tracks/stream", query: query)
        guard let link = result.streamUrl, let url = URL(string: link) else {
            throw APIError(status: 0, message: "No stream URL for \(amId)")
        }
        return url
    }
}
