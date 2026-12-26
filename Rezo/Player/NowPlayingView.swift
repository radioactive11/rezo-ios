import AVKit
import SwiftUI

// Full-screen Now Playing (iOS now playing handoff 19b "Full bleed", as rezo-web's PhoneFullPlayer
// builds it): the cover across the top, melting into the background, with the title, scrubber,
// controls and actions below it. Lyrics fade in over the cover, which blurs behind them; Up next
// opens the queue. Swipe down (or tap the chevron) to minimize it to the mini player: anywhere with
// the lyrics off; with them on, on the top bar, the title or the controls, as dragging the lyrics
// scrolls them. Everything sits inside the safe area, clear of the Dynamic Island and the home
// bar; only the cover and the background reach the screen's edges. A heart beside the title
// likes the song.
struct NowPlayingView: View {
    let close: () -> Void

    @Environment(Player.self) private var player
    @Environment(Toaster.self) private var toaster
    @Environment(Router.self) private var router
    @Environment(ItemActions.self) private var itemActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lyrics = LyricsState.loading
    // The album's moving cover, when it has one.
    @State private var motionURL: URL?
    @State private var lyricsOn = false
    @State private var showingQueue = false
    // How far the screen is dragged down, while it is.
    @State private var dragY: CGFloat = 0

    // The screen's background, which the cover's gradient melts into.
    private static let background = Color(hex: 0x0B0B0C)

    private var hasLyrics: Bool {
        if case .unavailable = lyrics { return false }
        return true
    }

    // "Playing from": autoplay, the list, or the user's own queue.
    private var playingFrom: String {
        let queue = player.queue
        if queue.nowPlaying?.suggested == true { return PlayQueue.suggestionsName }
        return queue.contextName.isEmpty ? "Your queue" : queue.contextName
    }

