import ClerkKit
import SwiftUI

// The signed-in app: Home and Library tabs, with Search in its own circle (iOS home handoff;
// rezo-web's phone TabBar). Search is Explore and search in one page. Each tab keeps its own stack
// of pages (Router). Scrolling down shrinks the tab bar on iOS 26 and later. Once
// something plays, the mini player sits just above the tab bar; tapping it slides Now Playing up
// over the whole screen.
struct AppShell: View {
    @Environment(Player.self) private var player
    @State private var toaster = Toaster()
    @State private var showingNowPlaying = false
    // The mini player's spinning disc, which follows the music.
    @State private var spin = DiscSpin()
    // The current tab and the pages open in it.
    @State private var router = Router()
    // Your playlists and artists, and the songs you've liked, shared by every tab.
    @State private var library = LibraryStore()
    @State private var likes = Likes()
    // What long-press menus open once they close (sheets, confirmations).
    @State private var itemActions = ItemActions()
    @Environment(Clerk.self) private var clerk
    // rezo:// links (AppLink), opened here once you're in.
    @Environment(LinkInbox.self) private var links

    var body: some View {
        ZStack {
            tabs

            if showingNowPlaying {
                NowPlayingView(close: closeNowPlaying)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
        }
        // Inside the environment below, which it reads.
        .modifier(ItemActionHost())
        .environment(toaster)
        .environment(spin)
        .environment(router)
        .environment(library)
        .environment(likes)
        .environment(itemActions)
        .onChange(of: player.isPlaying, initial: true) { _, playing in
            if playing { spin.play() } else { spin.pause() }
        }
        .onChange(of: player.track?.id) { _, _ in
            spin.reset(playing: player.isPlaying)
        }
        // Toasts sit above the tab bar (and the mini player), or near the top over Now Playing.
        .overlay(alignment: showingNowPlaying ? .top : .bottom) {
            if let message = toaster.message {
                ToastView(message: message, undo: toaster.undo)
                    .padding(.top, 72)
                    .padding(.bottom, player.track == nil ? 96 : 150)
                    .transition(.opacity.combined(with: .offset(y: showingNowPlaying ? -12 : 12)))
                    .zIndex(2)
            }
        }
        .animation(.rezo(0.3), value: toaster.message)
        .onAppear {
            player.onNotice = { [toaster] message in toaster.show(message) }
            router.closeNowPlaying = closeNowPlaying
            router.openNowPlaying = openNowPlaying
            library.toaster = toaster
            likes.toaster = toaster
            likes.onChange = { [library] in library.reload() }
            library.use(account: clerk.user?.id)
        }
        .onChange(of: clerk.user?.id) { _, account in library.use(account: account) }
        // A link that opened the app (or came in on the login screen): its page.
        .onChange(of: links.pending, initial: true) { _, link in
            guard let link else { return }
            links.pending = nil
            Task { await link.open(router: router, library: library, toaster: toaster) }
        }
        // Menus need your playlists (Add to playlist) and who you follow from the start.
        .task { await library.load() }
        // Nothing left to show (logged out).
        .onChange(of: player.track == nil) { _, empty in
            if empty { showingNowPlaying = false }
        }
    }

    private var tabs: some View {
        @Bindable var router = router
        // Taps go through the router, which decides where Search puts the cursor.
        let selection = Binding(get: { router.tab }, set: { router.select($0) })
        return TabView(selection: selection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                NavigationStack(path: $router.homePath) {
                    HomeView()
                        .modifier(AppDestinations())
                }
            }
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                NavigationStack(path: $router.libraryPath) {
                    LibraryView()
                        .modifier(AppDestinations())
                }
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack(path: $router.searchPath) {
                    SearchView()
                        .modifier(AppDestinations())
                }
            }
        }
        .modifier(MinimizeTabBarOnScroll())
        .modifier(MiniPlayerSpot(showing: player.track != nil, openFull: openNowPlaying))
    }

    private func openNowPlaying() {
        withAnimation(.rezo(0.5)) { showingNowPlaying = true }
    }

    private func closeNowPlaying() {
        withAnimation(.rezo(0.45)) { showingNowPlaying = false }
    }
}

private struct MinimizeTabBarOnScroll: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

// The mini player: in the tab bar's accessory spot on iOS 26.1 and later (it moves into the bar's
// row when the bar shrinks), floating just above the bar before that.
private struct MiniPlayerSpot: ViewModifier {
    let showing: Bool
    let openFull: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: showing) {
                AccessoryMiniPlayer(openFull: openFull)
            }
        } else {
            content.overlay(alignment: .bottom) {
                if showing {
                    // The handoff's own frame: 62pt tall, 16pt in from the sides, 96pt up from the
                    // bottom of the screen.
                    MiniPlayer(compact: false, openFull: openFull)
                        .frame(height: 62)
                        .shadow(color: .black.opacity(0.38), radius: 14, y: 10)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 62)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }
}
