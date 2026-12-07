import Observation
import SwiftUI

// A genre's chart (genre handoff 23c, as rezo-web's PhoneGenre builds it): a header in the genre's
// colour with its top three covers fanned out, running up under the status bar; then Play and
// Shuffle, the top 10 as big cards and #11–50 as rows. Each album opens its page; its own button
// plays it.
struct GenreView: View {
    let genre: Genre
    @State private var model: GenreModel
    @State private var scrollY: CGFloat = 0
    @Environment(Player.self) private var player

    // Past this much scroll the title has gone under the top bar, which then shows it.
    private static let titleAfter: CGFloat = 360

    init(genre: Genre) {
        self.genre = genre
        _model = State(initialValue: GenreModel(genre: genre))
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GenreHeader(genre: genre, covers: model.topCovers, safeTop: Self.statusBarHeight)
                    playButtons
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                    content
                }
                .padding(.bottom, 40)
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
                    Text(genre.name)
                        .font(.headline)
                        .opacity(scrollY > Self.titleAfter ? 1 : 0)
                        .animation(.rezo(0.26), value: scrollY > Self.titleAfter)
                }
            }
            .modifier(TopShade(shown: scrollY > 8))
        }
        .background(.black)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(genre.name)
        .task {
            model.attach(player)
            await model.load()
        }
    }

    // The status bar's height, which the web's spacing is measured from. (The page's own top
    // inset also counts the top bar.)
    private static var statusBarHeight: CGFloat {
        let scene = UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene
        return scene?.keyWindow?.safeAreaInsets.top ?? 0
    }

    private var playButtons: some View {
        let count = model.topCount
        let playingHere = model.fromHere && model.isPlaying
        return VStack(spacing: 9) {
            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    model.playTop()
                } label: {
                    Group {
                        if model.loading == .top {
                            ProgressView().tint(.black)
                        } else {
                            Label(playingHere ? "Pause" : "Play", systemImage: playingHere ? "pause.fill" : "play.fill")
                        }
                    }
                    .font(.body.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.pulse500, in: .rect(cornerRadius: 16))
                }
                .buttonStyle(PressScale())

                Button {
                    Haptics.tap()
                    model.shuffleTop()
                } label: {
                    Group {
                        if model.loading == .shuffle {
                            ProgressView().tint(.white)
                        } else {
                            Label("Shuffle", systemImage: "shuffle")
                        }
                    }
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.white.opacity(0.1), in: .rect(cornerRadius: 16))
                }
                .buttonStyle(PressScale())
            }
            .disabled(count == 0)
            .opacity(count == 0 ? 0.4 : 1)

            if count > 0 {
                Text(count == 1
                    ? "Play runs the #1 album from track 1. Shuffle mixes its songs."
                    : "Play runs the top \(count) albums in order, from #1 track 1. Shuffle mixes their songs.")
                    .font(.footnote)
                    .foregroundStyle(.gray400)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.albums {
        case .loading:
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        case .failed:
            message("\(genre.name) isn’t available right now. Try again in a bit.")
        case .loaded(let albums) where albums.isEmpty:
            message("There’s no chart for \(genre.name) yet.")
        case .loaded(let albums):
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Top \(model.topCount)")
                            .font(.system(size: 21, weight: .bold))
                            .tracking(-0.42)
                        Spacer()
                        if let updated = model.updated {
                            Text(updated)
                                .font(.footnote)
                                .foregroundStyle(.gray400)
                        }
                    }
                    .padding(.horizontal, 20)
                    Rail(spacing: 12) {
                        ForEach(Array(albums.prefix(GenreModel.topLength).enumerated()), id: \.element.id) { i, album in
                            TopAlbumCard(album: album, rank: i + 1, model: model)
                        }
                    }
                }
                if albums.count > GenreModel.topLength {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("\(GenreModel.topLength + 1)–\(albums.count)")
                            .font(.system(size: 21, weight: .bold))
                            .tracking(-0.42)
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            let rest = Array(albums.dropFirst(GenreModel.topLength))
                            ForEach(Array(rest.enumerated()), id: \.element.id) { i, album in
                                RankRow(album: album, rank: GenreModel.topLength + i + 1, last: i == rest.count - 1, model: model)
                            }
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.top, 26)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.gray400)
            .padding(.horizontal, 20)
            .padding(.top, 26)
    }
}

