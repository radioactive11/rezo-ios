import Foundation
import Observation

// Your library (iOS Library handoff 38b, with what rezo-srv has): your playlists and the ones you
// joined (Liked songs among them), and the artists you follow. Shared with the playlist page, so a
// rename, a delete or a new song shows in both. Pins are kept on this phone, per account.
// Every change shows at once, then syncs; a failure puts it back with "Couldn’t update. Try again."
@Observable
final class LibraryStore {
    enum Phase {
        case loading
        case loaded
        case failed
    }

    private(set) var phase = Phase.loading
    private(set) var playlists: [Playlist] = []
    // Newest follow first. The New release widget looks out for their releases.
    private(set) var artists: [Artist] = [] {
        didSet { WidgetBridge.shared.followsChanged(artists) }
    }
    // Who's in each shared playlist, by playlist id.
    private(set) var members: [String: PlaylistMembers] = [:]
    // Pinned items' ids (LibraryItem.id).
    private(set) var pins: Set<String> = []
    // Playlists deleted or left, hidden until their Undo notice closes.
    private var hidden: Set<String> = []
    private var pending: [String: Task<Void, Never>] = [:]
    private var account: String?

    // Shows the notices. The app shell hands over its own.
    @ObservationIgnored var toaster = Toaster()

    // MARK: - Loading

    // Whose pins to show (the signed-in account).
    func use(account: String?) {
        guard account != self.account else { return }
        self.account = account
        pins = Set(UserDefaults.standard.stringArray(forKey: pinsKey) ?? [])
    }

    func load() async {
        async let lists: [Playlist]? = API.get("/api/v1/playlists")
        async let followed: [Artist]? = API.get("/api/v1/artists/following")
        do {
            playlists = try await lists ?? []
            phase = .loaded
        } catch {
            if phase != .loaded { phase = .failed }
        }
        if let found = try? await followed { artists = found ?? [] }
        await loadMembers()
    }

    // Loads again in the background (after a change on a playlist's page).
    func reload() {
        Task { await load() }
    }

    // The people in each shared playlist, for the faces on its tile.
    private func loadMembers() async {
        let shared = playlists.filter { $0.isShared && !$0.isLiked }.map(\.id)
        await withTaskGroup(of: (String, PlaylistMembers?).self) { group in
            for id in shared {
                group.addTask { (id, try? await API.get(API.playlistPath(id, "/members"))) }
            }
            for await (id, found) in group {
                if let found { members[id] = found }
            }
        }
    }

    func loadMembers(of id: String) async {
        if let found: PlaylistMembers = try? await API.get(API.playlistPath(id, "/members")) {
            members[id] = found
        }
    }

    // MARK: - What's showing

    var liked: Playlist? { playlists.first(where: \.isLiked) }

    // Your own playlists, for "Add to another playlist" (Liked songs isn't one of them).
    var addablePlaylists: [Playlist] {
        playlists.filter { !$0.isLiked && !hidden.contains($0.id) }
    }

    func playlist(_ id: String) -> Playlist? {
        playlists.first { $0.id == id }
    }

