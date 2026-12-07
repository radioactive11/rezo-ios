import Foundation

// An artist's release as the artist page shows it (rezo-web's lib/releases.ts).
nonisolated struct Release: Identifiable, Hashable {
    enum Kind: String {
        case album = "Album"
        case ep = "EP"
        case single = "Single"
    }

    // The album's Apple Music id.
    let id: String
    // Without Apple's " - EP" / " - Single".
    let title: String
    let image: String
    let kind: Kind
    let year: Int?
    let trackCount: Int?
    // For sorting newest first ("" when unknown).
    let date: String

    init(_ album: ArtistAlbum) {
        id = album.amId
        title = Self.plainTitle(album.title)
        image = album.image
        kind = Self.kind(of: album.title, isSingle: album.isSingle)
        year = album.releaseDate.flatMap { Int($0.prefix(4)) }
        trackCount = album.trackCount.flatMap { $0 > 0 ? $0 : nil }
        date = album.releaseDate ?? ""
    }

    // "Album · 12 songs".
    var details: String {
        [kind.rawValue, trackCount.map { "\($0) \($0 == 1 ? "song" : "songs")" }].compactMap { $0 }.joined(separator: " · ")
    }

    // "Single · 2024".
    var kindAndYear: String {
        [kind.rawValue, year.map(String.init)].compactMap { $0 }.joined(separator: " · ")
    }

    // Out within the last 30 days. Needs a full "YYYY-MM-DD" date.
    var isRecent: Bool {
        guard date.count == 10, let released = Self.dayFormat.date(from: date) else { return false }
        let days = Date.now.timeIntervalSince(released) / 86_400
        return days >= 0 && days <= 30
    }

    // Newest first; undated releases last.
    static func newestFirst(_ releases: [Release]) -> [Release] {
        releases.sorted { $0.date > $1.date }
    }

    // Apple Music names EPs and singles "Title - EP" / "Title - Single".
    private static func suffix(of title: String) -> String? {
        ["EP", "Single"].first { title.hasSuffix(" - \($0)") }
    }

    // The title without Apple's " - EP" / " - Single".
    static func plainTitle(_ title: String) -> String {
        suffix(of: title).map { String(title.dropLast($0.count + 3)) } ?? title
    }

    static func kind(of title: String, isSingle: Bool?) -> Kind {
        let suffix = suffix(of: title)
        return isSingle == true || suffix == "Single" ? .single : suffix == "EP" ? .ep : .album
    }

    private static let dayFormat: DateFormatter = {
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        return format
    }()
}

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
