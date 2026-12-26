import SwiftUI
import UIKit

// The long-press menu for everything in the app (iOS context menus handoff 39b "Palette"): songs,
// albums, artists, playlists, lyric lines, songs in Up next and the mini player. A lifted preview
// of the item, a row of its four most-used actions as icons, then the rest in groups, with
// submenus for Add to playlist and Sleep timer. Built here only, so every screen matches.
// Left out until rezo-srv has them: saving albums, downloads, credits, release alerts, "Don’t
// recommend", private playlists, reporting lyrics, and lyric tees (the store can't be opened with
// a song picked yet).
extension View {
    // `showsAlbum` / `showsArtist`: false on that album's or artist's own page. `opensArtist`: an
    // artist whose tap doesn't open their page (Home's artist bubbles) gets Go to artist.
    func itemMenu(_ subject: MenuSubject, showsAlbum: Bool = true, showsArtist: Bool = true, opensArtist: Bool = false) -> some View {
        modifier(ItemMenuModifier(subject: subject, showsAlbum: showsAlbum, showsArtist: showsArtist, opensArtist: opensArtist))
    }

    // The menu when there's something to show it for (a recent search that's a song, album or
    // artist, not a typed search).
    @ViewBuilder
    func itemMenu(ifAny subject: MenuSubject?) -> some View {
        if let subject {
            itemMenu(subject)
        } else {
            self
        }
    }
}

private struct ItemMenuModifier: ViewModifier {
    let subject: MenuSubject
    let showsAlbum: Bool
    let showsArtist: Bool
    let opensArtist: Bool

    @Environment(LibraryStore.self) private var library
    @Environment(Likes.self) private var likes

    func body(content: Content) -> some View {
        content
            .contextMenu {
                ItemMenu(subject: subject, showsAlbum: showsAlbum, showsArtist: showsArtist, opensArtist: opensArtist)
            } preview: {
                // The preview doesn't get the screen's environment, so it's handed what it shows.
                ItemPreview(subject: subject, playlistItem: playlistItem)
            }
            // VoiceOver: the same actions, in the same order, without opening the menu.
            .accessibilityActions {
                ItemMenu(subject: subject, showsAlbum: showsAlbum, showsArtist: showsArtist, opensArtist: opensArtist, flat: true)
            }
            .onAppear {
                if let track = subject.likeableTrack { likes.want(track.id) }
            }
    }

    private var playlistItem: LibraryItem? {
        guard case .playlist(let playlist) = subject else { return nil }
        return LibraryItem(playlist: playlist, members: library.members[playlist.id], pinned: false, order: 0)
    }
}

// One row of a menu.
private struct MenuAction: Identifiable {
    enum Kind {
        case run(() -> Void)
        case share(URL, subject: String, message: String?)
        // A submenu: New playlist…, your recent playlists, More…
        case addToPlaylist(SongSource)
        // A submenu: 15 minutes, 30 minutes, 1 hour, End of song, Turn off.
        case sleepTimer
    }

    let id: String
    let label: String
    // The palette's label, when it's shorter ("Queue" for Add to queue).
    var short: String?
    let icon: String
    var destructive = false
    let kind: Kind
}

private struct MenuContent {
    var palette: [MenuAction]
    var groups: [[MenuAction]]
}

struct ItemMenu: View {
    let subject: MenuSubject
    var showsAlbum = true
    var showsArtist = true
    var opensArtist = false
    // Plain buttons, for VoiceOver's actions: no palette, groups or submenus.
    var flat = false

    @Environment(Player.self) private var player
    @Environment(Router.self) private var router
    @Environment(Likes.self) private var likes
    @Environment(LibraryStore.self) private var library
    @Environment(Toaster.self) private var toaster
    @Environment(ItemActions.self) private var actions

    // Add to playlist lists this many playlists, then More…
    private static let playlistsShown = 8

