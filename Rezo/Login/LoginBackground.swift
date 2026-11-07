import CoreImage.CIFilterBuiltins
import SwiftUI

// The login screen's backdrop, bottom to top: the current album's colour washing down from the
// top and fading to black behind the headline and buttons, a soft spotlight from the top edge,
// and a little film grain.
struct LoginBackground: View {
    let record: FeaturedRecord

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height

            ZStack {
                Color.black

                // The album's colour (from the cover list). Crossfades when the cover changes.
                ZStack {
                    LinearGradient(
                        stops: [
                            .init(color: record.color, location: 0),
                            .init(color: record.color, location: 0.3),
                            .init(color: record.color.opacity(0.45), location: 0.5),
                            .init(color: .clear, location: 0.72),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .id(record.id)
                    .transition(.opacity)
                }
                .animation(.rezo(1.2), value: record.id)

                // The spotlight: an ellipse 60% of the screen wide and 55% tall, centred just above
                // the top edge, fading from 14% white to clear.
                RadialGradient(
                    stops: [.init(color: .white.opacity(0.14), location: 0), .init(color: .clear, location: 0.72)],
                    center: .center,
                    startRadius: 0,
                    endRadius: width * 0.6
                )
                .frame(width: width * 1.2, height: width * 1.2)
                .scaleEffect(x: 1, y: (height * 0.55) / (width * 0.6))
                .position(x: width / 2, y: height * -0.06)

                Self.grain
                    .resizable(resizingMode: .tile)
                    .blendMode(.overlay)
                    .opacity(0.07)
            }
            .frame(width: width, height: height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // A tile of random grey noise, made once.
    private static let grain: Image = {
        let noise = CIFilter.randomGenerator().outputImage!
            .cropped(to: CGRect(x: 0, y: 0, width: 220, height: 220))
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        guard let tile = CIContext().createCGImage(noise, from: noise.extent) else { return Image(systemName: "circle") }
        return Image(decorative: tile, scale: 2)
    }()
}
