import UIKit
import WidgetKit

// Tells the widgets what they show: writes it where they can read it (SharedStore), then asks iOS to
// draw them again. The player calls in on every change; only changes a widget would show go out.
// (iOS limits how often widgets redraw, but not while the app is open or playing music.)
@MainActor
final class WidgetBridge {
    static let shared = WidgetBridge()

    // What the widgets have now.
    private var shown: NowPlayingState? = SharedStore.read(.nowPlaying)
    private var waiting: Task<Void, Never>?
    // The song the Lyric widget's words are being looked up for.
    private var lyricLoading: String?
    // Keeps that widget in step with the song.
    private var lyricFollowing: Task<Void, Never>?

    // Changes come in bursts (a new song stops, loads, then plays), so wait for one to settle.
    private static let settle = Duration.milliseconds(300)
    // How long a new song's cover may hold up its widget.
    private static let coverWait = Duration.seconds(3)

    private init() {
        let center = NotificationCenter.default
        // Closed while playing: nothing will tell the widgets later that the music stopped.
        center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WidgetBridge.shared.appWillClose() }
        }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Player.shared.session?.save() }
        }
        // A Lyric widget added since the song started has no line yet.
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                WidgetBridge.shared.updateLyric()
            }
        }
    }

    // MARK: - What's playing

    // Called by the player on every change.
    func playerChanged() {
        guard waiting == nil else { return }
        waiting = Task {
            // Pausing in the background lets iOS stop the app within moments: ask it to wait for this.
            let task = UIApplication.shared.beginBackgroundTask()
            try? await Task.sleep(for: Self.settle)
            waiting = nil
            await publish()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    // Writes the player's state out, if the widgets show something else.
    func publish() async {
        guard let state = current else { return }
        if state.songId != shown?.songId { await fetchCover(state.image) }
        // The player may have moved on meanwhile.
        guard let latest = current, !latest.looksLike(shown) else { return }
        shown = latest
        SharedStore.write(latest, to: .nowPlaying)
        Player.shared.session?.save()
        reload(.nowPlaying)
        updateLyric()
    }

    private var current: NowPlayingState? {
        let player = Player.shared
        guard let track = player.track else { return nil }
        return NowPlayingState(
            songId: track.id,
            title: track.title,
            artist: track.artist,
            image: track.image,
            isPlaying: player.status == .playing || player.status == .loading,
            isMoving: player.status == .playing,
            elapsedSec: player.currentTime(),
            durationSec: player.durationSec,
            savedAt: .now
        )
    }

    private func appWillClose() {
        lyricFollowing?.cancel()
        guard let state = current else { return }
        Player.shared.session?.save()
        SharedStore.write(state.stopped(at: state.elapsedSec, on: .now), to: .nowPlaying)
        reload(.nowPlaying)
        reload(.lyric)
    }

    // Puts the cover where the widgets look for it, so they don't show the song without one.
    private func fetchCover(_ image: String) async {
        guard let url = Artwork.url(image, pixels: CoverStore.largePixels) else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await CoverStore.file(for: url) }
            group.addTask { try? await Task.sleep(for: Self.coverWait) }
            await group.next()
            group.cancelAll()
        }
    }

    // MARK: - The lyric

    // The words of the song that's on, following it. Only looked up when there's a Lyric widget to
    // show them.
    func updateLyric() {
        guard let track = Player.shared.track, lyricLoading != track.id else { return }
        let saved: LyricLineState? = SharedStore.read(.lyric)
        let last = saved?.songId == track.id ? saved : nil
        // Without words, look again: the connection may have failed. (If the song has none, or they
        // have no times, the loader remembers.)
        if last?.lines != nil {
            followLyric()
            return
        }
        lyricFollowing?.cancel()
        lyricLoading = track.id
        Task {
            defer { if lyricLoading == track.id { lyricLoading = nil } }
            guard await hasLyricWidget() else { return }
            // If they take a while, the last song's words shouldn't carry on meanwhile.
            let slow = Task {
                try await Task.sleep(for: .seconds(1.5))
                reload(.lyric)
            }
            let lyrics = await LyricsLoader.load(track.id)
            slow.cancel()
            guard Player.shared.track?.id == track.id else { return }
            var new = LyricLineState(songId: track.id, title: track.title, artist: track.artist, image: track.image, line: nil)
            if case .ready(let lines) = lyrics {
                new = LyricLineState(
                    songId: track.id, title: track.title, artist: track.artist, image: track.image,
                    line: last?.line ?? WidgetLine.pick(from: lines), lines: WidgetLine.timed(lines)
                )
            }
            SharedStore.write(new, to: .lyric)
            followLyric()
        }
    }

    // The widget only plans a few lines ahead (LyricSchedule), so while the song plays it's asked to
    // plan again before those run out; and at once when the song is paused, skipped or moved.
    private func followLyric() {
        lyricFollowing?.cancel()
        lyricFollowing = Task {
            while await hasLyricWidget(), !Task.isCancelled, let state = current {
                // With the time as it is this moment, which is what its lines go by.
                SharedStore.write(state, to: .nowPlaying)
                reload(.lyric)
                guard state.runs, let lyric: LyricLineState = SharedStore.read(.lyric), lyric.songId == state.songId,
                      let lines = lyric.lines,
                      let refresh = LyricSchedule.plan(lines, song: state, from: .now).refresh
                else { return }
                try? await Task.sleep(for: .seconds(max(refresh.timeIntervalSinceNow, 2)))
            }
        }
    }

    private func hasLyricWidget() async -> Bool {
        let installed = (try? await WidgetCenter.shared.currentConfigurations()) ?? []
        return installed.contains { $0.kind == WidgetKind.lyric.rawValue }
    }

    // MARK: - The rest

    // Jump back in has something new to show.
    func recentsChanged() {
        reload(.jumpBackIn)
    }

    // Who you follow, for New release.
    func followsChanged(_ artists: [Artist]) {
        let follows = artists.map { FollowedArtist(id: $0.amId, name: $0.title, image: $0.image) }
        let before: [FollowedArtist] = SharedStore.read(.following) ?? []
        guard follows != before else { return }
        SharedStore.write(follows, to: .following)
        // The order doesn't matter to it.
        if Set(follows) != Set(before) { reload(.newRelease) }
    }

    // Logged out: the widgets forget this account.
    func signedOut() {
        waiting?.cancel()
        waiting = nil
        lyricFollowing?.cancel()
        shown = nil
        for file in [SharedStore.File.nowPlaying, .lyric, .recents, .following, .releases] {
            SharedStore.remove(file)
        }
        SavedSession.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func reload(_ kind: WidgetKind) {
        WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
    }
}

nonisolated enum WidgetLine {
    // The lines with their times. Nil if they all have the same one (words without timing).
    static func timed(_ lines: [LyricLine]) -> [TimedLine]? {
        let timed = lines.map {
            TimedLine(text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), start: $0.startMs / 1000, end: $0.endMs / 1000)
        }
        .sorted { $0.start < $1.start }
        guard let first = timed.first, let last = timed.last, last.start > first.start else { return nil }
        return timed
    }

    // Any one line that reads well on its own and fits.
    static func pick(from lines: [LyricLine]) -> String? {
        let texts = lines.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Not a few syllables ("Oh, oh"), not a paragraph, not a backing vocal in brackets.
        let good = texts.filter { (14...64).contains($0.count) && !$0.hasPrefix("(") && $0.split(separator: " ").count > 2 }
        return good.randomElement() ?? texts.filter { !$0.isEmpty && $0.count <= 90 }.randomElement()
    }
}
