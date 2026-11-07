import Observation
import SwiftUI

// A short message over the bottom of the screen for a moment, like rezo-web's notify():
// "Activity is coming soon". Any screen can show one through the environment.
@Observable
final class Toaster {
    private(set) var message: String?
    private var hideTask: Task<Void, Never>?

    func show(_ message: String) {
        self.message = message
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { self.message = nil }
        }
    }
}

// The message itself: a glass capsule just above the tab bar.
struct ToastView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .modifier(GlassCapsule())
            .accessibilityAddTraits(.updatesFrequently)
    }
}

// Liquid Glass on iOS 26 and later, frosted glass before.
struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial, in: .capsule)
                .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
        }
    }
}
