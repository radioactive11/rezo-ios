import Observation
import SwiftUI

// The app's tabs. Search is the tab bar's search circle: the Search page, which shows Explore (and
// your recent searches) until you type.
enum AppTab: Hashable {
    case home
    case library
    case search
}

// Pages pushed onto a tab.
struct ArtistRoute: Hashable {
    let id: String
}

struct AlbumRoute: Hashable {
    let id: String
}

// A playlist (Liked songs too), by its id. `edit` opens it ready to edit (a menu's Edit playlist).
struct PlaylistRoute: Hashable {
    let id: String
    var edit = false
}

// An artist's every release. Carries the releases the page that opens it already has; when those
// aren't all of them yet (`complete` false), Discography loads the full list itself.
struct DiscographyRoute: Hashable {
    let artistId: String
    let name: String
    let releases: [Release]
    let complete: Bool
}

struct GenreRoute: Hashable {
    let genre: Genre
}

// Every genre's tile.
struct AllGenresRoute: Hashable {}

// Which tab is showing and the pages open in each, so any screen can open a page: an artist or an
// album from a song's menu, from Now Playing or from another page. A page opens in the tab you're
// on.
@Observable
final class Router {
    private(set) var tab = AppTab.home
    var homePath = NavigationPath()
    var searchPath = NavigationPath()
    var libraryPath = NavigationPath()
    // Asks the Search page to put the cursor in its search bar (and the keyboard up). The page
    // clears it once it's done.
    var searchFocusRequested = false
    // Asks the app shell to put Now Playing away (when it opens a page).
    var closeNowPlaying: () -> Void = {}
    // Asks the app shell to bring Now Playing up.
    var openNowPlaying: () -> Void = {}
    // Now Playing should turn its lyrics on when it next shows (the mini player's Lyrics).
    var lyricsRequested = false

    // A tap in the tab bar. Search opens as you left it (with any page you opened from it), and puts
    // the cursor in the search bar when the Search page itself is showing. Tapping Search again
    // while you're on it goes back to the Search page.
    func select(_ new: AppTab) {
        if new == .search {
            if tab == .search { searchPath = NavigationPath() }
            tab = .search
            if searchPath.isEmpty { searchFocusRequested = true }
        } else {
            tab = new
        }
    }

    func openArtist(_ id: String) {
        push(ArtistRoute(id: id))
    }

    func openAlbum(_ id: String) {
        push(AlbumRoute(id: id))
    }

    func openPlaylist(_ id: String, edit: Bool = false) {
        push(PlaylistRoute(id: id, edit: edit))
    }

    // Now Playing with the lyrics showing.
    func openLyrics() {
        lyricsRequested = true
        openNowPlaying()
    }

    private func push(_ route: some Hashable) {
        closeNowPlaying()
        switch tab {
        case .search: searchPath.append(route)
        case .home: homePath.append(route)
        case .library: libraryPath.append(route)
        }
    }
}

// The pages any tab's stack can show.
struct AppDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: ArtistRoute.self) { route in
                ArtistView(id: route.id)
            }
            .navigationDestination(for: AlbumRoute.self) { route in
                AlbumView(id: route.id)
            }
            .navigationDestination(for: DiscographyRoute.self) { route in
                DiscographyView(route: route)
            }
            .navigationDestination(for: PlaylistRoute.self) { route in
                PlaylistView(id: route.id, startsEditing: route.edit)
            }
            .navigationDestination(for: GenreRoute.self) { route in
                GenreView(genre: route.genre)
            }
            .navigationDestination(for: AllGenresRoute.self) { _ in
                AllGenresView()
            }
    }
}
