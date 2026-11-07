import SwiftUI

// The first screen someone signed out sees: covers turning over, the brand line, and the ways in.
// One screen handles both sign-up and log-in. Design: iOS handoff 30a "Cover flow".
struct LoginView: View {
    @State private var index = 0
    @State private var signIn = SocialSignIn()

    private let records = FeaturedRecord.all

    // The design's screen (iPhone 16 Pro), in points. Every size and position below is the
    // design's, multiplied by `scale`.
    private static let design = CGSize(width: 402, height: 874)

    var body: some View {
        GeometryReader { proxy in
            // The design scaled to fit the screen: 1:1 on an iPhone 16 Pro, 9% bigger on a Pro Max
            // (the same shape), and a smaller copy, centred, on a shorter phone like the iPhone SE.
            let scale = min(proxy.size.width / Self.design.width, proxy.size.height / Self.design.height)

            ZStack {
                LoginBackground(record: records[index])

                ZStack(alignment: .top) {
                    Image("RezoLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 24 * scale)
                        .offset(y: 68 * scale)
                        .accessibilityLabel("Rezo")

                    CoverFlow(records: records, size: 204 * scale, index: $index)
                        .offset(y: 146 * scale)

                    NowShowing(record: records[index], scale: scale)
                        .padding(.horizontal, 40 * scale)
                        .offset(y: 412 * scale)

                    // Where the design has the headline, then its first two buttons (Apple and
                    // Google there; Google and Discord here).
                    VStack(spacing: 0) {
                        Headline(scale: scale)
                            .padding(.bottom, 32 * scale)
                        AuthButtons(signIn: signIn, scale: scale)
                    }
                    .padding(.horizontal, 20 * scale)
                    .offset(y: Headline.top * scale)

                    // In the design's third row (its email button), a failed sign-in says why.
                    if let error = signIn.error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.danger)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20 * scale)
                            .offset(y: 760 * scale)
                            .transition(.opacity.combined(with: .offset(y: 6)))
                    }

                    // 42pt above the bottom edge, as designed.
                    LegalText(scale: scale)
                        .padding(.horizontal, 20 * scale)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 42 * scale)
                }
                .frame(width: Self.design.width * scale, height: Self.design.height * scale)
                .animation(.rezo(0.3), value: signIn.error)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // Positions are measured from the top of the screen, status bar included, as in the design.
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// The album in the middle, under the carousel. Rises in each time it changes.
private struct NowShowing: View {
    let record: FeaturedRecord
    let scale: CGFloat

    // 15pt and 13pt as designed, growing with the text size setting.
    @ScaledMetric(relativeTo: .subheadline) private var titleSize: CGFloat = 15
    @ScaledMetric(relativeTo: .footnote) private var artistSize: CGFloat = 13

    var body: some View {
        ZStack {
            VStack(spacing: 2 * scale) {
                Text(record.title)
                    .font(.system(size: titleSize * scale, weight: .semibold))
                Text(record.artist)
                    .font(.system(size: artistSize * scale))
                    .foregroundStyle(.gray400)
            }
            .lineLimit(1)
            .id(record.id)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10 * scale)), removal: .identity))
        }
        .frame(maxWidth: .infinity)
        .animation(.rezo(0.5), value: record.id)
        // The carousel already tells VoiceOver which album is showing.
        .accessibilityHidden(true)
    }
}

// "All the music. / None of the ads." in Geist, 40pt, set solid. Display text: it keeps its size
// whatever the text size setting.
private struct Headline: View {
    let scale: CGFloat

    // Where the design's headline starts: the bottom block (headline 80, gap 32, buttons 56 + 10 +
    // 56 + 10 + 46, gap 14, legal line 17.4) sits 42pt above the bottom of the 874pt screen. Less
    // 6pt, as Geist's lines are 52pt tall at 40pt and the design's are 40.
    static let top: CGFloat = 874 - 42 - (80 + 32 + 178 + 14 + 17.4) - 6

    var body: some View {
        VStack(spacing: -12 * scale) {
            Text("All the music.")
                .font(Geist.font(size: 40 * scale, weight: 600))
            Text("None of the ads.")
                .font(Geist.font(size: 40 * scale, weight: 300))
                .foregroundStyle(.gray300)
        }
        .tracking(-1.8 * scale)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
