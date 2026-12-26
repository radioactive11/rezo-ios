import ClerkKit
import SwiftUI

// Shows the login screen to someone signed out, and the app (Home first) to someone signed in.
// Clerk keeps the session in the Keychain, so a returning user goes straight in. The music player
// is Player.shared, so it keeps playing across tabs (and with no screen at all); it stops on log out.
struct RootView: View {
    @Environment(Clerk.self) private var clerk
    @State private var player = Player.shared
    // A rezo:// link that opened the app, until the signed-in app opens its page.
    @State private var links = LinkInbox()

    var body: some View {
        ZStack {
            if clerk.user != nil {
                AppShell()
                    .transition(.opacity)
            } else {
                LoginView()
                    .transition(.opacity)
            }
        }
        .animation(.rezo(0.5), value: clerk.user?.id)
        .environment(player)
        .environment(links)
        .onOpenURL { url in
            if let link = AppLink(url) { links.pending = link }
        }
        .onChange(of: clerk.user?.id) { _, user in
            if user == nil {
                player.stop()
                WidgetBridge.shared.signedOut()
            }
        }
    }
}
