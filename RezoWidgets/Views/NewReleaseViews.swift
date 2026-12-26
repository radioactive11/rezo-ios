import SwiftUI
import WidgetKit

// New from your artists: the newest release from anyone you follow, with the artist's photo.

struct NewReleaseArt {
    var cover: CGImage?
    var artist: CGImage?
}

struct NewReleaseSmall: View {
    @Environment(\.clearLook) private var clear
    let news: ReleaseNews
    let art: NewReleaseArt

    static let coverHeight: CGFloat = 103
    static let faceSide: CGFloat = 43

    var body: some View {
        HomeFrame { size in
            let u = Unit(small: size)
            switch news {
            case .release(let release):
                ZStack(alignment: .topLeading) {
                    Group {
                        if let cover = art.cover { Picture(cover) } else { Color.white.opacity(0.08) }
                    }
                    .frame(width: size.width, height: size.height - u(158 - Self.coverHeight))
                    if let face = art.artist {
                        Circle()
                            .strokeBorder(clear ? .white : .pulse500, lineWidth: u(2))
                            .background(clear ? .clear : .widgetGround, in: .circle)
                            .overlay { Picture(face).frame(width: u(Self.faceSide), height: u(Self.faceSide)) }
                            .frame(width: u(52), height: u(52))
                            .pinned(.bottomTrailing, u(12), u(32))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: u(1)) {
                        Text(release.when)
                            .font(.system(size: u(12), weight: .semibold))
                            .foregroundStyle(clear ? .white : .pulse500)
                        Text("\(release.title) · \(release.artist)")
                            .font(.system(size: u(15), weight: .semibold))
                            .tracking(u(-0.3))
                    }
                    .lineLimit(1)
                    .padding(.trailing, u(12))
                    .pinned(.bottomLeading, u(14), u(12))
                }
            case .followsNobody:
                EmptyNote(icon: "person.badge.plus", title: "New releases", detail: "Follow artists in Rezo to see their new music", unit: u.k)
            case .unavailable:
                EmptyNote(icon: "sparkles", title: "New releases", detail: "Couldn’t check right now. It’ll try again soon.", unit: u.k)
            }
        }
    }
}
