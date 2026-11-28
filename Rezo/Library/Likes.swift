import Foundation
import Observation

// Which songs you've liked, shared by every screen that shows a heart. Looked up from the server
// as songs appear (GET /api/v1/likes/status, 100 at a time). Liking shows at once and syncs; a
// failure puts it back.
@Observable
final class Likes {
    private(set) var liked: Set<String> = []
    // Songs whose status is known.
    private var known: Set<String> = []

    @ObservationIgnored var toaster = Toaster()
    // Called after a like or unlike reaches the server (Library's song count changes).
    @ObservationIgnored var onChange: () -> Void = {}

    func isLiked(_ id: String) -> Bool { liked.contains(id) }

    // Finds out about any of `ids` not looked up yet.
    func load(_ ids: [String]) async {
        let unknown = Array(Set(ids).subtracting(known))
        guard !unknown.isEmpty else { return }
        for start in stride(from: 0, to: unknown.count, by: 100) {
            let batch = Array(unknown[start..<min(start + 100, unknown.count)])
            guard let status: [String: Bool] = try? await API.get(
                "/api/v1/likes/status",
                query: [URLQueryItem(name: "am_ids", value: batch.joined(separator: ","))]
            ) else { continue }
            for (id, isLiked) in status {
                known.insert(id)
                if isLiked { liked.insert(id) } else { liked.remove(id) }
            }
        }
    }

    // Songs a long-press menu may ask about, looked up together a moment after they show, so each
    // menu's heart is right.
    @ObservationIgnored private var wanted: Set<String> = []
    @ObservationIgnored private var wantTask: Task<Void, Never>?

    func want(_ id: String) {
        guard !known.contains(id), wanted.insert(id).inserted else { return }
        wantTask?.cancel()
        wantTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let ids = Array(wanted)
            wanted = []
            await load(ids)
        }
    }

    // Songs known to be liked (they're in Liked songs).
    func markLiked(_ ids: [String]) {
        known.formUnion(ids)
        liked.formUnion(ids)
    }

    // Likes or unlikes the song. Returns false if the server said no (and it's been put back).
    @discardableResult
    func set(_ track: Track, liked isLiked: Bool) async -> Bool {
        let id = track.id
        let before = liked.contains(id)
        guard before != isLiked else { return true }
        known.insert(id)
        if isLiked { liked.insert(id) } else { liked.remove(id) }
        do {
            try await API.call(isLiked ? "PUT" : "DELETE", "/api/v1/likes/\(id)")
            onChange()
            return true
        } catch {
            if before { liked.insert(id) } else { liked.remove(id) }
            toaster.show("Couldn’t update. Try again.")
            return false
        }
    }
}
