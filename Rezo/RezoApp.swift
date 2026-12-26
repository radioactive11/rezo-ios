import ClerkKit
import SwiftUI

// The app's starting point: iOS runs this first and shows the screen inside WindowGroup.
@main
struct RezoApp: App {
    init() {
        Geist.register()
        // The lyric cards' other faces (Geist Mono, Anton, Instrument Serif, Caveat).
        CardFonts.register()
        // Keep covers on disk, so screens fill in fast and still show art when offline.
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 200_000_000)
        Clerk.configure(
            publishableKey: AppConfig.clerkPublishableKey,
            options: .init(redirectConfig: .init(
                redirectUrl: AppConfig.signInReturnURL,
                callbackUrlScheme: AppConfig.signInReturnScheme
            ))
        )
        WidgetControls.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(Clerk.shared)
        }
    }
}
