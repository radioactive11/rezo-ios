import ClerkKit
import SwiftUI

// A playlist's page (iOS Playlist handoff 25b "Mosaic"), Liked songs too: a 2×2 of the first four
// covers over a blur of the first, the title, who made it, the song count and length, and the
// description; then Play / Shuffle, search and sort, the songs and Recommended. Edit (the ⋯ menu)
// renames it and reorders or removes songs. The playlist's name fades into the top bar once the
// header has scrolled away. Pull down to refresh.
// Not here until rezo-srv has them: public playlists, listen-only roles and downloads.
struct PlaylistView: View {
    @State private var model: PlaylistModel
    @Environment(LibraryStore.self) private var library
    @Environment(Likes.self) private var likes
    @Environment(Player.self) private var player
    @Environment(Toaster.self) private var toaster
    @Environment(Clerk.self) private var clerk
    @Environment(\.dismiss) private var dismiss

    // Scrolled past the header (the title then shows in the top bar). Only this is kept, not the
    // scroll position itself, so scrolling doesn't redraw the page every frame.
    @State private var pastHeader = false
    @State private var editing = false
    @State private var draftTitle = ""
    @State private var draftDescription = ""
    @State private var draftCollaborative = false
    @State private var sheet: PlaylistSheet?
    @State private var confirmingDelete = false
    // Runs once the sheet showing now has gone (an alert can't open over a closing sheet).
    @State private var afterSheet: (() -> Void)?
    @FocusState private var searchFocused: Bool

    // The title fades into the top bar past this point (the header's foot).
    private static let titleAt: CGFloat = 330

    // Opened with Edit playlist from a menu: editing starts once it's loaded.
    @State private var startsEditing: Bool

