import AVFoundation
import Combine
import MediaPlayer
import Observation
import UIKit

// The app's one music player (rezo-web's PlayerProvider). Audio: the song's own stream link when
// the API gave one (top songs), otherwise GET /api/v1/tracks/stream, falling back to the 30-second
// preview if the stream fails. Stream links run out after about 12 hours, so a failing stream
// first gets a fresh link (at most twice). Listeners with hi-res on get the lossless FLAC: a song
// whose FLAC isn't made yet waits up to 45 seconds for it, then plays standard; a failing FLAC
// steps down to the standard link once, from the same spot. What plays next: PlayQueue. When it's
// nearly out: SimilarSongs. A suggested song that won't play at all is skipped; any other shows an
// error. It keeps playing in the background and shows on the lock screen and in Control Center,
// whose buttons control it.
@Observable
final class Player {
    // Shared, because widgets' buttons can start the app in the background, with no screen to own it.
    static let shared = Player()

    enum Status {
        case idle
        case loading
        case playing
        case paused
        case failed
    }

    private(set) var status = Status.idle
    // Every change is shown to autoplay, so it sees when the queue is nearly out.
    private(set) var queue = PlayQueue() {
        didSet { similar.prefetch(queue) }
    }
    // Shown instead of the artist when the song can't play.
    private(set) var error: String?
    // Playing Apple's 30-second preview because the full stream failed.
    private(set) var onPreview = false
    // What the full song is streaming at, as its stream link said (never the setting): standard or
    // hi-res. Nil on a preview, and until the audio is ready.
    private(set) var quality: AudioQuality?
    private(set) var elapsedSec = 0.0
    private(set) var durationSec = 0.0
    // Autoplay is asking for similar songs.
    private(set) var findingMore = false
    // Hi-res audio on or off, and only on Wi-Fi (the account menu has the switches).
    let hiRes = HiResSetting()

    // Short messages for the person listening ("That's the end of the list"); the app shows
    // them as toasts.
    @ObservationIgnored var onNotice: (String) -> Void = { _ in }
    // On while a widget's button is starting a song: it plays at 320 kbps if its hi-res file isn't
    // made yet, as iOS puts the app back to sleep if there's no music soon.
    @ObservationIgnored var startsQuickly = false

    var track: Track? { queue.nowPlaying?.track }
    var isPlaying: Bool { status == .playing }
    // 0–1 through the song.
    var progress: Double { durationSec > 0 ? min(elapsedSec / durationSec, 1) : 0 }

    private static let playFailed = "We couldn’t play this song."
    // Fresh stream links one song may ask for before falling back, so a file that's broken
    // partway can't keep asking.
    private static let maxRefreshes = 2
    // Suggested songs that won't play skipped in a row, at most.
    private static let maxSkips = 3
    // Whether to ask for hi-res at all. On after checking AVPlayer streams rezo-srv's FLAC links
    // (play, pause, seek). False sends quality=default for every song, whatever the setting says,
    // and hides the hi-res switches.
    static let hiResAllowed = true
    // How long a song waits for its hi-res file to be made before playing at 320 kbps, and how
    // often it asks the server meanwhile (it won't start making the same file twice).
    private static let hiResWait = Duration.seconds(45)
    private static let hiResRetry = Duration.seconds(5)

    @ObservationIgnored private let player = AVPlayer()
    // Autoplay's similar songs: asked for as soon as the queue is nearly out, and added to it.
    @ObservationIgnored private let similar = SimilarSongs()
    // Suggested songs skipped in a row because they wouldn't play.
    @ObservationIgnored private var skips = 0
    // Bumped by every start(); a slower, older start() gives up when it sees a newer one.
    @ObservationIgnored private var request = 0
    // Bumped whenever the user picks something, so a wait for autoplay's songs is dropped.
    @ObservationIgnored private var autoplayRequest = 0
    // True while a stream link is being fetched (the audio is stopped, but it isn't "paused").
    @ObservationIgnored private var fetching = false
    // The song whose full stream is loaded (nil on a preview), what it's streaming at, and how many
    // fresh links it has had.
    @ObservationIgnored private var stream: (amId: String, quality: AudioQuality, refreshes: Int)?
    // The preview to fall back to if the stream fails.
    @ObservationIgnored private var fallback: URL?
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var itemObservers: Set<AnyCancellable> = []
    @ObservationIgnored private var observers: Set<AnyCancellable> = []
    @ObservationIgnored private var timeObserver: Any?
    // The lock screen's cover, for the song whose image link it came from.
    @ObservationIgnored private var artwork: (image: String, picture: UIImage, art: MPMediaItemArtwork)?
    @ObservationIgnored private var artworkLoading: String?
    // The lock screen's moving covers (iOS 26 and later) for an album: MPMediaItemAnimatedArtworks
    // by their lock screen key, none when the album has none.
    @ObservationIgnored private var motion: (album: String, arts: [String: AnyObject])?
    @ObservationIgnored private var motionLoading: String?

