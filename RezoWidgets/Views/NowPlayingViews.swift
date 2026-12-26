import AppIntents
import SwiftUI
import WidgetKit

// Now playing, small and medium: the cover as a record coming in from the corner, over its own
// blurred colours. Stopped, it keeps the song you left, on plain black, with Play.

struct NowPlayingArt {
    var disc: CGImage?
    var tint: CGImage?
}

struct NowPlayingBackground: View {
    let playing: Bool
    let tint: CGImage?

    var body: some View {
        ZStack {
            Color.widgetGround
            if playing, let tint {
                Image(decorative: tint, scale: 1).resizable()
            }
        }
    }
}

struct NowPlayingSmall: View {
    let state: NowPlayingState?
    let art: NowPlayingArt

    var body: some View {
        HomeFrame { size in
            let u = Unit(small: size)
            if let state {
                ZStack(alignment: .topLeading) {
                    Disc(image: art.disc, diameter: u(120), unit: u.k)
                        .offset(x: u(-18), y: u(-20))
                        // It reaches past the widget's edges, which mustn't stretch the rest.
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                    Button(intent: TogglePlaybackIntent()) {
                        if state.isPlaying {
                            ProgressRing(state: state, width: u(2.5)) {
                                Image(systemName: "pause.fill").font(.system(size: u(18)))
                            }
                            .frame(width: u(44), height: u(44))
                        } else {
                            RoundPlay(playing: false, side: u(44), icon: u(20))
                        }
                    }
                    .plainButton()
                    .accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                    .pinned(.topTrailing, u(12), u(12))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(state.title)
                            .font(.system(size: u(16), weight: .semibold))
                            .tracking(u(-0.32))
                        Text(state.artist)
                            .font(.system(size: u(13)))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    .lineLimit(1)
                    .padding(.trailing, u(12))
                    .pinned(.bottomLeading, u(14), u(13))
                }
            } else {
                EmptyNote(icon: "music.note", title: "Nothing playing", detail: "Play a song in Rezo", unit: u.k)
            }
        }
    }
}

struct NowPlayingMedium: View {
    let state: NowPlayingState?
    let art: NowPlayingArt

    var body: some View {
        HomeFrame { size in
            let u = Unit(wide: size)
            if let state {
                ZStack(alignment: .topLeading) {
                    Disc(image: art.disc, diameter: u(196), unit: u.k)
                        .offset(x: u(-44), y: u(-19))
                        // It reaches past the widget's edges, which mustn't stretch the rest.
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(state.title)
                            .font(.system(size: u(18), weight: .bold))
                            .tracking(u(-0.54))
                            .lineLimit(1)
                        Text(state.artist)
                            .font(.system(size: u(13)))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                            .padding(.top, u(1))
                        if state.isPlaying {
                            ProgressBar(state: state, height: u(4), track: 0.26)
                                .padding(.top, u(13))
                            Times(state: state, size: u(11))
                                .padding(.top, u(5))
                        } else {
                            Text(state.elapsedSec < 1 ? "Ready to play" : "You stopped at \(clock(state.elapsedSec))")
                                .font(.system(size: u(13)))
                                .foregroundStyle(.gray300)
                                .lineLimit(1)
                                .padding(.top, u(14))
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 0) {
                            Button(intent: PreviousSongIntent()) { skip("backward.fill", u) }
                                .accessibilityLabel("Previous song")
                                .padding(.leading, u(-10))
                            Spacer(minLength: 0)
                            Button(intent: TogglePlaybackIntent()) {
                                RoundPlay(playing: state.isPlaying, side: u(44), icon: u(20))
                            }
                            .accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                            Spacer(minLength: 0)
                            Button(intent: NextSongIntent()) { skip("forward.fill", u) }
                                .accessibilityLabel("Next song")
                                .padding(.trailing, u(-10))
                        }
                        .plainButton()
                    }
                    .padding(EdgeInsets(top: u(15), leading: u(170), bottom: u(10), trailing: u(16)))
                }
            } else {
                EmptyNote(icon: "music.note", title: "Nothing playing", detail: "Play a song in Rezo and it shows up here", unit: u.k)
            }
        }
    }

    private func skip(_ icon: String, _ u: Unit) -> some View {
        Image(systemName: icon)
            .font(.system(size: u(20)))
            .frame(width: u(44), height: u(44))
            .contentShape(.rect)
    }
}

// The record. Until its cover loads, an empty one.
private struct Disc: View {
    @Environment(\.clearLook) private var clear
    let image: CGImage?
    let diameter: CGFloat
    let unit: CGFloat

    var body: some View {
        Group {
            if let image {
                // A point bigger all round, for its edge.
                Picture(image).frame(width: diameter + 2, height: diameter + 2)
            } else {
                Circle().fill(.white.opacity(0.08))
            }
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(clear ? 0 : 0.45), radius: 11 * unit, y: 8 * unit)
        .accessibilityHidden(true)
    }
}

// MARK: - Progress

// iOS moves the ring, the bar and the times along by itself while a song plays, without asking Rezo
// for a new picture every second. Still pictures (previews, a song that's loading) draw their own.
private struct StillProgressKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stillProgress: Bool {
        get { self[StillProgressKey.self] }
        set { self[StillProgressKey.self] = newValue }
    }
}

struct ProgressRing<Icon: View>: View {
    @Environment(\.stillProgress) private var still
    let state: NowPlayingState
    let width: CGFloat
    @ViewBuilder let icon: Icon

    var body: some View {
        ZStack {
            if state.runs, !still {
                ProgressView(timerInterval: state.startedAt...state.endsAt, countsDown: false) {} currentValueLabel: {}
                    .progressViewStyle(.circular)
                    .tint(.white)
            } else {
                Circle()
                    .inset(by: width / 2)
                    .stroke(.white.opacity(0.3), lineWidth: width)
                Circle()
                    .inset(by: width / 2)
                    .trim(from: 0, to: state.progress)
                    .stroke(.white, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            icon
        }
        .contentShape(.circle)
    }
}

struct ProgressBar: View {
    @Environment(\.stillProgress) private var still
    let state: NowPlayingState
    let height: CGFloat
    let track: Double

    var body: some View {
        if state.runs, !still {
            ProgressView(timerInterval: state.startedAt...state.endsAt, countsDown: false) {} currentValueLabel: {}
                .progressViewStyle(.linear)
                .tint(.white)
                .frame(height: height)
        } else {
            GeometryReader { space in
                Capsule().fill(.white.opacity(track))
                Capsule().fill(.white).frame(width: space.size.width * state.progress)
            }
            .frame(height: height)
        }
    }
}

// "1:04" and "−1:27".
private struct Times: View {
    @Environment(\.stillProgress) private var still
    let state: NowPlayingState
    let size: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            if state.runs, !still {
                let hours = state.durationSec >= 3600
                Text(timerInterval: state.startedAt...state.endsAt, countsDown: false, showsHours: hours)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("−\(Text(timerInterval: state.startedAt...state.endsAt, countsDown: true, showsHours: hours))")
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                Text(clock(state.elapsedSec))
                Spacer(minLength: 0)
                if state.durationSec > 0 { Text("−\(clock(state.durationSec - state.elapsedSec))") }
            }
        }
        .font(.system(size: size, design: .monospaced))
        .foregroundStyle(.white.opacity(0.78))
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}