// The header: the genre's colour from the top, fading to black, with its top three covers fanned
// out (#2 left, #3 right, tilted out and a little lower; #1 in front in the middle), then where
// it sits and its name.
private struct GenreHeader: View {
    let genre: Genre
    let covers: [String?]
    let safeTop: CGFloat

    var body: some View {
        let hue = GenreTile.hue(for: genre.id)
        VStack(spacing: 6) {
            Text((genre.parentName ?? "Genre").uppercased())
                .font(.footnote.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.78))
            Text(genre.name)
                .font(.system(size: 34, weight: .bold))
                .tracking(-1.2)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                .accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, safeTop + 252)
        .padding(.bottom, 14)
        .frame(minHeight: safeTop + 376, alignment: .bottom)
        .background {
            GeometryReader { proxy in
                // An ellipse 120% of the width and 85% of the height across, centred at the top.
                let width = proxy.size.width
                let height = proxy.size.height
                ZStack {
                    Color.black
                    RadialGradient(
                        stops: [
                            .init(color: Color(oklch: 0.58, 0.17, hue), location: 0),
                            .init(color: Color(oklch: 0.34, 0.12, hue + 20), location: 0.55),
                            .init(color: .black, location: 1),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: width * 1.2
                    )
                    .frame(width: width * 2.4, height: width * 2.4)
                    .scaleEffect(x: 1, y: (height * 0.85) / (width * 1.2))
                    .position(x: width / 2, y: 0)
                }
            }
        }
        .overlay(alignment: .top) {
            CoverFan(covers: covers)
                .padding(.top, safeTop + 72)
        }
        .clipped()
    }
}

private struct CoverFan: View {
    let covers: [String?]

    // Left, middle, right: #2, #1, #3.
    private static let sizes: [CGFloat] = [132, 168, 132]
    private static let x: [CGFloat] = [-104, 0, 104]
    private static let y: [CGFloat] = [26, 0, 26]
    private static let turn: [Double] = [-14, 0, 14]

    var body: some View {
        let slots = [covers[safe: 1], covers[safe: 0], covers[safe: 2]]
        ZStack(alignment: .top) {
            // The middle is drawn last, so it's in front.
            ForEach([0, 2, 1], id: \.self) { slot in
                RemoteImage(url: Artwork.url(slots[slot] ?? nil, pixels: Int(Self.sizes[slot] * 3)), placeholder: .white.opacity(0.1))
                    .frame(width: Self.sizes[slot], height: Self.sizes[slot])
                    .clipShape(.rect(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.45), radius: 22, y: 20)
                    .rotationEffect(.degrees(Self.turn[slot]))
                    .offset(x: Self.x[slot], y: Self.y[slot])
            }
        }
        .frame(height: 200, alignment: .top)
        .accessibilityHidden(true)
    }
}

// A 168pt card: the cover (opens the album) with a glass play button, then the rank, title and
// artist.
private struct TopAlbumCard: View {
    let album: TrendingAlbum
    let rank: Int
    let model: GenreModel

