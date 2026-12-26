import SwiftUI

// What the Search page shows (iOS Explore + Search handoff 22c, as rezo-web's phone search builds
// it): while the bar is empty, Recent (if there's anything in it) and then `browse` (Explore); as
// you type, live results: the top result, up to four songs, and rails of artists and albums.
// Not here until the API has them: playlists in results and dictation.
struct SearchContent<Browse: View>: View {
    let model: SearchModel
    let recents: RecentSearches
    @ViewBuilder let browse: Browse

    var body: some View {
        if model.trimmed.isEmpty {
            VStack(alignment: .leading, spacing: 28) {
                if !recents.items.isEmpty {
                    RecentList(recents: recents) { text in model.query = text }
                }
                browse
            }
        } else {
            SearchResultsView(model: model, recents: recents)
        }
    }
}

// Recent searches and opened results, up to six, each removable. Tapping a search runs it again;
// tapping a result opens it (or plays the song).
private struct RecentList: View {
    let recents: RecentSearches
    let onSearch: (String) -> Void

    @Environment(Router.self) private var router
    @Environment(Player.self) private var player

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SearchHeading(title: "Recent") {
                Button("Clear") { withAnimation(.rezo(0.25)) { recents.clear() } }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.pulse500)
            }
            ForEach(recents.items.prefix(6)) { item in
                row(item)
            }
        }
    }

    private func row(_ item: RecentSearches.Item) -> some View {
        let (title, subtitle) = Self.text(item)
        return HStack(spacing: 12) {
            Button {
                Haptics.tap()
                open(item)
            } label: {
                HStack(spacing: 12) {
                    switch item {
                    case .query:
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 19))
                            .foregroundStyle(.gray400)
                            .frame(width: 48, height: 48)
                            .background(Color(hex: 0x18181B), in: .circle)
                    case .artist(let opened):
                        RemoteImage(url: Artwork.url(opened.image, pixels: 144))
                            .frame(width: 48, height: 48)
                            .clipShape(.circle)
                    case .album(let opened), .song(let opened, _):
                        RemoteImage(url: Artwork.url(opened.image, pixels: 144))
                            .frame(width: 48, height: 48)
                            .clipShape(.rect(cornerRadius: 10))
                    }
                    RowText(title: title, subtitle: subtitle)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .itemMenu(ifAny: Self.subject(item))

            Button {
                withAnimation(.rezo(0.25)) { recents.remove(item) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.gray400)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(title) from recent searches")
        }
        .frame(height: 62)
        .padding(.horizontal, 20)
    }

    private func open(_ item: RecentSearches.Item) {
        switch item {
        case .query(let text): onSearch(text)
        case .artist(let opened): router.openArtist(opened.id)
        case .album(let opened): router.openAlbum(opened.id)
        case .song(_, let track):
            recents.add(item)
            player.play([track], at: 0, from: "Search")
        }
    }

    private static func subject(_ item: RecentSearches.Item) -> MenuSubject? {
        switch item {
        case .query: nil
        case .artist(let opened): .artist(Artist(amId: opened.id, title: opened.title, image: opened.image))
        case .album(let opened): .album(MenuAlbum(id: opened.id, title: opened.title, artist: nil, image: opened.image ?? ""))
        case .song(_, let track): .track(track)
        }
    }

    private static func text(_ item: RecentSearches.Item) -> (String, String) {
        switch item {
        case .query(let text): (text, "Search")
        case .artist(let opened), .album(let opened), .song(let opened, _): (opened.title, opened.subtitle)
        }
    }
}

// The results: the top result, then up to four songs, and rails of artists and albums.
private struct SearchResultsView: View {
    let model: SearchModel
    let recents: RecentSearches

    @Environment(Player.self) private var player
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster

    var body: some View {
        if let results = model.results {
            if results.failed {
                Empty(title: "Search isn’t available right now", hint: "Check your connection and try again in a moment.")
            } else if results.isEmpty {
                Empty(title: "No results for “\(results.query)”", hint: "Check the spelling, or try an artist or song name.")
            } else {
                found(results)
                    .opacity(model.stale ? 0.6 : 1)
                    .animation(.easeOut(duration: 0.16), value: model.stale)
            }
        } else {
            ResultsSkeleton()
        }
    }

