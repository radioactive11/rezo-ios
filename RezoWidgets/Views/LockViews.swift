import AppIntents
import SwiftUI
import WidgetKit

// The Lock Screen's widgets. iOS draws them in one colour, so they're only light and shade.

// Now playing: the song and how far in it is.
struct LockSong: View {
    let state: NowPlayingState?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let state {
                Text(state.title)
                    .font(.system(size: 16, weight: .semibold))
                    .tracking(-0.16)
                Text(state.artist)
                    .font(.system(size: 14))
                    .opacity(0.85)
                ProgressBar(state: state, height: 5, track: 0.35)
                    .padding(.top, 7)
            } else {
                Text("Nothing playing").font(.system(size: 16, weight: .semibold))
                Text("Play a song in Rezo").font(.system(size: 14)).opacity(0.85)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// Play or pause, in a ring that fills with the song.
struct LockPlay: View {
    let state: NowPlayingState?

    var body: some View {
        GeometryReader { space in
            let k = min(space.size.width, space.size.height) / 72
            if let state {
                Button(intent: TogglePlaybackIntent()) {
                    ProgressRing(state: state, width: 5 * k) {
                        Image(systemName: state.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 26 * k))
                    }
                    .frame(width: space.size.width, height: space.size.height)
                }
                .plainButton()
                .accessibilityLabel(state.isPlaying ? "Pause" : "Play")
            } else {
                // Nothing to play yet: a tap opens Rezo.
                Image(systemName: "play.fill")
                    .font(.system(size: 26 * k))
                    .frame(width: space.size.width, height: space.size.height)
                    .accessibilityLabel("Open Rezo")
            }
        }
    }
}

// Shuffles Liked songs.
struct LockShuffleLiked: View {
    var body: some View {
        GeometryReader { space in
            let k = min(space.size.width, space.size.height) / 72
            Button(intent: ShuffleLikedIntent()) {
                VStack(spacing: 4 * k) {
                    Image(systemName: "heart.fill").font(.system(size: 23 * k))
                    Image(systemName: "shuffle").font(.system(size: 13 * k, weight: .semibold))
                }
                .frame(width: space.size.width, height: space.size.height)
                .contentShape(.circle)
            }
            .plainButton()
            .accessibilityLabel("Shuffle liked songs")
        }
    }
}

// The line being sung.
struct LockLyric: View {
    let lyric: LyricLineState?
    let words: LyricWords

    var body: some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold))
            .tracking(-0.16)
            .lineSpacing(-0.5)
            .lineLimit(3)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var text: String {
        guard let lyric else { return "Play a song in Rezo to see its words here" }
        return switch words {
        case .line(let line): line
        case .music: "♪ \(lyric.title)"
        case .none: "No lyrics for \(lyric.title)"
        }
    }
}
