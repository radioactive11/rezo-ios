import ClerkKit
import SwiftUI

// Shows the login screen to someone signed out, and the app (Home first) to someone signed in.
// Clerk keeps the session in the Keychain, so a returning user goes straight in.
struct RootView: View {
    @Environment(Clerk.self) private var clerk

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
    }
}
