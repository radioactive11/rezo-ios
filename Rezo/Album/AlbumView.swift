import SwiftUI

// The album page (iOS album handoff 21b "Full bleed", as rezo-web's PhoneAlbum builds it): the
// cover (moving, when the album has motion art) edge to edge under the top bar, with the title,
// artist and type · genre · year at its foot; then Play / Shuffle, the songs, release info and More
// by the artist. The cover lags behind the scroll, and the title fades into the top bar once the
// cover has scrolled away.
// Not here until the API has the data: Add to library, editorial notes, popular stars, explicit
// badges and downloads.
struct AlbumView: View {
    @State private var model: AlbumModel
    @Environment(Player.self) private var player
    @State private var scrollY: CGFloat = 0

    // The cover moves down at this share of the scroll, lagging behind the page.
    private static let parallax: CGFloat = 0.35
    // The title fades into the top bar once the cover is this close to scrolling away.
    private static let titleBeforeEnd: CGFloat = 72

    init(id: String) {
        _model = State(initialValue: AlbumModel(id: id))
    }

    var body: some View {
        GeometryReader { proxy in
            // A square as wide as the screen, at most 80% of its height.
            let coverHeight = min(proxy.size.width, (proxy.size.height + proxy.safeAreaInsets.top) * 0.8)
            let pastCover = scrollY > coverHeight - proxy.safeAreaInsets.top - Self.titleBeforeEnd

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    AlbumCover(model: model, height: coverHeight, scrollY: scrollY, parallax: Self.parallax)
                    switch model.album {
                    case .loading:
                        SongsSkeleton()
                            .padding(.top, 24)
                    case .failed:
                        VStack(alignment: .leading, spacing: 12) {
                            Text("This album didn’t load.")
                                .font(.subheadline)
                                .foregroundStyle(.gray400)
                            Button("Try again") {
                                Task { await model.retry() }
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 40)
                            .background(.white, in: .capsule)
                        }
                        .padding(20)
                    case .loaded:
                        playButtons
                            .padding(.horizontal, 20)
                            .padding(.top, 18)
                            .padding(.bottom, 14)
                        AlbumSongs(model: model)
                        ReleaseInfo(model: model)
                            .padding(.horizontal, 20)
                            .padding(.top, 18)
                        MoreBy(model: model)
                            .padding(.top, 26)
                    }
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
                    Text(model.title)
                        .font(.headline)
                        .lineLimit(1)
                        .opacity(pastCover ? 1 : 0)
                        .offset(y: pastCover ? 0 : 6)
                        .animation(.rezo(0.26), value: pastCover)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(
                        item: AppConfig.siteURL.appending(path: "album/\(model.id)"),
                        subject: Text(model.title),
                        message: Text([model.title, model.artistName].compactMap { $0 }.joined(separator: " · "))
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share \(model.title)")
                }
            }
            .modifier(TopShade(shown: pastCover))
        }
        .background(.black)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(model.title)
        .task { await model.load() }
    }

    // Play (the album from track 1, or pause / resume if it's what's playing) and Shuffle.
    private var playButtons: some View {
        let tracks = model.tracks
        let fromHere = tracks.contains { $0.id == player.track?.id }
        let playingHere = fromHere && player.isPlaying

        return HStack(spacing: 10) {
            Button {
                Haptics.tap()
                if fromHere {
                    player.toggle()
                } else if !tracks.isEmpty {
                    player.play(tracks, at: 0, from: model.title, source: model.source)
                }
            } label: {
                Label(playingHere ? "Pause" : "Play", systemImage: playingHere ? "pause.fill" : "play.fill")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.pulse500, in: .rect(cornerRadius: 12))
            }
            .buttonStyle(PressScale())

            Button {
                Haptics.tap()
                guard !tracks.isEmpty else { return }
                if !player.queue.shuffle { player.toggleShuffle() }
                player.play(tracks.shuffled(), at: 0, from: model.title, source: model.source)
            } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
            }
            .buttonStyle(PressScale())
        }
        .disabled(tracks.isEmpty)
        .opacity(tracks.isEmpty ? 0.5 : 1)
    }
}

