import AppIntents
import SwiftUI
import WidgetKit

// Lyric: the line being sung (or the one you stopped at), over its cover's colours (small) or under
// the cover itself (large).

struct LyricArt {
    // Small: the blurred background and the little cover.
    var tint: CGImage?
    var cover: CGImage?
    // Large: the cover, fading into the background.
    var hero: CGImage?
}

struct LyricBackground: View {
    let tint: CGImage?
    let large: Bool

    var body: some View {
        ZStack {
            large ? Color(hex: 0x0B0B0C) : .widgetGround
            if !large, let tint {
                Image(decorative: tint, scale: 1).resizable()
            }
        }
    }
}

// What stands where the line goes.
enum LyricWords: Equatable {
    case line(String)
    // Playing, but nothing is being sung.
    case music
    // The song has no lyrics.
    case none

    var text: String {
        switch self {
        case .line(let line): line
        case .music: "♪"
        case .none: "No lyrics for this song"
        }
    }
}

// The line itself; a new one fades in over the last.
private struct LyricText: View {
    let words: LyricWords
    let size: CGFloat
    let tracking: CGFloat
    let leading: CGFloat
    let width: CGFloat

    var body: some View {
        GeistText(words.text, size: size, weight: 700, tracking: tracking, leading: leading, width: width, lines: 4)
            .opacity(words == .none ? 0.7 : 1)
            .id(words.text)
            .transition(.opacity)
            .animation(.easeOut(duration: 0.2), value: words)
            .accessibilityLabel(words == .music ? "Music" : words.text)
    }
}

// The large widget's: the line being sung with the next one faded below it, which moves up and lights
// up when its turn comes. (iOS may be late with that; the line can be read all the same.)
private struct LyricScroll: View {
    let songId: String
    let moment: LyricSchedule.Moment
    let size: CGFloat
    let width: CGFloat

    // Rows of text that fit over the cover.
    private static let most = 5

    private struct Line: Identifiable {
        let id: String
        let words: LyricWords
        let text: GeistText
        let isNext: Bool
    }

    // A line is set the same way whether it's on or next, or it couldn't move from one to the other.
    private func line(_ cue: LyricSchedule.Cue, isNext: Bool) -> Line {
        let words = cue.line.map(LyricWords.line) ?? .music
        let text = GeistText(words.text, size: size, weight: 700, tracking: -0.035, leading: 1.08, width: width, lines: 3)
        return Line(id: "\(songId) \(cue.id)", words: words, text: text, isNext: isNext)
    }

    private var lines: [Line] {
        let now = line(moment.now, isNext: false)
        guard let next = moment.next.map({ line($0, isNext: true) }),
              now.text.layout.lines + next.text.layout.lines <= Self.most
        else { return [now] }
        return [now, next]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.28) {
            ForEach(lines) { line in
                line.text
                    .accessibilityLabel(line.words == .music ? "Music" : line.words.text)
                    .accessibilityHidden(line.isNext)
                    .opacity(line.isNext ? 0.45 : 1)
                    .transition(.asymmetric(
                        insertion: .offset(y: size * 0.6).combined(with: .opacity),
                        removal: .offset(y: -line.text.layout.size.height).combined(with: .opacity)
                    ))
            }
        }
        .animation(.smooth(duration: 0.35), value: moment)
    }
}

struct LyricSmall: View {
    let lyric: LyricLineState?
    let words: LyricWords
    let art: LyricArt

    var body: some View {
        HomeFrame { size in
            let u = Unit(small: size)
            if let lyric {
                ZStack(alignment: .topLeading) {
                    LyricText(words: words, size: u(19), tracking: -0.03, leading: 1.12, width: size.width - u(26))
                        .pinned(.topLeading, u(14), u(13))
                    HStack(spacing: u(8)) {
                        Thumb(image: art.cover, side: u(30), radius: u(6))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(lyric.title)
                                .font(.system(size: u(12.5), weight: .semibold))
                            Text(lyric.artist)
                                .font(.system(size: u(12)))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .lineLimit(1)
                    }
                    .padding(.trailing, u(12))
                    .pinned(.bottomLeading, u(14), u(13))
                }
            } else {
                EmptyNote(icon: "quote.opening", title: "Lyric", detail: "Play a song in Rezo to see its words here", unit: u.k)
            }
        }
    }
}

struct LyricLarge: View {
    let lyric: LyricLineState?
    let words: LyricWords
    // Where the song is in its lyrics. Nil if they have no times: then it's only `words`.
    let moment: LyricSchedule.Moment?
    // The song in `lyric` is playing.
    let playing: Bool
    let art: LyricArt

    static let hero = CGSize(width: 338, height: 250)

    var body: some View {
        HomeFrame { size in
            let u = Unit(wide: size)
            if let lyric {
                ZStack(alignment: .topLeading) {
                    if let hero = art.hero {
                        Picture(hero).frame(width: size.width, height: u(Self.hero.height))
                    }
                    Group {
                        if let moment {
                            LyricScroll(songId: lyric.songId, moment: moment, size: u(28), width: size.width - u(36))
                        } else {
                            LyricText(words: words, size: u(32), tracking: -0.035, leading: 1.08, width: size.width - u(36))
                        }
                    }
                    .pinned(.bottomLeading, u(18), u(80))
                    HStack(spacing: u(12)) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(lyric.title)
                                .font(.system(size: u(15), weight: .semibold))
                                .tracking(u(-0.15))
                            Text(lyric.artist)
                                .font(.system(size: u(13)))
                                .foregroundStyle(.gray300)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button(intent: TogglePlaybackIntent()) {
                            RoundPlay(playing: playing, side: u(44), icon: u(20))
                        }
                        .plainButton()
                        .accessibilityLabel(playing ? "Pause" : "Play")
                    }
                    .padding(.trailing, u(16))
                    .pinned(.bottomLeading, u(18), u(16))
                }
            } else {
                EmptyNote(icon: "quote.opening", title: "Lyric", detail: "Play a song in Rezo to see its words here", unit: u.k)
            }
        }
    }
}
