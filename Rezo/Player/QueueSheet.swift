import SwiftUI

// The queue, as a sheet over Now Playing (rezo-web's PhoneQueue): shuffle / repeat / autoplay, then
// what's playing, the songs the user queued (✕ removes one; Edit lets you drag them into a new
// order), the rest of the list it plays from and autoplay's similar songs (+ moves one into the
// user's queue). Tap a song to skip to it; long-press it for its menu. Swipe the sheet down to
// close it.
struct QueueSheet: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false

    var body: some View {
        let queue = player.queue
        let upcoming = queue.upNext + queue.remaining + queue.suggested
        let listName = queue.contextName.isEmpty ? "your picks" : queue.contextName
        let showSuggestions = !queue.suggested.isEmpty || player.findingMore

        VStack(spacing: 0) {
            header(upcoming)
                .padding(.horizontal, 20)
                .padding(.top, 20)

            HStack(spacing: 8) {
                QueueToggle(label: "Shuffle", systemImage: "shuffle", on: queue.shuffle, action: player.toggleShuffle)
                QueueToggle(
                    label: queue.repeatMode == .one ? "Repeat one" : "Repeat",
                    systemImage: queue.repeatMode == .one ? "repeat.1" : "repeat",
                    on: queue.repeatMode != .off,
                    action: player.cycleRepeat
                )
                QueueToggle(label: "Autoplay", systemImage: "infinity", on: queue.autoplay) {
                    player.setAutoplay(!queue.autoplay)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            List {
                if let current = queue.nowPlaying {
                    Section {
                        QueueRow(track: current.track, current: true, playing: player.isPlaying)
                            .itemMenu(.track(current.track))
                    } header: {
                        Heading(text: "Now playing")
                    }
                }

                Section {
                    if queue.upNext.isEmpty {
                        Text("Songs you add with “Play next” or “Add to queue” show up here.")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.45))
                            .modifier(PlainRow())
                    }
                    ForEach(queue.upNext) { item in
                        QueueRow(track: item.track) {
                            if !editing { player.jump(toQueued: item.id) }
                        } trailing: {
                            if !editing {
                                RowButton(systemImage: "xmark", label: "Remove \(item.track.title) from your queue") {
                                    withAnimation(.rezo(0.25)) { player.removeQueued(item.id) }
                                }
                            }
                        }
                        .itemMenu(.queueItem(item))
                    }
                    .onMove { source, destination in player.moveQueued(from: source, to: destination) }
                    .onDelete { offsets in
                        for offset in offsets { player.removeQueued(queue.upNext[offset].id) }
                    }
                } header: {
                    Heading(text: "In your queue") {
                        if !queue.upNext.isEmpty {
                            HStack(spacing: 16) {
                                Button(editing ? "Done" : "Edit") {
                                    withAnimation(.rezo(0.25)) { editing.toggle() }
                                }
                                Button("Clear") {
                                    Haptics.tap()
                                    withAnimation(.rezo(0.25)) {
                                        player.clearQueued()
                                        editing = false
                                    }
                                }
                            }
                        }
                    }
                }

                if !queue.remaining.isEmpty || (!queue.contextName.isEmpty && !showSuggestions) {
                    Section {
                        ForEach(queue.remaining) { item in
                            QueueRow(track: item.track) {
                                player.jump(toRemaining: item.id)
                            } trailing: {
                                promoteButton(item)
                            }
                            .itemMenu(.queueItem(item))
                            .moveDisabled(true)
                            .deleteDisabled(true)
                        }
                        if queue.remaining.isEmpty {
                            Text("End of \(listName).\(queue.autoplay ? " Similar songs play after this." : "")")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.45))
                                .modifier(PlainRow())
                        }
                    } header: {
                        // While shuffling, the order below isn't the order they'll play in.
                        Heading(text: queue.shuffle ? "Shuffling \(listName)" : "Next from \(listName)")
                    }
                }

                // Autoplay's picks, apart from the user's own: they play once everything above is done.
                if showSuggestions {
                    Section {
                        ForEach(queue.suggested) { item in
                            QueueRow(track: item.track) {
                                player.jump(toSuggested: item.id)
                            } trailing: {
                                promoteButton(item)
                            }
                            .itemMenu(.queueItem(item))
                            .moveDisabled(true)
                            .deleteDisabled(true)
                        }
                        if player.findingMore {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Finding similar songs…")
                            }
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.45))
                            .modifier(PlainRow())
                        }
                    } header: {
                        Heading(text: PlayQueue.suggestionsName)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            Color(hex: 0x18181B).opacity(0.9).background(.ultraThinMaterial)
        }
        .preferredColorScheme(.dark)
        // A song's menu opens its sheets and notices over this one while it's up.
        .modifier(ItemActionHost())
        .modifier(SheetToasts())
    }

    // + on a "Next from" or suggested song: moves it into the user's queue.
    private func promoteButton(_ item: PlayQueue.Item) -> some View {
        RowButton(systemImage: "text.badge.plus", label: "Add \(item.track.title) to your queue") {
            withAnimation(.rezo(0.25)) { player.promote(item.id) }
        }
    }

    // "Up next", how many songs and minutes are left, and a close button.
    private func header(_ upcoming: [PlayQueue.Item]) -> some View {
        let lengths = upcoming.map(\.track.durationSec)
        let minutes = lengths.allSatisfy { $0 != nil } ? Int((lengths.compactMap { $0 }.reduce(0, +) / 60).rounded()) : nil
        let songs = "\(upcoming.count) \(upcoming.count == 1 ? "song" : "songs")"

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Up next")
                    .font(.title2.weight(.bold))
                    .tracking(-0.44)
                Text(minutes.map { upcoming.isEmpty ? songs : "\(songs) · \($0) min" } ?? songs)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .modifier(GlassCircle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("Close queue")
        }
    }
}