    private func found(_ results: SearchModel.Results) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if let top = model.topResult {
                VStack(alignment: .leading, spacing: 0) {
                    SearchHeading(title: "Top result")
                    TopResultCard(top: top, onOpen: { open(top, in: results) }, onPlay: { play(top, in: results) })
                }
            }
            if !results.songs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    SearchHeading(title: "Songs")
                    ForEach(Array(results.songs.prefix(4).enumerated()), id: \.element.id) { index, track in
                        ResultSongRow(track: track, current: track.id == player.track?.id, playing: player.isPlaying) {
                            playSong(index, in: results)
                        }
                    }
                }
            }
            if !results.artists.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    SearchHeading(title: "Artists")
                    Rail(spacing: 16) {
                        ForEach(results.artists.prefix(8)) { artist in
                            Button { openArtist(artist) } label: {
                                VStack(spacing: 7) {
                                    ArtistPortrait(artist: artist, size: 84)
                                    Text(artist.title)
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .frame(width: 84)
                            }
                            .buttonStyle(PressScale())
                            .itemMenu(.artist(artist))
                        }
                    }
                }
            }
            if !results.albums.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    SearchHeading(title: "Albums")
                    Rail(spacing: 12) {
                        ForEach(results.albums.prefix(8)) { album in
                            Button { openAlbum(album) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    RemoteImage(url: Artwork.url(album.image, pixels: 400))
                                        .frame(width: 132, height: 132)
                                        .clipShape(.rect(cornerRadius: 14))
                                        .padding(.bottom, 5)
                                    Text(album.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                    Text(Self.albumSubtitle(album))
                                        .font(.caption)
                                        .foregroundStyle(.gray400)
                                }
                                .lineLimit(1)
                                .frame(width: 132, alignment: .leading)
                            }
                            .buttonStyle(PressScale())
                            .itemMenu(.album(MenuAlbum(album)))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func openArtist(_ artist: Artist) {
        recents.add(.artist(.init(id: artist.amId, title: artist.title, subtitle: "Artist", image: artist.image)))
        router.openArtist(artist.amId)
    }

    private func openAlbum(_ album: AlbumResult) {
        recents.add(.album(.init(id: album.amId, title: album.title, subtitle: Self.albumSubtitle(album), image: album.image)))
        router.openAlbum(album.amId)
    }

    // A tapped song plays on its own, with autoplay's similar songs after it, as on rezo-web (or
    // pauses / resumes if it's the one that's on).
    private func playSong(_ index: Int, in results: SearchModel.Results) {
        let track = results.songs[index]
        recents.add(.song(.init(id: track.id, title: track.title, subtitle: "Song · \(track.artist)", image: track.image), track))
        Haptics.tap()
        player.play([track], at: 0, from: "Search")
    }

    // The card opens the artist or album (or plays the song).
    private func open(_ top: SearchModel.TopResult, in results: SearchModel.Results) {
        switch top {
        case .artist(let artist): openArtist(artist)
        case .album(let album): openAlbum(album)
        case .song(_, let index): playSong(index, in: results)
        }
    }

    // Its play button: the artist's top songs, the album from track 1, or the song.
    private func play(_ top: SearchModel.TopResult, in results: SearchModel.Results) {
        Haptics.tap()
        switch top {
        case .song(_, let index):
            playSong(index, in: results)
        case .artist(let artist):
            Task {
                let songs: [TopSong]? = try? await API.get(
                    "/api/v1/artists/top-songs",
                    query: [URLQueryItem(name: "am_id", value: artist.amId)]
                )
                let tracks = (songs ?? []).map { Track($0, artistId: artist.amId) }
                if tracks.isEmpty {
                    toaster.show(songs == nil ? "Couldn’t play that right now" : "No songs from \(artist.title) to play yet")
                } else {
                    let source = PlaySource.artist(artist.amId, name: artist.title, image: artist.image)
                    player.play(tracks, at: 0, from: "Top songs · \(artist.title)", source: source)
                }
            }
        case .album(let album):
            Task {
                do {
                    let tracks = try await Tracklists.tracks(of: album.amId)
                    if tracks.isEmpty {
                        toaster.show("\(album.title) can’t be played yet")
                    } else {
                        let title = Release.plainTitle(album.title)
                        player.play(tracks, at: 0, from: title, source: .album(album.amId, title: title, image: album.image))
                    }
                } catch {
                    toaster.show("Couldn’t play that right now")
                }
            }
        }
    }

    static func albumSubtitle(_ album: AlbumResult) -> String {
        album.artistName.map { "Album · \($0)" } ?? "Album"
    }
}

// The top result: a card that opens the artist or album (or plays the song), with an orange play
// button: the artist's top songs, the album, or the song.
private struct TopResultCard: View {
    let top: SearchModel.TopResult
    let onOpen: () -> Void
    let onPlay: () -> Void

    @Environment(Player.self) private var player

    var body: some View {
        let (title, subtitle, image, round, isCurrent) = describe()
        let pause = isCurrent && player.isPlaying

        HStack(spacing: 14) {
            Button(action: onOpen) {
                HStack(spacing: 14) {
                    RemoteImage(url: Artwork.url(image, pixels: 252))
                        .frame(width: 84, height: 84)
                        .clipShape(round ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 14)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 22, weight: .bold))
                            .tracking(-0.44)
                            .foregroundStyle(.white)
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.gray400)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .itemMenu(subject)

            Button(action: onPlay) {
                Image(systemName: pause ? "pause.fill" : "play.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(.pulse500, in: .circle)
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("\(pause ? "Pause" : "Play") \(title)")
        }
        .padding(14)
        .background(Color(hex: 0x111113), in: .rect(cornerRadius: 22))
        .padding(.horizontal, 16)
    }

    private var subject: MenuSubject {
        switch top {
        case .artist(let artist): .artist(artist)
        case .album(let album): .album(MenuAlbum(album))
        case .song(let track, _): .track(track)
        }
    }

    private func describe() -> (String, String, String?, Bool, Bool) {
        switch top {
        case .artist(let artist):
            (artist.title, "Artist", artist.image, true, false)
        case .album(let album):
            (album.title, SearchResultsView.albumSubtitle(album), album.image, false, false)
        case .song(let track, _):
            (track.title, "Song · \(track.artist)", track.image, false, track.id == player.track?.id)
        }
    }
}

// A song found: cover (moving bars while it plays), title, "Song · artist". Long-press for its menu.
private struct ResultSongRow: View {
    let track: Track
    let current: Bool
    let playing: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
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
                RowText(title: track.title, subtitle: "Song · \(track.artist)", accent: current)
            }
            .frame(height: 62)
            .padding(.horizontal, 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .itemMenu(.track(track))
        .accessibilityLabel("\(current && playing ? "Pause" : "Play") \(track.title) by \(track.artist)")
    }
}

private struct RowText: View {
    let title: String
    let subtitle: String
    var accent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(accent ? Color.pulse500 : .white)
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.gray400)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Empty: View {
    let title: String
    let hint: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 32))
                .foregroundStyle(.gray500)
                .padding(.bottom, 8)
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
            Text(hint)
                .font(.subheadline)
                .foregroundStyle(.gray400)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 56)
    }
}

private struct ResultsSkeleton: View {
    var body: some View {
        let shade = Color.white.opacity(0.06)
        VStack(alignment: .leading, spacing: 12) {
            shade.frame(width: 112, height: 22).clipShape(.capsule).padding(.horizontal, 20)
            shade.frame(height: 112).clipShape(.rect(cornerRadius: 22)).padding(.horizontal, 16)
            shade.frame(width: 80, height: 22).clipShape(.capsule).padding(.horizontal, 20).padding(.top, 10)
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 12) {
                    shade.frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 10))
                    shade.frame(width: 180, height: 14).clipShape(.capsule)
                }
                .frame(height: 62)
                .padding(.horizontal, 20)
            }
        }
        .accessibilityLabel("Searching")
    }
}

// A section's title (21pt bold) with something on the right, such as Clear.
struct SearchHeading<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.42)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }
}

// A sideways row that snaps to its items, starting in line with the section titles.
struct Rail<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: spacing) {
                content
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}
