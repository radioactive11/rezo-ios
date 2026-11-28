import SwiftUI

// The pieces a playlist's page is made of (handoff 25b).

// A song: its cover (dimmed, with moving bars, while it's the one on), the title and artist, a
// heart if you've liked it (tap to unlike) and ⋯ for its options. Tapping the row plays it;
// long-pressing it opens the song's menu.
struct PlaylistSongRow: View {
    let song: PlaylistSong
    let current: Bool
    let playing: Bool
    let liked: Bool
    // Collaborative playlists say who added each song (to VoiceOver; the options sheet shows it).
    let showsAdder: Bool
    let divider: Bool
    let play: () -> Void
    let unlike: () -> Void
    let more: () -> Void
    let remove: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: Artwork.url(song.image, pixels: 144))
                .frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 8))
                .overlay {
                    if current {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.5))
                            if playing {
                                Image(systemName: "waveform")
                                    .font(.system(size: 14, weight: .semibold))
                                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                            } else {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: 14))
                            }
                        }
                        .foregroundStyle(.pulse500)
                    }
                }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.name)
                        .font(.system(size: 16, weight: current ? .semibold : .medium))
                        .foregroundStyle(current ? Color.pulse500 : .white)
                    Text(song.artistName)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                if liked {
                    Button(action: unlike) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.pulse500)
                            .frame(width: 28, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: more) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 20))
                        .foregroundStyle(.gray400)
                        .frame(width: 30, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if divider {
                    Rectangle().fill(.white.opacity(0.09)).frame(height: 0.5)
                }
            }
        }
        .frame(height: 60)
        .padding(.horizontal, 20)
        .contentShape(.rect)
        .onTapGesture(perform: play)
        // Long-press: the song's menu, as everywhere (⋯ also has Remove from this playlist).
        .itemMenu(.track(song.track))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, play)
        .accessibilityActions {
            if liked { Button("Unlike", action: unlike) }
            Button("More", action: more)
            Button("Remove", action: remove)
        }
    }

    private var accessibilityText: String {
        var text = "\(song.name), \(song.artistName)"
        if showsAdder, let adder = song.addedBy { text += ", added by \(adder.name)" }
        if liked { text += ", liked" }
        if current { text += playing ? ", playing" : ", paused" }
        return text
    }
}

// A song in edit mode: ⊖ to remove it at once (with Undo); the list adds the ≡ to drag it.
struct EditSongRow: View {
    let song: PlaylistSong
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: remove) {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 24))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color(hex: 0xFF453A))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(song.name)")
            RemoteImage(url: Artwork.url(song.image, pixels: 144))
                .frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.name)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                Text(song.artistName)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 60)
    }
}

// The edit panel: name, description and the invite link switch (on: anyone with the link can
// join and add songs; off: nobody new can join, and the people in it stay). The server has no
// public playlists, so there's no Public switch.
struct PlaylistEditPanel: View {
    @Binding var title: String
    @Binding var description: String
    @Binding var collaborative: Bool

    var body: some View {
        VStack(spacing: 10) {
            TextField("Playlist name", text: $title)
                .font(.system(size: 20, weight: .bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
                .accessibilityLabel("Playlist name")
            TextField("Add a description", text: $description, axis: .vertical)
                .font(.system(size: 15))
                .lineSpacing(6)
                .lineLimit(3, reservesSpace: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
                .accessibilityLabel("Description")
            Toggle(isOn: $collaborative) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Invite link")
                        .font(.system(size: 16))
                    Text("Anyone with the link can join and add songs")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .tint(.pulse500)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
        }
        .foregroundStyle(.white)
    }
}

// A suggested song with ⊕ to add it to the end of the playlist. Tapping the row plays it.
struct SuggestionRow: View {
    let track: Track
    let playlistName: String
    let add: () -> Void
    let play: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: Artwork.url(track.image, pixels: 144))
                .frame(width: 48, height: 48)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 16, weight: .medium))
                Text(track.artist)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Haptics.tap()
                add()
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 26))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(track.title) to \(playlistName)")
        }
        .frame(height: 60)
        .padding(.horizontal, 20)
        .contentShape(.rect)
        .onTapGesture(perform: play)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Sheets

// ⋯ on a song: Play next, Add to queue, Add to another playlist, Like or Unlike, Go to album, Go to
// artist and Remove from this playlist.
struct SongOptionsSheet: View {
    let model: PlaylistModel
    let song: PlaylistSong
    let addToPlaylist: () -> Void

    @Environment(Player.self) private var player
    @Environment(Router.self) private var router
    @Environment(Likes.self) private var likes
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let liked = likes.isLiked(song.amId)
        let track = song.track
        var rows = 4
        if track.albumId != nil { rows += 1 }
        if track.artistId != nil { rows += 1 }
        if !model.isLiked { rows += 1 }