    var body: some View {
        let menu = content
        if flat {
            ForEach(menu.palette + menu.groups.flatMap { $0 }) { action in
                flatRow(action)
            }
        } else {
            ControlGroup {
                ForEach(menu.palette) { action in
                    row(action, label: action.short ?? action.label)
                }
            }
            ForEach(Array(menu.groups.enumerated()), id: \.offset) { _, group in
                Section {
                    ForEach(group) { action in
                        row(action, label: action.label)
                    }
                }
            }
        }
    }

    // MARK: - Drawing

    @ViewBuilder
    private func row(_ action: MenuAction, label: String) -> some View {
        switch action.kind {
        case .run(let run):
            Button(role: action.destructive ? .destructive : nil, action: run) {
                Label(label, systemImage: action.icon)
            }
        case .share(let url, let subject, let message):
            ShareLink(item: url, subject: Text(subject), message: message.map { Text($0) }) {
                Label(label, systemImage: action.icon)
            }
        case .addToPlaylist(let source):
            Menu {
                Button("New playlist…", systemImage: "plus") {
                    actions.sheet = .newPlaylist(source)
                }
                let playlists = library.recentPlaylists
                Section {
                    ForEach(playlists.prefix(Self.playlistsShown)) { playlist in
                        Button(playlist.title, systemImage: playlist.isShared ? "person.2" : "music.note.list") {
                            add(source, to: playlist)
                        }
                    }
                    if playlists.count > Self.playlistsShown {
                        Button("More…", systemImage: "ellipsis") { pickPlaylist(source) }
                    }
                }
            } label: {
                Label(label, systemImage: action.icon)
            }
        case .sleepTimer:
            Menu {
                ForEach(Player.SleepTimer.allCases) { option in
                    Toggle(option.rawValue, isOn: Binding(
                        get: { player.sleepTimer == option },
                        set: { _ in player.setSleepTimer(option) }
                    ))
                }
                if player.sleepTimer != nil {
                    Button("Turn off", role: .destructive) { player.setSleepTimer(nil) }
                }
            } label: {
                Label(label, systemImage: action.icon)
            }
        }
    }

    // VoiceOver's version: a button each. Submenus open the full picker, or list their options.
    @ViewBuilder
    private func flatRow(_ action: MenuAction) -> some View {
        switch action.kind {
        case .run(let run):
            Button(action.label, action: run)
        case .share(let url, _, _):
            Button(action.label) { actions.sheet = .share([url]) }
        case .addToPlaylist(let source):
            Button(action.label) { pickPlaylist(source) }
        case .sleepTimer:
            ForEach(Player.SleepTimer.allCases) { option in
                Button("Sleep timer: \(option.rawValue)") { player.setSleepTimer(option) }
            }
            if player.sleepTimer != nil {
                Button("Turn off sleep timer") { player.setSleepTimer(nil) }
            }
        }
    }

    // MARK: - What each menu holds

    private var content: MenuContent {
        let menu: MenuContent = switch subject {
        case .track(let track): trackMenu(track)
        case .album(let album): albumMenu(album)
        case .artist(let artist): artistMenu(artist)
        case .playlist(let playlist): playlistMenu(playlist)
        case .lyric(let line): lyricMenu(line)
        case .queueItem(let item): queueMenu(item)
        case .nowPlaying(let track): nowPlayingMenu(track)
        }
        return MenuContent(palette: menu.palette, groups: menu.groups.filter { !$0.isEmpty })
    }

    // Like · Play next · Queue · Share, then Add to playlist, Start song radio, then Go to album
    // and Go to artist.
    private func trackMenu(_ track: Track) -> MenuContent {
        MenuContent(
            palette: [like(track), playNext(track), addToQueue(track), share(track)],
            groups: [
                [addToPlaylist(.tracks([track])), songRadio(track)],
                [goToAlbum(track.albumId), goToArtist(track.artistId)].compactMap { $0 },
            ]
        )
    }

