import Observation
import SwiftUI

// The app's tabs.
enum AppTab: Hashable {
    case home
    case explore
    case library
    case search
}

// Pages pushed onto a tab: an artist, an album.
struct ArtistRoute: Hashable {
    let id: String
}

struct AlbumRoute: Hashable {
    let id: String
}

// Which tab is showing and what's open in Home, so any screen can open a page: an artist or an
// album from a song's menu, from Now Playing or from another page.
@Observable
final class Router {
    var tab = AppTab.home
    var homePath = NavigationPath()
    // Asks the app shell to put Now Playing away (when it opens a page).
    var closeNowPlaying: () -> Void = {}

    func openArtist(_ id: String) {
        closeNowPlaying()
        tab = .home
        homePath.append(ArtistRoute(id: id))
    }

    func openAlbum(_ id: String) {
        closeNowPlaying()
        tab = .home
        homePath.append(AlbumRoute(id: id))
    }
}
