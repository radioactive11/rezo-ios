import SwiftUI

// Long-press a song: Play next, Add to queue, Go to album and Go to artist (each when known, and
// not already on that page) and Share.
struct SongMenu: View {
    let track: Track
    var showsArtist = true
    var showsAlbum = true

    @Environment(Player.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            player.playNext(track)
        }
        Button("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
            player.addToQueue(track)
        }
        if showsAlbum, let albumId = track.albumId {
            Button("Go to album", systemImage: "square.stack") {
                router.openAlbum(albumId)
            }
        }
        if showsArtist, let artistId = track.artistId {
            Button("Go to artist", systemImage: "music.microphone") {
                router.openArtist(artistId)
            }
        }
        ShareLink(item: track.shareURL, subject: Text(track.title), message: Text("\(track.title) · \(track.artist)")) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}