        return VStack(spacing: 0) {
            OptionsHeader(title: song.name, subtitle: subtitle) {
                RemoteImage(url: Artwork.url(song.image, pixels: 144))
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: 8))
            }
            OptionRow(title: "Play next", icon: "text.line.first.and.arrowtriangle.forward") {
                player.playNext(track)
                dismiss()
            }
            OptionRow(title: "Add to queue", icon: "text.badge.plus") {
                player.addToQueue(track)
                dismiss()
            }
            OptionRow(title: "Add to another playlist", icon: "plus.square", action: addToPlaylist)
            OptionRow(title: liked ? "Unlike" : "Like", icon: liked ? "heart.slash" : "heart") {
                dismiss()
                if liked && model.isLiked {
                    model.remove(song)
                } else {
                    Task { await likes.set(track, liked: !liked) }
                }
            }
            if let albumId = track.albumId {
                OptionRow(title: "Go to album", icon: "opticaldisc") {
                    dismiss()
                    router.openAlbum(albumId)
                }
            }
            if let artistId = track.artistId {
                OptionRow(title: "Go to artist", icon: "person") {
                    dismiss()
                    router.openArtist(artistId)
                }
            }
            if !model.isLiked {
                OptionRow(title: "Remove from this playlist", icon: "minus.circle", destructive: true) {
                    dismiss()
                    model.remove(song)
                }
            }
            Spacer(minLength: 0)
        }
        .presentationDetents([.height(CGFloat(96 + rows * 50))])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
    }

    // "Okomi · added by Priya" on a collaborative playlist.
    private var subtitle: String {
        if model.playlist?.isShared == true, let adder = song.addedBy {
            return "\(song.artistName) · added by \(adder.name)"
        }
        return song.artistName
    }
}

// ⋯ in the top bar: Edit playlist, Invite collaborators (yours), Share (the invite link, while
// it's on), then Delete playlist (yours) or Leave playlist (someone else's).
struct PlaylistOptionsSheet: View {
    let model: PlaylistModel
    let edit: () -> Void
    let invite: () -> Void
    let delete: () -> Void
    let leave: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let mine = model.isMine
        let link = model.playlist?.inviteURL
        let rows = 2 + (mine ? 1 : 0) + (link != nil ? 1 : 0)

        return VStack(spacing: 0) {
            OptionsHeader(title: model.title, subtitle: model.stats) {
                PlaylistMosaic(covers: model.covers, size: 44, radius: 8)
            }
            OptionRow(title: "Edit playlist", icon: "pencil") {
                dismiss()
                edit()
            }
            if mine {
                OptionRow(title: "Invite collaborators", icon: "person.badge.plus", action: invite)
            }
            if let link {
                ShareLink(item: link, subject: Text(model.title), message: Text("Join “\(model.title)” on Rezo")) {
                    OptionLabel(title: "Share", icon: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
            }
            if mine {
                OptionRow(title: "Delete playlist", icon: "trash", destructive: true) {
                    dismiss()
                    delete()
                }
            } else {
                OptionRow(title: "Leave playlist", icon: "rectangle.portrait.and.arrow.right", destructive: true) {
                    dismiss()
                    leave()
                }
            }
            Spacer(minLength: 0)
        }
        .presentationDetents([.height(CGFloat(96 + rows * 50))])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
    }
}

// The art, title and a line under it, over an options sheet's rows.
struct OptionsHeader<Art: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let art: Art

    var body: some View {
        HStack(spacing: 12) {
            art
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5)
        }
    }
}

struct OptionRow: View {
    let title: String
    let icon: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            OptionLabel(title: title, icon: icon, destructive: destructive)
        }
        .buttonStyle(.plain)
    }
}

struct OptionLabel: View {
    let title: String
    let icon: String
    var destructive = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 19))
                .frame(width: 26)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 16))
            Spacer()
        }
        .foregroundStyle(destructive ? Color(hex: 0xFF453A) : .white)
        .frame(height: 50)
        .padding(.horizontal, 22)
        .contentShape(.rect)
    }
}

// Add to another playlist: your playlists and the ones you've joined, ticked where the song
// already is. Several songs (an album) are added together.
struct AddToPlaylistSheet: View {
    let tracks: [Track]
    // The playlist it's being added from.
    let excluding: String

    init(track: Track, excluding: String = "") {
        self.init(tracks: [track], excluding: excluding)
    }

    init(tracks: [Track], excluding: String = "") {
        self.tracks = tracks
        self.excluding = excluding
    }

    @Environment(LibraryStore.self) private var library
    @Environment(Toaster.self) private var toaster
    @Environment(\.dismiss) private var dismiss
    @State private var contains: [String: Bool] = [:]
    @State private var adding: String?

