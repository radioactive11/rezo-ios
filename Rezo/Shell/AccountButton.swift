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

// Your photo (or initial) in the top bar. Tapping it shows who's signed in and "Log out", like
// rezo-web's AccountMenu.
struct AccountButton: View {
    // Sits the photo in a 44pt glass circle (iOS 26 and later; see AccountToolbarItem).
    var inGlassCircle = false

    @Environment(Clerk.self) private var clerk

    var body: some View {
        let user = clerk.user
        let email = user?.primaryEmailAddress?.emailAddress
        let fullName = [user?.firstName, user?.lastName].compactMap { $0 }.joined(separator: " ")
        let name = fullName.isEmpty ? (email ?? "Your account") : fullName

        Menu {
            Section {
                Button(role: .destructive) {
                    Task { try? await clerk.auth.signOut() }
                } label: {
                    Label("Log out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } header: {
                if let email, email != name {
                    Text("\(name)\n\(email)")
                } else {
                    Text(name)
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