    // Shuffle · Play next · Queue · Share, then Add to playlist and Like all songs, then Go to
    // artist. (No Add to library: the server doesn't save albums.)
    private func albumMenu(_ album: MenuAlbum) -> MenuContent {
        let source = SongSource.album(album.id)
        let list = PlaySource.album(album.id, title: album.title, image: album.image)
        return MenuContent(
            palette: [
                MenuAction(id: "shuffle", label: "Shuffle", icon: "shuffle", kind: .run {
                    withSongs(source) { player.startList($0, shuffled: true, from: album.title, source: list) }
                }),
                MenuAction(id: "next", label: "Play next", icon: "text.line.first.and.arrowtriangle.forward", kind: .run {
                    withSongs(source) { player.playNext($0, from: album.title, source: list) }
                }),
                MenuAction(id: "queue", label: "Add to queue", short: "Queue", icon: "text.line.last.and.arrowtriangle.forward", kind: .run {
                    withSongs(source) { player.addToQueue($0, from: album.title, source: list) }
                }),
                MenuAction(id: "share", label: "Share", icon: "square.and.arrow.up", kind: .share(
                    album.shareURL,
                    subject: album.title,
                    message: album.artist.map { "\(album.title) · \($0)" }
                )),
            ],
            groups: [
                [
                    addToPlaylist(source),
                    MenuAction(id: "likeall", label: "Like all songs", icon: "heart.circle", kind: .run {
                        withSongs(source) { tracks in Task { await likeAll(tracks) } }
                    }),
                ],
                showsArtist ? [goToAlbumArtist(album)] : [],
            ]
        )
    }

    // Follow · Play · Shuffle · Share, then Start artist radio. Once you follow them, Follow
    // goes, the radio takes its place, and Pin (to the top of Library) and Unfollow show.
    private func artistMenu(_ artist: Artist) -> MenuContent {
        let source = SongSource.artist(artist.amId)
        let name = "Top songs · \(artist.title)"
        let list = PlaySource.artist(artist.amId, name: artist.title, image: artist.image)
        let play = MenuAction(id: "play", label: "Play", icon: "play.fill", kind: .run {
            withSongs(source) { player.startList($0, shuffled: false, from: name, source: list) }
        })
        let shuffle = MenuAction(id: "shuffle", label: "Shuffle", icon: "shuffle", kind: .run {
            withSongs(source) { player.startList($0, shuffled: true, from: name, source: list) }
        })
        let share = MenuAction(id: "share", label: "Share", icon: "square.and.arrow.up", kind: .share(artist.shareURL, subject: artist.title, message: nil))
        let radio = MenuAction(id: "radio", label: "Start artist radio", short: "Radio", icon: "dot.radiowaves.left.and.right", kind: .run {
            artistRadio(artist)
        })
        let open = opensArtist ? [MenuAction(id: "open", label: "Go to artist", icon: "music.microphone", kind: .run {
            router.openArtist(artist.amId)
        })] : []
        if library.isFollowing(artist.amId) {
            let pinId = LibraryItem.id(artist)
            let pinned = library.pins.contains(pinId)
            let pin = MenuAction(id: "pin", label: pinned ? "Unpin" : "Pin", icon: pinned ? "pin.slash" : "pin", kind: .run {
                library.togglePin(id: pinId)
            })
            let unfollow = MenuAction(id: "unfollow", label: "Unfollow", icon: "person.badge.minus", kind: .run {
                Task { await library.unfollow(artist) }
            })
            return MenuContent(palette: [play, shuffle, radio, share], groups: [open, [pin, unfollow]])
        }
        let follow = MenuAction(id: "follow", label: "Follow", icon: "person.badge.plus", kind: .run {
            Task { await library.follow(artist) }
        })
        return MenuContent(palette: [follow, play, shuffle, share], groups: [open, [radio]])
    }