    private init() {
        similar.onFound = { [weak self] tracks in self?.queue.addSuggestions(tracks) }
        similar.onFinding = { [weak self] on in self?.findingMore = on }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in self?.timeControlChanged(status) }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in self?.interrupted(note) }
            .store(in: &observers)
        RemoteCommands.install(for: self)
    }

    // MARK: - Controls

    // Plays `tracks[index]`, then the rest of the list. `name` says where it's playing from, and
    // `source` what that is, when it's an album, a playlist or an artist's top songs.
    // Tapping the song that's on pauses or resumes it.
    func play(_ tracks: [Track], at index: Int, from name: String, source: PlaySource? = nil) {
        guard tracks.indices.contains(index) else { return }
        if track?.id == tracks[index].id {
            toggle()
            return
        }
        // A new list: what autoplay found for the old one no longer fits.
        similar.reset()
        play(queue.play(from: tracks, at: index, name: name, source: source))
    }

    // How far into the song it is right now, read straight from the audio (smoother than
    // `elapsedSec`, for lyrics that follow along frame by frame).
    func currentTime() -> Double {
        let seconds = player.currentTime().seconds
        return seconds.isFinite && !fetching && player.currentItem != nil ? max(seconds, 0) : elapsedSec
    }

    func toggle() {
        switch status {
        case .playing: pause()
        case .loading: break
        case .idle, .paused, .failed: resume()
        }
    }

    func resume() {
        guard let track else { return }
        if status == .failed || player.currentItem == nil {
            // A song brought back by restoreLast() carries on from where it stopped.
            start(track, at: status == .paused ? elapsedSec : 0)
            return
        }
        activateSession()
        player.play()
    }

    // After the app was closed: brings back the last song and its queue, paused where it stopped
    // (a widget is still showing it). Does nothing when there's a song on already.
    func restoreLast() {
        guard track == nil, let last = SavedSession.load() else { return }
        queue = PlayQueue(last.queue)
        elapsedSec = last.elapsedSec
        durationSec = last.durationSec
        status = .paused
        updateNowPlaying()
    }

    // What restoreLast() will need. Nil with nothing on.
    var session: SavedSession? {
        queue.saved.map { SavedSession(queue: $0, elapsedSec: elapsedSec, durationSec: durationSec) }
    }

    func pause() {
        player.pause()
    }

    func next() {
        switch queue.advance() {
        case .play(let item): play(item)
        case .restart: restart()
        case .needsAutoplay: runAutoplay(atEnd: false)
        case .end: onNotice("That’s the end of the list")
        }
    }

    // The song finished: on to the next one. At the very end it goes back to the start of this
    // one, paused, so Play plays it again.
    private func songEnded() {
        // That was the list's last song.
        if queue.remaining.isEmpty, queue.repeatMode == .off, let source = queue.contextSource { Recents.finished(source) }
        // The sleep timer said "End of song": it stops here, back at the start of the song.
        if sleepTimer == .endOfSong {
            sleepTimer = nil
            player.pause()
            seek(to: 0)
            return
        }
        switch queue.advance() {
        case .play(let item): play(item)
        case .restart: restart()
        case .needsAutoplay: runAutoplay(atEnd: true)
        case .end: stopAtEnd()
        }
    }

    // Nothing more to play: back to the start of this song, paused, so Play plays it again.
    private func stopAtEnd() {
        player.pause()
        seek(to: 0)
    }

    func previous() {
        guard let step = queue.goBack(elapsedSec: elapsedSec) else { return }
        if step.restart {
            restart()
        } else {
            play(step.item)
        }
    }

    // MARK: - The queue

    // Tapping a song in "In your queue".
    func jump(toQueued id: UUID) {
        if let item = queue.jumpToQueued(id) { play(item) }
    }

    // Tapping a song in "Next from".
    func jump(toRemaining id: UUID) {
        if let item = queue.jumpToRemaining(id) { play(item) }
    }

    // Tapping a song in "Autoplay · similar songs".
    func jump(toSuggested id: UUID) {
        if let item = queue.jumpToSuggested(id) { play(item) }
    }

    // "Play next": first in the user's queue. With nothing playing, it just plays.
    func playNext(_ track: Track) {
        guard self.track != nil else {
            play([track], at: 0, from: "")
            return
        }
        queue.addNext(track)
        onNotice("Playing next")
    }

    // "Add to queue": last in the user's queue. With nothing playing, it just plays.
    func addToQueue(_ track: Track) {
        guard self.track != nil else {
            play([track], at: 0, from: "")
            return
        }
        queue.add(track)
        onNotice("Added to queue")
    }

    // A whole album or playlist with "Play next", in its own order. With nothing playing, it
    // plays from `name`.
    func playNext(_ tracks: [Track], from name: String, source: PlaySource? = nil) {
        guard let first = tracks.first else { return }
        guard track != nil else {
            startList(tracks, shuffled: false, from: name, source: source)
            return
        }
        if tracks.count == 1 { return playNext(first) }
        for track in tracks.reversed() { queue.addNext(track) }
        onNotice("Playing next")
    }

    // A whole album or playlist, last in the user's queue.
    func addToQueue(_ tracks: [Track], from name: String, source: PlaySource? = nil) {
        guard let first = tracks.first else { return }
        guard track != nil else {
            startList(tracks, shuffled: false, from: name, source: source)
            return
        }
        if tracks.count == 1 { return addToQueue(first) }
        for track in tracks { queue.add(track) }
        onNotice("Added to queue")
    }

    // Play or Shuffle from a menu: the list from its first song (or a random one, with shuffle
    // on), even if that song is the one playing.
    func startList(_ tracks: [Track], shuffled: Bool, from name: String, source: PlaySource? = nil) {
        guard !tracks.isEmpty else { return }
        queue.shuffle = shuffled
        let index = shuffled ? Int.random(in: tracks.indices) : 0
        similar.reset()
        play(queue.play(from: tracks, at: index, name: name, source: source))
    }

    // Song radio for the song that's on: it keeps playing, and `tracks` come after it (instead of
    // what autoplay found).
    func continueWith(_ tracks: [Track], from name: String) {
        guard !tracks.isEmpty else { return }
        autoplayRequest += 1
        similar.reset()
        queue.continueWith(tracks, name: name)
    }

    // A queue song's menu: Play now.
    func playNow(_ id: UUID) {
        if queue.upNext.contains(where: { $0.id == id }) {
            jump(toQueued: id)
        } else if queue.remaining.contains(where: { $0.id == id }) {
            jump(toRemaining: id)
        } else {
            jump(toSuggested: id)
        }
    }

    // A queue song's menu: Move to top (first in "In your queue").
    func moveToTop(_ id: UUID) {
        queue.moveToTop(id)
        onNotice("Moved to the top")
    }

    // A queue song's menu: Remove from queue. Gives back what puts it where it was (for Undo).
    func removeFromQueue(_ id: UUID) -> (() -> Void)? {
        guard let removed = queue.remove(id) else { return nil }
        return { [weak self] in self?.queue.restore(removed) }
    }

    // MARK: - Sleep timer

    // When the music stops by itself: after a while, or at the end of the song that's on.
    enum SleepTimer: String, CaseIterable, Identifiable {
        case minutes15 = "15 minutes"
        case minutes30 = "30 minutes"
        case hour = "1 hour"
        case endOfSong = "End of song"

        var id: String { rawValue }

        var seconds: Double? {
            switch self {
            case .minutes15: 15 * 60
            case .minutes30: 30 * 60
            case .hour: 60 * 60
            case .endOfSong: nil
            }
        }
    }

    private(set) var sleepTimer: SleepTimer?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?

    // Sets the timer (or turns it off, with nil). Picking a new time starts it again.
    func setSleepTimer(_ timer: SleepTimer?) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimer = timer
        guard let timer else {
            onNotice("Sleep timer off")
            return
        }
        guard let seconds = timer.seconds else {
            onNotice("Music stops after this song")
            return
        }
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.sleepTask = nil
            self.sleepTimer = nil
            self.pause()
        }
        onNotice("Music stops in \(timer.rawValue)")
    }

    func promote(_ id: UUID) { queue.promote(id) }
    func removeQueued(_ id: UUID) { queue.removeQueued(id) }
    func moveQueued(from source: IndexSet, to destination: Int) { queue.moveQueued(from: source, to: destination) }
    func clearQueued() { queue.clearQueued() }
    func toggleShuffle() { queue.shuffle.toggle() }

    // Repeat keeps the queue going: autoplay stops, and asks again once repeat is off.
    func cycleRepeat() {
        queue.cycleRepeat()
        if queue.keepsGoing { similar.reset() }
    }

    func setAutoplay(_ on: Bool) {
        if !on { similar.reset() }
        queue.setAutoplay(on)
    }

    private func play(_ item: PlayQueue.Item) {
        autoplayRequest += 1
        if !item.suggested, Recents.played(item.track, in: queue) {
            WidgetBridge.shared.recentsChanged()
        }
        start(item.track)
    }

    // The current song from the top.
    private func restart() {
        guard let track else { return }
        if player.currentItem == nil || status == .failed {
            start(track)
            return
        }
        seek(to: 0)
        resume()
    }

    // The queue ran out with no similar songs in it yet (the answer was slow, or empty): wait for
    // them, then carry on. Songs the user queues meanwhile still play first. `atEnd`: the song
    // finished (rather than Next being pressed).
    private func runAutoplay(atEnd: Bool) {
        autoplayRequest += 1
        let request = autoplayRequest
        Task {
            await similar.fill(queue)
            guard request == autoplayRequest else { return }
            switch queue.advance() {
            case .play(let item): play(item)
            case .restart: restart()
            case .needsAutoplay, .end:
                onNotice("That’s the end of the list")
                if atEnd { stopAtEnd() }
            }
        }
    }

    func seek(to seconds: Double) {
        let target = max(0, durationSec > 0 ? min(seconds, durationSec) : seconds)
        elapsedSec = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    // Stops and forgets everything (on log out).
    func stop() {
        request += 1
        autoplayRequest += 1
        similar.reset()
        skips = 0
        fetching = false
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimer = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        itemObservers.removeAll()
        queue.clear()
        status = .idle
        error = nil
        onPreview = false
        quality = nil
        // The next account has its own setting.
        hiRes.reset()
        elapsedSec = 0
        durationSec = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Loading

    // Loads and plays `track`, from the start unless told otherwise.
    private func start(_ track: Track, at seconds: Double = 0) {
        request += 1
        let request = request
        player.pause()
        player.replaceCurrentItem(with: nil)
        itemObservers.removeAll()
        stream = nil
        fallback = nil
        error = nil
        onPreview = false
        quality = nil
        elapsedSec = seconds
        durationSec = track.durationSec ?? 0
        status = .loading
        fetching = true
        updateNowPlaying()

        Task {
            let wanted = await qualityToAsk()
            guard request == self.request else { return }
            var link: StreamLink?
            if wanted == .hiRes {
                link = await hiResLink(for: track.id, request: request)
                    ?? track.streamURL.map { StreamLink(url: $0, quality: .standard) }
            } else if let inline = track.streamURL {
                // The link that came with the song is the standard one: no need to ask.
                link = StreamLink(url: inline, quality: .standard)
            } else {
                link = try? await API.streamURL(for: track.id, quality: .standard)
            }
            guard request == self.request else { return }
            fetching = false
            if let link {
                stream = (track.id, link.quality, 0)
                fallback = track.previewURL
                load(link.url, quality: link.quality, at: seconds)
            } else if let preview = track.previewURL {
                onPreview = true
                load(preview, quality: nil, at: 0)
            } else {
                fail()
            }
        }
    }

    // The song's hi-res link. Before a song's FLAC is ready the server answers with the standard
    // link (and starts making the FLAC, in about 15–30 seconds), so this asks again every few
    // seconds until the FLAC is ready, for up to `hiResWait`; then it settles for the standard
    // link. It stops waiting if a request fails, and gives nil when a newer song took over.
    private func hiResLink(for amId: String, request: Int) async -> StreamLink? {
        let clock = ContinuousClock()
        let deadline = clock.now + (startsQuickly ? .zero : Self.hiResWait)
        var standard: StreamLink?
        while true {
            guard let link = try? await API.streamURL(for: amId, quality: .hiRes) else { return standard }
            guard request == self.request else { return nil }
            if link.quality == .hiRes { return link }
            standard = link
            guard clock.now + Self.hiResRetry < deadline else { return standard }
            try? await Task.sleep(for: Self.hiResRetry)
            guard request == self.request else { return nil }
        }
    }

    // The quality to ask the server for: what the hi-res switches say (when hi-res is allowed at
    // all), standard otherwise, including when the setting can't be looked up.
    private func qualityToAsk() async -> AudioQuality {
        guard Self.hiResAllowed else { return .standard }
        return await hiRes.qualityToAsk()
    }

    // `quality`: what the link streams at, shown once its audio is ready (nil for a preview).
    private func load(_ url: URL, quality: AudioQuality?, at seconds: Double) {
        let item = AVPlayerItem(url: url)
        itemObservers.removeAll()
        self.quality = nil
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                switch status {
                case .readyToPlay: self?.quality = quality
                case .failed: self?.streamFailed()
                default: break
                }
            }
            .store(in: &itemObservers)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.streamFailed() }
            .store(in: &itemObservers)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.songEnded() }
            .store(in: &itemObservers)

        player.replaceCurrentItem(with: item)
        if seconds > 0 {
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
        activateSession()
        player.play()
    }

    // The audio can't play: carry on from the same spot with the standard link (once, for a hi-res
    // stream) or a fresh standard link (at most twice), else try the preview, else say so. Hi-res is
    // never asked for again here, so a broken FLAC can't keep asking.
    private func streamFailed() {
        // One failure can be reported twice; handle it once.
        itemObservers.removeAll()
        quality = nil
        guard var current = stream else {
            usePreviewOrFail()
            return
        }
        let fresh: Bool
        if current.quality == .hiRes {
            current.quality = .standard
            fresh = false
        } else if current.refreshes < Self.maxRefreshes {
            current.refreshes += 1
            fresh = true
        } else {
            usePreviewOrFail()
            return
        }
        stream = current
        let at = elapsedSec
        let request = request
        status = .loading
        fetching = true
        Task {
            do {
                let link = try await API.streamURL(for: current.amId, quality: .standard, fresh: fresh)
                guard request == self.request else { return }
                fetching = false
                load(link.url, quality: link.quality, at: at)
            } catch {
                guard request == self.request else { return }
                fetching = false
                usePreviewOrFail()
            }
        }
    }

    private func usePreviewOrFail() {
        stream = nil
        guard let preview = fallback else {
            fail()
            return
        }
        fallback = nil
        onPreview = true
        load(preview, quality: nil, at: 0)
    }

    private func fail() {
        player.pause()
        status = .failed
        error = Self.playFailed
        updateNowPlaying()
        // A suggested song that won't play at all is skipped (a few in a row at most); any other
        // stays on, showing the error.
        if queue.nowPlaying?.suggested == true, queue.repeatMode != .one, skips < Self.maxSkips {
            skips += 1
            next()
        }
    }

    // Music keeps playing with the screen locked, and stops other apps' audio.
    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? session.setActive(true)
    }

    // MARK: - Following the audio

    private func tick(_ time: CMTime) {
        // With nothing loaded there's no time to follow (restoreLast() has set where it stopped).
        if time.seconds.isFinite, !fetching, player.currentItem != nil {
            elapsedSec = max(time.seconds, 0)
        }
        if let length = player.currentItem?.duration.seconds, length.isFinite, length > 0, abs(length - durationSec) > 0.5 {
            durationSec = length
            updateNowPlaying()
        }
    }

    private func timeControlChanged(_ value: AVPlayer.TimeControlStatus) {
        guard track != nil, status != .failed else { return }
        switch value {
        case .playing:
            status = .playing
            skips = 0
        case .waitingToPlayAtSpecifiedRate: status = .loading
        case .paused: if !fetching { status = .paused }
        @unknown default: break
        }
        updateNowPlaying()
    }

    // A phone call or an alarm pauses the music; it picks up again afterwards if it was playing.
    private func interrupted(_ note: Notification) {
        guard let info = note.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType)
        else { return }
        switch type {
        case .began:
            resumeAfterInterruption = status == .playing || status == .loading
        case .ended:
            let rawOptions = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if resumeAfterInterruption, AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume) {
                resume()
            }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    // MARK: - Lock screen

    private func updateNowPlaying() {
        WidgetBridge.shared.playerChanged()
        guard let track else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsedSec,
            MPNowPlayingInfoPropertyPlaybackRate: status == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if durationSec > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = durationSec
        }
        if let artwork, artwork.image == track.image {
            info[MPMediaItemPropertyArtwork] = artwork.art
        } else {
            loadArtwork(for: track)
        }
        if #available(iOS 26, *) {
            for (key, moving) in lockScreenMotion(for: track) {
                info[key] = moving
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(for track: Track) {
        let image = track.image
        guard artworkLoading != image, let url = Artwork.url(image, pixels: Self.lockScreenPixels) else { return }
        artworkLoading = image
        Task {
            defer { if artworkLoading == image { artworkLoading = nil } }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let picture = UIImage(data: data)
            else { return }
            artwork = (image, picture, Self.lockScreenArtwork(picture))
            if self.track?.image == image { updateNowPlaying() }
        }
    }

    // The song's album's moving covers in the shapes this lock screen shows, once it's known which
    // it has; until then, starts finding out (and the lock screen shows the still).
    @available(iOS 26, *)
    private func lockScreenMotion(for track: Track) -> [String: AnyObject] {
        guard let album = track.albumId, !LockScreenMotion.shapes.isEmpty else { return [:] }
        if let motion, motion.album == album { return motion.arts }
        loadMotion(album: album, cover: track.image)
        return [:]
    }

    @available(iOS 26, *)
    private func loadMotion(album: String, cover image: String) {
        guard motionLoading != album else { return }
        motionLoading = album
        Task {
            defer { if motionLoading == album { motionLoading = nil } }
            // A failed look-up (or cover download) is tried again at the next play, pause or skip.
            guard let covers = await AlbumMotion.covers(forAlbum: album),
                  let picture = await coverPicture(image)
            else { return }
            var arts: [String: AnyObject] = [:]
            for shape in LockScreenMotion.shapes {
                guard let stream = shape == .tall ? covers.tall : covers.square,
                      let still = await LockScreenMotion.still(album: album, shape: shape, cover: picture)
                else { continue }
                arts[shape.key] = LockScreenMotion.artwork(album: album, shape: shape, stream: stream, still: still)
            }
            motion = (album, arts)
            if self.track?.albumId == album { updateNowPlaying() }
        }
    }

    // The album cover at the lock screen's size: the one already loaded for the lock screen, else
    // downloaded now.
    private func coverPicture(_ image: String) async -> UIImage? {
        if let artwork, artwork.image == image { return artwork.picture }
        guard let url = Artwork.url(image, pixels: Self.lockScreenPixels),
              let (data, _) = try? await URLSession.shared.data(from: url)
        else { return nil }
        return UIImage(data: data)
    }

    // The lock screen's cover size: it fills the screen's width (1320 pixels on the largest
    // iPhones), and the tall moving cover's still is cut from it (1200 by 1600). The same size as
    // Now Playing's, so it's often loaded already.
    private static let lockScreenPixels = 1600

    // Made outside the main actor: the lock screen asks for the image from a background thread.
    nonisolated private static func lockScreenArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}

// The lock screen's, Control Center's and headphones' buttons.
private enum RemoteCommands {
    static func install(for player: Player) {
        let center = MPRemoteCommandCenter.shared()
        handle(center.playCommand) { [weak player] in player?.resume() }
        handle(center.pauseCommand) { [weak player] in player?.pause() }
        handle(center.togglePlayPauseCommand) { [weak player] in player?.toggle() }
        handle(center.nextTrackCommand) { [weak player] in player?.next() }
        handle(center.previousTrackCommand) { [weak player] in player?.previous() }
        center.changePlaybackPositionCommand.isEnabled = true
        handleSeek(center.changePlaybackPositionCommand) { [weak player] seconds in player?.seek(to: seconds) }
    }

    // iOS may call these from any thread, so they hop to the main actor to act.
    nonisolated private static func handle(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable () -> Void) {
        command.isEnabled = true
        command.addTarget { _ in
            Task { @MainActor in action() }
            return .success
        }
    }

    nonisolated private static func handleSeek(
        _ command: MPChangePlaybackPositionCommand,
        _ action: @escaping @MainActor @Sendable (Double) -> Void
    ) {
        command.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let seconds = event.positionTime
            Task { @MainActor in action(seconds) }
            return .success
        }
    }
}
