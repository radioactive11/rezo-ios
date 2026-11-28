import Observation
import SwiftUI

// The app's tabs. Search is the tab bar's search circle: it opens Explore with the cursor in the
// search bar at its top, and never stays selected itself.
enum AppTab: Hashable {
    case home
    case explore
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
    var explorePath = NavigationPath()
    var libraryPath = NavigationPath()
    // The search bar at the top of Explore is open (showing recent searches or results).
    var searchOpen = false
    // A change to the cursor in that search bar for Explore to make: true puts it there (and the
    // keyboard up), false takes it away. Explore clears it once it's done.
    var searchFocusRequest: Bool?
    // Asks the app shell to put Now Playing away (when it opens a page).
    var closeNowPlaying: () -> Void = {}
    // Asks the app shell to bring Now Playing up.
    var openNowPlaying: () -> Void = {}
    // Now Playing should turn its lyrics on when it next shows (the mini player's Lyrics).
    var lyricsRequested = false

    // A tap in the tab bar. Explore opens with the search bar left alone (the keyboard down, and
    // back to Explore itself if nothing's typed). Search opens Explore at its top with the cursor in
    // the search bar.
    func select(_ new: AppTab) {
        switch new {
        case .search:
            explorePath = NavigationPath()
            tab = .explore
            searchOpen = true
            searchFocusRequest = true
        case .explore:
            if tab != .explore { searchFocusRequest = false }
            tab = .explore
        case .home, .library:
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
        case .explore, .search: explorePath.append(route)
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
