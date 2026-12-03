import SwiftUI
import UIKit

// The lifted card above a long-press menu: the art (round for artists, a 2×2 mosaic for
// playlists), the title and a line under it, and a shared playlist's faces. A lyric line shows
// the line itself over the song's colours, with the song under it. As wide as the screen less
// 14pt each side.
struct ItemPreview: View {
    let subject: MenuSubject
    // A playlist's tile details (its people), worked out by the screen it's on.
    let playlistItem: LibraryItem?

    private static let background = Color(hex: 0x1C1C1E)

    var body: some View {
        Group {
            if case .lyric(let line) = subject {
                lyric(line)
            } else {
                card
            }
        }
        .frame(width: Self.width)
        .environment(\.colorScheme, .dark)
    }

    private static var width: CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return (scene?.screen.bounds.width ?? 390) - 28
    }

    private var card: some View {
        HStack(spacing: 14) {
            art
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let item = playlistItem, item.isShared, item.people.count > 1 {
                FaceStack(people: item.people, size: 22, ring: Self.background)
            }
        }
        .padding(12)
        .background(Self.background)
        .clipShape(.rect(cornerRadius: 18))
    }

    @ViewBuilder
    private var art: some View {
        switch subject {
        case .track(let track), .nowPlaying(let track):
            cover(track.image)
        case .queueItem(let item):
            cover(item.track.image)
        case .album(let album):
            cover(album.image)
        case .artist(let artist):
            ZStack {
                Color(hex: 0x2C2C2E)
                if let url = Artwork.url(artist.image, pixels: 180) {
                    RemoteImage(url: url)
                } else {
                    Text(String(artist.title.prefix(1)).uppercased())
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.gray400)
                }
            }
            .frame(width: 60, height: 60)
            .clipShape(.circle)
        case .playlist:
            if let item = playlistItem {
                LibraryArt(item: item, size: 60, radius: 8)
            }
        case .lyric:
            EmptyView()
        }
    }

    private func cover(_ image: String) -> some View {
        RemoteImage(url: Artwork.url(image, pixels: 180))
            .frame(width: 60, height: 60)
            .clipShape(.rect(cornerRadius: 8))
    }

    private var title: String {
        switch subject {
        case .track(let track), .nowPlaying(let track): track.title
        case .queueItem(let item): item.track.title
        case .album(let album): album.title
        case .artist(let artist): artist.title
        case .playlist(let playlist): playlistItem?.name ?? playlist.title
        case .lyric(let line): line.text
        }
    }

    private var subtitle: String {
        switch subject {
        case .track(let track), .nowPlaying(let track): track.artist
        case .queueItem(let item): "\(item.track.artist) · \(item.suggested ? "Autoplay" : "Up next")"
        case .album(let album): ["Album", album.artist].compactMap { $0 }.joined(separator: " · ")
        case .artist: "Artist"
        case .playlist: playlistItem?.subtitle ?? "Playlist"
        case .lyric(let line): "\(line.track.title) · \(line.track.artist)"
        }
    }

    // The line big and bold over a blur of the cover, then the cover, song and artist small.
    private func lyric(_ line: LyricMenuLine) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(line.text)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.42)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                RemoteImage(url: Artwork.url(line.track.image, pixels: 66))
                    .frame(width: 22, height: 22)
                    .clipShape(.rect(cornerRadius: 4))
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RemoteImage(url: Artwork.url(line.track.image, pixels: 120))
                    .padding(-40)
                    .blur(radius: 30)
                    .saturation(1.6)
                Color.black.opacity(0.42)
            }
        }
        .clipShape(.rect(cornerRadius: 18))
    }
}
