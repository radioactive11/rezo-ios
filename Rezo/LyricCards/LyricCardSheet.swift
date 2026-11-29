import ImageIO
import Photos
import SwiftUI

// What opens the lyric card picker: the song, its timed lyrics, and where in the song it was
// opened (the line sung there starts picked).
struct LyricCardRequest {
    let track: Track
    let lyrics: [LyricLine]
    let atMs: Double
}

// The lyric card sheet (design handoff 40 "Flow", as rezo-web's phone sheet lays it out): a live
// preview of the chosen style, the song's lines to pick 1–4 from (in song order; tapping a picked
// line drops it, but never the last one), a rail of all ten styles (the last one used is
// remembered), then Share and Save image. Share hands the 1080 × 1920 PNG and the song's link to
// iOS's share sheet; Save image puts the PNG in Photos.
struct LyricCardSheet: View {
    let request: LyricCardRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(Player.self) private var player
    // The last style used, on this phone.
    @AppStorage("rezo.lyricCard.style") private var styleId = CardStyle.blur.rawValue
    @State private var picks: [Int]
    @State private var cover: CGImage?
    @State private var coverReady = false
    @State private var tone = Tone.fallback
    @State private var working: Work?
    @State private var notices = Toaster()
    @State private var sharing: SharedCard?

    private let lines: [CardLine]

    private enum Work { case share, save }

    private struct SharedCard: Identifiable {
        let id = UUID()
        let items: [Any]
    }

    init(request: LyricCardRequest) {
        self.request = request
        let sung = request.lyrics.map { SungLine(text: $0.text, startMs: $0.startMs) }
        let lines = CardText.cardLines(sung)
        self.lines = lines
        let at = CardText.lineAt(request.atMs, lyrics: sung, lines: lines)
        _picks = State(initialValue: at >= 0 ? [at] : [])
    }

    private var style: CardStyle { CardStyle(rawValue: styleId) ?? .blur }
    private var picked: [CardLine] { picks.map { lines[$0] } }
    private var full: Bool { picks.count >= LyricCards.maxLines }

    // Until the audio says how long the song is, its lyrics' end stands in.
    private var durationMs: Double {
        if player.track?.id == request.track.id, player.durationSec > 0 { return player.durationSec * 1000 }
        if let seconds = request.track.durationSec, seconds > 0 { return seconds * 1000 }
        return request.lyrics.last?.endMs ?? 0
    }