    // Play · Shuffle · Play next · Share (the invite link, when it's on; else Add to queue), then
    // Edit playlist and Invite people (yours), then Pin and the invite link's switch, then Delete
    // playlist (yours) or Leave playlist (one you joined). Liked songs: the first four and Pin.
    private func playlistMenu(_ playlist: Playlist) -> MenuContent {
        let source = SongSource.playlist(playlist.id)
        let name = playlist.isLiked ? "Liked songs" : playlist.title
        let list = PlaySource.playlist(playlist.id, title: name, image: playlist.coverImages.first)
        let mine = playlist.isMine && !playlist.isLiked
        let pinned = library.isPinned(playlist)

        let play = MenuAction(id: "play", label: "Play", icon: "play.fill", kind: .run {
            withSongs(source) { player.startList($0, shuffled: false, from: name, source: list) }
        })
        let shuffle = MenuAction(id: "shuffle", label: "Shuffle", icon: "shuffle", kind: .run {
            withSongs(source) { player.startList($0, shuffled: true, from: name, source: list) }
        })
        let next = MenuAction(id: "next", label: "Play next", icon: "text.line.first.and.arrowtriangle.forward", kind: .run {
            withSongs(source) { player.playNext($0, from: name, source: list) }
        })
        let queue = MenuAction(id: "queue", label: "Add to queue", short: "Queue", icon: "text.line.last.and.arrowtriangle.forward", kind: .run {
            withSongs(source) { player.addToQueue($0, from: name, source: list) }
        })
        let share = playlist.inviteURL.map { url in
            MenuAction(id: "share", label: "Share", icon: "square.and.arrow.up", kind: .share(url, subject: playlist.title, message: "Join “\(playlist.title)” on Rezo"))
        }
        let pin = MenuAction(id: "pin", label: pinned ? "Unpin" : "Pin", icon: pinned ? "pin.slash" : "pin", kind: .run {
            library.togglePin(id: LibraryItem.id(playlist))
        })

        var first: [MenuAction] = share == nil ? [] : [queue]
        var second = [pin]
        var last: [MenuAction] = []
        if mine {
            first.append(MenuAction(id: "edit", label: "Edit playlist", icon: "pencil", kind: .run {
                router.openPlaylist(playlist.id, edit: true)
            }))
            first.append(MenuAction(id: "invite", label: "Invite people", icon: "person.badge.plus", kind: .run {
                actions.sheet = .invite(playlist.id)
            }))
            if playlist.inviteCode != nil {
                second.append(MenuAction(id: "link", label: "Turn off invite link", icon: "lock", kind: .run {
                    Task { await library.turnOffInvite(playlist) }
                }))
            } else if playlist.memberCount == 0 {
                second.append(MenuAction(id: "collab", label: "Make collaborative", icon: "person.3", kind: .run {
                    Task { await library.makeCollaborative(playlist) }
                }))
            }
            last.append(MenuAction(id: "delete", label: "Delete playlist", icon: "trash", destructive: true, kind: .run {
                actions.confirm(
                    "Delete “\(playlist.title)”?",
                    message: playlist.memberCount > 0 ? "It’s deleted for everyone in it, too." : nil,
                    button: "Delete"
                ) { library.remove(playlist) }
            }))
        } else if !playlist.isLiked {
            last.append(MenuAction(id: "leave", label: "Leave playlist", icon: "rectangle.portrait.and.arrow.right", destructive: true, kind: .run {
                actions.confirm(
                    "Leave “\(playlist.title)”?",
                    message: "You can join again with its invite link.",
                    button: "Leave"
                ) { library.remove(playlist) }
            }))
        }
        return MenuContent(palette: [play, shuffle, next, share ?? queue], groups: [first, second, last])
    }