// The cover: a square as wide as the screen, running up under the status bar. Its picture is the
// album's moving cover over the still one, lagging behind the scroll; the video plays only while
// the cover is on screen. At its foot: the title, then the artist and type · genre · year.
private struct AlbumCover: View {
    let model: AlbumModel
    let height: CGFloat
    let scrollY: CGFloat
    let parallax: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color(hex: 0x111113)
            .frame(height: height)
            .overlay {
                ZStack {
                    RemoteImage(url: Artwork.url(model.album.value?.image, pixels: 1200), placeholder: Color(hex: 0x111113))
                    if let motion = model.motionURL, !reduceMotion {
                        MotionArtwork(url: motion, playing: scrollY < height)
                            .id(motion)
                    }
                }
                .offset(y: min(max(scrollY, 0), height) * parallax)
            }
            // Keeps the top bar and the text at the foot readable over any cover.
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
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    // 32pt, smaller for long titles so they fit on two lines.
                    Text(model.title)
                        .font(Geist.font(size: 32, weight: 700))
                        .tracking(-1.28)
                        .lineLimit(2)
                        .minimumScaleFactor(0.69)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 10) {
                        artist
                        if !model.meta.isEmpty {
                            if model.artistName != nil {
                                Text("·").foregroundStyle(.white.opacity(0.4)).accessibilityHidden(true)
                            }
                            Text(model.meta)
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.62))
                                .fixedSize()
                        }
                    }
                    .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            }
    }

    // The artist's small photo and name in orange, opening their page. A compilation's credit
    // ("Various Artists") is plain text.
    @ViewBuilder
    private var artist: some View {
        if let name = model.artistName {
            if let artistId = model.artistId {
                NavigationLink(value: ArtistRoute(id: artistId)) {
                    HStack(spacing: 8) {
                        Group {
                            if let artist = model.artist {
                                ArtistPortrait(artist: artist, size: 22)
                            } else {
                                Circle().fill(.white.opacity(0.15))
                            }
                        }
                        .frame(width: 22, height: 22)
                        Text(name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.pulse500)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the artist’s page")
            } else {
                Text(name).font(.body.weight(.semibold))
            }
        }
    }
}

// The songs as 54pt rows: number (moving bars while it plays), title, length, with a hairline
// under the text. The song that's on turns orange. Albums on more than one disc get a "DISC N"
// heading before each disc. Long-press a song for its menu.
private struct AlbumSongs: View {
    let model: AlbumModel
    @Environment(Player.self) private var player

    var body: some View {
        let entries = model.entries
        let multiDisc = Set(entries.map(\.disc)).count > 1

        if entries.isEmpty {
            Text("This album’s songs aren’t available right now.")
                .font(.subheadline)
                .foregroundStyle(.gray400)
                .padding(.horizontal, 20)
                .padding(.top, 8)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if multiDisc, index == 0 || entries[index - 1].disc != entry.disc {
                        Text("DISC \(entry.disc)")
                            .font(.footnote.weight(.semibold))
                            .tracking(0.65)
                            .foregroundStyle(.gray400)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                            .padding(.bottom, 6)
                            .accessibilityAddTraits(.isHeader)
                    }
                    let last = index == entries.count - 1 || (multiDisc && entries[index + 1].disc != entry.disc)
                    SongRow(
                        entry: entry,
                        albumArtist: model.album.value?.artistName,
                        current: entry.track.id == player.track?.id,
                        playing: player.isPlaying,
                        divider: !last
                    ) {
                        Haptics.tap()
                        player.play(model.tracks, at: index, from: model.title, source: model.source)
                    }
                }
            }
        }
    }
}

