import Foundation

// What plays next, as on rezo-web (lib/player/queue.ts). Order of play: "In your queue" (songs the
// user added with Play next / Add to queue) first, then the rest of the list the current song was
// played from ("Next from: …"), then autoplay (similar music, found by the Player).
// "Previous" restarts the song if it's more than 3 seconds in, otherwise goes back one.
nonisolated struct PlayQueue {
    // A song's place in the queue. The same song can be queued twice, so each place has its own id.
    struct Item: Identifiable {
        let id = UUID()
        let track: Track
    }

    enum Repeat {
        case off
        case all
        case one
    }

    // What to do after a move.
    enum Step {
        // Play this from the start.
        case play(Item)
        // Start the current song over.
        case restart
        // Nothing left: find similar music (autoplay is on).
        case needsAutoplay
        // Nothing left, and autoplay is off.
        case end
    }

    private static let historyLimit = 50
    private static let restartAfterSec = 3.0

    // Oldest first.
    private(set) var history: [Item] = []
    private(set) var nowPlaying: Item?
    // "In your queue".
    private(set) var upNext: [Item] = []
    // Where the songs come from ("Top 100: Global", "Top songs · SZA"…), the whole list (so
    // repeat can start it over) and what's left of it.
    private(set) var contextName = ""
    private(set) var contextTracks: [Track] = []
    private(set) var remaining: [Item] = []
    var shuffle = false
    var repeatMode = Repeat.off
    var autoplay = true

    // Plays `tracks[index]`; the songs after it come next. The user's own queue is kept.
    mutating func play(from tracks: [Track], at index: Int, name: String) -> Item {
        pushHistory()
        let item = Item(track: tracks[index])
        nowPlaying = item
        contextName = name
        contextTracks = tracks
        remaining = tracks[(index + 1)...].map { Item(track: $0) }
        return item
    }

    // The song ended or "Next" was pressed.
    mutating func advance() -> Step {
        guard nowPlaying != nil else { return .end }
        if repeatMode == .one { return .restart }

        if !upNext.isEmpty {
            pushHistory()
            let item = upNext.removeFirst()
            nowPlaying = item
            return .play(item)
        }

        if remaining.isEmpty, repeatMode == .all {
            remaining = contextTracks.map { Item(track: $0) }
        }
        if !remaining.isEmpty {
            pushHistory()
            let item = remaining.remove(at: shuffle ? Int.random(in: 0..<remaining.count) : 0)
            nowPlaying = item
            return .play(item)
        }
        return autoplay ? .needsAutoplay : .end
    }

    // "Previous": the song to play, and whether it's the current one starting over.
    mutating func goBack(elapsedSec: Double) -> (item: Item, restart: Bool)? {
        guard let current = nowPlaying else { return nil }
        if elapsedSec > Self.restartAfterSec || history.isEmpty {
            return (current, true)
        }
        let previous = history.removeLast()
        upNext.insert(current, at: 0)
        nowPlaying = previous
        return (previous, false)
    }

    // Tapping a song in "In your queue": the ones above it are skipped.
    mutating func jumpToQueued(_ id: UUID) -> Item? {
        guard let i = upNext.firstIndex(where: { $0.id == id }) else { return nil }
        pushHistory()
        let item = upNext[i]
        nowPlaying = item
        upNext.removeFirst(i + 1)
        return item
    }

    // Tapping a song in "Next from": it clears "In your queue" and skips the ones above it.
    mutating func jumpToRemaining(_ id: UUID) -> Item? {
        guard let i = remaining.firstIndex(where: { $0.id == id }) else { return nil }
        pushHistory()
        let item = remaining[i]
        nowPlaying = item
        upNext = []
        remaining.removeFirst(i + 1)
        return item
    }

    // "Add to queue": last in the user's queue.
    mutating func add(_ track: Track) {
        upNext.append(Item(track: track))
    }

    // "Play next": first in the user's queue, ahead of anything already added.
    mutating func addNext(_ track: Track) {
        upNext.insert(Item(track: track), at: 0)
    }

    // Moves a "Next from" song into "In your queue".
    mutating func promote(_ id: UUID) {
        guard let i = remaining.firstIndex(where: { $0.id == id }) else { return }
        upNext.append(remaining.remove(at: i))
    }

    mutating func removeQueued(_ id: UUID) {
        upNext.removeAll { $0.id == id }
    }

    // A song taken out of the queue, and where it was, so Undo can put it back.
    struct Removed {
        let item: Item
        let wasQueued: Bool
        let index: Int
    }

    // "Move to top": first in "In your queue", from there or from "Next from".
    mutating func moveToTop(_ id: UUID) {
        if let i = upNext.firstIndex(where: { $0.id == id }) {
            upNext.insert(upNext.remove(at: i), at: 0)
        } else if let i = remaining.firstIndex(where: { $0.id == id }) {
            upNext.insert(remaining.remove(at: i), at: 0)
        }
    }

    // "Remove from queue", from either list.
    mutating func remove(_ id: UUID) -> Removed? {
        if let i = upNext.firstIndex(where: { $0.id == id }) {
            return Removed(item: upNext.remove(at: i), wasQueued: true, index: i)
        }
        if let i = remaining.firstIndex(where: { $0.id == id }) {
            return Removed(item: remaining.remove(at: i), wasQueued: false, index: i)
        }
        return nil
    }

    mutating func restore(_ removed: Removed) {
        if removed.wasQueued {
            upNext.insert(removed.item, at: min(removed.index, upNext.count))
        } else {
            remaining.insert(removed.item, at: min(removed.index, remaining.count))
        }
    }

    // Moves the songs at `source` to just before position `destination` (as a list's drag-to-reorder
    // reports it).
    mutating func moveQueued(from source: IndexSet, to destination: Int) {
        let moving = source.map { upNext[$0] }
        var rest = upNext.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: destination - source.count { $0 < destination })
        upNext = rest
    }

    mutating func clearQueued() {
        upNext = []
    }

    // Autoplay found more music: it becomes the list to continue from.
    mutating func continueWith(_ tracks: [Track], name: String) {
        contextName = name
        contextTracks = tracks
        remaining = tracks.map { Item(track: $0) }
    }

    mutating func cycleRepeat() {
        repeatMode = switch repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }

    // Everything, forgotten (on log out).
    mutating func clear() {
        self = PlayQueue()
    }

    private mutating func pushHistory() {
        guard let nowPlaying else { return }
        history.append(nowPlaying)
        if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
    }
}