// Shuffle, Repeat or Autoplay: orange on an orange tint while on.
private struct QueueToggle: View {
    let label: String
    let systemImage: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.select()
            action()
        } label: {
            Label(label, systemImage: systemImage)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(on ? Color.pulse500 : .white.opacity(0.8))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(on ? Color.pulse500.opacity(0.16) : .white.opacity(0.08), in: .capsule)
        }
        .buttonStyle(PressScale())
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.rezo(0.2), value: on)
    }
}

// A section's small grey heading, with an optional action on the right.
private struct Heading<Action: View>: View {
    let text: String
    let action: Action

    init(text: String, @ViewBuilder action: () -> Action = { EmptyView() }) {
        self.text = text
        self.action = action()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.88)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
            Spacer(minLength: 12)
            action
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.pulse500)
                .buttonStyle(.plain)
        }
        .padding(.top, 12)
    }
}

// A song row: cover, title over artist, then its buttons. Tapping the row plays it. The song that's
// on has moving bars and an orange title, and nothing to tap.
private struct QueueRow<Trailing: View>: View {
    let track: Track
    var current = false
    var playing = false
    var onPlay: (() -> Void)?
    let trailing: Trailing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        track: Track,
        current: Bool = false,
        playing: Bool = false,
        onPlay: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.track = track
        self.current = current
        self.playing = playing
        self.onPlay = onPlay
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: Artwork.url(track.image, pixels: 132))
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if current {
                        Image(systemName: "waveform")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.pulse500)
                            .symbolEffect(.variableColor.iterative, isActive: playing && !reduceMotion)
                    }
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(current ? Color.pulse500 : .white)
                }
                Text(track.artist)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            trailing
        }
        .frame(minHeight: 60)
        .contentShape(.rect)
        .onTapGesture {
            guard let onPlay else { return }
            Haptics.tap()
            onPlay()
        }
        .modifier(PlainRow())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(onPlay == nil ? [] : .isButton)
        .accessibilityAction { onPlay?() }
    }
}

// A list row with no background or separator, inset like the rest of the sheet.
private struct PlainRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 12))
    }
}

// A 36pt round icon button at the end of a row.
private struct RowButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }
}
