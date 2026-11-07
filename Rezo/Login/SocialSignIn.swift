import AuthenticationServices
import ClerkKit
import Observation
import UIKit

// The accounts people sign up or log in with, in button order: Google first (the white button),
// then Discord. Same as rezo-web (components/auth/modes.ts). Each also has to be turned on in
// Clerk's SSO connections.
enum AuthProvider: CaseIterable {
    case google
    case discord

    var name: String {
        switch self {
        case .google: "Google"
        case .discord: "Discord"
        }
    }

    // The logo in the asset catalog.
    var logo: String {
        switch self {
        case .google: "GoogleLogo"
        case .discord: "DiscordLogo"
        }
    }

    var clerkProvider: OAuthProvider {
        switch self {
        case .google: .google
        case .discord: .discord
        }
    }
}

// Signs up or logs in with Google or Discord through Clerk. Clerk opens the provider's page in a
// secure browser sheet, then creates the session; RootView sees the signed-in user and shows Home.
// Logging in without an account signs you up instead (and the other way round), so one screen
// serves both.
@Observable
final class SocialSignIn {
    // The provider being connected to, while its sheet is open.
    private(set) var loading: AuthProvider?
    // Shown above the buttons after a failed attempt.
    private(set) var error: String?

    func start(_ provider: AuthProvider, clerk: Clerk) async {
        guard loading == nil else { return }
        loading = provider
        error = nil
        defer { loading = nil }

        do {
            let result = try await clerk.auth.signInWithOAuth(provider: provider.clerkProvider)
            guard result.isComplete else {
                error = Self.failed
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = Self.message(for: error, provider: provider)
        }
    }

    // The copy matches rezo-web's AUTH_ERRORS.
    private static let failed = "We couldn't sign you in. Try again."

    // Nil when the person closed the sheet themselves: nothing went wrong, so nothing to say.
    private static func message(for error: Error, provider: AuthProvider) -> String? {
        if case ASWebAuthenticationSessionError.canceledLogin = error { return nil }
        if let apiError = error as? ClerkAPIError, apiError.code == "oauth_access_denied" {
            return "Sign-in was cancelled. Try again."
        }
        if error is URLError {
            return "We couldn't reach \(provider.name). Check your connection and try again."
        }
        return failed
    }
}

private extension TransferFlowResult {
    // True once there's a session. Anything else needs a step this app doesn't ask for.
    var isComplete: Bool {
        switch self {
        case .signIn(let signIn): signIn.status == .complete
        case .signUp(let signUp): signUp.status == .complete
        }
    }
}