    var body: some View {
        let current = album.amId == model.currentAlbumId
        NavigationLink(value: AlbumRoute(id: album.amId)) {
            VStack(alignment: .leading, spacing: 8) {
                RemoteImage(url: Artwork.url(album.image, pixels: 500))
                    .frame(width: 168, height: 168)
                    .overlay { if current { NowPlayingVeil(playing: model.isPlaying) } }
                    .clipShape(.rect(cornerRadius: 14))
                HStack(alignment: .top, spacing: 8) {
                    Text("\(rank)")
                        .font(.system(size: 28, weight: .heavy))
                        .tracking(-1.4)
                        .foregroundStyle(current ? Color.pulse500 : .white)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(album.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(current ? Color.pulse500 : .white)
                        Text(album.artistName)
                            .font(.caption)
                            .foregroundStyle(.gray400)
                    }
                    .lineLimit(1)
                    .padding(.top, 1)
                }
            }
            .frame(width: 168, alignment: .leading)
        }
        .buttonStyle(PressScale())
        .itemMenu(.album(MenuAlbum(album)))
        .accessibilityLabel("Number \(rank), \(album.name), \(album.artistName)")
        // Over the cover's bottom-right corner; outside the link, so tapping it doesn't open
        // the album.
        .overlay(alignment: .topTrailing) {
            AlbumPlayButton(album: album, model: model, glass: true)
                .padding(.top, 124)
                .padding(.trailing, 8)
        }
    }
}

// A ranked row: rank, cover, title and artist (opening the album), and a play button.
private struct RankRow: View {
    let album: TrendingAlbum
    let rank: Int
    let last: Bool
    let model: GenreModel

    var body: some View {
        let current = album.amId == model.currentAlbumId
        HStack(spacing: 12) {
            NavigationLink(value: AlbumRoute(id: album.amId)) {
                HStack(spacing: 12) {
                    Text("\(rank)")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(current ? Color.pulse500 : .gray400)
                        .frame(width: 26)
                    RemoteImage(url: Artwork.url(album.image, pixels: 150))
                        .frame(width: 48, height: 48)
                        .overlay { if current { NowPlayingVeil(playing: model.isPlaying) } }
                        .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(current ? Color.pulse500 : .white)
                        Text(album.artistName)
                            .font(.footnote)
                            .foregroundStyle(.gray400)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .itemMenu(.album(MenuAlbum(album)))
            AlbumPlayButton(album: album, model: model, glass: false)
        }
        .frame(minHeight: 62)
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(.white.opacity(0.09)).frame(height: 0.5).padding(.leading, 100)
            }
        }
    }
}

// Plays the album (a spinner while its songs load), or pauses it while it's playing.
private struct AlbumPlayButton: View {
    let album: TrendingAlbum
    let model: GenreModel
    let glass: Bool

    var body: some View {
        let on = album.amId == model.currentAlbumId && model.isPlaying
        let size: CGFloat = glass ? 36 : 34
        Button {
            Haptics.tap()
            model.playAlbum(album)
        } label: {
            Group {
                if model.loading == .album(album.amId) {
                    ProgressView().tint(glass || !on ? .white : .black).controlSize(.small)
                } else {
                    Image(systemName: on ? "pause.fill" : "play.fill")
                        .font(.system(size: 13))
                }
            }
            .foregroundStyle(on && !glass ? .black : .white)
            .frame(width: size, height: size)
            .background {
                if glass {
                    Circle().fill(.clear).modifier(GlassCircle())
                } else {
                    Circle().fill(on ? Color.pulse500 : .white.opacity(0.1))
                }
            }
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("\(on ? "Pause" : "Play") \(album.name)")
    }
}

// Over the current album's cover: a dark veil with an orange ring, and moving bars while it plays
// (a pause sign while it's paused).
private struct NowPlayingVeil: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            Image(systemName: playing ? "waveform" : "pause.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.variableColor.iterative, isActive: playing && !reduceMotion)
        }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.pulse500, lineWidth: 2))
    }
}

// A genre's chart, and playing from it (genre handoff, "Play rules"): Play runs the top 10 albums
// in order from #1 track 1, Shuffle mixes their songs, and an album's own button plays it from
// track 1 with the rest of the top 10 after it. While an album from the page is the current one,
// Play pauses and resumes it instead. The top 10's songs load as the page opens, so they start at
// once.
@Observable
final class GenreModel {
    enum Loading: Equatable {
        case top
        case shuffle
        case album(String)
    }

    // What Play plays.
    static let topLength = 10

