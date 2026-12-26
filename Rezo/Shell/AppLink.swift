import Foundation
import Observation

// A link into the app, on the same paths as the web player's pages: listen.rezonance.in/album/{id}
// is rezo://album/{id}. The web player offers these as "Open in the app" (iOS asks before it opens
// the app). A free Apple account can't make the https links themselves open the app (Universal
// Links need a paid one), so the web page hands over the rezo:// one.
//   rezo://album/{id}     the album
//   rezo://artist/{id}    the artist
//   rezo://playlist/{id}  the playlist
//   rezo://track/{id}     the song's album, as the web's /track/{id} does
//   rezo://join/{code}    joins a shared playlist, then opens it
//   rezo://nowplaying     Now Playing, and rezo://lyrics the same with its lyrics on: the widgets'
//                         own links, for the song they show
// Anything else (rezo:// on its own, a page the app doesn't have) just opens the app. Sign-in's
// return address, rezo://callback, never gets here: the sign-in window takes it.
enum AppLink: Equatable {
    case album(String)
    case artist(String)
    case playlist(String)
    case track(String)
    case join(String)
    case nowPlaying
    case lyrics

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == AppConfig.linkScheme else { return nil }
        // In rezo://album/123, "album" is the host and "/123" the path. Anything after ? is ignored.
        let parts = ([url.host() ?? ""] + url.pathComponents).filter { !$0.isEmpty && $0 != "/" }
        switch parts.first {
        case "nowplaying": self = .nowPlaying; return
        case "lyrics": self = .lyrics; return
        default: break
        }
        guard parts.count >= 2 else { return nil }
        let id = parts[1]
        switch parts[0] {
        case "album": self = .album(id)
        case "artist": self = .artist(id)
        case "playlist": self = .playlist(id)
        case "track": self = .track(id)
        case "join": self = .join(id)
        default: return nil
        }
    }

    // Opens the page the link is for, in the tab you're on.
    func open(router: Router, library: LibraryStore, toaster: Toaster) async {
        switch self {
        case .album(let id):
            router.openAlbum(id)
        case .artist(let id):
            router.openArtist(id)
        case .playlist(let id):
            router.openPlaylist(id)
        case .track(let id):
            let song: SongAlbum? = try? await API.get("/api/v1/tracks", query: [URLQueryItem(name: "am_id", value: id)])
            if let album = song?.albumId, !album.isEmpty {
                router.openAlbum(album)
            } else {
                toaster.show("Couldn’t open that song")
            }
        case .join(let code):
            // As the web's JoinScreen: safe if you're already in it.
            do {
                let joined: JoinedPlaylist = try await API.post("/api/v1/playlists/join", body: JoinRequest(inviteCode: code))
                library.reload()
                router.openPlaylist(joined.id)
            } catch let error as APIError where error.status == 404 || error.status == 400 {
                toaster.show("This invite link doesn’t work anymore. Ask for a new one.", seconds: 4)
            } catch let error as APIError where error.status == 409 {
                toaster.show("This playlist is full", seconds: 3)
            } catch {
                toaster.show("Couldn’t join right now. Try again.")
            }
        case .nowPlaying, .lyrics:
            // The app may have been closed since that song played.
            Player.shared.restoreLast()
            guard Player.shared.track != nil else { return }
            if self == .lyrics { router.openLyrics() } else { router.openNowPlaying() }
        }
    }

    // GET /api/v1/tracks?am_id=…: only the album is needed.
    private nonisolated struct SongAlbum: Decodable {
        let albumId: String?
    }

    // POST /api/v1/playlists/join.
    private nonisolated struct JoinRequest: Encodable {
        let inviteCode: String
    }

    private nonisolated struct JoinedPlaylist: Decodable {
        let id: String
    }
}

// The last link that arrived, kept until the signed-in app opens it: one that comes in on the login
// screen opens once you've signed in.
@Observable
final class LinkInbox {
    var pending: AppLink?
}
