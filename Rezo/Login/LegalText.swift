import SafariServices
import SwiftUI

// "By continuing you agree to Rezo's Terms and Privacy Policy." Each name opens its page in an
// in-app browser once AppConfig has its URL; until then it's plain white text.
struct LegalText: View {
    // The login screen's scale (see LoginView).
    let scale: CGFloat

    @State private var page: Page?
    // 12pt as designed, growing with the text size setting.
    @ScaledMetric(relativeTo: .caption) private var textSize: CGFloat = 12

    private struct Page: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        Text(copy)
            .font(.system(size: textSize * scale))
            .lineSpacing(1.5 * scale)
            .foregroundStyle(.gray400)
            .tint(.white)
            .multilineTextAlignment(.center)
            .environment(\.openURL, OpenURLAction { url in
                page = Page(url: url)
                return .handled
            })
            .sheet(item: $page) { page in
                SafariView(url: page.url).ignoresSafeArea()
            }
    }

    private var copy: AttributedString {
        var text = AttributedString("By continuing you agree to Rezo’s ")
        text += link("Terms", to: AppConfig.termsURL)
        text += AttributedString(" and ")
        text += link("Privacy Policy", to: AppConfig.privacyURL)
        text += AttributedString(".")
        return text
    }

    private func link(_ label: String, to url: URL?) -> AttributedString {
        var part = AttributedString(label)
        part.foregroundColor = .white
        part.link = url
        return part
    }
}

// Safari inside the app, for pages like Terms.
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
