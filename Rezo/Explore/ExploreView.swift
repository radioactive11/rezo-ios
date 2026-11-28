import ClerkKit
import Observation
import SwiftUI

// Explore and Search in one page (iOS Explore + Search handoff 22c "Editorial", as rezo-web's phone
// Explore builds it): a large title with the search bar under it, then Apple's top playlists as
// paging cards, the charts as cards of their top three, and the genre tiles. Tapping the search bar
// (or the tab bar's Search button) swaps the page for recent searches, then live results as you
// type; Cancel brings Explore back. Scrolling puts the keyboard away. Pull down to refresh.
// Not here until the API has the data: new releases (the top playlists take their place), regional
// charts and moods. Top playlists say so when tapped until their page is built.
struct ExploreView: View {
    @State private var model = ExploreModel()
    @State private var search = SearchModel()
    @State private var recents = RecentSearches()
    @FocusState private var searchFocused: Bool
    @Environment(Router.self) private var router
    @Environment(Clerk.self) private var clerk

    var body: some View {
        @Bindable var router = router
        ScrollView {
            Group {
                if router.searchOpen {
                    SearchContent(model: search, recents: recents)
                } else {
                    explore
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(.black)
        .navigationTitle("Explore")
        .navigationBarTitleDisplayMode(.large)
        .searchable(
            text: $search.query,
            isPresented: $router.searchOpen,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Artists, songs, albums"
        )
        .searchFocused($searchFocused)
        .onSubmit(of: .search) {
            // Search on the keyboard: the query goes into Recent.
            let text = search.trimmed
            if !text.isEmpty { recents.add(.query(text)) }
        }
        .task { await model.load() }
        .refreshable {
            // Only Explore itself reloads; results keep themselves up to date as you type.
            if !router.searchOpen { await model.load(again: true) }
        }
        .onAppear {
            recents.use(account: clerk.user?.id)
            focusAsAsked()
        }
        .onChange(of: clerk.user?.id) { _, account in recents.use(account: account) }
        .onChange(of: router.searchFocusRequest) { _, _ in focusAsAsked() }
    }

    // Does what the tab bar asked: the cursor into the search bar (Search), or out of it
    // (Explore), closing search too when nothing's typed.
    private func focusAsAsked() {
        guard let focus = router.searchFocusRequest else { return }
        router.searchFocusRequest = nil
        if focus {
            router.searchOpen = true
            searchFocused = true
        } else {
            searchFocused = false
            if search.trimmed.isEmpty { router.searchOpen = false }
        }
    }

    private var explore: some View {
        VStack(alignment: .leading, spacing: 28) {
            switch model.trending {
            case .loading:
                FeedSkeleton()
            case .failed:
                Text("Explore couldn’t load. Check your connection and try again.")
                    .font(.subheadline)
                    .foregroundStyle(.gray400)
                    .padding(.horizontal, 20)
            case .loaded(let trending):
                feed(trending)
            }
            genres
        }
    }

    @ViewBuilder
    private func feed(_ trending: Trending) -> some View {
        let playlists = trending.playlists ?? []
        let songs = trending.songs ?? []
        let albums = trending.albums ?? []

        if !playlists.isEmpty {
            PlaylistCards(playlists: Array(playlists.prefix(8)))
        }
        if !songs.isEmpty || !albums.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SearchHeading(title: "Charts")
                Rail(spacing: 12) {
                    if !songs.isEmpty {
                        SongsChart(name: trending.songsChartName.nonEmpty ?? "Top songs", songs: songs.map { Track($0) })
                    }
                    if !albums.isEmpty {
                        AlbumsChart(name: trending.albumsChartName.nonEmpty ?? "Top albums", albums: albums)
                    }
                }
            }
        }
    }

    // Genre tiles, each opening its chart; All genres opens them all in a grid.
    @ViewBuilder
    private var genres: some View {
        if let tiles = model.genres.value?.filter({ $0.image?.isEmpty == false }), !tiles.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SearchHeading(title: "Genres") {
                    NavigationLink("All genres", value: AllGenresRoute())
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.pulse500)
                }
                Rail(spacing: 10) {
                    ForEach(tiles) { genre in
                        NavigationLink(value: GenreRoute(genre: genre)) {
                            GenreTile(genre: genre)
                        }
                        .buttonStyle(PressScale())
                    }
                }
            }
        }
    }
}

// The charts and genres Explore is made of.
@Observable
final class ExploreModel {
    private(set) var trending: Loadable<Trending> = .loading
    private(set) var genres: Loadable<[Genre]> = .loading
    private var loaded = false

    func load(again: Bool = false) async {
        guard again || !loaded else { return }
        loaded = true
        async let charts: Trending = API.get("/api/v1/trending")
        async let allGenres: [Genre]? = API.get("/api/v1/genres")
        // A failed refresh keeps what's showing.
        if let found = try? await charts { trending = .loaded(found) } else if trending.value == nil { trending = .failed }
        if let found = try? await allGenres { genres = .loaded(found) } else if genres.value == nil { genres = .failed }
    }
}

// Large paging cards: Apple's top playlists (the design's new releases, which the API doesn't
// have).
private struct PlaylistCards: View {
    let playlists: [TrendingPlaylist]
    @Environment(Toaster.self) private var toaster