    var body: some View {
        VStack(spacing: 0) {
            if let track = player.track {
                cover(track)
                controls(track)
                    .padding(.horizontal, 24)
                    .padding(.top, 7)
                    .contentShape(.rect)
                    .gesture(swipeDown)
                // Under the actions; shrinks first on short screens.
                Spacer(minLength: 24)
                    .frame(maxHeight: 56)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.background.ignoresSafeArea())
        .offset(y: dragY)
        .sheet(isPresented: $showingQueue) {
            QueueSheet()
        }
        // The mini player's Lyrics, or the Lyric widget (which can ask while this is showing).
        .onChange(of: router.lyricsRequested, initial: true) { _, requested in
            if requested {
                router.lyricsRequested = false
                lyricsOn = true
            }
        }
        .task(id: player.track?.id) {
            guard let track = player.track else { return }
            lyrics = .loading
            motionURL = nil
            async let found = LyricsLoader.load(track.id)
            if let albumId = track.albumId {
                motionURL = await AlbumMotion.url(forAlbum: albumId)
            }
            lyrics = await found
        }
    }

    // MARK: - Cover

    // The cover takes whatever height the rest leaves, so the controls always sit near the bottom.
    // Its picture runs up behind the status bar to the top of the screen.
    private func cover(_ track: Track) -> some View {
        Color.clear
            .frame(minHeight: 240)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            // On the lyrics, a drag scrolls them instead.
            .gesture(swipeDown, isEnabled: !lyricsOn)
            .background {
                // With lyrics on: blurred, darker, more saturated and a little bigger. The album's
                // moving cover plays over the still one (not with Reduce Motion), in time with the
                // music: it pauses when the music does.
                RemoteImage(url: Artwork.url(track.image, pixels: 1600))
                    .overlay {
                        if let motionURL, !reduceMotion {
                            MotionArtwork(url: motionURL, playing: player.isPlaying)
                                .id(motionURL)
                        }
                    }
                    .overlay(.black.opacity(lyricsOn ? 0.55 : 0))
                    .saturation(lyricsOn ? 1.4 : 1)
                    .blur(radius: lyricsOn ? 30 : 0)
                    .scaleEffect(lyricsOn ? 1.15 : 1)
                    .animation(.rezo(0.5), value: lyricsOn)
                    .id(track.id)
                    .transition(.opacity)
                    .overlay {
                        // Darker at the very top, behind the status bar, then melting into the
                        // background at the bottom.
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.55), location: 0),
                                .init(color: .clear, location: 0.24),
                                .init(color: .clear, location: 0.55),
                                .init(color: Self.background, location: 1),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .clipped()
                    .ignoresSafeArea(edges: .top)
            }
            .overlay(alignment: .top) {
                VStack(spacing: 10) {
                    // The grabber hints at swiping down. It sits just below the Dynamic Island.
                    Capsule()
                        .fill(.white.opacity(0.35))
                        .frame(width: 36, height: 5)
                    header
                }
                .padding(.top, 6)
                .contentShape(.rect)
                .gesture(swipeDown)
            }
            .overlay {
                if case .ready(let lines) = lyrics, lyricsOn {
                    LyricsView(lines: lines)
                        // A fresh start for each song's lyrics.
                        .id(track.id)
                        .padding(.top, 66)
                        .padding(.bottom, 104)
                        .padding(.horizontal, 24)
                        .transition(.opacity)
                }
            }
            // Title and artist, over the bottom of the cover.
            .overlay(alignment: .bottomLeading) {
                titleAndArtist(track)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 30)
                    .contentShape(.rect)
                    .gesture(swipeDown)
            }
            .animation(.rezo(0.4), value: lyricsOn)
            .animation(.rezo(0.42), value: track.id)
    }

    private var header: some View {
        HStack(spacing: 12) {
            GlassCircleButton(systemImage: "chevron.down", label: "Close") {
                Haptics.tap()
                close()
            }

            VStack(spacing: 1) {
                Text("PLAYING FROM")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.66)
                    .foregroundStyle(.white.opacity(0.6))
                Text(playingFrom)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            Menu {
                if let track = player.track {
                    ShareLink(item: track.shareURL, subject: Text(track.title), message: Text("\(track.title) · \(track.artist)")) {
                        Label("Share song", systemImage: "square.and.arrow.up")
                    }
                }
                if let albumId = player.track?.albumId {
                    Button("Go to album", systemImage: "square.stack") { router.openAlbum(albumId) }
                }
                if let artistId = player.track?.artistId {
                    Button("Go to artist", systemImage: "music.microphone") { router.openArtist(artistId) }
                }
                Button("Up next", systemImage: "list.bullet") { showingQueue = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .modifier(GlassCircle())
            }
            .accessibilityLabel("More options")
        }
        .frame(height: 44)
        .padding(.horizontal, 16)
    }

    // With the heart at the right, level with the middle of the two lines.
    private func titleAndArtist(_ track: Track) -> some View {
        HStack(spacing: 12) {
            titleLines(track)
            LikeButton(track: track)
        }
    }

    private func titleLines(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(track.title)
                .font(.system(size: 32, weight: .bold))
                .tracking(-1.28)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                if let error = player.error {
                    Text(error).foregroundStyle(.danger)
                } else if let artistId = track.artistId {
                    // Puts Now Playing away on the way to the artist's page.
                    Button(track.artist) {
                        Haptics.tap()
                        router.openArtist(artistId)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.7))
                    .accessibilityHint("Opens the artist’s page")
                } else {
                    Text(track.artist).foregroundStyle(.white.opacity(0.7))
                }
                if player.onPreview {
                    PreviewBadge()
                } else if let quality = player.quality {
                    QualityBadge(quality: quality)
                }
            }
            .font(.system(size: 17))
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(track.id)
        .transition(.opacity.combined(with: .offset(y: 10)))
    }

    // MARK: - Controls

    private func controls(_ track: Track) -> some View {
        VStack(spacing: 0) {
            Scrubber()
            Transport()
                .padding(.top, 10)
            HStack {
                ActionButton(systemImage: "quote.bubble", label: "Lyrics", on: lyricsOn, dimmed: !hasLyrics) {
                    if hasLyrics {
                        Haptics.select()
                        lyricsOn.toggle()
                    } else {
                        toaster.show("Lyrics aren’t available for this song")
                    }
                }
                Spacer()
                AirPlayButton()
                    .frame(width: 48, height: 40)
                    .accessibilityLabel("AirPlay")
                Spacer()
                // While the lyrics show, Share makes a lyric card, starting on the line being sung.
                if lyricsOn, case .ready(let lines) = lyrics {
                    Button {
                        Haptics.tap()
                        itemActions.sheet = .lyricCard(LyricCardRequest(track: track, lyrics: lines, atMs: player.currentTime() * 1000))
                    } label: {
                        shareIcon
                    }
                    .accessibilityLabel("Share lyrics as a card")
                } else {
                    ShareLink(item: track.shareURL, subject: Text(track.title), message: Text("\(track.title) · \(track.artist)")) {
                        shareIcon
                    }
                    .accessibilityLabel("Share \(track.title)")
                }
                Spacer()
                ActionButton(systemImage: "list.bullet", label: "Up next", on: showingQueue) {
                    Haptics.tap()
                    showingQueue = true
                }
            }
            .padding(.top, 14)
        }
    }

    private var shareIcon: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 20))
            .foregroundStyle(.white.opacity(0.72))
            .frame(width: 48, height: 40)
    }

    // MARK: - Swipe down to close

    // Dragged this far, letting go closes it.
    private static let closeDistance: CGFloat = 140

    private var swipeDown: some Gesture {
        // Measured against the screen, not the view: the view moves with the finger, so measured
        // against itself the drag would barely register.
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { drag in
                // Only downward, mostly vertical drags.
                guard drag.translation.height > 0, abs(drag.translation.height) > abs(drag.translation.width) else { return }
                // A bump as it passes the point where letting go closes it.
                if (dragY > Self.closeDistance) != (drag.translation.height > Self.closeDistance) { Haptics.thud() }
                dragY = drag.translation.height
            }
            .onEnded { drag in
                // Far enough, or a quick flick, closes it; otherwise it springs back.
                if drag.translation.height > Self.closeDistance || drag.predictedEndTranslation.height > 320 {
                    close()
                } else {
                    withAnimation(.spring(duration: 0.4, bounce: 0.15)) { dragY = 0 }
                }
            }
    }
}

