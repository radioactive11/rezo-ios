import AppIntents
import SwiftUI
import WidgetKit

// Trending: the chart's number one (small), or its top five (large).

struct TrendingArt {
    // The number one's cover, shaded for the text on it.
    var hero: CGImage?
    // The other rows' covers, by album id.
    var covers: [String: CGImage] = [:]
}

struct TrendingSmall: View {
    let chart: TrendingChart?
    let art: TrendingArt

    static let shade: Art.Shade = [(0, 0.34), (0.4, 0.1), (1, 0.84)]

    var body: some View {
        HomeFrame { size in
            let u = Unit(small: size)
            if let chart, let top = chart.albums.first {
                ZStack(alignment: .topLeading) {
                    if let hero = art.hero { Picture(hero) }
                    BigRank(size: u(88), unit: u.k)
                        .pinned(.topLeading, u(11), u(4))
                    CoverPill(text: chart.title, unit: u.k)
                        .padding(.leading, u(56))
                        .pinned(.topTrailing, u(13), u(14))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(top.title)
                            .font(.system(size: u(16), weight: .semibold))
                            .tracking(u(-0.32))
                        HStack(spacing: u(7)) {
                            Text(top.artist)
                                .font(.system(size: u(13)))
                                .foregroundStyle(.inkSoft)
                            MoveLabel(move: top.move, unit: u.k)
                        }
                    }
                    .lineLimit(1)
                    .padding(.trailing, u(12))
                    .pinned(.bottomLeading, u(14), u(13))
                }
            } else {
                EmptyNote(icon: "chart.bar.fill", title: "Trending", detail: "The chart couldn’t load. It’ll try again soon.", unit: u.k)
            }
        }
    }
}

struct TrendingLarge: View {
    @Environment(\.clearLook) private var clear
    let chart: TrendingChart?
    let art: TrendingArt

    static let shade: Art.Shade = [(0, 0.3), (0.4, 0.05), (1, 0.82)]
    static let heroHeight: CGFloat = 154
    static let coverSide: CGFloat = 36

    var body: some View {
        HomeFrame { size in
            let u = Unit(wide: size)
            if let chart, let top = chart.albums.first {
                // The design's five rows end 9 points from the bottom; a taller widget spreads them.
                let row = min((size.height - u(161) - u(9)) / 4, u(52))
                ZStack(alignment: .topLeading) {
                    Link(destination: top.link) { hero(chart, top, u) }
                        .frame(height: u(Self.heroHeight))
                    Button(intent: PlayItemIntent(top.source, resumes: false)) {
                        RoundPlay(playing: false, side: u(44), icon: u(20), color: .white)
                    }
                    .plainButton()
                    .accessibilityLabel("Play \(top.title)")
                    .offset(x: size.width - u(14) - u(44), y: u(Self.heroHeight) - u(12) - u(44))
                    VStack(spacing: 0) {
                        ForEach(Array(chart.albums.dropFirst().prefix(4).enumerated()), id: \.element.id) { index, album in
                            Link(destination: album.link) { self.row(index + 2, album, u) }
                                .frame(height: row)
                        }
                    }
                    .padding(EdgeInsets(top: u(161), leading: u(14), bottom: 0, trailing: u(16)))
                }
            } else {
                EmptyNote(icon: "chart.bar.fill", title: "Trending", detail: "The chart couldn’t load. It’ll try again soon.", unit: u.k)
            }
        }
    }

    private func hero(_ chart: TrendingChart, _ top: ChartAlbum, _ u: Unit) -> some View {
        ZStack(alignment: .topLeading) {
            if let hero = art.hero { Picture(hero) } else { Color.white.opacity(0.06) }
            BigRank(size: u(96), unit: u.k)
                .pinned(.topLeading, u(13), u(6))
            CoverPill(text: chart.title, unit: u.k)
                .pinned(.topTrailing, u(14), u(14))
            VStack(alignment: .leading, spacing: 0) {
                Text(top.title)
                    .font(.system(size: u(20), weight: .bold))
                    .tracking(u(-0.6))
                HStack(spacing: u(8)) {
                    Text(top.artist)
                        .font(.system(size: u(13.5)))
                        .foregroundStyle(.inkSoft)
                    MoveLabel(move: top.move, unit: u.k)
                }
            }
            .lineLimit(1)
            .padding(.trailing, u(76))
            .pinned(.bottomLeading, u(16), u(13))
        }
    }

    private func row(_ rank: Int, _ album: ChartAlbum, _ u: Unit) -> some View {
        HStack(spacing: u(10)) {
            Text("\(rank)")
                .font(.system(size: u(16), weight: .bold))
                .frame(width: u(14))
            Thumb(image: art.covers[album.id], side: u(Self.coverSide), radius: u(8))
            VStack(alignment: .leading, spacing: 0) {
                Text(album.title)
                    .font(.system(size: u(14.5), weight: .semibold))
                    .tracking(u(-0.145))
                Text(album.artist)
                    .font(.system(size: u(12.5)))
                    .foregroundStyle(clear ? .white.opacity(0.9) : .gray300)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            MoveLabel(move: album.move, unit: u.k)
        }
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
    }
}

// The number one's big "1".
private struct BigRank: View {
    @Environment(\.clearLook) private var clear
    let size: CGFloat
    let unit: CGFloat

    var body: some View {
        GeistText("1", size: size, weight: 800, tracking: -0.07, leading: 1)
            .shadow(color: .black.opacity(clear ? 0 : 0.35), radius: 7 * unit, y: 2 * unit)
            .accessibilityLabel("Number 1")
    }
}

// How far an album has moved up or down the chart, or NEW.
private struct MoveLabel: View {
    @Environment(\.clearLook) private var clear
    let move: ChartMove
    let unit: CGFloat

    var body: some View {
        switch move {
        case .none:
            EmptyView()
        case .up(let places):
            arrow("arrowtriangle.up.fill", places, .rising)
                .accessibilityLabel("Up \(places)")
        case .down(let places):
            arrow("arrowtriangle.down.fill", places, .falling)
                .accessibilityLabel("Down \(places)")
        case .new:
            Text("NEW")
                .font(.system(size: 11 * unit, weight: .bold))
                .tracking(0.44 * unit)
                .foregroundStyle(clear ? .white : .pulse500)
                .padding(.horizontal, 5 * unit)
                .padding(.vertical, 2 * unit)
                .background(clear ? .white.opacity(0.2) : .pulse500.opacity(0.16), in: .rect(cornerRadius: 4 * unit))
                .fixedSize()
        }
    }

    private func arrow(_ icon: String, _ places: Int, _ color: Color) -> some View {
        HStack(spacing: 3 * unit) {
            Image(systemName: icon).font(.system(size: 8 * unit))
            Text("\(places)").font(.system(size: 12 * unit, weight: .semibold))
        }
        .foregroundStyle(clear ? .white : color)
        .fixedSize()
        .accessibilityElement(children: .ignore)
    }
}
