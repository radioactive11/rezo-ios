import UIKit

// Small taps you feel under your finger.
enum Haptics {
    // A button press: play, pause, next, previous.
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // A firmer press, for something that moves the whole screen (closing Now Playing).
    static func thud() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    // Picking an option or switching something on or off: shuffle, repeat, lyrics.
    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
