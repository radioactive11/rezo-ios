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
    // The main artist's Apple Music id, when known.
    var artistId: String?
    // The album's Apple Music id, when known: its moving cover comes from GET /api/v1/albums.
    var albumId: String?
    // The album's name, when known (the artist page shows it under the title).
    var album: String?
    // Always the standard (320 kbps) link: the player skips it when the listener wants hi-res.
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

// How a song streams: "default" is the usual 320 kbps AAC link, "hi-res" a lossless FLAC (up to
// 24-bit/192 kHz). It's both what the listener's setting asks for (GET /api/v1/me/quality) and what
// a stream link turned out to be (the stream reply's "quality"); anything else counts as "default".
nonisolated enum AudioQuality: String, Codable {
    case standard = "default"
    case hiRes = "hi-res"

    init(from decoder: Decoder) throws {
        self = AudioQuality(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .standard
    }
}

// GET /api/v1/tracks/stream?am_id=…&quality=…
nonisolated struct StreamResult: Decodable {
    let streamUrl: String?
    // What the link plays at. Asking for hi-res before the song's FLAC is ready still gets the
    // standard link, and says "default".
    let quality: AudioQuality?
}

// GET /api/v1/me/quality, and the body of PUT /api/v1/me/quality.
nonisolated struct QualitySetting: Codable {
    let quality: AudioQuality
}

// A song's audio link and what it plays at.
nonisolated struct StreamLink {
    let url: URL
    let quality: AudioQuality
}

extension API {
    // A playable audio link for the song. `quality` is always sent: without it the server picks the
    // listener's own setting. `fresh` skips the server's saved link, for when that one failed to
    // play (links run out after about 12 hours).
    static func streamURL(for amId: String, quality: AudioQuality, fresh: Bool = false) async throws -> StreamLink {
        var query = [
            URLQueryItem(name: "am_id", value: amId),
            URLQueryItem(name: "quality", value: quality.rawValue),
        ]
        if fresh { query.append(URLQueryItem(name: "fresh", value: "1")) }
        let result: StreamResult = try await get("/api/v1/tracks/stream", query: query)
        guard let link = result.streamUrl, let url = URL(string: link) else {
            throw APIError(status: 0, message: "No stream URL for \(amId)")
        }
        return StreamLink(url: url, quality: result.quality ?? .standard)
    }

    // The listener's quality setting (the website has the switch for it).
    static func qualitySetting() async throws -> AudioQuality {
        let setting: QualitySetting = try await get("/api/v1/me/quality")
        return setting.quality
    }
}
