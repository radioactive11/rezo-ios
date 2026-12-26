import SwiftUI

// A section's title (21pt bold), with a chevron when tapping it does something.
private struct SectionTitle: View {
    let title: String
    var chevron = false
    var turned = false

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.42)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.gray500)
                    .rotationEffect(.degrees(turned ? 90 : 0))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .accessibilityAddTraits(.isHeader)
    }
}

private let shimmer = Color.white.opacity(0.06)

// Popular: the top songs as 64pt rows (rank, cover, title over album). Tapping a row plays it with
// the rest after it. The header shows all of them (up to 10) or five.
struct PopularSection: View {
    let model: ArtistModel
    @Environment(Player.self) private var player
    @State private var all = false

    private static let shown = 5

    var body: some View {
        let songs = model.topSongs.value ?? []
        VStack(alignment: .leading, spacing: 0) {
            if songs.count > Self.shown {
                Button {
                    Haptics.select()
                    withAnimation(.rezo(0.3)) { all.toggle() }
                } label: {
                    SectionTitle(title: "Popular", chevron: true, turned: all)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(all ? "Popular: show five songs" : "Popular: show all \(songs.count) songs")
            } else {
                SectionTitle(title: "Popular")
            }

            switch model.topSongs {
            case .loading:
                ForEach(0..<Self.shown, id: \.self) { _ in
                    HStack(spacing: 14) {
                        Color.clear.frame(width: 16)
                        shimmer.frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 8) {
                            shimmer.frame(width: 160, height: 14).clipShape(.capsule)
                            shimmer.frame(width: 96, height: 11).clipShape(.capsule)
                        }
                    }
                    .frame(height: 64)
                    .padding(.horizontal, 20)
                }
            case .failed:
                note("Top songs aren’t available right now.")
            case .loaded(let songs) where songs.isEmpty:
                note("No top songs yet.")
            case .loaded(let songs):
                ForEach(Array((all ? songs : Array(songs.prefix(Self.shown))).enumerated()), id: \.element.id) { i, song in
                    PopularRow(rank: i + 1, track: song, current: song.id == player.track?.id, playing: player.isPlaying) {
                        Haptics.tap()
                        player.play(songs, at: i, from: "Top songs · \(model.name)", source: model.source)
                    }
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.gray400)
            .padding(.horizontal, 20)
    }
}

private struct PopularRow: View {
    let rank: Int
    let track: Track
    let current: Bool
    let playing: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text("\(rank)")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(current ? Color.pulse500 : .gray500)
                    .frame(width: 16)
                RemoteImage(url: Artwork.url(track.image, pixels: 144))
                    .frame(width: 48, height: 48)
                    .overlay {
                        if current && playing {
                            ZStack {
                                Color.black.opacity(0.45)
                                Image(systemName: "waveform")
                                    .font(.system(size: 18, weight: .semibold))
                                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(current ? Color.pulse500 : .white)
                    // Apple doesn't give play counts, so the album stands in.
                    if let album = track.album {
                        Text(album)
                            .font(.footnote)
                            .foregroundStyle(.gray400)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 64)
            .padding(.horizontal, 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .itemMenu(.track(track), showsArtist: false)
        .accessibilityLabel("\(current && playing ? "Pause" : "Play") \(track.title)")
    }
}

// The newest release as a card: cover, "Out now" (for 30 days) or its year, title, type and song
// count, and a play button.
struct LatestReleaseCard: View {
    let model: ArtistModel
    let release: Release

    @Environment(Player.self) private var player
    @Environment(Toaster.self) private var toaster
    @Environment(Router.self) private var router
    @State private var loading = false

    var body: some View {
        let playingThis = player.queue.contextName == release.title && player.track != nil

        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: "Latest release")
            HStack(spacing: 14) {
                RemoteImage(url: Artwork.url(release.image, pixels: 264))
                    .frame(width: 88, height: 88)
                    .clipShape(.rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        if release.isRecent {
                            Text("OUT NOW").foregroundStyle(.pulse500)
                        } else if let year = release.year {
                            Text(String(year)).foregroundStyle(.gray500)
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(0.6)
                    Text(release.title)
                        .font(.system(size: 18, weight: .bold))
                        .tracking(-0.36)
                        .padding(.top, 2)
                    Text(release.details)
                        .font(.footnote)
                        .foregroundStyle(.gray400)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    Haptics.tap()
                    Task { await play(playingThis) }
                } label: {
                    Group {
                        if loading {
                            ProgressView().tint(.black).controlSize(.small)
                        } else {
                            Image(systemName: playingThis && player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15))
                        }
                    }
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(.white, in: .circle)
                }
                .buttonStyle(PressScale())
                .accessibilityLabel("\(playingThis && player.isPlaying ? "Pause" : "Play") \(release.title)")
            }
            .padding(12)
            .background(Color(hex: 0x111113), in: .rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
            .onTapGesture { router.openAlbum(release.id) }
            .itemMenu(.album(MenuAlbum(release, artist: model.name, artistId: model.id)), showsArtist: false)
            .accessibilityAction(named: "Open \(release.title)") { router.openAlbum(release.id) }
            .padding(.horizontal, 16)
        }
    }

    // Its songs are looked up when it's played.
    private func play(_ playingThis: Bool) async {
        if playingThis {
            player.toggle()
            return
        }
        loading = true
        defer { loading = false }
        do {
            let tracks = try await model.tracks(of: release)
            if tracks.isEmpty {
                toaster.show("This release has no songs to play yet")
            } else {
                player.play(tracks, at: 0, from: release.title, source: .album(release.id, title: release.title, image: release.image))
            }
        } catch {
            toaster.show("Couldn’t play this release right now")
        }
    }
}

// Discography: every release as 140pt covers in a rail, newest first. The header opens them all.
struct DiscographyRail: View {
    let model: ArtistModel

    var body: some View {
        switch model.releases {
        case .failed:
            EmptyView()
        case .loaded(let releases) where releases.isEmpty:
            EmptyView()
        default:
            VStack(alignment: .leading, spacing: 0) {
                NavigationLink(value: DiscographyRoute(
                    artistId: model.id,
                    name: model.name,
                    releases: model.releases.value ?? [],
                    complete: model.releasesComplete
                )) {
                    SectionTitle(title: "Discography", chevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Discography: show every release")

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        if let releases = model.releases.value {
                            ForEach(releases) { release in
                                NavigationLink(value: AlbumRoute(id: release.id)) {
                                    ReleaseTile(release: release, size: 140)
                                }
                                .buttonStyle(PressScale())
                                .itemMenu(.album(MenuAlbum(release, artist: model.name, artistId: model.id)), showsArtist: false)
                            }
                        } else {
                            ForEach(0..<3, id: \.self) { _ in
                                VStack(alignment: .leading, spacing: 8) {
                                    shimmer.frame(width: 140, height: 140).clipShape(.rect(cornerRadius: 14))
                                    shimmer.frame(width: 96, height: 12).clipShape(.capsule)
                                }
                            }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            }
        }
    }
}

// A release's cover, title, and type with its year.
struct ReleaseTile: View {
    let release: Release
    let size: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            RemoteImage(url: Artwork.url(release.image, pixels: 420))
                .aspectRatio(1, contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: 14))
                .padding(.bottom, 6)
            Text(release.title)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(.white)
            Text(release.kindAndYear)
                .font(.caption)
                .foregroundStyle(.gray400)
        }
        .lineLimit(1)
        .frame(width: size, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// About: a card with a 180pt photo (fading into the card) carrying where they're from and when
// they were born or formed, then the bio cut to three lines; tapping the bio shows all of it.
struct AboutCard: View {
    let model: ArtistModel
    @State private var expanded = false

    var body: some View {
        if let artist = model.artist.value {
            let bio = artist.bio?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let facts = Self.facts(of: artist)
            if !bio.isEmpty || !facts.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle(title: "About")
                    VStack(alignment: .leading, spacing: 0) {
                        if let photo = model.aboutPhotoURL {
                            RemoteImage(url: photo)
                                .frame(height: 180)
                                .overlay {
                                    LinearGradient(
                                        stops: [.init(color: .clear, location: 0.4), .init(color: Color(hex: 0x111113, opacity: 0.95), location: 1)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                }
                                .overlay(alignment: .bottomLeading) {
                                    factList(facts)
                                        .padding(.horizontal, 16)
                                        .padding(.bottom, 12)
                                }
                        } else if !facts.isEmpty {
                            factList(facts)
                                .padding(.horizontal, 16)
                                .padding(.top, 16)
                        }

                        if bio.isEmpty {
                            Color.clear.frame(height: 16)
                        } else {
                            Button {
                                withAnimation(.rezo(0.3)) { expanded.toggle() }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(bio)
                                        .font(.system(size: 15))
                                        .lineSpacing(4)
                                        .foregroundStyle(.gray200)
                                        .lineLimit(expanded ? nil : 3)
                                        .multilineTextAlignment(.leading)
                                    Text(expanded ? "Show less" : "Read more")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.gray400)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.top, 12)
                                .padding(.bottom, 16)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(Color(hex: 0x111113))
                    .clipShape(.rect(cornerRadius: 22))
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    // Where they're from (the first part: "West Reading" of "West Reading, PA, United States") and
    // when they were born or formed.
    private static func facts(of artist: Artist) -> [(value: String, label: String)] {
        var facts: [(String, String)] = []
        if let origin = artist.origin, let place = origin.split(separator: ",").first {
            facts.append((place.trimmingCharacters(in: .whitespaces), "From"))
        }
        if let date = artist.bornOrFormed, !date.isEmpty {
            facts.append((date, artist.isGroup == true ? "Formed" : "Born"))
        }
        return facts
    }

    @ViewBuilder
    private func factList(_ facts: [(value: String, label: String)]) -> some View {
        if !facts.isEmpty {
            HStack(alignment: .top, spacing: 20) {
                ForEach(facts, id: \.label) { fact in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(fact.value)
                            .font(.system(size: 22, weight: .bold))
                            .tracking(-0.66)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(fact.label)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// Fans also like: similar artists as 96pt portraits in a rail, each opening their page.
struct FansAlsoLike: View {
    let model: ArtistModel

    var body: some View {
        switch model.similar {
        case .failed:
            EmptyView()
        case .loaded(let artists) where artists.isEmpty:
            EmptyView()
        default:
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle(title: "Fans also like")
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        if let artists = model.similar.value {
                            ForEach(artists) { artist in
                                NavigationLink(value: ArtistRoute(id: artist.amId)) {
                                    VStack(spacing: 8) {
                                        ArtistPortrait(artist: artist, size: 96)
                                        Text(artist.title)
                                            .font(.footnote.weight(.medium))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 96)
                                }
                                .buttonStyle(PressScale())
                                .itemMenu(.artist(artist))
                            }
                        } else {
                            ForEach(0..<4, id: \.self) { _ in
                                VStack(spacing: 8) {
                                    shimmer.frame(width: 96, height: 96).clipShape(.circle)
                                    shimmer.frame(width: 64, height: 11).clipShape(.capsule)
                                }
                            }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            }
        }
    }
}

// An artist's photo in a circle, or their initial when there's none.
struct ArtistPortrait: View {
    let artist: Artist
    let size: CGFloat

    var body: some View {
        ZStack {
            Color(hex: 0x1F1F23)
            if let url = Artwork.url(artist.image, pixels: Int(size * 3)) {
                RemoteImage(url: url)
            } else {
                Text(String(artist.title.prefix(1)).uppercased())
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.gray400)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}