// How far through the song it is. Drag along it to jump; the bar thickens while dragged.
private struct Scrubber: View {
    @Environment(Player.self) private var player
    // 0–1 while a finger is on it.
    @State private var dragging: Double?

    var body: some View {
        let duration = player.durationSec
        let fraction = dragging ?? player.progress

        VStack(spacing: 2) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Rectangle()
                        .fill(.white.opacity(dragging == nil ? 0.88 : 1))
                        .frame(width: proxy.size.width * fraction)
                }
                .clipShape(.capsule)
                .frame(height: dragging == nil ? 6 : 11)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            guard duration > 0 else { return }
                            if dragging == nil { Haptics.select() }
                            dragging = min(max(drag.location.x / proxy.size.width, 0), 1)
                        }
                        .onEnded { drag in
                            guard duration > 0 else { return }
                            player.seek(to: min(max(drag.location.x / proxy.size.width, 0), 1) * duration)
                            Haptics.tap()
                            dragging = nil
                        }
                )
            }
            .frame(height: 28)

            HStack {
                Text(Self.time(fraction * duration))
                Spacer()
                Text(duration > 0 ? "−" + Self.time(duration - fraction * duration) : "–:––")
            }
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
        .animation(.rezo(0.2), value: dragging == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Seek")
        .accessibilityValue("\(Self.time(player.elapsedSec)) of \(Self.time(duration))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.seek(to: player.elapsedSec + 5)
            case .decrement: player.seek(to: player.elapsedSec - 5)
            @unknown default: break
            }
        }
    }

    // 83 → "1:23".
    static func time(_ seconds: Double) -> String {
        let whole = Int(seconds.isFinite ? max(seconds, 0) : 0)
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}

