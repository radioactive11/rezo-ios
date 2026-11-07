import ClerkKit
import SwiftUI

// Your photo (or initial) in the top bar. Tapping it shows who's signed in and "Log out", like
// rezo-web's AccountMenu.
struct AccountButton: View {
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
            avatar(initial: String((user?.firstName ?? email ?? "?").prefix(1)).uppercased())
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
