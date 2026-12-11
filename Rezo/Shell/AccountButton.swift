import ClerkKit
import SwiftUI

// The account button's spot in the top bar. On iOS 26 the bar puts a custom view like this one on
// a capsule of glass, which is wider than it is tall: an oval behind the round photo. So the bar's
// glass is turned off here and the photo gets its own 44pt circle of glass, the size of the bar's
// round icon buttons. Before iOS 26 the bar has no glass, so the photo shows alone.
struct AccountToolbarItem: ToolbarContent {
    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing) {
                AccountButton(inGlassCircle: true)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                AccountButton()
            }
        }
    }
}

// Your photo (or initial) in the top bar. Tapping it shows who's signed in, the hi-res switches
// and "Log out", like rezo-web's AccountMenu.
struct AccountButton: View {
    // Sits the photo in a 44pt glass circle (iOS 26 and later; see AccountToolbarItem).
    var inGlassCircle = false

    @Environment(Clerk.self) private var clerk
    @Environment(Player.self) private var player
    @Environment(Toaster.self) private var toaster

    var body: some View {
        let user = clerk.user
        let email = user?.primaryEmailAddress?.emailAddress
        let fullName = [user?.firstName, user?.lastName].compactMap { $0 }.joined(separator: " ")
        let name = fullName.isEmpty ? (email ?? "Your account") : fullName

        Menu {
            Section {
                if Player.hiResAllowed { hiResSwitches }
            } header: {
                if let email, email != name {
                    Text("\(name)\n\(email)")
                } else {
                    Text(name)
                }
            }
            Section {
                Button(role: .destructive) {
                    Task { try? await clerk.auth.signOut() }
                } label: {
                    Label("Log out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        } label: {
            let photo = avatar(initial: String((user?.firstName ?? email ?? "?").prefix(1)).uppercased())
            if inGlassCircle, #available(iOS 26, *) {
                photo
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            } else {
                photo
            }
        }
        .accessibilityLabel("Account")
        // The switch shows your saved setting by the time the menu opens.
        .task(id: user?.id) {
            if user != nil { await player.hiRes.load() }
        }
    }

    // "Hi-res audio" is saved to your account (the website has the same switch); "Hi-res only on
    // Wi-Fi" is this phone's. Both count from the next song.
    @ViewBuilder
    private var hiResSwitches: some View {
        @Bindable var hiRes = player.hiRes
        Toggle(isOn: Binding(
            get: { hiRes.on },
            set: { on in
                Task {
                    if await !hiRes.set(on) { toaster.show("Couldn’t save that. Try again.") }
                }
            }
        )) {
            Text("Hi-res audio")
            if hiRes.loaded {
                Text("Lossless FLAC. A song’s first hi-res play can take up to 45 seconds to start.")
            } else if hiRes.loadFailed {
                Text("Couldn’t load your setting. Check your connection.")
            } else {
                Text("Loading…")
            }
        }
        .disabled(!hiRes.loaded)
        Toggle(isOn: $hiRes.wifiOnly) {
            Text("Hi-res only on Wi-Fi")
            Text("320 kbps on mobile data and hotspots")
        }
        .disabled(!hiRes.on)
    }

    private func avatar(initial: String) -> some View {
        Text(initial)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.black)
            .frame(width: 32, height: 32)
            .background(.pulse500)
            .overlay {
                if let url = clerk.user.flatMap({ URL(string: $0.imageUrl) }) {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }
            }
            .clipShape(.circle)
    }
}
