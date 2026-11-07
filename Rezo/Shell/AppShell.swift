import SwiftUI

// The signed-in app: Home, Explore and Library tabs, with Search in its own circle (iOS home
// handoff; rezo-web's phone TabBar). Scrolling down shrinks the tab bar on iOS 26 and later.
struct AppShell: View {
    @State private var toaster = Toaster()

    var body: some View {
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
        .environment(toaster)
        .overlay(alignment: .bottom) {
            if let message = toaster.message {
                ToastView(message: message)
                    .padding(.bottom, 96)
                    .transition(.opacity.combined(with: .offset(y: 12)))
            }
        }
        .animation(.rezo(0.3), value: toaster.message)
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
