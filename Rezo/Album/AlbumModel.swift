import Foundation
import Observation

// Everything the album page shows, as rezo-web's album page loads it: the album with its songs
// (GET /api/v1/albums/tracks), then its main artist and their releases. The album request has no
// genre, release date or label, so those come from the artist's release list, which also fills
// "More by".
@Observable
final class AlbumModel {
    // A song in the list, with its number and disc as the album has them.
    struct Entry: Identifiable {
        let track: Track
        let number: Int
        let disc: Int

        var id: String { "\(disc)-\(number)-\(track.id)" }
    }

    let id: String
    private(set) var album: Loadable<AlbumWithTracks> = .loading
    private(set) var entries: [Entry] = []
    // The main artist on most of the songs (none on a compilation).
    private(set) var artistId: String?
    private(set) var artist: Artist?
    // The artist's releases, newest first.
    private(set) var releases: Loadable<[Release]> = .loading
    // This album as the artist's release list has it, for the details its own request lacks.
    private(set) var listed: ArtistAlbum?
    // The moving cover from GET /api/v1/albums, when the songs request doesn't carry it.
    private(set) var detailsMotionURL: URL?

    // Whether every page of the artist's releases arrived (so Discography needn't ask again).
    private(set) var releasesComplete = false

    // The page's loading, once started.
    private var loading: Task<Void, Never>?

    init(id: String) {
        self.id = id
    }

    var tracks: [Track] { entries.map(\.track) }

    // Without Apple's " - EP" / " - Single".
    var title: String { album.value.map { Release.plainTitle($0.title) } ?? "" }
    // What its songs play from.
    var source: PlaySource { .album(id, title: title, image: album.value?.image) }

    var artistName: String? {
        album.value?.artistName.flatMap { $0.isEmpty ? nil : $0 } ?? artist?.title
    }

    var releaseDate: String? { album.value?.releaseDate ?? listed?.releaseDate }
    var label: String? { album.value?.recordLabel ?? listed?.recordLabel }
    var year: String? { releaseDate.map { String($0.prefix(4)) } }

    // "EP · Indie soul · 2025"; albums leave their type out. Apple adds the catch-all "Music" to
    // most genre lists, so that's skipped.
    var meta: String {
        guard let album = album.value else { return "" }
        let kind = Release.kind(of: album.title, isSingle: album.isSingle ?? listed?.isSingle)
        let genre = listed?.genreNames?.first { $0 != "Music" }
        return [kind == .album ? nil : kind.rawValue, genre, year].compactMap { $0 }.joined(separator: " · ")
    }

    // The artist's other releases, newest first, up to 12.
    var moreBy: Loadable<[Release]> {
        switch releases {
        case .loading: .loading
        case .failed: .failed
        case .loaded(let all): .loaded(Array(all.filter { $0.id != id }.prefix(12)))
        }
    }

    // The moving cover, when the album has one.
    var motionURL: URL? {
        guard let link = album.value?.animImage, !link.isEmpty, !link.contains("{") else { return detailsMotionURL }
        return URL(string: link)
    }

    // Loads the page once. The work runs in a task of the model's own, not the page's: when iOS
    // briefly takes the page off screen and puts it back (as the stack of pages rearranges), the
    // page's task is stopped, and the album would show as not available with nothing to load it
    // again.
    func load() async {
        if loading == nil { loading = Task { await fetch() } }
        await loading?.value
    }

    // "Try again", after the album didn't load.
    func retry() async {
        album = .loading
        loading = nil
        await load()
    }

    private func fetch() async {
        do {
            let found: AlbumWithTracks = try await API.get(
                "/api/v1/albums/tracks",
                query: [URLQueryItem(name: "am_id", value: id)]
            )
            album = .loaded(found)
            entries = (found.tracks ?? []).enumerated().map { i, song in
                Entry(track: Track(song, in: found), number: song.trackNumber ?? i + 1, disc: song.discNumber ?? 1)
            }
            artistId = Self.mainArtist(of: entries)
        } catch {
            album = .failed
            return
        }

        guard let artistId else {
            // A compilation: no one artist's releases to show.
            releases = .failed
            await loadMotion()
            return
        }
        let query = [URLQueryItem(name: "am_id", value: artistId)]
        async let details: Void = loadArtist(query)
        async let albums: Void = loadReleases(artistId)
        async let motion: Void = loadMotion()
        _ = await (details, albums, motion)
    }

    private func loadMotion() async {
        guard album.value?.animImage?.isEmpty != false else { return }
        detailsMotionURL = await AlbumMotion.url(forAlbum: id)
    }

    // MARK: - Loading

    private func loadArtist(_ query: [URLQueryItem]) async {
        artist = try? await API.get("/api/v1/artists", query: query)
    }

    private func loadReleases(_ artistId: String) async {
        releasesComplete = await ArtistReleases.load(of: artistId) { all in
            listed = all.first { $0.amId == id }
            releases = .loaded(Release.newestFirst(all.map(Release.init)))
        }
        if !releasesComplete, releases.value == nil { releases = .failed }
    }

    // The artist on more than half of the songs.
    private static func mainArtist(of entries: [Entry]) -> String? {
        var counts: [String: Int] = [:]
        for entry in entries {
            if let artistId = entry.track.artistId { counts[artistId, default: 0] += 1 }
        }
        return counts.first { $0.value * 2 > entries.count }?.key
    }
}