// Shuffle, previous, play/pause (a 76pt orange circle), next and repeat, spread across the width.
// Shuffle and repeat turn orange while on.
private struct Transport: View {
    @Environment(Player.self) private var player

    var body: some View {
        let queue = player.queue
        let repeatLabel = switch queue.repeatMode {
        case .off: "Repeat off"
        case .all: "Repeat all"
        case .one: "Repeat one"
        }
        HStack {
            Button {
                Haptics.select()
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(queue.shuffle ? Color.pulse500 : .white.opacity(0.7))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(queue.shuffle ? "Shuffle on" : "Shuffle off")
            Spacer()
            Button {
                Haptics.tap()
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 30))
                    .frame(width: 56, height: 56)
            }
            .accessibilityLabel("Previous")
            Spacer()
            Button {
                Haptics.tap()
                player.toggle()
            } label: {
                PlayerIcon(size: 30)
                    .foregroundStyle(.black)
                    .frame(width: 76, height: 76)
                    .background(.pulse500, in: .circle)
            }
            .accessibilityLabel(PlayerIcon.label(for: player.status))
            Spacer()
            Button {
                Haptics.tap()
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 30))
                    .frame(width: 56, height: 56)
            }
            .accessibilityLabel("Next")
            Spacer()
            Button {
                Haptics.select()
                player.cycleRepeat()
            } label: {
                Image(systemName: queue.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(queue.repeatMode == .off ? .white.opacity(0.7) : Color.pulse500)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(repeatLabel)
        }
        .buttonStyle(PressScale())
    }
}

// Like or unlike the song: an outline heart, filled orange once liked. It shows at once and
// syncs with the server (Likes). No message: the heart itself shows it worked (a failure still
// says so).
private struct LikeButton: View {
    let track: Track

    @Environment(Likes.self) private var likes

    var body: some View {
        let liked = likes.isLiked(track.id)
        Button {
            Haptics.tap()
            Task { await likes.set(track, liked: !liked) }
        } label: {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: 26))
                .foregroundStyle(liked ? Color.pulse500 : .white.opacity(0.72))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("Like")
        .accessibilityAddTraits(liked ? .isSelected : [])
        // Finds out whether each new song is already liked.
        .task(id: track.id) { await likes.load([track.id]) }
    }
}

// A 48×40 capsule in the row under the transport. A toggle's "on" is an orange icon on an orange
// tint; `dimmed` is still tappable (to say why it's off).
private struct ActionButton: View {
    let systemImage: String
    let label: String
    var on = false
    var dimmed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20))
                .foregroundStyle(on ? Color.pulse500 : .white.opacity(0.72))
                .frame(width: 48, height: 40)
                .background(on ? Color.pulse500.opacity(0.16) : .clear, in: .capsule)
                .opacity(dimmed ? 0.3 : 1)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.rezo(0.2), value: on)
    }
}

// A 44pt glass circle with an icon.
struct GlassCircleButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .modifier(GlassCircle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
    }
}

// Liquid Glass on iOS 26 and later, frosted glass before.
struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
                .background(.ultraThinMaterial, in: .circle)
                .overlay(Circle().strokeBorder(.white.opacity(0.14)))
        }
    }
}

// iOS's AirPlay picker: plays the music on speakers and TVs nearby.
private struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor(white: 1, alpha: 0.72)
        picker.activeTintColor = UIColor(red: 1, green: 106 / 255, blue: 61 / 255, alpha: 1)
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {}
}
