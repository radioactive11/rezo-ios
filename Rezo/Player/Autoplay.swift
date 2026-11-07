import Foundation

// "Keep playing similar music when the queue ends" (rezo-web's lib/player/autoplay.ts): top songs
// of a few artists similar to the last song's artist, else the songs chart. Skips anything in
// `played`. Nil when there's nothing new to play.
enum Autoplay {
    private static let count = 10
    private static let similarArtistsTried = 3

    static func findTracks(after last: Track, skipping played: Set<String>) async throws -> (name: String, tracks: [Track])? {
        let fresh = { (tracks: [Track]) in tracks.filter { !played.contains($0.id) } }

        if let artistId = last.artistId {
            do {
                let similar: [Artist]? = try await API.get(
                    "/api/v1/artists/similar",
                    query: [URLQueryItem(name: "am_id", value: artistId)]
                )
                // A different few each time the queue runs out.
                var tracks: [Track] = []
                for artist in (similar ?? []).shuffled().prefix(similarArtistsTried) {
                    let songs: [TopSong]? = try await API.get(
                        "/api/v1/artists/top-songs",
                        query: [URLQueryItem(name: "am_id", value: artist.amId)]
                    )
                    tracks += fresh((songs ?? []).map { Track($0, artistId: artist.amId) }).prefix(4)
                    if tracks.count >= count { break }
                }
                if !tracks.isEmpty {
                    return ("Similar to \(last.artist)", Array(tracks.prefix(count)))
                }
            } catch {
                // Falls back to the charts below.
            }
        }

        let trending: Trending = try await API.get("/api/v1/trending")
        let tracks = fresh((trending.songs ?? []).map { Track($0) }).prefix(count)
        guard !tracks.isEmpty else { return nil }
        let name = trending.songsChartName.flatMap { $0.isEmpty ? nil : $0 } ?? "Top songs"
        return (name, Array(tracks))
    }
}