    // Everything, filtered and sorted: pinned first, then the sort. Artists have no dates, so
    // for Recents and Recently added they follow the playlists, newest follow first.
    func items(filter: LibraryFilter?, sort: LibrarySort) -> [LibraryItem] {
        var all: [LibraryItem] = []
        for (index, playlist) in playlists.enumerated() where !hidden.contains(playlist.id) {
            all.append(LibraryItem(playlist: playlist, members: members[playlist.id], pinned: pins.contains(LibraryItem.id(playlist)), order: index))
        }
        for (index, artist) in artists.enumerated() {
            all.append(LibraryItem(artist: artist, pinned: pins.contains(LibraryItem.id(artist)), order: index))
        }

        let shown = all.filter { item in
            switch filter {
            case nil: true
            case .playlists: item.kind != .artist
            case .shared: item.playlist?.isShared == true
            case .artists: item.kind == .artist
            }
        }

        return shown.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            switch sort {
            case .recents, .added:
                if (a.kind == .artist) != (b.kind == .artist) { return b.kind == .artist }
                if let pa = a.playlist, let pb = b.playlist {
                    let da = sort == .recents ? pa.updated : pa.created
                    let db = sort == .recents ? pb.updated : pb.created
                    if da != db { return da > db }
                }
                return a.order < b.order
            case .alphabetical:
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .creator:
                let order = a.creator.localizedStandardCompare(b.creator)
                if order != .orderedSame { return order == .orderedAscending }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }

    func isFollowing(_ artistId: String) -> Bool {
        artists.contains { $0.amId == artistId }
    }

    // Your playlists you can add songs to, most recently changed first (the Add to playlist menu).
    var recentPlaylists: [Playlist] {
        addablePlaylists.sorted { $0.updated > $1.updated }
    }

    // MARK: - Changes

    // Follows the artist (from a menu, or Undo after unfollowing).
    func follow(_ artist: Artist) async {
        guard !isFollowing(artist.amId) else { return }
        artists.insert(artist, at: 0)
        do {
            let result: FollowResult = try await API.post("/api/v1/artists/follow", body: [FollowRequest(artist)])
            if (result.followed ?? []).contains(where: { $0.amId == artist.amId }) {
                toaster.show("Following \(artist.title)", seconds: 2.6)
                return
            }
            toaster.show("We couldn’t follow \(artist.title) right now")
        } catch {
            toaster.show("Couldn’t update. Try again.")
        }
        artists.removeAll { $0.amId == artist.amId }
    }

    // The artist page followed someone: they show in the library straight away.
    func followed(_ artist: Artist) {
        guard !isFollowing(artist.amId) else { return }
        artists.insert(artist, at: 0)
    }

    // Unfollows the artist (the artist page or a menu): gone from the library at once, with Undo.
    // Their pin goes too, and comes back with Undo. Put back if the server couldn't unfollow.
    func unfollow(_ artist: Artist) async {
        let index = artists.firstIndex { $0.amId == artist.amId }
        artists.removeAll { $0.amId == artist.amId }
        do {
            try await API.call("DELETE", "/api/v1/artists/follow/\(artist.amId)")
            let pinId = LibraryItem.id(artist)
            let wasPinned = pins.contains(pinId)
            if wasPinned { setPin(pinId, false) }
            toaster.show("Unfollowed \(artist.title)", seconds: 3.2) { [weak self] in
                Task {
                    await self?.follow(artist)
                    if wasPinned, self?.isFollowing(artist.amId) == true { self?.setPin(pinId, true) }
                }
            }
        } catch {
            if !isFollowing(artist.amId) { artists.insert(artist, at: min(index ?? 0, artists.count)) }
            toaster.show("Couldn’t unfollow \(artist.title). Try again.")
        }
    }

    func togglePin(_ item: LibraryItem) {
        togglePin(id: item.id)
    }

    func isPinned(_ playlist: Playlist) -> Bool {
        pins.contains(LibraryItem.id(playlist))
    }

    // `id`: a LibraryItem's id ("playlist:…", "artist:…").
    func togglePin(id: String) {
        if pins.contains(id) {
            pins.remove(id)
            toaster.show("Unpinned", seconds: 3.2)
        } else {
            pins.insert(id)
            toaster.show("Pinned to the top", seconds: 3.2)
        }
        UserDefaults.standard.set(Array(pins), forKey: pinsKey)
    }

    // Pins or unpins without a notice (unfollowing, and its Undo).
    private func setPin(_ id: String, _ on: Bool) {
        if on { pins.insert(id) } else { pins.remove(id) }
        UserDefaults.standard.set(Array(pins), forKey: pinsKey)
    }

    // A new playlist, at the top. Collaborative ones get their invite link straight away.
    func create(title: String, collaborative: Bool) async -> Playlist? {
        do {
            var playlist: Playlist = try await API.post("/api/v1/playlists", body: NewPlaylistRequest(title: title, description: ""))
            playlists.insert(playlist, at: playlists.firstIndex(where: \.isLiked).map { $0 + 1 } ?? 0)
            if collaborative, let code = await turnOnInvite(playlist) {
                playlist.inviteCode = code
            }
            toaster.show("Created “\(title)”", seconds: 3.2)
            return playlist
        } catch {
            toaster.show(Self.message(for: error, fallback: "Couldn’t create the playlist. Try again."))
            return nil
        }
    }

    // A playlist's new details, from its page.
    func update(_ playlist: Playlist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[index] = playlist
    }

    // Deletes your playlist, or leaves someone else's. It goes at once, with Undo; the server hears
    // about it only once the notice closes.
    func remove(_ playlist: Playlist) {
        let id = playlist.id
        hidden.insert(id)
        pending[id]?.cancel()
        pending[id] = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            pending[id] = nil
            do {
                if playlist.isMine {
                    try await API.call("DELETE", API.playlistPath(id))
                } else {
                    try await API.call("POST", API.playlistPath(id, "/leave"))
                }
                playlists.removeAll { $0.id == id }
                members[id] = nil
            } catch {
                toaster.show("Couldn’t update. Try again.")
            }
            hidden.remove(id)
        }
        let verb = playlist.isMine ? "Deleted" : "Left"
        toaster.show("\(verb) “\(playlist.title)”", seconds: 4) { [weak self] in
            self?.pending[id]?.cancel()
            self?.pending[id] = nil
            self?.hidden.remove(id)
        }
    }

