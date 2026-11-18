import AVFoundation
import Combine
import SwiftUI

// An album's motion artwork: a short, muted, looping video (HLS) over its cover. It stays invisible
// until its first frame is ready, then fades in, so a slow or failed load just shows the cover.
// `playing` pauses and resumes it (Now Playing follows the music). `mixesWithOthers` is for
// screens with no Rezo music (the login screen): it switches the app's audio to a mode that lets
// other apps' music carry on. Elsewhere it must stay off, or it would stop Rezo's own music.
struct MotionArtwork: UIViewRepresentable {
    let url: URL
    var playing = true
    var mixesWithOthers = false

    func makeUIView(context: Context) -> LoopingVideoView {
        if mixesWithOthers {
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
        }
        return LoopingVideoView(url: url)
    }

    func updateUIView(_ view: LoopingVideoView, context: Context) {
        view.setPlaying(playing)
    }

    static func dismantleUIView(_ view: LoopingVideoView, coordinator: ()) {
        view.stop()
    }
}

final class LoopingVideoView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private let player: AVPlayer
    private var observers: Set<AnyCancellable> = []

    init(url: URL) {
        player = AVPlayer(url: url)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        // Nothing to see in the background, so it stops there.
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        super.init(frame: .zero)

        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.opacity = 0

        playerLayer.publisher(for: \.isReadyForDisplay)
            .filter { $0 }
            .first()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.fadeIn() }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.player.seek(to: .zero)
                self?.player.play()
            }
            .store(in: &observers)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func setPlaying(_ playing: Bool) {
        if playing { player.play() } else { player.pause() }
    }

    func stop() {
        player.pause()
        observers.removeAll()
    }

    private func fadeIn() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.6
        playerLayer.add(fade, forKey: "fade")
        playerLayer.opacity = 1
    }
}

// Albums' moving covers, looked up once per album per session (rezo-web's useAlbum).
enum AlbumMotion {
    // HLS links: the square cover, and the tall (3:4) one made for the lock screen.
    struct Covers: Sendable {
        let square: URL?
        let tall: URL?
    }

    private static var cache: [String: Covers] = [:]

    // The album's square moving cover, or nil when it has none.
    static func url(forAlbum id: String) async -> URL? {
        await covers(forAlbum: id)?.square
    }

    // GET /api/v1/albums?am_id=… → its anim_image and anim_image_tall; nil when the look-up failed
    // (which isn't remembered, so it's tried again next time).
    static func covers(forAlbum id: String) async -> Covers? {
        if let known = cache[id] { return known }
        let album: AlbumDetails? = try? await API.get("/api/v1/albums", query: [URLQueryItem(name: "am_id", value: id)])
        guard let album else { return nil }
        let link = { (text: String?) in text.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
        let found = Covers(square: link(album.animImage), tall: link(album.animImageTall))
        cache[id] = found
        return found
    }
}

nonisolated private struct AlbumDetails: Decodable {
    let animImage: String?
    let animImageTall: String?
}
