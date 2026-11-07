import AVFoundation
import Combine
import SwiftUI

// A cover, filled with the album's main colour while it loads.
struct CoverImage: View {
    let record: FeaturedRecord
    // How many pixels wide to fetch it.
    let pixels: Int

    var body: some View {
        AsyncImage(url: record.artURL(pixels: pixels)) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            record.color
        }
    }
}

// The centre cover. It slowly pushes in under a drifting light (the design's stand-in for motion
// artwork), and the album's motion artwork fades in over it once the video starts. With Reduce
// Motion on, it's just the still cover. Same as rezo-web's LiveCover.
struct LiveCover: View {
    let record: FeaturedRecord
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var lightDrifting = false

    var body: some View {
        let pixels = Int(size * displayScale)
        // Each layer is pinned to the cover's size: the light is bigger than the cover, and in a
        // stack it would make the video fill (and crop to) that bigger area.
        Group {
            if reduceMotion {
                CoverImage(record: record, pixels: pixels)
                    .frame(width: size, height: size)
            } else {
                CoverImage(record: record, pixels: pixels)
                    .frame(width: size, height: size)
                    .keyframeAnimator(initialValue: Push(), repeating: true) { cover, push in
                        cover
                            .scaleEffect(push.scale)
                            .offset(x: push.x * size, y: push.y * size)
                    } keyframes: { _ in
                        // The design's 14s push (scale 1.03 → 1.12 → 1.07), then the same in reverse.
                        KeyframeTrack(\.scale) {
                            CubicKeyframe(1.12, duration: 7)
                            CubicKeyframe(1.07, duration: 7)
                            CubicKeyframe(1.12, duration: 7)
                            CubicKeyframe(1.03, duration: 7)
                        }
                        KeyframeTrack(\.x) {
                            CubicKeyframe(-0.02, duration: 7)
                            CubicKeyframe(0.018, duration: 7)
                            CubicKeyframe(-0.02, duration: 7)
                            CubicKeyframe(0, duration: 7)
                        }
                        KeyframeTrack(\.y) {
                            CubicKeyframe(-0.015, duration: 7)
                            CubicKeyframe(-0.026, duration: 7)
                            CubicKeyframe(-0.015, duration: 7)
                            CubicKeyframe(0, duration: 7)
                        }
                    }
                    .overlay { light }
                    .overlay {
                        if let url = record.motionURL {
                            MotionArtwork(url: url)
                                .frame(width: size, height: size)
                        }
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 8))
    }

    // A soft light drifting from the bottom-right corner to the top-left and back.
    private var light: some View {
        RadialGradient(
            colors: [.white.opacity(0.35), .clear],
            center: .center,
            startRadius: 0,
            endRadius: size * 0.7
        )
        .frame(width: size * 2.2, height: size * 2.2)
        .offset(
            x: (lightDrifting ? -0.6 : 0.6) * size,
            y: (lightDrifting ? -0.6 : 0.6) * size
        )
        .blendMode(.softLight)
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
                lightDrifting = true
            }
        }
    }
}

// Where the push is: how much bigger, and how far it has drifted (as a share of the cover's size).
private struct Push {
    var scale = 1.03
    var x = 0.0
    var y = 0.0
}

// The album's motion artwork: a short, muted, looping video over the cover. It stays invisible
// until its first frame is ready, then fades in, so a slow or failed load just shows the cover.
private struct MotionArtwork: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> LoopingVideoView {
        LoopingVideoView(url: url)
    }

    func updateUIView(_ view: LoopingVideoView, context: Context) {}

    static func dismantleUIView(_ view: LoopingVideoView, coordinator: ()) {
        view.stop()
    }
}

private final class LoopingVideoView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }

    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    private let player: AVPlayer
    private var observers: Set<AnyCancellable> = []

    init(url: URL) {
        // "Ambient" mixes with other apps' audio, so this silent video never stops music that's
        // already playing.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)

        player = AVPlayer(url: url)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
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

        player.play()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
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
