import SwiftUI

// An artist in "Your artists": their photo in a circle (an orange ring when picked) and their name.
struct ArtistBubble: View {
    let artist: Artist
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Color(hex: 0x1F1F23)
                    if let url = Artwork.url(artist.image, pixels: 204) {
                        RemoteImage(url: url)
                    } else {
                        // No photo: their initial.
                        Text(String(artist.title.prefix(1)).uppercased())
                            .font(.title.weight(.semibold))
                            .foregroundStyle(.gray400)
                    }
                }
                .frame(width: 68, height: 68)
                .clipShape(.circle)
                .padding(2)
                .overlay(Circle().strokeBorder(selected ? Color.pulse500 : .clear, lineWidth: 2).padding(-2))
                .padding(2)

                Text(artist.title)
                    .font(.caption.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? .white : .gray400)
                    .lineLimit(1)
            }
            .frame(width: 76)
        }
        .buttonStyle(PressScale())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// Trending (or an artist's top songs): the top three as big swipeable cards, then rows down to #10.
// `onPlay` gets the song's place in the list.
struct SongList: View {
    let songs: [RankedSong]
    // The player's song (playing or paused), and whether it's playing.
    let nowPlaying: String?
    let playing: Bool
    let onPlay: (Int) -> Void

    var body: some View {
        let cards = Array(songs.prefix(HomeModel.cardCount))
        let rows = Array(songs.dropFirst(HomeModel.cardCount))

        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { i, song in
                        TrendCard(song: song, current: song.id == nowPlaying, playing: playing) { onPlay(i) }
                            // As wide as the screen, less 72pt, so the next card peeks in.
                            .containerRelativeFrame(.horizontal) { width, _ in width - 72 }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, song in
                    TrendRow(
                        song: song,
                        current: song.id == nowPlaying,
                        playing: playing,
                        divider: i < rows.count - 1
                    ) { onPlay(HomeModel.cardCount + i) }
                }
            }
        }
    }
}

// What VoiceOver says for a song in the list.
private func playLabel(_ song: RankedSong, current: Bool, playing: Bool) -> String {
    "\(current && playing ? "Pause" : "Play") number \(song.rank), \(song.track.title) by \(song.track.artist)"
}

// One of the top three: full-bleed art, its rank large in the corner, and a play button (pause
// while it's the song playing).
private struct TrendCard: View {
    let song: RankedSong
    let current: Bool
    let playing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RemoteImage(url: Artwork.url(song.track.image, pixels: 1000), placeholder: Color(hex: 0x18181B))
                .overlay {
                    LinearGradient(
                        stops: [.init(color: .black.opacity(0.05), location: 0.3), .init(color: .black.opacity(0.8), location: 1)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .topLeading) {
                    Text("\(song.rank)")
                        .font(.system(size: 88, weight: .heavy))
                        .tracking(-6)
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
                        .padding(.top, 2)
                        .padding(.leading, 18)
                }
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.track.title)
                                .font(.title2.weight(.bold))
                                .tracking(-0.7)
                            Text(song.track.artist)
                                .font(.subheadline)
                                .opacity(0.8)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: current && playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.black)
                            .frame(width: 48, height: 48)
                            .background(.white, in: .circle)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
                .foregroundStyle(.white)
                .frame(height: 300)
                .clipShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(PressScale())
        .contextMenu { SongMenu(track: song.track) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(playLabel(song, current: current, playing: playing))
        .accessibilityAddTraits(.isButton)
    }
}

// Long-press a song: Play next, Add to queue, Share.
private struct SongMenu: View {
    let track: Track
    @Environment(Player.self) private var player

    var body: some View {
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            player.playNext(track)
        }
        Button("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") {
            player.addToQueue(track)
        }
        ShareLink(item: track.shareURL, subject: Text(track.title), message: Text("\(track.title) · \(track.artist)")) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}

// #4 onward: rank, cover (with moving bars over it while it plays), title and artist. The song
// that's on is orange.
private struct TrendRow: View {
    let song: RankedSong
    let current: Bool
    let playing: Bool
    let divider: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text("\(song.rank)")
                    .font(.body.weight(.bold))
                    .foregroundStyle(current ? Color.pulse500 : .white)
                    .frame(minWidth: 26)

