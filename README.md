<p align="center">
  <img src="Rezo/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Rezo app icon">
</p>

<h1 align="center">Rezo for iPhone</h1>

<p align="center"><b>All the music. None of the ads. Every song at 320 kbps.</b></p>

<p align="center">
  The iPhone app for <a href="https://rezonance.in">Rezo</a>. Sign in with Google or Discord.
</p>

<p align="center">
  <img src="docs/screenshots/now-playing.jpg" width="200" alt="Now Playing screen">
  <img src="docs/screenshots/lyrics.jpg" width="200" alt="Synced lyrics">
  <img src="docs/screenshots/artist.jpg" width="200" alt="An artist page">
  <img src="docs/screenshots/genre.jpg" width="200" alt="A genre page with its top 10 albums">
</p>

## What it does

- **Play anything:** search songs, albums and artists, or browse by genre.
- **Lyrics that follow the song:** synced word by word, on the Now Playing screen.
- **Lyric cards:** pick up to 4 lines, choose from 10 styles, then share the image or save it to
  Photos.
- **Playlists with friends:** share an invite link and friends can add songs too.
- **Your library:** liked songs, your playlists and the artists you follow.
- **Artist and album pages:** top songs, albums and similar artists.
- **Keeps playing:** when your queue ends, Rezo plays similar music.
- **Lock screen:** moving album covers, and the album art on the Always On screen.
- **Widgets:** what's playing, its lyrics line by line, trending albums, new releases from your artists
  and what you played lately, on the Home Screen and the Lock Screen.
- **Long-press anything** for quick actions.

## Install it (no App Store needed)

Rezo isn't on the App Store. You install it with **SideStore**, a free app that installs apps
using your own Apple account.

1. Set up SideStore on your iPhone. Follow
   [SideStore's install guide](https://docs.sidestore.io/docs/installation/prerequisites). It
   needs a computer once, for the first setup.
2. In SideStore, add this source:

   ```
   https://github.com/radioactive11/rezo-ios/releases/latest/download/source.json
   ```

   Or download `Rezo.ipa` from [Releases](https://github.com/radioactive11/rezo-ios/releases) and
   open it with SideStore.
3. Open Rezo and sign in with Google or Discord.

You need:

- An iPhone with iOS 18 or newer.
- A free Apple account (for SideStore).
- A Google or Discord account (to sign in).

Good to know:

- With a free Apple account, apps stop opening after **7 days** unless they're refreshed.
  SideStore refreshes them; open SideStore every few days to be sure.
- A free Apple account can have **3** of these apps on a phone at once, and SideStore is one of
  them.
- AltStore Classic works too, with the same source.
- If SideStore or AltStore asks about app extensions while installing, keep them: they're the widgets.
- Only install Rezo from this repo's Releases page or the source above. A changed copy from
  somewhere else could steal your sign-in.

## Report a problem

Open an issue on the [Issues](https://github.com/radioactive11/rezo-ios/issues) page. Say what you
did, what happened, your iPhone model and iOS version, and which Rezo release you installed.

Issues are welcome for bugs and ideas. Pull requests aren't accepted.

## Build it yourself

You need a Mac with Xcode 26.1 or newer.

1. Open `Rezo.xcodeproj`.
2. Select the **Rezo** project (the blue icon) → **Build Settings**, search for `REZO_BUNDLE_ID` and
   change it to something only you use (for example `com.yourname.rezo`). The app, its widgets and
   the storage they share all take their names from it.
3. Select the **Rezo** target → **Signing & Capabilities** and pick your own **Team**. Do the same for
   the **RezoWidgets** target.
4. Pick your iPhone at the top and press Run.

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