    // Share card (the lyric card picker, with this line picked) · Copy · Play from here. (No Make a
    // tee or Report a lyric problem yet.)
    private func lyricMenu(_ line: LyricMenuLine) -> MenuContent {
        MenuContent(
            palette: [
                MenuAction(id: "card", label: "Share card", short: "Card", icon: "photo.on.rectangle", kind: .run {
                    actions.sheet = .lyricCard(LyricCardRequest(track: line.track, lyrics: line.lyrics, atMs: line.startMs))
                }),
                MenuAction(id: "copy", label: "Copy", icon: "doc.on.doc", kind: .run {
                    UIPasteboard.general.string = line.text
                    toaster.show("Lyric copied")
                }),
                MenuAction(id: "here", label: "Play from here", short: "Play here", icon: "play.circle", kind: .run(line.playFromHere)),
            ],
            groups: []
        )
    }

    // Play now · To top · Like · Share, then Add to playlist and the album and artist, then
    // Remove from queue (with Undo).
    private func queueMenu(_ item: PlayQueue.Item) -> MenuContent {
        let track = item.track
        return MenuContent(
            palette: [
                MenuAction(id: "now", label: "Play now", icon: "play.fill", kind: .run { player.playNow(item.id) }),
                MenuAction(id: "top", label: "Move to top", short: "To top", icon: "arrow.up.to.line", kind: .run { player.moveToTop(item.id) }),
                like(track),
                share(track),
            ],
            groups: [
                [addToPlaylist(.tracks([track])), goToAlbum(track.albumId), goToArtist(track.artistId)].compactMap { $0 },
                [MenuAction(id: "remove", label: "Remove from queue", icon: "minus.circle", destructive: true, kind: .run {
                    if let undo = player.removeFromQueue(item.id) {
                        toaster.show("Removed from queue", seconds: 2.8, undo: undo)
                    }
                })],
            ]
        )
    }

    // Like · Playlist · Lyrics · Share, then the album, the artist and song radio, then Sleep
    // timer and Play on… (AirPlay).
    private func nowPlayingMenu(_ track: Track) -> MenuContent {
        let sleepLabel = player.sleepTimer.map { "Sleep timer · \($0.rawValue)" } ?? "Sleep timer"
        return MenuContent(
            palette: [
                like(track),
                addToPlaylist(.tracks([track]), short: "Playlist"),
                MenuAction(id: "lyrics", label: "Lyrics", icon: "quote.bubble", kind: .run { router.openLyrics() }),
                share(track),
            ],
            groups: [
                [goToAlbum(track.albumId), goToArtist(track.artistId), songRadio(track)].compactMap { $0 },
                [
                    MenuAction(id: "sleep", label: sleepLabel, icon: "moon.zzz", kind: .sleepTimer),
                    MenuAction(id: "airplay", label: "Play on…", icon: "airplayaudio", kind: .run { AirPlayPicker.show() }),
                ],
            ]
        )
    }

    // MARK: - Shared rows

    private func like(_ track: Track) -> MenuAction {
        let liked = likes.isLiked(track.id)
        return MenuAction(
            id: "like",
            label: liked ? "Unlike" : "Like",
            short: liked ? "Liked" : "Like",
            icon: liked ? "heart.fill" : "heart",
            kind: .run {
                Task {
                    if await likes.set(track, liked: !liked) {
                        toaster.show(liked ? "Removed from Liked songs" : "Added to Liked songs")
                    }
                }
            }
        )
    }

    private func playNext(_ track: Track) -> MenuAction {
        MenuAction(id: "next", label: "Play next", icon: "text.line.first.and.arrowtriangle.forward", kind: .run { player.playNext(track) })
    }

    private func addToQueue(_ track: Track) -> MenuAction {
        MenuAction(id: "queue", label: "Add to queue", short: "Queue", icon: "text.line.last.and.arrowtriangle.forward", kind: .run { player.addToQueue(track) })
    }

    private func share(_ track: Track) -> MenuAction {
        MenuAction(id: "share", label: "Share", icon: "square.and.arrow.up", kind: .share(track.shareURL, subject: track.title, message: "\(track.title) · \(track.artist)"))
    }

