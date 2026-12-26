import Foundation

// The album charts the Trending widget shows: Apple's top albums, or one genre's. (Albums, because
// rezo-srv sends its top songs in a random order, and has no song charts for genres.)

// Where an album was on the chart before.
nonisolated enum ChartMove: Equatable {
    // The same place, or not known yet.
    case none
    case up(Int)
    case down(Int)
    case new
}

nonisolated struct ChartAlbum: Identifiable {
    let id: String
    let title: String
    let artist: String
    let image: String
    let move: ChartMove

    var link: URL { URL(string: "\(AppConfig.linkScheme)://album/\(id)")! }
    var source: PlaySource { .album(id, title: title, image: image) }
}

nonisolated struct TrendingChart {
    // "Trending", or the genre's name.
    let title: String
    // The top five, best first.
    let albums: [ChartAlbum]
}

nonisolated enum Charts {
    // How many the widget has room for.
    private static let shown = 5
    // Two widgets showing the same chart share one download.
    private static let fresh: TimeInterval = 20 * 60

    // `genre`: its id, or nil for all of them. If it can't load, the last one it had. Nil with none.
    static func load(genre: String?, name: String) async -> (chart: TrendingChart, current: Bool)? {
        let file = "chart-\(genre ?? "all")"
        let saved: SavedChart? = SharedStore.read(named: file)
        if let saved, abs(saved.fetchedAt.timeIntervalSinceNow) < fresh {
            return (saved.chart(name), true)
        }
        guard let albums = try? await fetch(genre), !albums.isEmpty else {
            return saved.map { ($0.chart(name), false) }
        }
        let new = SavedChart(
            fetchedAt: .now,
            top: albums.prefix(shown).map { .init(id: $0.amId, title: Release.plainTitle($0.name), artist: $0.artistName, image: $0.image) },
            days: SavedChart.adding(albums.map(\.amId), to: saved?.days ?? [])
        )
        SharedStore.write(new, named: file)
        return (new.chart(name), true)
    }

    private static func fetch(_ genre: String?) async throws -> [TrendingAlbum] {
        if let genre {
            let chart: GenreChart = try await PublicAPI.get("/api/v1/genres/albums", query: [URLQueryItem(name: "genre_id", value: genre)])
            return chart.albums ?? []
        }
        let trending: Trending = try await PublicAPI.get("/api/v1/trending")
        return trending.albums ?? []
    }
}

// A chart as it was last loaded, with its order on each of the last few days: the server doesn't say
// what moved, so the phone works it out.
nonisolated struct SavedChart: Codable {
    struct Album: Codable {
        let id: String
        let title: String
        let artist: String
        let image: String
    }

    struct Order: Codable {
        let day: String
        let ids: [String]
    }

    let fetchedAt: Date
    let top: [Album]
    // Oldest first, today's last.
    let days: [Order]

    static func adding(_ ids: [String], to days: [Order]) -> [Order] {
        let today = Day.text(.now)
        return (days.filter { $0.day < today } + [Order(day: today, ids: ids)]).suffix(8)
    }

    func chart(_ name: String) -> TrendingChart {
        // Compared with the last day before the newest, if that's within a week.
        let before = days.dropLast().last { (Day.ago($0.day) ?? .max) <= 7 }
        return TrendingChart(title: name, albums: top.enumerated().map { index, album in
            ChartAlbum(
                id: album.id, title: album.title, artist: album.artist, image: album.image,
                move: Self.move(of: album.id, to: index, since: before)
            )
        })
    }

    private static func move(of id: String, to place: Int, since before: Order?) -> ChartMove {
        guard let before else { return .none }
        guard let was = before.ids.firstIndex(of: id) else { return .new }
        return was > place ? .up(was - place) : was < place ? .down(place - was) : .none
    }
}

// A genre with a chart, for the widget's Genre setting.
nonisolated struct GenreName: Codable, Hashable {
    let id: String
    let name: String
}

nonisolated enum GenreList {
    // Every genre that has a chart, by name. The last list it had if it can't load.
    static func load() async -> [GenreName] {
        if let genres: [Genre] = try? await PublicAPI.get("/api/v1/genres") {
            // Without a picture there's no chart ("Music", the whole catalogue).
            let names = genres.filter { $0.image?.isEmpty == false }.map { GenreName(id: $0.id, name: $0.name) }
            if !names.isEmpty {
                SharedStore.write(names, to: .genres)
                return names
            }
        }
        return SharedStore.read(.genres) ?? []
    }
}
