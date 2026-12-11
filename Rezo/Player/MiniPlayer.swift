import SwiftUI

// The mini player (iOS handoff 31c "Vinyl"), just above the tab bar once something plays. The cover
// is a spinning vinyl disc that stops on pause; the glass behind is tinted with the record's
// colours; then the title over the artist, and previous / play-pause in a progress ring / next.
// Tapping it (or swiping it up) opens Now Playing; a long press opens its menu. `compact` while the
// tab bar is shrunk: it shares the bar's row, so just the disc, the title and play/pause stay.
struct MiniPlayer: View {
    let compact: Bool
    let openFull: () -> Void

    @Environment(Player.self) private var player

    var body: some View {
        if let track = player.track {
            ZStack {
                // Tapping, swiping up and the long-press menu live on an empty layer under the bar's
                // contents, which let touches through to it (all but the buttons). With the menu on
                // the contents themselves, they moved a frame behind the bar as it shrank or grew
                // (seen on the iPhone, 2026-12-03).
                Color.clear
                    .contentShape(.capsule)
                    .onTapGesture {
                        Haptics.tap()
                        openFull()
                    }
                    // Swiping it up opens Now Playing too.
                    .gesture(
                        DragGesture(minimumDistance: 12).onEnded { drag in
                            guard drag.translation.height < -24, abs(drag.translation.height) > abs(drag.translation.width) else { return }
                            Haptics.tap()
                            openFull()
                        }
                    )
                    .itemMenu(.nowPlaying(track))

                // Sized from the height iOS gives the bar in the same pass that lays it out, so the
                // disc and text move in the same frame as the bar when it shrinks or grows. (Saving
                // the measured height and redrawing afterwards left them a frame behind.)
                GeometryReader { proxy in
                    content(track, height: max(proxy.size.height, 1))
                }
            }
            .foregroundStyle(.white)
            .background { TintedGlass(track: track) }
            .animation(.rezo(0.44), value: compact)
            .animation(.rezo(0.38), value: track.id)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            // VoiceOver reads the bar as one element, with its controls as actions.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityDescription(track))
            .accessibilityAction(.default, openFull)
            .accessibilityAction(named: player.isPlaying ? "Pause" : "Play") { player.toggle() }
            .accessibilityAction(named: "Next") { player.next() }
            .accessibilityAction(named: "Previous") { player.previous() }
            .accessibilityAction(named: "Open player", openFull)
        }
    }

    // Everything keeps the design's proportions of the bar's height (62pt tall, or 50pt shrunk), so
    // the disc always sits concentric with the bar's rounded left end: the same space above, below
    // and to the left of it. Shrunk, the ring does the same at the right end.
    private func content(_ track: Track, height: CGFloat) -> some View {
        let design: CGFloat = compact ? 50 : 62
        let scale = height / design
        let discInset = (compact ? 7 : 8) * scale
        let disc = height - discInset * 2
        let ring = (compact ? 38 : 42) * scale
        let trailing = compact ? (height - ring) / 2 : 9 * scale

        return HStack(spacing: (compact ? 8 : 10) * scale) {
            Disc(track: track, size: disc)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .font(.system(size: 14, weight: .semibold))
                        .tracking(-0.14)
                    if player.onPreview {
                        PreviewBadge()
                    } else if player.quality == .hiRes {
                        QualityBadge(quality: .hiRes)
                    }
                }
                if !compact {
                    Group {
                        if let error = player.error {
                            Text(error).foregroundStyle(.danger)
                        } else {
                            Text(track.artist).foregroundStyle(.white.opacity(0.62))
                        }
                    }
                    .font(.system(size: 12.5))
                    .transition(.opacity)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            // The new song's title and artist rise in.
            .id(track.id)
            .transition(.opacity.combined(with: .offset(y: 4)))

            if !compact {
                SkipButton(systemImage: "backward.fill", label: "Previous") { player.previous() }
                    .transition(.opacity)
            }
            ProgressRing(size: ring)
            if !compact {
                SkipButton(systemImage: "forward.fill", label: "Next") { player.next() }
                    .transition(.opacity)
            }
        }
        .padding(.leading, discInset)
        .padding(.trailing, trailing)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // "Now playing, Kill Bill by SZA, paused, 0:48 of 2:33".
    private func accessibilityDescription(_ track: Track) -> String {
        let state = player.isPlaying ? "playing" : "paused"
        var description = "Now playing, \(track.title) by \(track.artist), \(state)"
        if player.durationSec > 0 {
            description += ", \(Self.time(player.elapsedSec)) of \(Self.time(player.durationSec))"
        }
        return description
    }

    private static func time(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0))
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}

// On iOS 26 and later the mini player sits in the tab bar's own accessory spot, which says when
// the bar has shrunk.
@available(iOS 26, *)
struct AccessoryMiniPlayer: View {
    let openFull: () -> Void
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        MiniPlayer(compact: placement == .inline, openFull: openFull)
    }
}

// The cover as a vinyl record: fine grooves over it and a dark spindle hole in the middle (which
// doesn't turn). It spins a full turn every 7 seconds while the music plays and freezes where it
// is on pause (DiscSpin). A new song's cover fades in. With Reduce Motion, just the round cover.
private struct Disc: View {
    let track: Track
    let size: CGFloat

    @Environment(DiscSpin.self) private var spin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            TimelineView(.animation(paused: !spin.spinning || reduceMotion)) { context in
                ZStack {
                    RemoteImage(url: Artwork.url(track.image, pixels: 150))
                    if !reduceMotion { Grooves() }
                }
                .rotationEffect(.degrees(reduceMotion ? 0 : spin.angle(at: context.date)))
            }
            .id(track.id)
            .transition(.opacity)