    private func addToPlaylist(_ source: SongSource, short: String? = nil) -> MenuAction {
        MenuAction(id: "addpl", label: "Add to playlist", short: short, icon: "text.badge.plus", kind: .addToPlaylist(source))
    }

    private func songRadio(_ track: Track) -> MenuAction {
        MenuAction(id: "radio", label: "Start song radio", icon: "dot.radiowaves.left.and.right", kind: .run {
            Task {
                do {
                    let similar = try await Radio.similar(to: track)
                    guard !similar.isEmpty else {
                        toaster.show("No radio for this song yet")
                        return
                    }
                    let name = "\(track.title) radio"
                    if player.track?.id == track.id {
                        player.continueWith(similar, from: name)
                    } else {
                        player.startList([track] + similar, shuffled: false, from: name)
                    }
                    toaster.show("Song radio started")
                } catch {
                    toaster.show("Couldn’t start the radio. Try again.")
                }
            }
        })
    }

    private func goToAlbum(_ id: String?) -> MenuAction? {
        guard showsAlbum, let id else { return nil }
        return MenuAction(id: "album", label: "Go to album", icon: "square.stack", kind: .run { router.openAlbum(id) })
    }

    private func goToArtist(_ id: String?) -> MenuAction? {
        guard showsArtist, let id else { return nil }
        return MenuAction(id: "artist", label: "Go to artist", icon: "music.microphone", kind: .run { router.openArtist(id) })
    }

    // An album's artist, from the list it was in, else from its songs.
    private func goToAlbumArtist(_ album: MenuAlbum) -> MenuAction {
        MenuAction(id: "artist", label: "Go to artist", icon: "music.microphone", kind: .run {
            if let id = album.artistId { return router.openArtist(id) }
            Task {
                let tracks = (try? await Tracklists.tracks(of: album.id)) ?? []
                if let id = tracks.lazy.compactMap(\.artistId).first {
                    router.openArtist(id)
                } else {
                    toaster.show("Couldn’t open the artist. Try again.")
                }
            }
        })
    }

    // MARK: - Doing it

    // Loads the songs, then runs `use` with them (if there are any).
    private func withSongs(_ source: SongSource, _ use: @escaping ([Track]) -> Void) {
        Task {
            do {
                let tracks = try await source.load()
                if tracks.isEmpty {
                    toaster.show("There are no songs here yet")
                } else {
                    use(tracks)
                }
            } catch {
                toaster.show("Couldn’t load the songs. Try again.")
            }
        }
    }

    private func add(_ source: SongSource, to playlist: Playlist) {
        withSongs(source) { tracks in
            Task { await PlaylistAdding.add(tracks, to: playlist, library: library, toaster: toaster) }
        }
    }

    // More… (and VoiceOver's Add to playlist): every playlist you can add to.
    private func pickPlaylist(_ source: SongSource) {
        withSongs(source) { actions.sheet = .pickPlaylist($0) }
    }

    private func likeAll(_ tracks: [Track]) async {
        await likes.load(tracks.map(\.id))
        let unliked = tracks.filter { !likes.isLiked($0.id) }
        guard !unliked.isEmpty else {
            toaster.show("They’re all in Liked songs")
            return
        }
        var liked = 0
        for track in unliked {
            if await likes.set(track, liked: true) { liked += 1 }
        }
        if liked > 0 {
            toaster.show("Liked \(liked) \(liked == 1 ? "song" : "songs")")
        }
    }

    private func artistRadio(_ artist: Artist) {
        Task {
            do {
                let tracks = try await Radio.artist(artist.amId)
                guard !tracks.isEmpty else {
                    toaster.show("No radio for \(artist.title) yet")
                    return
                }
                player.startList(tracks, shuffled: false, from: "\(artist.title) radio")
                toaster.show("Artist radio started")
            } catch {
                toaster.show("Couldn’t start the radio. Try again.")
            }
        }
    }
}