    // Turns the invite link on (anyone with it can join and add songs) and gives its code. A link
    // that's already on stays the same.
    @discardableResult
    func turnOnInvite(_ playlist: Playlist) async -> String? {
        if let code = self.playlist(playlist.id)?.inviteCode ?? playlist.inviteCode { return code }
        return await newInvite(playlist.id)
    }

    // Turns the invite link on, from the playlist's menu.
    func makeCollaborative(_ playlist: Playlist) async {
        if await turnOnInvite(playlist) != nil {
            toaster.show("“\(playlist.title)” is collaborative", seconds: 3.2)
        }
    }

    // A new invite link; the old one stops working.
    func resetInvite(_ playlist: Playlist) async {
        if await newInvite(playlist.id) != nil {
            toaster.show("New link created", seconds: 3.2)
        }
    }

    private func newInvite(_ id: String) async -> String? {
        do {
            let result: InviteResult = try await API.send("POST", API.playlistPath(id, "/invite"))
            change(id) { $0.inviteCode = result.inviteCode }
            return result.inviteCode
        } catch {
            toaster.show("Couldn’t update. Try again.")
            return nil
        }
    }

    // Turns the invite link off: nobody new can join, and the people already in it stay.
    func turnOffInvite(_ playlist: Playlist) async {
        let before = self.playlist(playlist.id)?.inviteCode
        change(playlist.id) { $0.inviteCode = nil }
        toaster.show("Invite link turned off", seconds: 3.2)
        do {
            try await API.call("DELETE", API.playlistPath(playlist.id, "/invite"))
        } catch {
            change(playlist.id) { $0.inviteCode = before }
            toaster.show("Couldn’t update. Try again.")
        }
    }

    // Takes someone out of your playlist. The songs they added stay.
    func removeMember(_ person: PlaylistPerson, from playlist: Playlist) async {
        let before = members[playlist.id]
        members[playlist.id]?.members.removeAll { $0.id == person.id }
        change(playlist.id) { $0.memberCount = max($0.memberCount - 1, 0) }
        toaster.show("\(person.name) removed", seconds: 3.2)
        do {
            try await API.call("DELETE", API.playlistPath(playlist.id, "/members/\(person.id)"))
        } catch {
            members[playlist.id] = before
            change(playlist.id) { $0.memberCount += 1 }
            toaster.show("Couldn’t update. Try again.")
        }
    }

