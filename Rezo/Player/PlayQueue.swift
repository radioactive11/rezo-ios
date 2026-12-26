import Foundation

// What plays next, as on rezo-web (lib/player/queue.ts). Order of play: "In your queue" (songs the
// user added with Play next / Add to queue) first, then the rest of the list the current song was
// played from ("Next from: …"), then autoplay's similar songs ("Autoplay · similar songs", which
// SimilarSongs adds as soon as the queue is nearly out).
// "Previous" restarts the song if it's more than 3 seconds in, otherwise goes back one.
nonisolated struct PlayQueue {
    // A song's place in the queue. The same song can be queued twice, so each place has its own id.
    struct Item: Identifiable {
        let id = UUID()
        let track: Track
        // Autoplay picked it, not the user.
        var suggested = false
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
        // Nothing left: wait for similar songs (autoplay is on).
        case needsAutoplay
        // Nothing left, and autoplay is off.
        case end
    }

    private static let historyLimit = 50
    private static let restartAfterSec = 3.0

    // The heading over autoplay's songs, and "Playing from" while one is on.
    static let suggestionsName = "Autoplay · similar songs"

    // Oldest first.
    private(set) var history: [Item] = []
    private(set) var nowPlaying: Item?
    // "In your queue".
    private(set) var upNext: [Item] = []
    // Where the songs come from ("Top 100: Global", "Top songs · SZA"…), the whole list (so
    // repeat can start it over) and what's left of it.
    private(set) var contextName = ""
    // What that list is, when it's an album, a playlist or an artist's top songs.
    private(set) var contextSource: PlaySource?
    private(set) var contextTracks: [Track] = []
    private(set) var remaining: [Item] = []
    // "Autoplay · similar songs": they play once the list is done.
    private(set) var suggested: [Item] = []
    var shuffle = false
    private(set) var repeatMode = Repeat.off
    private(set) var autoplay = true

    // Repeat keeps the queue going for ever, so it never runs out.
    var keepsGoing: Bool {
        repeatMode == .one || (repeatMode == .all && !contextTracks.isEmpty)
    }

    // Songs still to play after the current one before the queue runs out.
    var songsLeft: Int {
        upNext.count + remaining.count + suggested.count
    }

    // Plays `tracks[index]`; the songs after it come next. The user's own queue is kept.
    mutating func play(from tracks: [Track], at index: Int, name: String, source: PlaySource? = nil) -> Item {
        pushHistory()
        let item = Item(track: tracks[index])
        nowPlaying = item
        contextName = name
        contextSource = source
        contextTracks = tracks
        remaining = tracks[(index + 1)...].map { Item(track: $0) }
        // Found for the old list.
        suggested = []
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

        // The list is done: autoplay's songs take over, and the list is left behind.
        if !suggested.isEmpty {
            pushHistory()
            let item = suggested.removeFirst()
            nowPlaying = item
            leaveList()
            return .play(item)
        }
        return autoplay ? .needsAutoplay : .end
    }

    // "Previous": the song to play, and whether it's the current one starting over. The current
    // song goes back to the top of "In your queue" (or of the suggestions, if it was one).
    mutating func goBack(elapsedSec: Double) -> (item: Item, restart: Bool)? {
        guard let current = nowPlaying else { return nil }
        if elapsedSec > Self.restartAfterSec || history.isEmpty {
            return (current, true)
        }
        let previous = history.removeLast()
        if current.suggested {
            suggested.insert(current, at: 0)
        } else {
            upNext.insert(current, at: 0)
        }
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

    // Tapping a song in "Autoplay · similar songs": everything above it is skipped (the user's
    // queue, the rest of the list, earlier suggestions).
    mutating func jumpToSuggested(_ id: UUID) -> Item? {
        guard let i = suggested.firstIndex(where: { $0.id == id }) else { return nil }
        pushHistory()
        let item = suggested[i]
        nowPlaying = item
        upNext = []
        leaveList()
        suggested.removeFirst(i + 1)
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

    // Moves a "Next from" song, or a suggestion (now the user's pick), into "In your queue".
    mutating func promote(_ id: UUID) {
        if let i = remaining.firstIndex(where: { $0.id == id }) {
            upNext.append(remaining.remove(at: i))
        } else if let i = suggested.firstIndex(where: { $0.id == id }) {
            upNext.append(picked(suggested.remove(at: i)))
        }
    }

    mutating func removeQueued(_ id: UUID) {
        upNext.removeAll { $0.id == id }
    }

    // A song taken out of the queue, and where it was, so Undo can put it back.
    struct Removed {
        enum Place {
            case upNext
            case remaining
            case suggested
        }

        let item: Item
        let place: Place
        let index: Int
    }

    // "Move to top": first in "In your queue", from there, from "Next from" or from the suggestions.
    mutating func moveToTop(_ id: UUID) {
        if let i = upNext.firstIndex(where: { $0.id == id }) {
            upNext.insert(upNext.remove(at: i), at: 0)
        } else if let i = remaining.firstIndex(where: { $0.id == id }) {
            upNext.insert(remaining.remove(at: i), at: 0)
        } else if let i = suggested.firstIndex(where: { $0.id == id }) {
            upNext.insert(picked(suggested.remove(at: i)), at: 0)
        }
    }

    // "Remove from queue", from any of the lists.
    mutating func remove(_ id: UUID) -> Removed? {
        if let i = upNext.firstIndex(where: { $0.id == id }) {
            return Removed(item: upNext.remove(at: i), place: .upNext, index: i)
        }
        if let i = remaining.firstIndex(where: { $0.id == id }) {
            return Removed(item: remaining.remove(at: i), place: .remaining, index: i)
        }
        if let i = suggested.firstIndex(where: { $0.id == id }) {
            return Removed(item: suggested.remove(at: i), place: .suggested, index: i)
        }
        return nil
    }

    mutating func restore(_ removed: Removed) {
        switch removed.place {
        case .upNext:
            upNext.insert(removed.item, at: min(removed.index, upNext.count))
        case .remaining:
            remaining.insert(removed.item, at: min(removed.index, remaining.count))
        case .suggested:
            // Not if autoplay's songs were dropped since.
            guard autoplay, !keepsGoing else { return }
            suggested.insert(removed.item, at: min(removed.index, suggested.count))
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

    // Song radio for the song that's on: its songs become the list to continue from. Autoplay's
    // songs, found for the old list, are dropped.
    mutating func continueWith(_ tracks: [Track], name: String) {
        contextName = name
        contextSource = nil
        contextTracks = tracks
        remaining = tracks.map { Item(track: $0) }
        suggested = []
    }

    // Autoplay found songs like the one playing: they go last, after the user's songs and the rest
    // of the list. Songs already played (as far back as history goes), playing or queued are left
    // out. Nothing is added while autoplay is off or repeat keeps the queue going.
    mutating func addSuggestions(_ tracks: [Track]) {
        guard autoplay, !keepsGoing else { return }
        var seen = Set((history + upNext + remaining + suggested).map(\.track.id))
        if let nowPlaying { seen.insert(nowPlaying.track.id) }
        for track in tracks where seen.insert(track.id).inserted {
            suggested.append(Item(track: track, suggested: true))
        }
    }

    // Turning autoplay off drops its songs.
    mutating func setAutoplay(_ on: Bool) {
        autoplay = on
        if !on { suggested = [] }
    }

    // Once repeat keeps the queue going, autoplay's songs would never play: they're dropped.
    mutating func cycleRepeat() {
        repeatMode = switch repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        if keepsGoing { suggested = [] }
    }

    // The song that's on and what comes after it, to carry on from once the app has been closed.
    // Autoplay's songs are left out: it finds new ones.
    struct Saved: Codable {
        let nowPlaying: Track
        let upNext: [Track]
        let remaining: [Track]
        let contextName: String
        let contextSource: PlaySource?
        let contextTracks: [Track]
        let shuffle: Bool
    }

    var saved: Saved? {
        guard let nowPlaying else { return nil }
        return Saved(
            nowPlaying: nowPlaying.track,
            upNext: upNext.map(\.track),
            remaining: remaining.map(\.track),
            contextName: contextName,
            contextSource: contextSource,
            contextTracks: contextTracks,
            shuffle: shuffle
        )
    }

    init() {}

    init(_ saved: Saved) {
        // Stream links that came with the songs have run out by now; each song gets a new one.
        func renewed(_ track: Track) -> Track {
            var track = track
            track.streamURL = nil
            return track
        }
        nowPlaying = Item(track: renewed(saved.nowPlaying))
        upNext = saved.upNext.map { Item(track: renewed($0)) }
        remaining = saved.remaining.map { Item(track: renewed($0)) }
        contextName = saved.contextName
        contextSource = saved.contextSource
        contextTracks = saved.contextTracks.map(renewed)
        shuffle = saved.shuffle
    }

    // Everything, forgotten (on log out).
    mutating func clear() {
        self = PlayQueue()
    }

    // Autoplay has taken over: there's no list any more.
    private mutating func leaveList() {
        contextName = ""
        contextSource = nil
        contextTracks = []
        remaining = []
    }

    // A suggestion the user moved into their own queue.
    private func picked(_ item: Item) -> Item {
        var item = item
        item.suggested = false
        return item
    }

    private mutating func pushHistory() {
        guard let nowPlaying else { return }
        history.append(nowPlaying)
        if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
    }
}