private struct SongRow: View {
    let entry: AlbumModel.Entry
    let albumArtist: String?
    let current: Bool
    let playing: Bool
    let divider: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let track = entry.track
        // Songs credited to someone else (a guest, a compilation) show their artist.
        let byline = track.artist != albumArtist ? track.artist : nil

        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if current && playing {
                        Image(systemName: "waveform")
                            .font(.system(size: 14, weight: .semibold))
                            .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                    } else {
                        Text("\(entry.number)")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                    }
                }
                .foregroundStyle(current ? Color.pulse500 : .gray500)
                .frame(width: 22)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.body.weight(current ? .semibold : .medium))
                            .foregroundStyle(current ? Color.pulse500 : .white)
                        if let byline {
                            Text(byline)
                                .font(.footnote)
                                .foregroundStyle(.gray400)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let seconds = track.durationSec {
                        Text(Self.duration(seconds))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.gray400)
                    }
                }
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if divider {
                        Rectangle().fill(.white.opacity(0.09)).frame(height: 0.5)
                    }
                }
            }
            .frame(height: 54)
            .padding(.horizontal, 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .itemMenu(.track(track), showsAlbum: false)
        .accessibilityLabel("\(current && playing ? "Pause" : "Play") \(track.title), track \(entry.number)")
    }

    // 225 → "3:45".
    static func duration(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0))
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}

// "November 7, 2025", "11 songs, 41 minutes", "℗ 2025 Harbour Records": each line when known.
private struct ReleaseInfo: View {
    let model: AlbumModel

    var body: some View {
        let count = model.entries.count
        let seconds = model.tracks.compactMap(\.durationSec).reduce(0, +)
        let songs = count > 0
            ? ["\(count) \(count == 1 ? "song" : "songs")", seconds > 0 ? Self.lengthInWords(seconds) : nil].compactMap { $0 }.joined(separator: ", ")
            : nil
        let label = model.label.map { ["℗", model.year, $0].compactMap { $0 }.joined(separator: " ") }

        VStack(alignment: .leading, spacing: 5) {
            if let date = model.releaseDate { Text(Self.releaseDate(date)) }
            if let songs { Text(songs) }
            if let label { Text(label) }
        }
        .font(.system(size: 13.5))
        .foregroundStyle(.gray400)
    }

    // "2024-08-23" → "August 23, 2024"; a bare "2024" stays as it is.
    static func releaseDate(_ date: String) -> String {
        guard date.count == 10, let day = dayFormat.date(from: date) else { return date }
        return day.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "en_US"), timeZone: .gmt))
    }

    // To the minute: 2460 → "41 minutes"; 3840 → "1 hour, 4 minutes".
    static func lengthInWords(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        let plural = { (count: Int, unit: String) in "\(count) \(unit)\(count == 1 ? "" : "s")" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return plural(rest, "minute") }
        return rest > 0 ? "\(plural(hours, "hour")), \(plural(rest, "minute"))" : plural(hours, "hour")
    }

    private static let dayFormat: DateFormatter = {
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        return format
    }()
}

// More by the artist: their newest releases as 150pt covers in a rail. The header opens all of
// them.
private struct MoreBy: View {
    let model: AlbumModel

    var body: some View {
        if let artistId = model.artistId {
            switch model.moreBy {
            case .failed:
                EmptyView()
            case .loaded(let releases) where releases.isEmpty:
                EmptyView()
            default:
                VStack(alignment: .leading, spacing: 12) {
                    NavigationLink(value: DiscographyRoute(
                        artistId: artistId,
                        name: model.artist?.title ?? model.artistName ?? "",
                        releases: model.releases.value ?? [],
                        complete: model.releasesComplete
                    )) {
                        HStack(spacing: 4) {
                            Text(model.artistName.map { "More by \($0)" } ?? "More by this artist")
                                .font(.system(size: 21, weight: .bold))
                                .tracking(-0.42)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.gray500)
                        }
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)

                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            if let releases = model.moreBy.value {
                                ForEach(releases) { release in
                                    NavigationLink(value: AlbumRoute(id: release.id)) {
                                        ReleaseTile(release: release, size: 150)
                                    }
                                    .buttonStyle(PressScale())
                                    .itemMenu(.album(MenuAlbum(release, artist: model.artistName, artistId: model.artistId ?? "")))
                                }
                            } else {
                                ForEach(0..<3, id: \.self) { _ in
                                    Color.white.opacity(0.06).frame(width: 150, height: 150).clipShape(.rect(cornerRadius: 14))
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
}