    private func change(_ id: String, _ edit: (inout Playlist) -> Void) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        edit(&playlists[index])
    }

    private var pinsKey: String { "library.pins.\(account ?? "signed-out")" }

    // The server's reason when it's one people can act on (a full playlist), else `fallback`.
    static func message(for error: Error, fallback: String) -> String {
        if let error = error as? APIError, error.status == 409 {
            return "That’s the limit for playlists. Delete one to make room."
        }
        return fallback
    }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case playlists = "Playlists"
    // Playlists with other people in them, or with the invite link on.
    case shared = "Shared"
    case artists = "Artists"

    var id: String { rawValue }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case recents = "Recents"
    case added = "Recently added"
    case alphabetical = "Alphabetical"
    case creator = "Creator"

    var id: String { rawValue }
}

// One tile (or row) in the library: Liked songs, a playlist or an artist.
struct LibraryItem: Identifiable, Hashable {
    enum Kind {
        case liked
        case playlist
        case artist
    }

    let id: String
    let kind: Kind
    let name: String
    // A playlist's first four covers; an artist's photo.
    let covers: [String]
    let playlist: Playlist?
    let artist: Artist?
    // A shared playlist's people, owner first, once they've loaded.
    let people: [PlaylistPerson]
    let pinned: Bool
    // Its place in the server's list.
    let order: Int

    static func id(_ playlist: Playlist) -> String { "playlist:\(playlist.id)" }
    static func id(_ artist: Artist) -> String { "artist:\(artist.amId)" }

    init(playlist: Playlist, members: PlaylistMembers?, pinned: Bool, order: Int) {
        id = Self.id(playlist)
        kind = playlist.isLiked ? .liked : .playlist
        name = playlist.isLiked ? "Liked songs" : playlist.title
        covers = playlist.coverImages
        self.playlist = playlist
        artist = nil
        people = playlist.isShared ? (members?.everyone ?? [playlist.owner]) : []
        self.pinned = pinned
        self.order = order
    }

    init(artist: Artist, pinned: Bool, order: Int) {
        id = Self.id(artist)
        kind = .artist
        name = artist.title
        covers = artist.image.nonEmpty.map { [$0] } ?? []
        playlist = nil
        self.artist = artist
        people = []
        self.pinned = pinned
        self.order = order
    }

    var isShared: Bool { playlist?.isShared == true && kind == .playlist }

    // "128 songs", "Playlist · You", "You, Priya, Jonah", "You, Priya +3", "Artist".
    var subtitle: String {
        switch kind {
        case .liked:
            let count = playlist?.trackCount ?? 0
            return "\(count) \(count == 1 ? "song" : "songs")"
        case .artist:
            return "Artist"
        case .playlist:
            if isShared, people.count > 1 {
                let names = people.map(\.name)
                return names.count > 3 ? names.prefix(2).joined(separator: ", ") + " +\(names.count - 2)" : names.joined(separator: ", ")
            }
            return "Playlist · \(playlist?.owner.name ?? "You")"
        }
    }

    // Who made it, for the Creator sort.
    var creator: String {
        switch kind {
        case .liked: "You"
        case .playlist: playlist?.owner.name ?? ""
        case .artist: name
        }
    }

    // One sentence for VoiceOver: "Late nights, collaborative playlist with Priya and Jonah, pinned".
    var accessibilityLabel: String {
        var parts = [name]
        switch kind {
        case .liked: parts.append("playlist, \(subtitle)")
        case .artist: parts.append("artist")
        case .playlist:
            let others = people.filter { !$0.isYou }.map(\.name)
            if isShared {
                parts.append(others.isEmpty ? "collaborative playlist" : "collaborative playlist with \(others.formatted(.list(type: .and)))")
            } else {
                parts.append("playlist by \(playlist?.owner.name ?? "you")")
            }
        }
        if pinned { parts.append("pinned") }
        return parts.joined(separator: ", ")
    }
}
