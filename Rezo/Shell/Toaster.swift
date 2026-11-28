import Observation
import SwiftUI

// A short message over the bottom of the screen for a moment, like rezo-web's notify():
// "Activity is coming soon". Any screen can show one through the environment. A message can carry
// an Undo button (Library's "Deleted “Late nights”").
@Observable
final class Toaster {
    struct Message: Equatable {
        let id = UUID()
        let text: String
        // Shown as an Undo button when there's something to undo.
        let undo: (() -> Void)?

        static func == (a: Message, b: Message) -> Bool { a.id == b.id }
    }

    private(set) var message: Message?
    private var hideTask: Task<Void, Never>?

    func show(_ text: String, seconds: Double = 2.2, undo: (() -> Void)? = nil) {
        let message = Message(text: text, undo: undo)
        self.message = message
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, self.message == message { self.message = nil }
        }
    }

    // The Undo button: runs the undo and puts the message away.
    func undo() {
        message?.undo?()
        hideTask?.cancel()
        message = nil
    }
}

// The message itself: a glass capsule just above the tab bar, with Undo on the right when there's
// something to undo.
struct ToastView: View {
    let message: Toaster.Message
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            if message.undo != nil {
                Button("Undo", action: undo)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.pulse500)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(.white.opacity(0.14), in: .capsule)
                    .buttonStyle(.plain)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, message.undo == nil ? 20 : 8)
        .frame(minHeight: 48)
        .modifier(GlassCapsule())
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityAction(named: "Undo") { if message.undo != nil { undo() } }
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