    var body: some View {
        Rail(spacing: 12) {
            ForEach(playlists) { playlist in
                Button {
                    toaster.show("Playlists are coming soon")
                } label: {
                    RemoteImage(url: Artwork.url(playlist.image, pixels: 700), placeholder: Color(hex: 0x111113))
                        .overlay {
                            LinearGradient(
                                stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.8), location: 1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        .overlay(alignment: .bottomLeading) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("TOP PLAYLIST")
                                    .font(.system(size: 12, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(.pulse500)
                                Text(playlist.name)
                                    .font(.title2.weight(.bold))
                                    .tracking(-0.7)
                                    .foregroundStyle(.white)
                                    .padding(.top, 2)
                                if let curator = playlist.curatorName {
                                    Text(curator)
                                        .font(.subheadline)
                                        .foregroundStyle(.white.opacity(0.75))
                                }
                            }
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                        }
                        .frame(height: 230)
                        .clipShape(.rect(cornerRadius: 26))
                        .containerRelativeFrame(.horizontal) { width, _ in width - 64 }
                }
                .buttonStyle(PressScale())
            }
        }
    }
}

// The songs chart's top three. Play starts it from #1 with the whole chart queued; a row plays
// from that song.
private struct SongsChart: View {
    let name: String
    let songs: [Track]
    @Environment(Player.self) private var player

    var body: some View {
        let fromHere = songs.contains { $0.id == player.track?.id }
        ChartCard(title: name, playing: fromHere && player.isPlaying) {
            Haptics.tap()
            if fromHere { player.toggle() } else { player.play(songs, at: 0, from: name) }
        } rows: {
            ForEach(Array(songs.prefix(3).enumerated()), id: \.element.id) { index, track in
                Button {
                    Haptics.tap()
                    player.play(songs, at: index, from: name)
                } label: {
                    ChartRow(rank: index + 1, current: track.id == player.track?.id, image: track.image, title: track.title, subtitle: track.artist)
                }
                .buttonStyle(.plain)
                .itemMenu(.track(track))
            }
        }
    }
}

// The albums chart's top three, each opening its album. Play starts #1 from its first song.
private struct AlbumsChart: View {
    let name: String
    let albums: [TrendingAlbum]
    @Environment(Player.self) private var player
    @Environment(Toaster.self) private var toaster

    var body: some View {
        let top = albums[0]
        let fromTop = player.track?.albumId == top.amId
        ChartCard(title: name, playing: fromTop && player.isPlaying) {
            Haptics.tap()
            if fromTop {
                player.toggle()
                return
            }
            Task {
                do {
                    let tracks = try await Tracklists.tracks(of: top.amId)
                    if tracks.isEmpty {
                        toaster.show("\(top.name) can’t be played yet")
                    } else {
                        player.play(tracks, at: 0, from: Release.plainTitle(top.name))
                    }
                } catch {
                    toaster.show("Couldn’t play that right now")
                }
            }
        } rows: {
            ForEach(Array(albums.prefix(3).enumerated()), id: \.element.id) { index, album in
                NavigationLink(value: AlbumRoute(id: album.amId)) {
                    ChartRow(rank: index + 1, current: player.track?.albumId == album.amId, image: album.image, title: album.name, subtitle: album.artistName)
                }
                .buttonStyle(.plain)
                .itemMenu(.album(MenuAlbum(album)))
            }
        }
    }
}

// A chart as a card: its name and a play button, then its top three.
private struct ChartCard<Rows: View>: View {
    let title: String
    let playing: Bool
    let onPlay: () -> Void
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onPlay) {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.black)
                        .frame(width: 32, height: 32)
                        .background(.white, in: .circle)
                }
                .buttonStyle(PressScale())
                .accessibilityLabel("\(playing ? "Pause" : "Play") \(title)")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            rows
        }
        .foregroundStyle(.white)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .background(Color(hex: 0x111113), in: .rect(cornerRadius: 22))
        .containerRelativeFrame(.horizontal) { width, _ in width - 80 }
    }
}

private struct ChartRow: View {
    let rank: Int
    let current: Bool
    let image: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(current ? Color.pulse500 : .gray500)
                .frame(width: 18, alignment: .leading)
            RemoteImage(url: Artwork.url(image, pixels: 120))
                .frame(width: 40, height: 40)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(current ? Color.pulse500 : .white)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.gray400)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
        .contentShape(.rect)
    }
}

private struct FeedSkeleton: View {
    var body: some View {
        let shade = Color.white.opacity(0.06)
        VStack(alignment: .leading, spacing: 28) {
            shade.frame(height: 230).clipShape(.rect(cornerRadius: 26)).padding(.leading, 20).padding(.trailing, 44)
            VStack(alignment: .leading, spacing: 12) {
                shade.frame(width: 96, height: 22).clipShape(.capsule).padding(.horizontal, 20)
                shade.frame(height: 226).clipShape(.rect(cornerRadius: 22)).padding(.leading, 20).padding(.trailing, 60)
            }
        }
        .accessibilityLabel("Loading Explore")
    }
}

extension Optional where Wrapped == String {
    // The text, or nil when it's missing or empty.
    var nonEmpty: String? {
        guard let self, !self.isEmpty else { return nil }
        return self
    }
}
