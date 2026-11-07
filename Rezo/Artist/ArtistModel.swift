import Foundation
import Observation

// Everything the artist page shows, loaded from rezo-srv as rezo-web's artist page does: the
// artist (with About and, when cached, the editorial media, else asked for), their top songs,
// every release (in pages of 25, each shown as it arrives), similar artists, and whether you
// follow them. Each part loads on its own, so a slow or failed one doesn't hold up the rest.
@Observable
final class ArtistModel {
    typealias Load<Value> = Loadable<Value>

    let id: String
    private(set) var artist: Load<Artist> = .loading
    private(set) var topSongs: Load<[Track]> = .loading
    // Newest first.
    private(set) var releases: Load<[Release]> = .loading
    private(set) var similar: Load<[Artist]> = .loading
    private(set) var following = false
    private(set) var followError: String?
    // The editorial media: a looping video, the name as a logo, a wide background image.
    private(set) var videoURL: URL?
    private(set) var logoURL: URL?
    private(set) var heroURL: URL?

    private var loaded = false

    init(id: String) {
        self.id = id
    }

    var name: String { artist.value?.title ?? "" }

    // The hero's still: the artist's photo, else the wide background image, else the latest cover.
    var photoURL: URL? {
        Artwork.url(artist.value?.image, pixels: 1200) ?? heroURL ?? Artwork.url(releases.value?.first?.image, pixels: 1200)
    }

    // About's wide photo: the background image, else the photo above.
    var aboutPhotoURL: URL? { heroURL ?? photoURL }

    func load() async {
        guard !loaded else { return }
        loaded = true
        let query = [URLQueryItem(name: "am_id", value: id)]

        async let details: Void = loadArtist(query)
        async let songs: Void = loadTopSongs(query)
        async let albums: Void = loadReleases()
        async let fans: Void = loadSimilar(query)
        async let followed: Void = loadFollowing()
        _ = await (details, songs, albums, fans, followed)
    }

    // Shown as followed straight away; undone if the backend couldn't follow them.
    func follow() async {
        guard let artist = artist.value, !following else { return }
        following = true
        followError = nil
        do {
            let result: FollowResult = try await API.post("/api/v1/artists/follow", body: [FollowRequest(artist)])
            if (result.followed ?? []).contains(where: { $0.amId == artist.amId }) { return }
            followError = "We couldn’t follow \(artist.title) right now. Try again later."
        } catch {
            followError = "Following didn’t work. Check your connection and try again."
        }
        following = false
    }

    // The songs of a release, to play it (GET /api/v1/albums/tracks).
    func tracks(of release: Release) async throws -> [Track] {
        let album: AlbumWithTracks = try await API.get(
            "/api/v1/albums/tracks",
            query: [URLQueryItem(name: "am_id", value: release.id)]
        )
        return (album.tracks ?? []).map { Track($0, in: album) }
    }

    // MARK: - Loading

    private func loadArtist(_ query: [URLQueryItem]) async {
        do {
            let found: Artist = try await API.get("/api/v1/artists", query: query)
            artist = .loaded(found)
            var video = found.editorialVideo
            var logo = found.editorialArtwork
            var hero = found.editorialHero
            // Not cached yet: ask for it (which also caches it).
            if video == nil, logo == nil, hero == nil,
               let editorial: ArtistEditorial = try? await API.get("/api/v1/artists/editorial", query: query) {
                video = editorial.editorialVideo
                logo = editorial.editorialArtwork
                hero = editorial.editorialHero
            }
            videoURL = Self.usable(video)
            logoURL = Self.usable(logo)
            heroURL = Self.usable(hero)
        } catch {
            artist = .failed
        }
    }

    private func loadTopSongs(_ query: [URLQueryItem]) async {
        do {
            let songs: [TopSong]? = try await API.get("/api/v1/artists/top-songs", query: query)
            var seen = Set<String>()
            topSongs = .loaded((songs ?? []).filter { seen.insert($0.amId).inserted }.map { Track($0, artistId: id) })
        } catch {
            topSongs = .failed
        }
    }

    // Page 1 shows as soon as it arrives; the rest follow one after another, each added to the
    // list. A failed page stops there and keeps what already arrived.
    private func loadReleases() async {
        var all: [ArtistAlbum] = []
        var cursor: String?
        repeat {
            var query = [URLQueryItem(name: "am_id", value: id)]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            guard let page: AlbumsPage = try? await API.get("/api/v1/artists/albums", query: query) else {
                if all.isEmpty { releases = .failed }
                return
            }
            all += page.albums
            // A release can show up on more than one page.
            var seen = Set<String>()
            releases = .loaded(Release.newestFirst(all.filter { seen.insert($0.amId).inserted }.map(Release.init)))
            cursor = page.nextCursor
        } while cursor != nil
    }

    private func loadSimilar(_ query: [URLQueryItem]) async {
        do {
            let artists: [Artist]? = try await API.get("/api/v1/artists/similar", query: query)
            var seen = Set<String>()
            similar = .loaded((artists ?? []).filter { seen.insert($0.amId).inserted })
        } catch {
            similar = .failed
        }
    }

    // Only decides the Follow button, so the page still works without it.
    private func loadFollowing() async {
        let followed: [Artist]? = try? await API.get("/api/v1/artists/following")
        if (followed ?? []).contains(where: { $0.amId == id }) { following = true }
    }

    // Editorial links the backend couldn't fully fill in (an Apple template still holding a "{c}"
    // placeholder) can't load, so they count as missing.
    private static func usable(_ link: String?) -> URL? {
        guard let link, !link.isEmpty, !link.contains("{") else { return nil }
        return URL(string: link)
    }
}