            if !reduceMotion {
                Circle()
                    .fill(Color(hex: 0x0B0B0C))
                    .frame(width: size * 0.22, height: size * 0.22)
                    .background(Circle().fill(.white.opacity(0.35)).padding(-1.5))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
    }
}

// A record's grooves: a fine dark ring every 3pt, darkening the cover beneath.
private struct Grooves: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let reach = hypot(size.width, size.height) / 2
            var radius: CGFloat = 2.75
            while radius < reach {
                let ring = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(Path(ellipseIn: ring), with: .color(.black.opacity(0.14)), lineWidth: 0.5)
                radius += 3
            }
        }
        .blendMode(.multiply)
        .allowsHitTesting(false)
    }
}

// The bar's "tinted glass": the cover, blurred, deepened and darkened to fill it, then a dark glass
// layer with a soft highlight along its top-left edge and a fine dark outline. The tint crossfades
// when the song changes.
private struct TintedGlass: View {
    let track: Track

    var body: some View {
        ZStack {
            RemoteImage(url: Artwork.url(track.image, pixels: 120))
                .padding(-30)
                .blur(radius: 13)
                .saturation(1.9)
                // Darkened to 75%, so the white text stays readable over light covers.
                .overlay(.black.opacity(0.25))
                .opacity(0.85)
                .id(track.id)
                .transition(.opacity)
            Color(red: 24 / 255, green: 24 / 255, blue: 28 / 255).opacity(0.3)
            Capsule()
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .topLeading, endPoint: .center),
                    lineWidth: 1
                )
            Capsule()
                .stroke(.black.opacity(0.65), lineWidth: 0.5)
        }
        .clipShape(.capsule)
        .animation(.rezo(0.6), value: track.id)
        .allowsHitTesting(false)
    }
}

// Play/pause inside a thin white ring that fills clockwise from 12 o'clock as the song plays.
private struct ProgressRing: View {
    let size: CGFloat
    @Environment(Player.self) private var player

    private static let stroke: CGFloat = 2.5

    var body: some View {
        Button {
            Haptics.tap()
            player.toggle()
        } label: {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.3), lineWidth: Self.stroke)
                Circle()
                    .trim(from: 0, to: player.progress)
                    .stroke(.white, style: StrokeStyle(lineWidth: Self.stroke, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: player.progress)
                icon
            }
            .padding(Self.stroke / 2)
            .frame(width: size, height: size)
            .contentShape(.circle)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(PlayerIcon.label(for: player.status))
    }

    @ViewBuilder
    private var icon: some View {
        switch player.status {
        case .loading:
            ProgressView().tint(.white).controlSize(.small)
        case .playing:
            Image(systemName: "pause.fill").font(.system(size: 18))
        case .failed:
            Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold))
        case .idle, .paused:
            // Nudged right so the triangle looks centred.
            Image(systemName: "play.fill").font(.system(size: 18)).offset(x: 2)
        }
    }
}

// Previous or next: a 20pt icon in a 34pt slot, easy to hit at 44pt.
private struct SkipButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 20))
                .frame(width: 34, height: 34)
                .contentShape(.rect.inset(by: -5))
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
    }
}

// How far the mini player's disc has turned. It keeps the angle between plays, so pausing freezes
// the disc where it is and playing carries on from there; a new song starts it from 0. Kept by the
// app shell, so the angle survives the bar resizing.
@Observable
final class DiscSpin {
    // Degrees turned before the current stretch of playing.
    private var base = 0.0
    // When the current stretch of playing began (nil while paused).
    private var since: Date?

    // A full turn every 7 seconds.
    private static let degreesPerSecond = 360.0 / 7

    var spinning: Bool { since != nil }

    func angle(at date: Date) -> Double {
        base + (since.map { date.timeIntervalSince($0) } ?? 0) * Self.degreesPerSecond
    }

    func play() {
        if since == nil { since = .now }
    }

    func pause() {
        base = angle(at: .now)
        since = nil
    }

    // A new song: back to 0, spinning if the music is playing.
    func reset(playing: Bool) {
        base = 0
        since = playing ? .now : nil
    }
}

// Play, pause, a spinner while loading, or "try again" after a failure (Now Playing's big button).
struct PlayerIcon: View {
    let size: CGFloat
    @Environment(Player.self) private var player

    var body: some View {
        switch player.status {
        case .loading:
            ProgressView()
                .tint(.black)
                .controlSize(size > 20 ? .regular : .small)
        case .playing:
            Image(systemName: "pause.fill").font(.system(size: size))
        case .failed:
            Image(systemName: "arrow.clockwise").font(.system(size: size, weight: .semibold))
        case .idle, .paused:
            Image(systemName: "play.fill").font(.system(size: size))
        }
    }

    static func label(for status: Player.Status) -> String {
        switch status {
        case .loading: "Loading"
        case .playing: "Pause"
        case .failed: "Try again"
        case .idle, .paused: "Play"
        }
    }
}

// "PREVIEW": only Apple's 30-second clip is playing, because the full song couldn't load.
struct PreviewBadge: View {
    var body: some View {
        OutlinedBadge(text: "PREVIEW")
    }
}

// What the song is streaming at, as its stream link said (never the setting): "HI-RES" for the
// lossless FLAC, "320 KBPS" for the standard link.
struct QualityBadge: View {
    let quality: AudioQuality

    var body: some View {
        switch quality {
        case .hiRes:
            OutlinedBadge(text: "HI-RES").accessibilityLabel("Hi-res lossless")
        case .standard:
            OutlinedBadge(text: "320 KBPS").accessibilityLabel("320 kilobits per second")
        }
    }
}

// The badges' look: small bold capitals in a thin rounded outline.
private struct OutlinedBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .tracking(0.5)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.4)))
    }
}