    let genre: Genre
    private(set) var albums: Loadable<[TrendingAlbum]> = .loading
    private(set) var refreshedAt: Date?
    private(set) var loading: Loading?
    // Goes up with every tap, so a load that was overtaken (or tapped again to cancel) doesn't play.
    private var tap = 0
    // The chart's loading, once started.
    private var fetching: Task<Void, Never>?

    private var player: Player?

    init(genre: Genre) {
        self.genre = genre
    }

    var top: [TrendingAlbum] { Array((albums.value ?? []).prefix(Self.topLength)) }
    var topCount: Int { top.count }
    var topCovers: [String?] { (0..<3).map { top[safe: $0]?.image } }
    var currentAlbumId: String? { player?.track?.albumId }
    var isPlaying: Bool { player?.isPlaying ?? false }
    var fromHere: Bool { (albums.value ?? []).contains { $0.amId == currentAlbumId } }

    // "Updated 2 hours ago".
    var updated: String? {
        guard let refreshedAt else { return nil }
        let minutes = max(0, Int(Date.now.timeIntervalSince(refreshedAt) / 60))
        let ago = { (count: Int, unit: String) in "Updated \(count) \(unit)\(count == 1 ? "" : "s") ago" }
        if minutes < 1 { return "Updated just now" }
        if minutes < 60 { return ago(minutes, "minute") }
        if minutes < 60 * 24 { return ago(minutes / 60, "hour") }
        return ago(minutes / (60 * 24), "day")
    }

    func attach(_ player: Player) {
        self.player = player
    }

    // Loads the chart once, in a task of the model's own (see AlbumModel.load): a page briefly taken
    // off screen would otherwise stop its loading half way, with nothing to start it again.
    func load() async {
        if fetching == nil { fetching = Task { await fetch() } }
        await fetching?.value
    }

    private func fetch() async {
        do {
            let chart: GenreChart = try await API.get(
                "/api/v1/genres/albums",
                query: [URLQueryItem(name: "genre_id", value: genre.id)]
            )
            albums = .loaded(chart.albums ?? [])
            refreshedAt = chart.refreshedAt.flatMap { try? Date($0, strategy: .iso8601) }
            Tracklists.prefetch(top.map(\.amId))
        } catch let error as APIError where error.status == 404 {
            albums = .loaded([])
        } catch {
            albums = .failed
        }
    }

    func playTop() {
        if fromHere {
            player?.toggle()
            return
        }
        play(.top, ids: top.map(\.amId)) { $0 }
    }

    func shuffleTop() {
        play(.shuffle, ids: top.map(\.amId)) { [player] tracks in
            if player?.queue.shuffle == false { player?.toggleShuffle() }
            return tracks.shuffled()
        }
    }

    func playAlbum(_ album: TrendingAlbum) {
        if album.amId == currentAlbumId {
            player?.toggle()
            return
        }
        let rest = top.map(\.amId).filter { $0 != album.amId }
        play(.album(album.amId), ids: [album.amId] + rest) { $0 }
    }

    // Loads `ids`' songs, then plays what `pick` makes of them (in `ids` order). Tapping the same
    // button again while it loads cancels.
    private func play(_ key: Loading, ids: [String], pick: @escaping ([Track]) -> [Track]) {
        guard let player else { return }
        if loading == key {
            tap += 1
            loading = nil
            return
        }
        tap += 1
        let mine = tap
        loading = key
        Task {
            var lists: [[Track]?] = []
            for id in ids {
                lists.append(try? await Tracklists.tracks(of: id))
            }
            guard mine == tap else { return }
            loading = nil
            // An album's own button needs that album.
            if case .album = key, lists.first.map({ $0 == nil || $0?.isEmpty == true }) ?? true {
                player.onNotice("Couldn’t play that right now")
                return
            }
            let tracks = lists.compactMap { $0 }.flatMap { $0 }
            guard !tracks.isEmpty else {
                player.onNotice("Couldn’t play that right now")
                return
            }
            player.play(pick(tracks), at: 0, from: genre.name)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
