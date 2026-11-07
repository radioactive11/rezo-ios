import ClerkKit
import SwiftUI

// "Continue with Google" (white) and "Continue with Discord" (on glass), 56pt tall and 10pt apart,
// in the design's places for its first two buttons. `scale` is the login screen's (see LoginView).
struct AuthButtons: View {
    @Environment(Clerk.self) private var clerk
    let signIn: SocialSignIn
    let scale: CGFloat

    var body: some View {
        VStack(spacing: 10 * scale) {
            ForEach(AuthProvider.allCases, id: \.self) { provider in
                ProviderButton(provider: provider, loading: signIn.loading, scale: scale) {
                    Task { await signIn.start(provider, clerk: clerk) }
                }
            }
        }
    }
}

private struct ProviderButton: View {
    let provider: AuthProvider
    // Whichever provider is connecting, if any. All buttons wait until it's done.
    let loading: AuthProvider?
    let scale: CGFloat
    let action: () -> Void

    // 17pt as designed, growing with the text size setting.
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17

    var body: some View {
        let busy = loading == provider
        let primary = provider == .google
        let icon = 20 * scale

        Button(action: action) {
            HStack(spacing: 10 * scale) {
                if busy {
                    ProgressView()
                        .tint(primary ? .black : .white)
                        .frame(width: icon, height: icon)
                } else {
                    Image(provider.logo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: icon, height: icon)
                }
                Text(busy ? "Connecting to \(provider.name)…" : "Continue with \(provider.name)")
            }
            .font(.system(size: textSize * scale, weight: .semibold))
            .tracking(-0.17 * scale)
            .foregroundStyle(primary ? .black : .white)
            .frame(maxWidth: .infinity, minHeight: 56 * scale)
            .contentShape(.capsule)
        }
        .buttonStyle(CapsuleButtonStyle(primary: primary))
        .disabled(loading != nil)
        .opacity(loading != nil && !busy ? 0.5 : 1)
    }
}

// The white capsule, or the glass one (Liquid Glass on iOS 26 and later, frosted glass before).
private struct CapsuleButtonStyle: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        if primary {
            configuration.label
                .background(.white, in: .capsule)
                .opacity(pressed ? 0.8 : 1)
                .scaleEffect(pressed ? 0.98 : 1)
                .animation(.rezo(0.2), value: pressed)
        } else if #available(iOS 26, *) {
            configuration.label
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            configuration.label
                .background(.ultraThinMaterial, in: .capsule)
                .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
                .opacity(pressed ? 0.8 : 1)
                .scaleEffect(pressed ? 0.98 : 1)
                .animation(.rezo(0.2), value: pressed)
        }
    }
}