                RemoteImage(url: Artwork.url(song.track.image, pixels: 160))
                    .frame(width: 52, height: 52)
                    .overlay {
                        if current && playing {
                            ZStack {
                                Color.black.opacity(0.45)
                                // Still bars when the system asks for less motion.
                                Image(systemName: "waveform")
                                    .font(.system(size: 20, weight: .semibold))
                                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 2) {
                    Text(song.track.title)
                        .font(.body.weight(.semibold))
                        .tracking(-0.17)
                        .foregroundStyle(current ? Color.pulse500 : .white)
                    Text(song.track.artist)
                        .font(.subheadline)
                        .foregroundStyle(.gray400)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) {
                    if divider {
                        Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5)
                    }
                }
            }
            .frame(minHeight: 68)
            .padding(.horizontal, 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .contextMenu { SongMenu(track: song.track) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(playLabel(song, current: current, playing: playing))
        .accessibilityAddTraits(.isButton)
    }
}

// A genre in its own colour, with its #1 album's cover tilted into the bottom-right corner
// (rezo-web's GenreTile, "rail").
struct GenreTile: View {
    let genre: Genre
    let action: () -> Void

    var body: some View {
        let hue = Self.hue(for: genre.id)
        Button(action: action) {
            Text(genre.name)
                .font(.system(size: 17, weight: .bold))
                .tracking(-0.34)
                .multilineTextAlignment(.leading)
                .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                .frame(width: 150 * 0.78, alignment: .leading)
                .padding(14)
                .frame(width: 150, height: 110, alignment: .topLeading)
                .background {
                    LinearGradient(
                        colors: [Color(oklch: 0.58, 0.17, hue), Color(oklch: 0.36, 0.12, hue + 20)],
                        startPoint: UnitPoint(x: 0.18, y: 0.12),
                        endPoint: UnitPoint(x: 0.82, y: 0.88)
                    )
                }
                .overlay(alignment: .bottomTrailing) {
                    RemoteImage(url: Artwork.url(genre.image, pixels: 250))
                        .frame(width: 81, height: 81)
                        .clipShape(.rect(cornerRadius: 10))
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
                        .rotationEffect(.degrees(18))
                        .offset(x: 14, y: 10)
                }
                .foregroundStyle(.white)
                .clipShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(PressScale())
    }

    // Each genre's colour, as a hue, from rezo-web (components/genres/genres.ts). A genre the
    // backend adds later still gets a steady colour of its own.
    private static let hues: [String: Double] = [
        "20": 165, "8": 145, "5": 225, "17": 265, "7": 245, "18": 285, "11": 205, "51": 325,
        "14": 345, "21": 0, "1263": 20, "1267": 80, "1269": 305, "1185": 40, "1266": 125,
        "punjabi": 60, "1264": 185, "1265": 100,
    ]

    static func hue(for id: String) -> Double {
        if let known = hues[id] { return known }
        var hash = 0
        for unit in id.utf16 { hash = (hash * 31 + Int(unit)) % 360 }
        return Double(hash)
    }
}

// Shrinks a little while pressed.
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.rezo(0.16), value: configuration.isPressed)
    }
}

// Grey shapes in the places of the artists, cards and rows while Home loads.
struct HomeSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 14) {
                skeleton.frame(width: 150, height: 24).clipShape(.capsule).padding(.horizontal, 20)
                HStack(spacing: 16) {
                    ForEach(0..<5, id: \.self) { _ in skeleton.frame(width: 72, height: 72).clipShape(.circle) }
                }
                .padding(.horizontal, 20)
            }
            VStack(alignment: .leading, spacing: 14) {
                skeleton.frame(width: 120, height: 24).clipShape(.capsule).padding(.horizontal, 20)
                SongsSkeleton()
            }
        }
        .padding(.top, 20)
        .accessibilityLabel("Loading")
    }

    private var skeleton: Color { .white.opacity(0.06) }
}

struct SongsSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.white.opacity(0.06)
                .frame(height: 300)
                .clipShape(.rect(cornerRadius: 28))
                .padding(.leading, 20)
                .padding(.trailing, 52)
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 12) {
                    Color.white.opacity(0.06).frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 6) {
                        Color.white.opacity(0.06).frame(width: 160, height: 14).clipShape(.capsule)
                        Color.white.opacity(0.06).frame(width: 100, height: 12).clipShape(.capsule)
                    }
                }
                .frame(height: 68)
                .padding(.leading, 58)
            }
        }
        .accessibilityLabel("Loading songs")
    }
}
