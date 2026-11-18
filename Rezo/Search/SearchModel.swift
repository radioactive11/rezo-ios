import Foundation
import Observation

// Live search, as rezo-web's search does it: songs, artists and albums at once, 180ms after the
// last keystroke. Results for an earlier query stay up (dimmed) until the new ones arrive.
@Observable
final class SearchModel {
    struct Results {
        // The query these results are for.
        let query: String
        let songs: [Track]
        let artists: [Artist]
        let albums: [AlbumResult]
        // Every search request failed.
        let failed: Bool

        var isEmpty: Bool { songs.isEmpty && artists.isEmpty && albums.isEmpty }
    }

    // The best match, shown first.
    enum TopResult {
        case artist(Artist)
        case album(AlbumResult)
        case song(Track, index: Int)
    }

    var query = "" {
        didSet { schedule() }
    }

    private(set) var results: Results?
    private var task: Task<Void, Never>?

    private static let debounce: Duration = .milliseconds(180)

    var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    // The results showing are for an earlier query; the next ones are on their way.
    var stale: Bool { results != nil && results?.query != trimmed }

    // The backend doesn't rank across types, so: an artist named exactly the query, else one whose
    // name starts with it; else an album, then a song, whose title starts with it; else the first
    // artist, album or song, in Apple's order.
    var topResult: TopResult? {
        guard let results else { return nil }
        let query = results.query.lowercased()
        let same = { (text: String) in text.lowercased() == query }
        let starts = { (text: String) in text.lowercased().hasPrefix(query) }
        if let artist = results.artists.first(where: { same($0.title) }) ?? results.artists.first(where: { starts($0.title) }) {
            return .artist(artist)
        }
        if let album = results.albums.first(where: { starts($0.title) }) { return .album(album) }
        if let index = results.songs.firstIndex(where: { starts($0.title) }) { return .song(results.songs[index], index: index) }
        if let artist = results.artists.first { return .artist(artist) }
        if let album = results.albums.first { return .album(album) }
        if let song = results.songs.first { return .song(song, index: 0) }
        return nil
    }

    private func schedule() {
        task?.cancel()
        let text = trimmed
        guard !text.isEmpty else { return }
        task = Task {
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            async let songs: [SongResult]? = Self.search("/api/v1/tracks/search", text)
            async let artists: [Artist]? = Self.search("/api/v1/artists/search", text)
            async let albums: [AlbumResult]? = Self.search("/api/v1/albums/search", text)
            let (foundSongs, foundArtists, foundAlbums) = await (songs, artists, albums)
            guard !Task.isCancelled else { return }

            var seen = Set<String>()
            results = Results(
                query: text,
                songs: (foundSongs ?? []).map(Track.init),
                artists: (foundArtists ?? []).filter { seen.insert($0.amId).inserted },
                albums: foundAlbums ?? [],
                failed: foundSongs == nil && foundArtists == nil && foundAlbums == nil
            )
        }
    }

    // GET `path`?q=…: the results ([] when the server sends null), or nil if the request failed.
    private static func search<T: Decodable>(_ path: String, _ text: String) async -> [T]? {
        do {
            let found: [T]? = try await API.get(path, query: [URLQueryItem(name: "q", value: text)])
            return found ?? []
        } catch {
            return nil
        }
    }
}
