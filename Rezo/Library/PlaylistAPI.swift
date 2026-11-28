import Foundation

// Playlists and likes from rezo-srv (/api/v1/playlists…, /likes…), as rezo-web's
// lib/api/playlists/types.ts describes them. A playlist is yours ("owner") or one you joined with
// its invite link ("member"). Liked songs is a playlist of its own (kind "liked"). The server has
// no public playlists, no listen-only roles, no pins and no downloads.

// GET /api/v1/playlists (one item), GET /api/v1/playlists/{id}.
nonisolated struct Playlist: Decodable, Identifiable, Hashable {
    let id: String
    // "user" or "liked".
    let kind: String
    var title: String
    var description: String?
    // Your role in it: "owner" or "member".
    let role: String
    let owner: PlaylistPerson
    // People who joined (not counting the owner). 0 means it isn't shared.
    var memberCount: Int
    // The invite link's code. Only the owner gets it, and only while the link is on.
    var inviteCode: String?
    var trackCount: Int
    // The first four songs' covers, in the playlist's order.
    var coverImages: [String]
    // Only with ?contains_am_id=…: whether that song is in it.
    var containsTrack: Bool?
    let createdAt: String
    var updatedAt: String

    var isLiked: Bool { kind == "liked" }
    var isMine: Bool { role == "owner" }
    // Shared with other people, or open to them through the invite link.
    var isShared: Bool { memberCount > 0 || inviteCode != nil || role == "member" }

    var inviteURL: URL? { inviteCode.map(Playlist.inviteURL) }

    // The link people join with. rezonance.in sends /join/… on to the web player.
    static func inviteURL(_ code: String) -> URL {
        AppConfig.siteURL.appending(path: "join/\(code)")
    }

    var updated: Date { ServerDate.parse(updatedAt) ?? .distantPast }
    var created: Date { ServerDate.parse(createdAt) ?? .distantPast }
}

// An owner, member or the person who added a song. `isYou` marks you.
nonisolated struct PlaylistPerson: Decodable, Identifiable, Hashable {
    let id: String
    let firstName: String?
    let lastName: String?
    // Their Clerk photo.
    let imageUrl: String?
    let isYou: Bool
    // Members only: when they joined.
    let joinedAt: String?

    // "You", else their name, else "Someone" (rezo-web's personName).
    var name: String {
        if isYou { return "You" }
        let full = [firstName, lastName].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
        return full.isEmpty ? "Someone" : full
    }

    // "PS" for Priya Shah; "?" with no name.
    var initials: String {
        let letters = [firstName, lastName].compactMap { $0?.first.map(String.init) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

// GET /api/v1/playlists/{id}/members: the owner, then everyone who joined (oldest first).
nonisolated struct PlaylistMembers: Decodable, Hashable {
    let owner: PlaylistPerson
    var members: [PlaylistPerson]

    var everyone: [PlaylistPerson] { [owner] + members }
}

// A song in a playlist (GET /api/v1/playlists/{id}/tracks, one item).
nonisolated struct PlaylistSong: Decodable, Hashable {
    let amId: String
    let albumId: String?
    let artistId: String?
    let artistIds: [String]?
    let name: String
    let artistName: String
    let albumName: String?
    let image: String
    let durationMs: Int?
    // Who added it. Missing in Liked songs, and when they deleted their account.
    let addedBy: PlaylistPerson?
    let addedAt: String

    var added: Date { ServerDate.parse(addedAt) ?? .distantPast }

    var track: Track {
        Track(
            id: amId,
            title: name,
            artist: artistName,
            image: image,
            artistId: artistId ?? artistIds?.first,
            albumId: albumId,
            album: albumName.flatMap { $0.isEmpty ? nil : $0 },
            durationSec: durationMs.map { Double($0) / 1000 }
        )
    }
}

// One page of a playlist's songs. `nextCursor` is missing on the last page.
nonisolated struct PlaylistSongPage: Decodable {
    let tracks: [PlaylistSong]?
    let nextCursor: String?
}

// POST /api/v1/playlists/{id}/tracks.
nonisolated struct AddSongsResult: Decodable {
    struct Skipped: Decodable {
        let amId: String
        // "already_added" or "not_found".
        let reason: String
    }

    let added: [PlaylistSong]?
    let skipped: [Skipped]?
}

// POST /api/v1/playlists/{id}/invite.
nonisolated struct InviteResult: Decodable {
    let inviteCode: String
}

// Request bodies. The server turns away any key it doesn't know, so these carry only its own.
nonisolated struct NewPlaylistRequest: Encodable {
    let title: String
    let description: String
}

nonisolated struct PlaylistChangeRequest: Encodable {
    let title: String?
    let description: String?
}

nonisolated struct AddSongsRequest: Encodable {
    let amIds: [String]
}

nonisolated struct MoveSongRequest: Encodable {
    // The song it goes after; nil puts it at the top.
    let afterAmId: String?
}

// The server's times: RFC 3339, with or without fractions of a second
// ("2026-10-26T07:00:00.123456Z"). The fraction is dropped: whole seconds are enough to sort by.
nonisolated enum ServerDate {
    // Safe to share: ISO8601DateFormatter is thread-safe.
    nonisolated(unsafe) private static let formatter = ISO8601DateFormatter()

    static func parse(_ text: String) -> Date? {
        // Cuts ".123456" out of "…T07:00:00.123456Z".
        guard let dot = text.firstIndex(of: ".") else { return formatter.date(from: text) }
        let end = text[dot...].dropFirst().firstIndex { !$0.isNumber } ?? text.endIndex
        return formatter.date(from: String(text[..<dot] + text[end...]))
    }
}

extension API {
    static func playlistPath(_ id: String, _ rest: String = "") -> String {
        "/api/v1/playlists/\(id)\(rest)"
    }

    // Every song in a playlist, a page of 100 at a time (rezo-web does the same).
    static func allSongs(in id: String) async throws -> [PlaylistSong] {
        var songs: [PlaylistSong] = []
        var cursor: String?
        repeat {
            var query = [URLQueryItem(name: "limit", value: "100")]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page: PlaylistSongPage = try await get(playlistPath(id, "/tracks"), query: query)
            songs += page.tracks ?? []
            cursor = page.nextCursor.nonEmpty
        } while cursor != nil
        return songs
    }
}