    var body: some View {
        let lists = library.addablePlaylists.filter { $0.id != excluding }
        VStack(spacing: 0) {
            SheetHeader(title: "Add to a playlist") { EmptyView() } trailing: { SheetCloseButton() }
            if lists.isEmpty {
                Text("You don’t have any other playlists yet. Make one in Library with +.")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(32)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(lists) { playlist in
                            Button {
                                add(to: playlist)
                            } label: {
                                row(playlist)
                            }
                            .buttonStyle(.plain)
                            .disabled(adding != nil)
                        }
                    }
                    .padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
            }
        }
        .foregroundStyle(.white)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .task {
            // Ticks only make sense for one song.
            guard tracks.count == 1, let track = tracks.first else { return }
            let found: [Playlist]? = try? await API.get("/api/v1/playlists", query: [URLQueryItem(name: "contains_am_id", value: track.id)])
            for playlist in found ?? [] {
                contains[playlist.id] = playlist.containsTrack ?? false
            }
        }
    }

    private func row(_ playlist: Playlist) -> some View {
        HStack(spacing: 12) {
            PlaylistMosaic(covers: playlist.coverImages, size: 48, radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.title)
                    .font(.system(size: 16, weight: .medium))
                Text("\(playlist.trackCount) \(playlist.trackCount == 1 ? "song" : "songs")")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if adding == playlist.id {
                ProgressView()
            } else if contains[playlist.id] == true {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.pulse500)
                    .accessibilityLabel("Already in it")
            }
        }
        .frame(height: 64)
        .padding(.horizontal, 20)
        .contentShape(.rect)
    }

    private func add(to playlist: Playlist) {
        if contains[playlist.id] == true {
            toaster.show("Already in \(playlist.title)")
            return
        }
        adding = playlist.id
        Task {
            if await PlaylistAdding.add(tracks, to: playlist, library: library, toaster: toaster) {
                dismiss()
            }
            adding = nil
        }
    }
}

// Adds songs to one of your playlists and says how it went: "Added to Late nights", "Added 12
// songs to Late nights", "Already in Late nights". False if it didn't reach the server.
enum PlaylistAdding {
    @discardableResult
    static func add(_ tracks: [Track], to playlist: Playlist, library: LibraryStore, toaster: Toaster) async -> Bool {
        guard !tracks.isEmpty else { return false }
        do {
            let result: AddSongsResult = try await API.post(
                API.playlistPath(playlist.id, "/tracks"),
                body: AddSongsRequest(amIds: tracks.map(\.id))
            )
            let added = result.added?.count ?? 0
            let already = result.skipped?.filter { $0.reason == "already_added" }.count ?? 0
            if added > 1 {
                toaster.show("Added \(added) songs to \(playlist.title)", seconds: 2.6)
            } else if added == 1 {
                toaster.show("Added to \(playlist.title)", seconds: 2.6)
            } else if already > 0 {
                toaster.show("Already in \(playlist.title)")
            } else {
                toaster.show(tracks.count == 1 ? "\(tracks[0].title) can’t be added yet" : "These songs can’t be added yet")
            }
            library.reload()
            return true
        } catch {
            toaster.show(LibraryStore.message(for: error, fallback: "Couldn’t update. Try again."))
            return false
        }
    }
}

// Search songs to add (from an empty playlist): results as you type, each added with ⊕.
struct AddSongsSheet: View {
    let model: PlaylistModel

    @State private var query = ""
    @State private var results: [SongResult] = []
    @State private var searching = false
    @FocusState private var focused: Bool

    var body: some View {
        let inPlaylist = Set(model.songs.map(\.amId))
        VStack(spacing: 0) {
            SheetHeader(title: "Add songs") { EmptyView() } trailing: { SheetCloseButton() }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17))
                    .foregroundStyle(.gray400)
                TextField("Search songs to add", text: $query)
                    .font(.system(size: 16))
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button {
                        query = ""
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
            .frame(height: 44)
            .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    if searching && results.isEmpty {
                        ProgressView().padding(30)
                    } else if !query.trimmingCharacters(in: .whitespaces).isEmpty && results.isEmpty {
                        Text("No songs found for “\(query)”")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(30)
                    }
                    ForEach(results, id: \.amId) { result in
                        let added = inPlaylist.contains(result.amId)
                        HStack(spacing: 12) {
                            RemoteImage(url: Artwork.url(result.image, pixels: 144))
                                .frame(width: 48, height: 48)
                                .clipShape(.rect(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.name)
                                    .font(.system(size: 16, weight: .medium))
                                Text(result.artistName)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                Haptics.tap()
                                Task { await model.add(Track(result)) }
                            } label: {
                                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.system(size: 26))
                                    .foregroundStyle(added ? Color.pulse500 : .white)
                                    .frame(width: 36, height: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .disabled(added)
                            .accessibilityLabel(added ? "\(result.name) is in \(model.title)" : "Add \(result.name) to \(model.title)")
                        }
                        .frame(height: 60)
                        .padding(.horizontal, 20)
                    }
                }
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .foregroundStyle(.white)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .modifier(SheetToasts())
        .onAppear { focused = true }
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                results = []
                return
            }
            // Waits for a pause in typing.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            searching = true
            let found: [SongResult]? = try? await API.get("/api/v1/tracks/search", query: [URLQueryItem(name: "q", value: text)])
            guard !Task.isCancelled else { return }
            results = found ?? []
            searching = false
        }
    }
}
