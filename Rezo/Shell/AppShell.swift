import SwiftUI

// The signed-in app: Home, Explore and Library tabs, with Search in its own circle (iOS home
// handoff; rezo-web's phone TabBar). Scrolling down shrinks the tab bar on iOS 26 and later. Once
// something plays, the mini player sits just above the tab bar; tapping it slides Now Playing up
// over the whole screen.
struct AppShell: View {
    @Environment(Player.self) private var player
    @State private var toaster = Toaster()
    @State private var showingNowPlaying = false

    var body: some View {
        ZStack {
            tabs

            if showingNowPlaying {
                NowPlayingView(close: closeNowPlaying)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
        }
        .environment(toaster)
        // Toasts sit above the tab bar (and the mini player), or near the top over Now Playing.
        .overlay(alignment: showingNowPlaying ? .top : .bottom) {
            if let message = toaster.message {
                ToastView(message: message)
                    .padding(.top, 72)
                    .padding(.bottom, player.track == nil ? 96 : 150)
                    .transition(.opacity.combined(with: .offset(y: showingNowPlaying ? -12 : 12)))
                    .zIndex(2)
            }
        }
        .animation(.rezo(0.3), value: toaster.message)
        .onAppear {
            player.onNotice = { [toaster] message in toaster.show(message) }
        }
        // Nothing left to show (logged out).
        .onChange(of: player.track == nil) { _, empty in
            if empty { showingNowPlaying = false }
        }
    }

    private var tabs: some View {
        TabView {
            Tab("Home", systemImage: "house.fill") {
                NavigationStack {
                    HomeView()
                }
            }
            Tab("Explore", systemImage: "safari") {
                NavigationStack {
                    ComingSoonView(title: "Explore", systemImage: "safari")
                }
            }
            Tab("Library", systemImage: "books.vertical") {
                NavigationStack {
                    ComingSoonView(title: "Library", systemImage: "books.vertical")
                }
            }
            Tab(role: .search) {
                NavigationStack {
                    ComingSoonView(title: "Search", systemImage: "magnifyingglass")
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
                    MiniPlayer(compact: false, openFull: openFull)
                        .frame(height: 54)
                        .modifier(GlassCapsule())
                        .padding(.horizontal, 16)
                        .padding(.bottom, 58)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }
}

// A tab that isn't built yet.
struct ComingSoonView: View {
    let title: String
    let systemImage: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text("Coming soon."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .navigationTitle(title)
    }
}
