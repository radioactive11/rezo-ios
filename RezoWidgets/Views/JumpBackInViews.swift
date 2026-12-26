import AppIntents
import SwiftUI
import WidgetKit

// Jump back in: the last thing you played, and four before it. Each plays from where you left it.

struct JumpBackInArt {
    // The first one's cover, shaded for the text on it.
    var hero: CGImage?
    // The others', by RecentItem.id.
    var covers: [String: CGImage] = [:]
}

struct JumpBackInMedium: View {
    let items: [RecentItem]
    let art: JumpBackInArt

    static let shade: Art.Shade = [(0.15, 0), (0.6, 0.62), (1, 0.85)]
    static let heroWidth: CGFloat = 180
    static let tile: CGFloat = 63

    var body: some View {
        HomeFrame { size in
            let u = Unit(wide: size)
            if let first = items.first {
                ZStack(alignment: .topLeading) {
                    Link(destination: first.link) { hero(first, u) }
                        .frame(width: u(Self.heroWidth), height: size.height)
                    Button(intent: PlayItemIntent(first.source, resumes: true)) {
                        RoundPlay(playing: false, side: u(44), icon: u(20), color: .white)
                    }
                    .plainButton()
                    .accessibilityLabel("Play \(first.title)")
                    .offset(x: u(Self.heroWidth) - u(12) - u(44), y: size.height - u(12) - u(44))
                    tiles(u)
                        .frame(height: size.height)
                        .padding(.leading, size.width - u(12) - u(134))
                }
            } else {
                EmptyNote(icon: "clock.arrow.circlepath", title: "Jump back in", detail: "What you play in Rezo on this iPhone shows up here", unit: u.k)
            }
        }
    }

    private func hero(_ item: RecentItem, _ u: Unit) -> some View {
        ZStack(alignment: .topLeading) {
            if let hero = art.hero { Picture(hero) } else { Color.white.opacity(0.08) }
            VStack(alignment: .leading, spacing: u(3)) {
                Text(item.title)
                    .font(.system(size: u(17), weight: .bold))
                    .tracking(u(-0.51))
                    .lineSpacing(u(-2))
                    .lineLimit(3)
                Text(item.kind.label)
                    .font(.system(size: u(12.5)))
                    .foregroundStyle(.inkSoft)
                    .lineLimit(1)
            }
            .padding(.trailing, u(62))
            .pinned(.bottomLeading, u(14), u(14))
        }
    }

    // Two by two; a place with nothing in it yet stays a faint square.
    private func tiles(_ u: Unit) -> some View {
        VStack(spacing: u(8)) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: u(8)) {
                    ForEach(0..<2, id: \.self) { column in
                        let index = 1 + row * 2 + column
                        if index < items.count {
                            let item = items[index]
                            Button(intent: PlayItemIntent(item.source, resumes: true)) {
                                Thumb(image: art.covers[item.id], side: u(Self.tile), radius: u(10))
                            }
                            .plainButton()
                            .accessibilityLabel("Play \(item.title)")
                        } else {
                            RoundedRectangle(cornerRadius: u(10), style: .continuous)
                                .fill(.white.opacity(0.06))
                                .frame(width: u(Self.tile), height: u(Self.tile))
                        }
                    }
                }
            }
        }
    }
}
