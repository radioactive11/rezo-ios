import Foundation

// The song you stopped at and its queue, kept on this phone, so a widget's Play can carry on after
// iOS has closed the app.
nonisolated struct SavedSession: Codable {
    let queue: PlayQueue.Saved
    let elapsedSec: Double
    let durationSec: Double

    private static let file = URL.applicationSupportDirectory.appending(path: "last-session.json")

    static func load() -> SavedSession? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(SavedSession.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? data.write(to: Self.file, options: .atomic)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: file)
    }
}
