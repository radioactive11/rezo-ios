import Foundation

// Albums' songs (GET /api/v1/albums/tracks), each loaded once per visit and shared, so an album
// that's been loaded starts straight away afterwards. A failed load is tried again next time.
enum Tracklists {
    private static var loads: [String: Task<AlbumWithTracks, Error>] = [:]

    static func album(_ id: String) async throws -> AlbumWithTracks {
        if let load = loads[id] { return try await load.value }
        let load = Task {
            try await API.get("/api/v1/albums/tracks", query: [URLQueryItem(name: "am_id", value: id)]) as AlbumWithTracks
        }
        loads[id] = load
        do {
            return try await load.value
        } catch {
            loads[id] = nil
            throw error
        }
    }

    static func tracks(of id: String) async throws -> [Track] {
        let album = try await album(id)
        return (album.tracks ?? []).map { Track($0, in: album) }
    }

    // Starts loading in the background, so a later play is instant.
    static func prefetch(_ ids: [String]) {
        for id in ids where loads[id] == nil {
            Task { _ = try? await album(id) }
        }
    }
}
