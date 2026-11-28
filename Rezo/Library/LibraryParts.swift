import SwiftUI

// The pieces Library's grid and list are made of (handoff 38b).

// Someone's photo, or their initials on a colour picked from their id, in a ring.
struct Face: View {
    let person: PlaylistPerson
    var size: CGFloat = 24
    var ring: Color = .black

    var body: some View {
        Text(person.initials.prefix(2))
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(oklch: 0.55, 0.12, Self.hue(person.id)))
            .overlay {
                if let url = person.imageUrl.nonEmpty.flatMap(URL.init(string:)) {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }
            }
            .clipShape(.circle)
            .padding(2)
            .background(ring, in: .circle)
            .accessibilityHidden(true)
    }

    // The same colour for the same person, every time.
    private static func hue(_ id: String) -> Double {
        Double(id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 })
    }
}

// Faces overlapping by a third, owner first: up to `max`, then a "+n" bubble.
struct FaceStack: View {
    let people: [PlaylistPerson]
    var size: CGFloat = 22
    var max = 3
    var ring: Color = .black

    var body: some View {
        let more = people.count - max
        // Each face is 4pt wider than `size` with its ring; they overlap by a third of `size`.
        HStack(spacing: -size * 0.32 - 4) {
            ForEach(people.prefix(max)) { person in
                Face(person: person, size: size, ring: ring)
            }
            if more > 0 {
                Text("+\(more)")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: size, minHeight: size)
                    .background(Color(hex: 0x2C2C2E), in: .capsule)
                    .padding(2)
                    .background(ring, in: .capsule)
            }
        }
        .accessibilityHidden(true)
    }
}

// A playlist's covers: the first four as a 2×2 mosaic, else the first one, else a note on grey.
struct PlaylistMosaic: View {
    let covers: [String]
    var size: CGFloat
    var radius: CGFloat = 12

    var body: some View {
        Group {
            if covers.count >= 4 {
                let half = size / 2
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        cover(0, half)
                        cover(1, half)
                    }
                    HStack(spacing: 0) {
                        cover(2, half)
                        cover(3, half)
                    }
                }
            } else if let first = covers.first {
                RemoteImage(url: Artwork.url(first, pixels: Self.pixels(size)))
            } else {
                Color(hex: 0x18181B)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.3))
                            .foregroundStyle(.gray500)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius))
        .accessibilityHidden(true)
    }

    private func cover(_ index: Int, _ side: CGFloat) -> some View {
        RemoteImage(url: Artwork.url(covers[index], pixels: Self.pixels(side)))
            .frame(width: side, height: side)
    }

    // Sharp on a 3× screen, rounded up to sizes the image server keeps.
    static func pixels(_ points: CGFloat) -> Int {
        let wanted = Int(points * 3)
        return [120, 300, 500, 700, 1000].first { $0 >= wanted } ?? 1000
    }
}

// An item's art at `size`: the Liked songs gradient with its heart, a playlist's mosaic, or an
// artist's photo in a circle.
struct LibraryArt: View {
    let item: LibraryItem
    let size: CGFloat
    var radius: CGFloat = 8

    var body: some View {
        switch item.kind {
        case .liked:
            LikedArt(size: size, radius: radius)
        case .playlist:
            PlaylistMosaic(covers: item.covers, size: size, radius: radius)
        case .artist:
            RemoteImage(url: Artwork.url(item.covers.first, pixels: PlaylistMosaic.pixels(size)))
                .frame(width: size, height: size)
                .clipShape(.circle)
                .accessibilityHidden(true)
        }
    }
}

// Liked songs' tile: a warm gradient with a white heart.
struct LikedArt: View {
    let size: CGFloat
    var radius: CGFloat = 8

    var body: some View {
        LinearGradient(
            colors: [Color(oklch: 0.62, 0.2, 35), Color(oklch: 0.42, 0.16, 10)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: "heart.fill")
                .font(.system(size: size * 0.42))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius))
        .accessibilityHidden(true)
    }
}

// Small icons before a row's subtitle: pinned, then shared (people) or private (lock).
struct LibraryFlags: View {
    let item: LibraryItem

    var body: some View {
        HStack(spacing: 5) {
            if item.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.pulse500)
            }
            if item.isShared {
                Image(systemName: "person.3")
                    .font(.system(size: 11))
            } else if item.kind == .playlist {
                Image(systemName: "lock")
                    .font(.system(size: 11))
            }
        }
        .accessibilityHidden(true)
    }
}

// The grid: a square cover with the people on it (shared playlists) and a pin badge, then the
// name and a line under it. Artists are round, with their name centred.
struct LibraryTile: View {
    let item: LibraryItem

    var body: some View {
        let centred = item.kind == .artist
        VStack(alignment: centred ? .center : .leading, spacing: 0) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        LibraryArt(item: item, size: proxy.size.width, radius: 12)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if item.isShared, !item.people.isEmpty {
                        FaceStack(people: item.people, size: 22, ring: .black.opacity(0.6))
                            .padding(3)
                            .background(.black.opacity(0.5), in: .capsule)
                            .background(.ultraThinMaterial.opacity(0.6), in: .capsule)
                            .padding(8)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if item.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.pulse500)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.5), in: .capsule)
                            .padding(8)
                    }
                }
            Text(item.name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 8)
            Text(item.subtitle)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 2)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.accessibilityLabel)
        .accessibilityAddTraits(.isButton)
    }
}

// The list: art, the name, and a line led by small icons; faces on the right of shared playlists.
struct LibraryRow: View {
    let item: LibraryItem
    var artSize: CGFloat = 56
    var faces = true
    var horizontalPadding: CGFloat = 20

    var body: some View {
        HStack(spacing: 14) {
            LibraryArt(item: item, size: artSize, radius: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 16, weight: .semibold))
                    .tracking(-0.16)
                    .foregroundStyle(.white)
                HStack(spacing: 5) {
                    LibraryFlags(item: item)
                    Text(item.subtitle)
                }
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if faces, item.isShared, item.people.count > 1 {
                FaceStack(people: item.people, size: 24)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 7)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.accessibilityLabel)
        .accessibilityAddTraits(.isButton)
    }
}

// A filter chip: white when on, a faint fill when off.
struct LibraryChip<Label: View>: View {
    let on: Bool
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(on ? .black : .white)
                .padding(.horizontal, 14)
                .frame(minWidth: 34, minHeight: 34)
                .background(on ? Color.white : Color.white.opacity(0.06), in: .capsule)
                .overlay {
                    if !on { Capsule().strokeBorder(.white.opacity(0.08)) }
                }
        }
        .buttonStyle(PressScale())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
