# Rezo for iPhone

The iPhone app for [Rezo](https://rezonance.in): stream music, follow artists, make playlists with
friends and read synced lyrics. Sign in with Google or Discord.

## Install it (no App Store needed)

Rezo isn't on the App Store. You install it with **SideStore**, a free app that installs apps
using your own Apple account.

1. Set up SideStore on your iPhone. Follow the guide at
   [github.com/SideStore/SideStore](https://github.com/SideStore/SideStore). It needs a computer
   once, for the first setup.
2. In SideStore, add this source:

   ```
   https://github.com/radioactive11/rezo-ios/releases/latest/download/source.json
   ```

   Or download `Rezo.ipa` from [Releases](https://github.com/radioactive11/rezo-ios/releases) and
   open it with SideStore.
3. Open Rezo and sign in with Google or Discord.

Good to know:

- With a free Apple account, apps stop opening after **7 days** unless they're refreshed.
  SideStore refreshes them; open SideStore every few days to be sure.
- A free Apple account can have **3** of these apps on a phone at once, and SideStore is one of
  them.
- AltStore Classic works too, with the same source.
- Needs iOS 18 or newer.

## Build it yourself

You need a Mac with Xcode 26.1 or newer.

1. Open `Rezo.xcodeproj`.
2. Select the **Rezo** target → **Signing & Capabilities**. Pick your own **Team** and change the
   **Bundle Identifier** to something only you use (for example `com.yourname.rezo`).
3. Pick your iPhone at the top and press Run.

To make the install file without signing it: `scripts/build-ipa.sh`. It writes
`build/ipa/Rezo.ipa`.

After Google or Discord, sign-in returns to the app at `rezo://callback` (see
`Rezo/AppConfig.swift`). That address has to be on the Clerk instance's allowlist.

## Make a release

Push a version tag:

```
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions (`.github/workflows/release.yml`) builds `Rezo.ipa`, writes `source.json` and
publishes both on the Releases page. SideStore picks up the new version from the source.

## License

- The app's code: [GNU GPL v3](LICENSE). You can use and change it, but copies you hand out must
  stay open source under the same license.
- Fonts (Geist, Geist Mono, Anton, Caveat, Instrument Serif): SIL Open Font License 1.1, see
  [`Rezo/Fonts/OFL.txt`](Rezo/Fonts/OFL.txt).
- Code packages (Clerk iOS SDK, Nuke, PhoneNumberKit): MIT, see
  [`Rezo/ThirdPartyLicenses.txt`](Rezo/ThirdPartyLicenses.txt).