    init(id: String, startsEditing: Bool = false) {
        _model = State(initialValue: PlaylistModel(id: id))
        _startsEditing = State(initialValue: startsEditing)
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading where model.playlist == nil:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .missing:
                message("This playlist isn’t available", "It may have been deleted, or you’re no longer in it.")
            case .failed:
                message("This playlist didn’t load", "Check your connection and try again.", retry: true)
            default:
                if editing { editor } else { page }
            }
        }
        .background(.black)
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .modifier(TopShade(shown: editing || pastHeader))
        .task {
            model.toaster = toaster
            model.library = library
            model.likes = likes
            await model.load(account: clerk.user?.id)
            if startsEditing {
                startsEditing = false
                if model.playlist?.isMine == true, !model.isLiked { startEditing() }
            }
        }
        .onChange(of: library.playlist(model.id)) { _, _ in model.refreshFromLibrary() }
        .sheet(item: $sheet, onDismiss: {
            afterSheet?()
            afterSheet = nil
        }) { sheet in
            switch sheet {
            case .song(let song):
                SongOptionsSheet(model: model, song: song) { self.sheet = .addTo(song.track) }
            case .playlist:
                PlaylistOptionsSheet(
                    model: model,
                    edit: startEditing,
                    invite: { self.sheet = .invite },
                    delete: { afterSheet = { confirmingDelete = true } },
                    leave: { afterSheet = leave }
                )
            case .invite:
                InviteSheet(playlistId: model.id)
            case .addTo(let track):
                AddToPlaylistSheet(track: track, excluding: model.id)
            case .search:
                AddSongsSheet(model: model)
            }
        }
        .alert("Delete “\(model.title)”?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                if let playlist = model.playlist {
                    library.remove(playlist)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if (model.playlist?.memberCount ?? 0) > 0 {
                Text("It’s deleted for everyone in it, too.")
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Text(model.title)
                .font(.headline)
                .lineLimit(1)
                .opacity(editing || pastHeader ? 1 : 0)
                .animation(.rezo(0.26), value: pastHeader)
        }
        if editing {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done", action: finishEditing)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.pulse500)
            }
        } else if model.playlist != nil, !model.isLiked {
            if model.isMine {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        sheet = .invite
                    } label: {
                        Image(systemName: "person.badge.plus")
                    }
                    .accessibilityLabel("Invite collaborators")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    sheet = .playlist
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Playlist options")
            }
        }
    }

    // MARK: - The page

    private var page: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                    .padding(.top, 116)
                playButtons
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 10)
                if model.songsLoaded && model.songs.isEmpty {
                    emptyState
                } else {
                    tools
                    songList
                }
                if !model.isLiked {
                    suggestionsSection
                        .padding(.top, 30)
                }
            }
            .padding(.bottom, 60)
            .background(alignment: .top) { backdrop }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .ignoresSafeArea(edges: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > Self.titleAt
        } action: { _, past in
            pastHeader = past
        }
        .refreshable { await model.load(account: clerk.user?.id) }
    }

    // The first song's cover, blurred and darkened, fading to black.
    @ViewBuilder
    private var backdrop: some View {
        if let first = model.covers.first {
            RemoteImage(url: Artwork.url(first, pixels: 300), placeholder: .black)
                .saturation(1.5)
                .blur(radius: 60)
                .overlay(Color.black.opacity(0.55))
                .padding(-100)
                .frame(height: 540)
                .clipped()
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            Group {
                if model.isLiked && model.covers.isEmpty {
                    LikedArt(size: mosaicSize, radius: 14)
                } else {
                    PlaylistMosaic(covers: model.covers, size: mosaicSize, radius: 14)
                }
            }
            .shadow(color: .black.opacity(0.55), radius: 35, y: 30)
            .animation(.rezo(0.3), value: model.covers)

            Text(model.title)
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.78)
                .multilineTextAlignment(.center)
                .padding(.top, 20)
                .accessibilityAddTraits(.isHeader)

            if !model.isLiked, !model.people.isEmpty {
                HStack(spacing: 8) {
                    FaceStack(people: model.people, size: 22, max: 4)
                    Text(Self.madeBy(model.people))
                        .font(.system(size: 14.5))
                        .foregroundStyle(.gray200)
                        .lineLimit(1)
                }
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Made by \(Self.madeBy(model.people))")
            }

            Text(model.stats)
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 4)

            if let description = model.playlist?.description.nonEmpty {
                Text(description)
                    .font(.system(size: 14.5))
                    .lineSpacing(6)
                    .foregroundStyle(.gray300)
                    .multilineTextAlignment(.center)
                    .lineLimit(typeSize >= .xxLarge ? 4 : 2)
                    .padding(.top, 10)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var mosaicSize: CGFloat { typeSize >= .xxLarge ? 180 : 240 }

    // Play (from the top of the view; Pause while this playlist plays) and Shuffle.
    private var playButtons: some View {
        let view = model.view
        let fromHere = model.songs.contains { $0.amId == player.track?.id }
        let playingHere = fromHere && player.isPlaying
        let shuffleOn = fromHere && player.queue.shuffle

        return HStack(spacing: 10) {
            Button {
                Haptics.tap()
                if fromHere {
                    player.toggle()
                } else if !view.isEmpty {
                    player.play(view.map(\.track), at: 0, from: model.title, source: model.source)
                }
            } label: {
                Label(playingHere ? "Pause" : "Play", systemImage: playingHere ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.pulse500, in: .rect(cornerRadius: 16))
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(playingHere ? "Pause" : "Play \(model.title)")

            Button {
                Haptics.tap()
                guard !view.isEmpty else { return }
                if !player.queue.shuffle { player.toggleShuffle() }
                player.play(view.map(\.track).shuffled(), at: 0, from: model.title, source: model.source)
            } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(shuffleOn ? Color.pulse500 : .white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.white.opacity(0.1), in: .rect(cornerRadius: 16))
            }
            .buttonStyle(PressScale())
        }
        .disabled(view.isEmpty)
        .opacity(view.isEmpty ? 0.4 : 1)
    }

    // Search in playlist, and the sort menu.
    @ViewBuilder
    private var tools: some View {
        if !model.songs.isEmpty {
            @Bindable var model = model
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17))
                        .foregroundStyle(.gray400)
                    TextField("Search in playlist", text: $model.query)
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                    if !model.query.isEmpty {
                        Button {
                            model.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 17))
                                .foregroundStyle(.gray400)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))

                Menu {
                    Picker("Sort", selection: $model.sort) {
                        ForEach(model.sorts) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    let custom = model.sort == model.defaultSort
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 15))
                        Text(custom ? "Sort" : model.sort.rawValue)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(custom ? .white : Color.pulse500)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
                }
                .accessibilityLabel("Sort: \(model.sort.rawValue)")
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var songList: some View {
        let view = model.view
        if !model.songsLoaded {
            SongsSkeleton()
        } else if view.isEmpty {
            Text("No songs match “\(model.query)”")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(30)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(view.enumerated()), id: \.element.amId) { index, song in
                    PlaylistSongRow(
                        song: song,
                        current: player.track?.id == song.amId,
                        playing: player.isPlaying,
                        liked: likes.isLiked(song.amId),
                        showsAdder: model.playlist?.isShared == true,
                        divider: index < view.count - 1,
                        play: {
                            Haptics.tap()
                            player.play(view.map(\.track), at: index, from: model.title, source: model.source)
                        },
                        unlike: { unlike(song) },
                        more: { sheet = .song(song) },
                        remove: { model.remove(song) }
                    )
                }
            }
        }
    }

    private func unlike(_ song: PlaylistSong) {
        Haptics.select()
        if model.isLiked {
            model.remove(song)
        } else {
            Task { await likes.set(song.track, liked: false) }
        }
    }

    // No songs yet: a way to find some, then suggestions.
    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("Let’s find something for your playlist")
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.4)
                .multilineTextAlignment(.center)
            Button {
                sheet = .search
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18))
                    Text("Search songs to add")
                        .font(.system(size: 16))
                    Spacer()
                }
                .foregroundStyle(.gray400)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 26)
    }

    // Recommended (Suggested songs on an empty playlist): four at a time, each added with a tap.
    @ViewBuilder
    private var suggestionsSection: some View {
        let empty = model.songsLoaded && model.songs.isEmpty
        if !model.suggestions.isEmpty || model.loadingSuggestions {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(empty ? "Suggested songs" : "Recommended")
                            .font(.system(size: 21, weight: .bold))
                            .tracking(-0.42)
                            .accessibilityAddTraits(.isHeader)
                        Text(empty ? "Popular right now" : "Based on what’s in this playlist")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    Button {
                        Haptics.tap()
                        Task { await model.refreshSuggestions() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.white.opacity(0.1), in: .circle)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel("Refresh recommendations")
                }
                .padding(.horizontal, 20)

                ForEach(model.suggestions.prefix(4), id: \.id) { track in
                    SuggestionRow(track: track, playlistName: model.title) {
                        Task { await model.add(track) }
                    } play: {
                        player.play([track], at: 0, from: "Recommended")
                    }
                    .itemMenu(.track(track))
                }
            }
            .foregroundStyle(.white)
            .animation(.rezo(0.3), value: model.suggestions.prefix(4).map(\.id))
        }
    }

    // MARK: - Edit mode

    // Name, description and the invite link switch (yours only), then the songs with ⊖ to remove
    // and ≡ to drag. Done saves.
    private var editor: some View {
        List {
            Section {
                if model.isMine {
                    PlaylistEditPanel(title: $draftTitle, description: $draftDescription, collaborative: $draftCollaborative)
                }
                Group {
                    if model.canReorder {
                        Text("Drag \(Image(systemName: "line.3.horizontal")) to reorder. Tap \(Image(systemName: "minus.circle.fill")) to remove.")
                    } else {
                        Text("Tap \(Image(systemName: "minus.circle.fill")) to remove.")
                    }
                }
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 4)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

            Section {
                ForEach(model.songs, id: \.amId) { song in
                    EditSongRow(song: song) { model.remove(song) }
                        .listRowBackground(Color.black)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 12))
                        .listRowSeparatorTint(.white.opacity(0.09))
                }
                .onMove(perform: moveAction)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, Binding.constant(EditMode.active))
        .padding(.top, 8)
    }

    // Dragging, for playlists that can be reordered (not Liked songs).
    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard model.canReorder else { return nil }
        let model = model
        return { model.move(from: $0, to: $1) }
    }

    private func startEditing() {
        draftTitle = model.playlist?.title ?? ""
        draftDescription = model.playlist?.description ?? ""
        draftCollaborative = model.playlist?.inviteCode != nil
        searchFocused = false
        model.query = ""
        withAnimation(.rezo(0.3)) { editing = true }
    }

    // Saves everything at once; it shows straight away and syncs in the background.
    private func finishEditing() {
        let title = draftTitle
        let description = draftDescription
        let collaborative = draftCollaborative
        withAnimation(.rezo(0.3)) { editing = false }
        guard let playlist = model.playlist, playlist.isMine else { return }
        Task {
            await model.save(title: title, description: description)
            if collaborative != (playlist.inviteCode != nil) {
                if collaborative {
                    await library.makeCollaborative(playlist)
                } else {
                    await library.turnOffInvite(playlist)
                }
                model.refreshFromLibrary()
            }
        }
    }

    private func leave() {
        guard let playlist = model.playlist else { return }
        library.remove(playlist)
        dismiss()
    }

    // MARK: - Helpers

    private func message(_ title: String, _ detail: String, retry: Bool = false) -> some View {
        VStack(spacing: 12) {
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.gray400)
                .multilineTextAlignment(.center)
            if retry {
                Button("Try again") {
                    Task { await model.load(account: clerk.user?.id) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 20)
                .frame(minHeight: 40)
                .background(.white, in: .capsule)
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // "You", "You & Priya", "You, Priya & Kabir", "You, Priya & 3 others".
    static func madeBy(_ people: [PlaylistPerson]) -> String {
        let names = people.map(\.name)
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2, 3: return names.dropLast().joined(separator: ", ") + " & " + names.last!
        default: return names.prefix(2).joined(separator: ", ") + " & \(names.count - 2) others"
        }
    }
}

enum PlaylistSheet: Identifiable {
    case song(PlaylistSong)
    case playlist
    case invite
    case addTo(Track)
    case search

    var id: String {
        switch self {
        case .song(let song): "song:\(song.amId)"
        case .playlist: "playlist"
        case .invite: "invite"
        case .addTo(let track): "add:\(track.id)"
        case .search: "search"
        }
    }
}