    private var song: CardSong {
        let track = request.track
        return CardSong(id: track.id, title: track.title, artist: track.artist, art: cover, durationMs: durationMs, lines: lines)
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                header
                CardPreview(style: style, song: song, picked: picked, tone: tone)
                    .frame(height: geometry.size.height * 0.34)
                    .padding(.horizontal, 16)
                lineList
                    .padding(.top, 16)
                VStack(spacing: 12) {
                    StyleRail(selected: style, song: song, picked: picked, tone: tone) { option in
                        Haptics.select()
                        styleId = option.rawValue
                    }
                    actions
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
                .overlay(alignment: .top) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                }
            }
        }
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) {
            if let message = notices.message {
                ToastView(message: message, undo: notices.undo)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .animation(.rezo(0.3), value: notices.message)
        .task { await loadCover() }
        .sheet(item: $sharing) { shared in
            ShareSheet(items: shared.items)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Parts

    private var header: some View {
        ZStack {
            Text("Share card")
                .font(.system(size: 17, weight: .semibold))
            HStack {
                GlassCircleButton(systemImage: "xmark", label: "Close") { dismiss() }
                Spacer()
            }
        }
        .frame(height: 60)
        .padding(.horizontal, 16)
    }

    private var lineList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    songHeader
                    HStack(alignment: .firstTextBaseline) {
                        Text("Pick up to \(LyricCards.maxLines) lines")
                            .font(.system(size: 22, weight: .semibold))
                            .tracking(-0.44)
                        Spacer(minLength: 12)
                        Text("\(picks.count) / \(LyricCards.maxLines)")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(full ? Color.pulse500 : Color.gray400)
                            .accessibilityLabel("\(picks.count) of \(LyricCards.maxLines) picked")
                    }
                    .padding(.top, 24)
                    .padding(.bottom, 10)
                    if lines.isEmpty {
                        Text("This song has no lines to put on a card.")
                            .font(.subheadline)
                            .foregroundStyle(.gray400)
                            .padding(.vertical, 24)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(lines, id: \.i) { line in
                                lineRow(line).id(line.i)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            // The line it opened on starts in the middle.
            .onAppear {
                if let first = picks.first { proxy.scrollTo(first, anchor: .center) }
            }
        }
    }

    private var songHeader: some View {
        HStack(spacing: 12) {
            RemoteImage(url: Artwork.url(request.track.image, pixels: 156))
                .frame(width: 52, height: 52)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(song.shortTitle)
                    .font(.system(size: 17, weight: .semibold))
                Text(request.track.artist)
                    .font(.system(size: 14))
                    .foregroundStyle(.gray400)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    // A numbered check (accent once picked), the line, and when it's sung. Lines aren't editable:
    // cards quote the song exactly.
    private func lineRow(_ line: CardLine) -> some View {
        let order = picks.firstIndex(of: line.i)
        let on = order != nil
        let shape = RoundedRectangle(cornerRadius: 10)
        return Button {
            toggle(line.i)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    if let order {
                        Circle().fill(Color.pulse500)
                        Text("\(order + 1)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.black)
                    } else {
                        Circle().strokeBorder(Color(hex: 0x3A3A40), lineWidth: 1.5)
                    }
                }
                .frame(width: 20, height: 20)
                Text(line.text)
                    .font(.system(size: 15))
                    .lineSpacing(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                Text(CardText.timestamp(line.ms))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.gray500)
            }
            .foregroundStyle(on ? Color.white : full ? Color(hex: 0x3A3A40) : Color.gray300)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(on ? Color.pulse500.opacity(0.14) : .clear, in: shape)
            .overlay {
                if on { shape.strokeBorder(Color.pulse500.opacity(0.45), lineWidth: 1) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(line.text), at \(CardText.timestamp(line.ms))")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Takes this line off the card" : "Puts this line on the card")
    }

    private var actions: some View {
        let ready = !picked.isEmpty && coverReady && working == nil
        return HStack(spacing: 10) {
            Button {
                Task { await share() }
            } label: {
                actionLabel("Share", systemImage: "square.and.arrow.up", busy: working == .share)
                    .foregroundStyle(.black)
                    .background(.white, in: .capsule)
            }
            Button {
                Task { await save() }
            } label: {
                actionLabel("Save image", systemImage: "arrow.down.to.line", busy: working == .save)
                    .foregroundStyle(.white)
                    .background(Color(hex: 0x1F1F23), in: .capsule)
            }
        }
        .buttonStyle(PressScale())
        .disabled(!ready)
        .opacity(ready || working != nil ? 1 : 0.5)
        .padding(.horizontal, 16)
    }

    private func actionLabel(_ title: String, systemImage: String, busy: Bool) -> some View {
        HStack(spacing: 8) {
            if busy {
                ProgressView().tint(title == "Share" ? .black : .white)
            } else {
                Image(systemName: systemImage)
            }
            Text(title)
        }
        .font(.system(size: 17, weight: .semibold))
        .frame(maxWidth: .infinity)
        .frame(height: 50)
    }

    // MARK: - Doing things

    // Lines stay in song order. A 5th line isn't added; the last line can't be dropped.
    private func toggle(_ i: Int) {
        if let at = picks.firstIndex(of: i) {
            guard picks.count > 1 else { return }
            picks.remove(at: at)
        } else if full {
            notices.show("Up to \(LyricCards.maxLines) lines")
            return
        } else {
            picks.append(i)
            picks.sort()
        }
        Haptics.select()
    }

    private var meta: CardImage.Meta {
        CardImage.Meta(songId: request.track.id, title: request.track.title, artist: request.track.artist, url: request.track.shareURL)
    }

    // The PNG for what's on screen. Drawn on the spot (a moment), after the spinner has shown.
    private func makePNG() async -> Data? {
        try? await Task.sleep(for: .milliseconds(30))
        return CardImage.png(style: style, song: song, picked: picked, tone: tone, meta: meta)
    }

    private var fileName: String {
        let name = song.shortTitle.components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|")).joined()
            .trimmingCharacters(in: .whitespaces)
        return "\(name.isEmpty ? "Rezo" : name) – lyric card.png"
    }

    private func share() async {
        guard working == nil else { return }
        working = .share
        defer { working = nil }
        guard let png = await makePNG() else {
            notices.show("Couldn’t make the card. Try again.")
            return
        }
        // A file, so the image keeps the song's link inside it.
        let folder = FileManager.default.temporaryDirectory.appending(path: "LyricCards", directoryHint: .isDirectory)
        let file = folder.appending(path: fileName)
        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: file)
        } catch {
            notices.show("Couldn’t make the card. Try again.")
            return
        }
        sharing = SharedCard(items: [file, request.track.shareURL])
    }

    private func save() async {
        guard working == nil else { return }
        working = .save
        defer { working = nil }
        guard let png = await makePNG() else {
            notices.show("Couldn’t make the card. Try again.")
            return
        }
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else {
            notices.show("Allow Rezo to add photos in Settings")
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }
            Haptics.select()
            notices.show("Card saved")
        } catch {
            notices.show("Couldn’t save the card")
        }
    }

    // The cover at 1200px (the full-bleed styles need it that big), and the colour the cards
    // take from it. Kept for the next card of the same song.
    private static var lastCover: (url: URL, image: CGImage, tone: Tone)?

    private func loadCover() async {
        defer { coverReady = true }
        guard let url = Artwork.url(request.track.image, pixels: 1200) else { return }
        if let last = Self.lastCover, last.url == url {
            cover = last.image
            tone = last.tone
            return
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return }
        let found = CardImage.tone(of: image)
        Self.lastCover = (url, image, found)
        cover = image
        tone = found
    }
}

// The chosen card, as big as its space allows, with rounded corners (the saved image is
// square-cornered).
private struct CardPreview: View {
    let style: CardStyle
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / LyricCards.width, geometry.size.height / LyricCards.height)
            LyricCardView(style: style, song: song, picked: picked, tone: tone)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: LyricCards.width * scale, height: LyricCards.height * scale, alignment: .topLeading)
                .clipShape(.rect(cornerRadius: 18 * scale))
                .shadow(color: .black.opacity(0.45), radius: 20, y: 14)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityElement()
        .accessibilityLabel("Preview of the \(style.name) card")
        .accessibilityAddTraits(.isImage)
    }
}

// All ten styles as small copies of the real card, side by side; the chosen one ringed.
private struct StyleRail: View {
    let selected: CardStyle
    let song: CardSong
    let picked: [CardLine]
    let tone: Tone
    let select: (CardStyle) -> Void

    private static let scale: CGFloat = 0.2

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(CardStyle.allCases) { option in
                        let on = option == selected
                        Button {
                            select(option)
                        } label: {
                            VStack(spacing: 6) {
                                LyricCardView(style: option, song: song, picked: picked, tone: tone)
                                    .scaleEffect(Self.scale, anchor: .topLeading)
                                    .frame(width: LyricCards.width * Self.scale, height: LyricCards.height * Self.scale, alignment: .topLeading)
                                    .clipShape(.rect(cornerRadius: 6))
                                    .overlay {
                                        if on {
                                            RoundedRectangle(cornerRadius: 9)
                                                .strokeBorder(Color.pulse500, lineWidth: 2)
                                                .padding(-4)
                                        }
                                    }
                                Text(option.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(on ? Color.white : Color.gray400)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(option)
                        .accessibilityLabel("\(option.name) style")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
    }
}
