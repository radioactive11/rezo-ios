import Foundation
import Observation

// Everything Home shows, loaded from rezo-srv: the artists you follow, the charts and the genres.
// Tapping an artist swaps Trending for their own top songs (loaded once per artist); tapping them
// again goes back. Same as rezo-web's phone home (components/home/MobileHome.tsx).
@Observable
final class HomeModel {
    enum Phase {
        case loading
        case loaded
        // Your artists couldn't load, so there's no page to show.
        case failed
    }

    enum TopSongs {
        case loading
        case loaded([RankedSong])
        case failed
    }

    // What the songs section shows.
    enum Songs {
        case loading
        case list([RankedSong])
        case message(String)
    }

    // Big cards for the top of the list, then rows down to #10 (from the design).
    static let cardCount = 3
    static let listEnd = 10

    private(set) var phase = Phase.loading
    private(set) var artists: [Artist] = []
    // Nil when the charts couldn't load.
    private(set) var trending: Trending?
    // Nil when the genres couldn't load.
    private(set) var genres: [Genre]?
    private(set) var selectedArtist: Artist?
    private var topSongs: [String: TopSongs] = [:]

    // The chart's name, or the selected artist's.
    var songsTitle: String { selectedArtist == nil ? "Trending" : "Top songs" }

    // Where the songs play from, as the full player says ("Top 100: Global", "Top songs · SZA").
    var listName: String {
        if let selectedArtist { return "Top songs · \(selectedArtist.title)" }
        if let name = trending?.songsChartName, !name.isEmpty { return name }
        return "Top songs"
    }

    // Genres with a chart get a tile (that leaves out "Music", the whole catalogue).
    var genreTiles: [Genre] { (genres ?? []).filter { $0.image?.isEmpty == false } }

    var songs: Songs {
        if let selectedArtist {
            switch topSongs[selectedArtist.id] {
            case .loading, nil: return .loading
            case .failed: return .message("Top songs aren’t available right now.")
            case .loaded(let songs):
                return songs.isEmpty ? .message("No songs to show yet.") : .list(Array(songs.prefix(Self.listEnd)))
            }
        }
        guard let trending else { return .message("Charts aren’t available right now. Try again in a bit.") }
        let songs = (trending.songs ?? []).prefix(Self.listEnd).enumerated().map { i, song in
            RankedSong(track: Track(song), rank: i + 1)
        }
        return .list(songs)
    }

    // Loads (or reloads) the page. A failed reload keeps what's already showing.
    func load() async {
        async let followed: [Artist]? = API.get("/api/v1/artists/following")
        async let charts: Trending = API.get("/api/v1/trending")
        async let allGenres: [Genre]? = API.get("/api/v1/genres")

        do {
            // am_id is the key, so drop repeats. An empty list can arrive as null.
            var seen = Set<String>()
            artists = (try await followed ?? []).filter { seen.insert($0.amId).inserted }
            // The page still works without charts or genres.
            trending = try? await charts
            do {
                genres = try await allGenres ?? []
            } catch {
                genres = nil
            }
            phase = .loaded
        } catch {
            if phase != .loaded { phase = .failed }
        }
    }

    func select(_ artist: Artist) {
        if selectedArtist?.id == artist.id {
            selectedArtist = nil
            return
        }
        selectedArtist = artist
        switch topSongs[artist.id] {
        case .loading, .loaded: return
        // Tried again each time the artist is tapped.
        case .failed, nil: break
        }

        topSongs[artist.id] = .loading
        Task {
            do {
                let found: [TopSong]? = try await API.get(
                    "/api/v1/artists/top-songs",
                    query: [URLQueryItem(name: "am_id", value: artist.amId)]
                )
                var seen = Set<String>()
                let unique = (found ?? []).filter { seen.insert($0.amId).inserted }
                topSongs[artist.id] = .loaded(unique.enumerated().map { i, song in
                    RankedSong(track: Track(song, artistId: artist.amId), rank: i + 1)
                })
            } catch {
                topSongs[artist.id] = .failed
            }
        }
    }

    func clearSelection() {
        selectedArtist = nil
    }
}

// A song in Home's lists, whichever list it came from, with its place in that list.
nonisolated struct RankedSong: Identifiable {
    let track: Track
    let rank: Int

    var id: String { track.id }
}
