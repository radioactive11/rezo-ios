import Foundation

// Autoplay (rezo-web's lib/player/autoplay.ts): the music keeps going with songs similar to the one
// playing (GET /api/v1/tracks/similar). As soon as the queue is nearly out (2 or fewer songs after
// the current one), it asks, and the songs that come back go straight into the queue, after the
// user's songs and the rest of the list. The first ask about a song can take ~20 s while the server
// builds its list (and may come back short, even empty), so asking this early hides the wait.
final class SimilarSongs {
    // Ask once the queue has this many songs (or fewer) after the current one.
    private static let askWhenLeft = 2
    // The answer leaves out what's queued and this many songs played lately; at most this many ids.
    private static let recentExcluded = 20
    private static let maxExcluded = 50
    // A song whose answer comes back empty (or fails) gets one more ask, when the queue runs out.
    // After that it isn't asked about again until the user starts a new list.
    private static let maxAsks = 2
    // Songs remembered as having come back empty.
    private static let missesKept = 200

    // Songs came back: add them to the queue.
    var onFound: ([Track]) -> Void = { _ in }
    // A request started (true) or ended (false).
    var onFinding: (Bool) -> Void = { _ in }

    // The one request in flight: the song it's about, and its number (each ask gets the next one).
    private var pending: (seed: String, number: Int, task: Task<Void, Never>)?
    private var asks = 0
    // The queue place it last asked about, so it asks once per song, not on every queue change.
    private var askedFor: UUID?
    // Songs whose answer came back empty or failed, and how many times.
    private var misses: [String: Int] = [:]

    // The queue changed (a new song, a song removed…): if it's nearly out, ask about the song
    // playing, once per song.
    func prefetch(_ queue: PlayQueue) {
        guard let now = queue.nowPlaying,
              queue.autoplay,
              !queue.keepsGoing,
              queue.songsLeft <= Self.askWhenLeft,
              askedFor != now.id
        else { return }
        askedFor = now.id
        ask(about: now.track.id, excluding: Self.excluded(queue))
    }

    // The queue ran out with no suggestions in it: waits for the request in flight, else asks about
    // the last song (its one retry, if it came back empty before). Whatever it finds is added before
    // this returns.
    func fill(_ queue: PlayQueue) async {
        guard let last = queue.nowPlaying, queue.autoplay else { return }
        let task = pending?.task ?? ask(about: last.track.id, excluding: Self.excluded(queue))
        await task?.value
    }

    // Stop and forget (a new list, autoplay turned off, repeat turned on, sign out).
    func reset() {
        pending?.task.cancel()
        pending = nil
        askedFor = nil
        misses = [:]
        onFinding(false)
    }

    // One request at a time: asking about the song already in flight gives back that request;
    // asking about another drops the old one (the server finishes building that song's list
    // anyway). Nil when this song has had all its asks.
    @discardableResult
    private func ask(about seed: String, excluding exclude: [String]) -> Task<Void, Never>? {
        if let pending, pending.seed == seed { return pending.task }
        if misses[seed, default: 0] >= Self.maxAsks { return nil }
        pending?.task.cancel()

        asks += 1
        let number = asks
        let task = Task { [weak self] in
            let result: Result<[Track], Error>
            do {
                result = .success(try await API.similarSongs(to: seed, excluding: exclude))
            } catch {
                result = .failure(error)
            }
            guard let self else { return }
            // Dropped for another song (or a reset): not a miss, and nothing to add.
            if !Task.isCancelled {
                switch result {
                case .success(let songs) where songs.isEmpty:
                    miss(seed)
                case .success(let songs):
                    misses[seed] = nil
                    onFound(songs)
                case .failure(let error):
                    // An unknown song (404) won't become known: don't ask about it again.
                    miss(seed, times: (error as? APIError)?.status == 404 ? Self.maxAsks : 1)
                }
            }
            if pending?.number == number {
                pending = nil
                onFinding(false)
            }
        }
        pending = (seed, number, task)
        onFinding(true)
        return task
    }

    private func miss(_ seed: String, times: Int = 1) {
        misses[seed, default: 0] += times
        if misses.count > Self.missesKept, let any = misses.keys.first(where: { $0 != seed }) {
            misses[any] = nil
        }
    }

    // Apple ids the answer should leave out: songs still queued (suggestions included), then the
    // last ~20 played.
    private static func excluded(_ queue: PlayQueue) -> [String] {
        let items = queue.upNext + queue.remaining + queue.suggested + queue.history.suffix(recentExcluded).reversed()
        var seen = Set<String>()
        return Array(items.map(\.track.id).filter { seen.insert($0).inserted }.prefix(maxExcluded))
    }
}

extension API {
    // Up to 8 songs like `amId` (GET /api/v1/tracks/similar), never the song itself, and none of
    // `exclude`. A different mix each call. The first call about a song can take ~20 s, which the
    // request's usual 60-second wait covers.
    static func similarSongs(to amId: String, excluding exclude: [String] = []) async throws -> [Track] {
        var query = [URLQueryItem(name: "am_id", value: amId)]
        if !exclude.isEmpty {
            query.append(URLQueryItem(name: "exclude", value: exclude.joined(separator: ",")))
        }
        let songs: [SongResult]? = try await get("/api/v1/tracks/similar", query: query)
        return (songs ?? []).map(Track.init)
    }
}
