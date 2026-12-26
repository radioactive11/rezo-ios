import AppIntents
import SwiftUI
import WidgetKit

// What the widgets share: their colours, how they scale, buttons, labels and empty states.

// The design was drawn at one iPhone's sizes (a small widget is 158 points wide). Others are a bit
// bigger or smaller, and everything grows or shrinks with them.
nonisolated struct Unit {
    let size: CGSize
    let k: CGFloat

    init(small size: CGSize) { self.init(size, width: 158) }
    init(wide size: CGSize) { self.init(size, width: 338) }

    private init(_ size: CGSize, width: CGFloat) {
        self.size = size
        k = size.width / width
    }

    func callAsFunction(_ value: CGFloat) -> CGFloat { value * k }
}

extension ShapeStyle where Self == Color {
    // The widgets' own background.
    static var widgetGround: Color { Color(hex: 0x111113) }
    static var inkSoft: Color { Color(hex: 0xEDEDF0) }
    static var rising: Color { Color(hex: 0x3DDC84) }
    static var falling: Color { Color(hex: 0xFF7A86) }
}

extension EnvironmentValues {
    // iOS's Clear and Tinted Home Screens: no background, no colours but the pictures'.
    var clearLook: Bool { widgetRenderingMode == .accented }
}

// A Home Screen widget's frame: finds its size, and keeps text light (the widgets are always dark).
struct HomeFrame<Content: View>: View {
    @ViewBuilder let content: (CGSize) -> Content

    var body: some View {
        GeometryReader { space in
            content(space.size)
                .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

// A picture (Art), filling its frame. Keeps its colours in the Clear and Tinted looks.
struct Picture: View {
    let image: CGImage

    init(_ image: CGImage) { self.image = image }

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .widgetAccentedRenderingMode(.fullColor)
    }
}

// A small square cover with rounded corners; plain grey until (or unless) it loads.
struct Thumb: View {
    let image: CGImage?
    let side: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Picture(image).scaledToFill()
            } else {
                Color.white.opacity(0.1)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}

// A round play or pause button: a black icon on `color`, or in the Clear look a white circle the icon
// is cut out of (black would turn white there too).
struct RoundPlay: View {
    @Environment(\.clearLook) private var clear
    let playing: Bool
    let side: CGFloat
    let icon: CGFloat
    var color = Color.pulse500

    var body: some View {
        if clear {
            Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white)
                .frame(width: side, height: side)
        } else {
            Circle()
                .fill(color)
                .frame(width: side, height: side)
                .overlay {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: icon))
                        .foregroundStyle(.black)
                }
        }
    }
}

// A label in a dark capsule, over a cover ("Trending"). Nothing dark shows in the Clear look, so
// there it's a pale one.
struct CoverPill: View {
    @Environment(\.clearLook) private var clear
    let text: String
    let unit: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: 12 * unit, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 9 * unit)
            .frame(height: 22 * unit)
            .background(clear ? Color.white.opacity(0.22) : .black.opacity(0.6), in: .capsule)
    }
}

// Nothing to show yet: what to do about it, under Rezo's name.
struct EmptyNote: View {
    let icon: String
    let title: String
    let detail: String
    let unit: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 22 * unit, weight: .semibold))
                .foregroundStyle(.pulse500)
            Spacer(minLength: 0)
            Text(title)
                .font(.system(size: 16 * unit, weight: .semibold))
                .tracking(-0.32 * unit)
                .lineLimit(2)
            Text(detail)
                .font(.system(size: 13 * unit))
                .foregroundStyle(.gray300)
                .lineLimit(3)
                .padding(.top, 2 * unit)
        }
        .minimumScaleFactor(0.8)
        .padding(EdgeInsets(top: 14 * unit, leading: 14 * unit, bottom: 13 * unit, trailing: 12 * unit))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

extension View {
    // A button that's just its picture, with nothing of iOS's own around it.
    func plainButton() -> some View { buttonStyle(.plain) }

    // Placed by its distance from the widget's edges, as the design's CSS does.
    func pinned(_ alignment: Alignment, _ x: CGFloat, _ y: CGFloat) -> some View {
        padding(alignment.horizontal == .trailing ? .trailing : .leading, x)
            .padding(alignment.vertical == .bottom ? .bottom : .top, y)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }
}

// "1:04".
nonisolated func clock(_ seconds: Double) -> String {
    let whole = Int(max(seconds, 0))
    let hours = whole / 3600, minutes = whole / 60 % 60, rest = whole % 60
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}
