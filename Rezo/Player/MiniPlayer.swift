import SwiftUI

// Just above the tab bar once something plays (iOS home handoff; rezo-web's PhoneMiniPlayer): the
// round cover, title over artist, then previous, play/pause inside a progress ring, next and
// repeat. Tapping it opens Now Playing. `compact` while the tab bar is shrunk: it shares the row,
// so only play/pause stays.
struct MiniPlayer: View {
    let compact: Bool
    let openFull: () -> Void

    @Environment(Player.self) private var player

    var body: some View {
        if let track = player.track {
            let size: CGFloat = compact ? 30 : 38
            HStack(spacing: 10) {
                RemoteImage(url: Artwork.url(track.image, pixels: 120))
                    .frame(width: size, height: size)
                    .clipShape(.circle)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                        if player.onPreview { PreviewBadge() }
                    }
                    if let error = player.error {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.danger)
                    } else {
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.62))
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The new song's title rises in.
                .id(track.id)
                .transition(.opacity.combined(with: .offset(y: 8)))

                if compact {
                    PlayRing(size: size)
                } else {
                    HStack(spacing: 2) {
                        MiniButton(systemImage: "backward.fill", label: "Previous") {
                            Haptics.tap()
                            player.previous()
                        }
                        PlayRing(size: size)
                            .padding(.horizontal, 2)
                        MiniButton(systemImage: "forward.fill", label: "Next") {
                            Haptics.tap()
                            player.next()
                        }
                        MiniButton(
                            systemImage: player.queue.repeatMode == .one ? "repeat.1" : "repeat",
                            label: Self.repeatLabel(player.queue.repeatMode),
                            on: player.queue.repeatMode != .off
                        ) {
                            Haptics.select()
                            player.cycleRepeat()
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .contentShape(.rect)
            .onTapGesture {
                Haptics.tap()
                openFull()
            }
            .animation(.rezo(0.36), value: track.id)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Now playing: \(track.title) by \(track.artist)")
            .accessibilityAction(named: "Open player", openFull)
        }
    }

    private static func repeatLabel(_ mode: PlayQueue.Repeat) -> String {
        switch mode {
        case .off: "Repeat off"
        case .all: "Repeat all"
        case .one: "Repeat one"
        }
    }
}

// A small icon button in the mini player. `on` turns it orange (repeat while it's on).
private struct MiniButton: View {
    let systemImage: String
    let label: String
    var on = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: systemImage.hasPrefix("repeat") ? 15 : 17, weight: .semibold))
                .foregroundStyle(on ? Color.pulse500 : .white)
                .frame(width: 32, height: 38)
                .contentShape(.rect)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
        .animation(.rezo(0.2), value: on)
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

// Play/pause in a white circle, with how far through the song it is drawn around it.
struct PlayRing: View {
    let size: CGFloat
    @Environment(Player.self) private var player

    var body: some View {
        Button {
            Haptics.tap()
            player.toggle()
        } label: {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.2), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: player.progress)
                    .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle()
                    .fill(.white)
                    .padding(4)
                PlayerIcon(size: size * 0.38)
                    .foregroundStyle(.black)
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(PlayerIcon.label(for: player.status))
    }
}

// Play, pause, a spinner while loading, or "try again" after a failure.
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
        Text("PREVIEW")
            .font(.system(size: 9, weight: .bold))
            .tracking(0.5)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.4)))
    }
}
