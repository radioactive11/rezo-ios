import SwiftUI

// The artist page (iOS artist handoff 20a "Hero stamp", as rezo-web's PhoneArtist builds it): a
// tall hero (the artist's motion video, else a still) with their name logo over it and Follow /
// Play / Shuffle under it; then Popular, the latest release, Discography, About and Fans also
// like. The hero lags behind the scroll, and the name fades into the top bar once it has scrolled
// away. Discography's header opens every release; each release opens its album page.
// Listener and follower counts aren't shown: Apple doesn't provide them.
struct ArtistView: View {
    @State private var model: ArtistModel
    @Environment(Player.self) private var player
    @Environment(Toaster.self) private var toaster
    // How far the page has scrolled.
    @State private var scrollY: CGFloat = 0

    // The background moves down at this share of the scroll, lagging behind the page.
    private static let parallax: CGFloat = 0.4
    // The name fades into the top bar once the hero is this close to scrolling away.
    private static let titleBeforeEnd: CGFloat = 80

    init(id: String) {
        _model = State(initialValue: ArtistModel(id: id))
    }

    var body: some View {
        GeometryReader { proxy in
            let heroHeight = min(max(proxy.size.height * 0.75, 480), 600)
            let pastHero = scrollY > heroHeight - proxy.safeAreaInsets.top - Self.titleBeforeEnd

            ScrollView {
                VStack(spacing: 0) {
                    ArtistHero(model: model, height: heroHeight, scrollY: scrollY, parallax: Self.parallax)
                    sections
                        .padding(.top, 28)
                        .padding(.bottom, 40)
                }
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, y in
                scrollY = y
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(model.name)
                        .font(.headline)
                        .lineLimit(1)
                        .opacity(pastHero ? 1 : 0)
                        .offset(y: pastHero ? 0 : 6)
                        .animation(.rezo(0.26), value: pastHero)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: AppConfig.siteURL.appending(path: "artist/\(model.id)"), subject: Text(model.name)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share \(model.name)")
                }
            }
            .modifier(TopShade(shown: pastHero))
        }
        .background(.black)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(model.name)
        .task { await model.load() }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 26) {
            PopularSection(model: model)
            if let latest = model.releases.value?.first {
                LatestReleaseCard(model: model, release: latest)
            }
            DiscographyRail(model: model)
            AboutCard(model: model)
            FansAlsoLike(model: model)
        }
    }
}

// The top bar's shade: none over the hero, a soft dark blur once it has scrolled away (iOS 26's
// scroll-edge effect; a dark bar before that).
struct TopShade: ViewModifier {
    let shown: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.scrollEdgeEffectHidden(!shown, for: .top)
        } else {
            content.toolbarBackground(shown ? .visible : .hidden, for: .navigationBar)
        }
    }
}

// The hero, up to 600pt tall. Its background is the artist's motion video over a still (their
// photo, else Apple's wide background image, else the latest cover), lagging behind the scroll;
// the video plays only while the hero is on screen. At its foot: the name logo (else the name in
// type) and the actions.
private struct ArtistHero: View {
    let model: ArtistModel
    let height: CGFloat
    let scrollY: CGFloat
    let parallax: CGFloat

    @Environment(Player.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color(hex: 0x111113)
            .frame(height: height)
            .overlay {
                ZStack {
                    RemoteImage(url: model.photoURL, placeholder: Color(hex: 0x111113))
                    if let video = model.videoURL, !reduceMotion {
                        MotionArtwork(url: video, playing: scrollY < height)
                            .id(video)
                    }
                }
                .offset(y: min(max(scrollY, 0), height) * parallax)
            }
            // Keeps the top bar and the text at the foot readable over any background.
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.4), location: 0),
                        .init(color: .clear, location: 0.25),
                        .init(color: .clear, location: 0.5),
                        .init(color: .black, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            .overlay(alignment: .bottom) {
                VStack(spacing: 16) {
                    ArtistName(name: model.name, logoURL: model.logoURL)
                    actions
                        .padding(.top, 4)
                    if let error = model.followError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .foregroundStyle(.white)
    }

    // Follow · Play · Shuffle: Play in the middle, a round button the same size either side.
    private var actions: some View {
        let songs = model.topSongs.value ?? []
        let fromHere = songs.contains { $0.id == player.track?.id }
        let playingHere = fromHere && player.isPlaying

        return HStack(spacing: 20) {
            followButton

            Button {
                Haptics.tap()
                // The top songs from #1, or pause / resume if they're what's playing.
                if fromHere {
                    player.toggle()
                } else if !songs.isEmpty {
                    player.play(songs, at: 0, from: "Top songs · \(model.name)", source: model.source)
                }
            } label: {
                Image(systemName: playingHere ? "pause.fill" : "play.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(.pulse500, in: .circle)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PressScale())
            .disabled(songs.isEmpty)
            .opacity(songs.isEmpty ? 0.5 : 1)
            .accessibilityLabel(playingHere ? "Pause" : "Play")

            Button {
                Haptics.tap()
                guard !songs.isEmpty else { return }
                // The top songs in random order, with shuffle left on.
                if !player.queue.shuffle { player.toggleShuffle() }
                player.play(songs.shuffled(), at: 0, from: "Top songs · \(model.name)", source: model.source)
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .modifier(GlassCircle())
            }
            .buttonStyle(PressScale())
            .disabled(songs.isEmpty)
            .opacity(songs.isEmpty ? 0.5 : 1)
            .accessibilityLabel("Shuffle")
        }
    }

    // + to follow, ✓ once you do (here or from a menu elsewhere), which unfollows with a tap.
    private var followButton: some View {
        let following = model.following || library.isFollowing(model.id)
        // The library's copy, if the page's own details didn't load.
        let artist = model.artist.value ?? library.artists.first { $0.amId == model.id }

        return Button {
            Haptics.tap()
            guard let artist else { return }
            if following {
                model.unfollowed()
                Task { await library.unfollow(artist) }
            } else {
                Task {
                    await model.follow()
                    if model.following { library.followed(artist) }
                }
            }
        } label: {
            Image(systemName: following ? "checkmark" : "plus")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .modifier(GlassCircle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressScale())
        .disabled(artist == nil)
        .accessibilityLabel(following ? "Following" : "Follow")
        .accessibilityHint(following ? "Unfollows \(model.name)" : "")
    }
}

// The artist's name logo, fitted inside 300 × 100 at its own shape with a soft shadow (about its
// height is kept while it loads). Without one, or if it fails, the name in type: 60pt bold on one
// line, smaller for longer names.
private struct ArtistName: View {
    let name: String
    let logoURL: URL?

    var body: some View {
        Group {
            if let logoURL {
                AsyncImage(url: logoURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 300, maxHeight: 100)
                            .shadow(color: .black.opacity(0.35), radius: 15, y: 6)
                            .transition(.opacity)
                    case .failure:
                        typed
                    default:
                        Color.clear.frame(height: 80)
                    }
                }
            } else {
                typed
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isHeader)
    }

    private var typed: some View {
        Text(name)
            .font(Geist.font(size: 60, weight: 700))
            .tracking(-3)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
    }
}
