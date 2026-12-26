import Foundation

// App-wide settings.
nonisolated enum AppConfig {
    // Clerk's publishable key for the live instance (clerk.rezonance.in), the one live rezonance.in
    // uses. Publishable keys are public (the website sends its key to every browser), so it's safe
    // to ship in the app.
    static let clerkPublishableKey = "pk_live_Y2xlcmsucmV6b25hbmNlLmluJA"

    // Where Google or Discord sends you back after signing in. Clerk's default is
    // "<the app's ID>://callback", but every copy installed with SideStore or AltStore gets a
    // different app ID, so the app uses this one fixed address instead. It has to be on the
    // production Clerk instance's "Allowlist for mobile SSO redirect" (Native applications page).
    static let signInReturnScheme = linkScheme
    static let signInReturnURL = "\(signInReturnScheme)://callback"

    // The app's own links (rezo://album/…, see AppLink), registered in Info.plist. The web player
    // offers them as "Open in the app".
    static let linkScheme = "rezo"

    // The live rezo-srv, which accepts sign-ins from that Clerk instance.
    static let apiBaseURL = URL(string: "https://api.rezonance.in")!

    // The website, for links people share (rezonance.in/track/…).
    static let siteURL = URL(string: "https://rezonance.in")!

    // The legal pages don't exist yet (rezo-web's landing links hide them too). Set these and the
    // login screen's "Terms" and "Privacy Policy" turn into links.
    static let termsURL: URL? = nil
    static let privacyURL: URL? = nil
}
