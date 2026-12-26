import Foundation

// Every release of an artist (GET /api/v1/artists/albums, in pages of up to 25, one after another).
enum ArtistReleases {
    // `page` gets the list so far, each release once, as each page arrives. False when a page
    // failed: what arrived before it is kept.
    static func load(of artistId: String, page: ([ArtistAlbum]) -> Void) async -> Bool {
        var all: [ArtistAlbum] = []
        var cursor: String?
        repeat {
            var query = [URLQueryItem(name: "am_id", value: artistId)]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            guard let next: AlbumsPage = try? await API.get("/api/v1/artists/albums", query: query) else { return false }
            all += next.albums
            // A release can show up on more than one page.
            var seen = Set<String>()
            page(all.filter { seen.insert($0.amId).inserted })
            cursor = next.nextCursor
        } while cursor != nil
        return true
    }
}
