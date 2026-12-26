import Foundation
import Observation
import SwiftUI

// A playlist's page (Liked songs too), loaded from rezo-srv: the playlist, the people in it, every
// song, and songs to suggest. Search and sort make the view; playing plays the view. Changes show
// at once and sync; a failure puts them back.
@Observable
final class PlaylistModel {
    enum Phase {
        case loading
        case loaded
        // Not there, or not yours to see (the server says 404 for both).
        case missing
        case failed
    }

    let id: String
    private(set) var phase = Phase.loading
    private(set) var playlist: Playlist?
    private(set) var members: PlaylistMembers?
    // In the playlist's own order (Liked songs: newest first).
    private(set) var songs: [PlaylistSong] = [] {
        didSet { rebuildView() }
    }
    private(set) var songsLoaded = false
    var query = "" {
        didSet { if query != oldValue { rebuildView() } }
    }
    var sort = PlaylistSort.custom {
        didSet {
            UserDefaults.standard.set(sort.rawValue, forKey: sortKey)
            if sort != oldValue { rebuildView() }
        }
    }
    // The songs as they show: searched, then sorted. Worked out only when the songs, the search or
    // the sort change, not every time the page draws (Liked songs can have hundreds).
    private(set) var view: [PlaylistSong] = []
    // When each song was added, read from the server's text once per song.
    @ObservationIgnored private var addedDates: [String: Date] = [:]
    // Recommended songs, the first four showing.
    private(set) var suggestions: [Track] = []
    private(set) var loadingSuggestions = false
    // Songs already suggested, so a refresh brings new ones.
    private var suggested: Set<String> = []
    private var seeds: [String] = []
    private var account = ""
    // Removals still on their way to the server, so an Undo waits for them.
    private var removals: [String: Task<Void, Never>] = [:]

    @ObservationIgnored var toaster = Toaster()
    @ObservationIgnored var library: LibraryStore?
    @ObservationIgnored var likes: Likes?

    init(id: String) {
        self.id = id
    }

    var title: String {
        guard let playlist else { return "" }
        return playlist.isLiked ? "Liked songs" : playlist.title
    }

    // What its songs play from.
    var source: PlaySource { .playlist(id, title: title, image: covers.first) }

    var isLiked: Bool { playlist?.isLiked == true }
    var isMine: Bool { playlist?.isMine == true }
    // Owners and members can add, remove and reorder songs (Liked songs can't be reordered).
    var canEdit: Bool { playlist != nil }
    var canReorder: Bool { !isLiked }

    var sorts: [PlaylistSort] { isLiked ? [.recent, .title, .artist] : PlaylistSort.allCases }
    var defaultSort: PlaylistSort { isLiked ? .recent : .custom }

    // The owner, then everyone who joined; just the owner when it isn't shared.
    var people: [PlaylistPerson] {
        guard let playlist else { return [] }
        return playlist.isShared ? (members?.everyone ?? [playlist.owner]) : [playlist.owner]
    }

    // The first four covers in the playlist's order.
    var covers: [String] {
        songsLoaded ? Array(songs.prefix(4).map(\.image)) : (playlist?.coverImages ?? [])
    }

    private func rebuildView() {
        let text = query.trimmingCharacters(in: .whitespaces)
        var list = songs
        if !text.isEmpty {
            list = list.filter { $0.name.localizedStandardContains(text) || $0.artistName.localizedStandardContains(text) }
        }
        switch sort {
        case .custom:
            break
        case .recent:
            for song in list where addedDates[song.amId] == nil {
                addedDates[song.amId] = song.added
            }
            list.sort { (addedDates[$0.amId] ?? .distantPast) > (addedDates[$1.amId] ?? .distantPast) }
        case .title:
            list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .artist:
            list.sort {
                let order = $0.artistName.localizedStandardCompare($1.artistName)
                return order == .orderedSame ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : order == .orderedAscending
            }
        }
        view = list
    }

    // Dragging works only in the playlist's own order, with no search.
    var canDrag: Bool { canReorder && sort == .custom && query.isEmpty }

    // "16 songs · 56 min", "1 hr 4 min" past an hour, or "No songs yet".
    var stats: String {
        let count = songsLoaded ? songs.count : (playlist?.trackCount ?? 0)
        guard count > 0 else { return "No songs yet" }
        let songsText = "\(count) \(count == 1 ? "song" : "songs")"
        let seconds = songs.compactMap(\.durationMs).reduce(0, +) / 1000
        guard songsLoaded, seconds > 0 else { return songsText }
        let minutes = Int((Double(seconds) / 60).rounded())
        let length = minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
        return "\(songsText) · \(length)"
    }

    // MARK: - Loading

    func load(account: String?) async {
        self.account = account ?? "signed-out"
        if let known = library?.playlist(id), playlist == nil {
            playlist = known
            useSavedSort()
        }
        async let found: Playlist = API.get(API.playlistPath(id))
        async let list = API.allSongs(in: id)
        do {
            let loaded = try await found
            playlist = loaded
            library?.update(loaded)
            useSavedSort()
            phase = .loaded
        } catch let error as APIError where error.status == 404 || error.status == 400 {
            phase = .missing
            return
        } catch {
            if playlist == nil {
                phase = .failed
                return
            }
            phase = .loaded
        }
        if let loaded = try? await list {
            songs = loaded
            songsLoaded = true
        } else if !songsLoaded {
            toaster.show("Songs didn’t load. Pull down to try again.")
        }
        if let playlist, playlist.isShared {
            members = try? await API.get(API.playlistPath(id, "/members"))
        }
        if isLiked {
            likes?.markLiked(songs.map(\.amId))
        } else {
            await likes?.load(songs.map(\.amId))
        }
        if suggestions.isEmpty && !isLiked { await refreshSuggestions() }
    }

    private func useSavedSort() {
        let saved = UserDefaults.standard.string(forKey: sortKey).flatMap(PlaylistSort.init(rawValue:))
        let chosen = saved.flatMap { sorts.contains($0) ? $0 : nil } ?? defaultSort
        if sort != chosen { sort = chosen }
    }

    // Saved per account and playlist, like rezo-web.
    private var sortKey: String { "playlist.sort.\(account).\(id)" }

    // MARK: - Changes

    // Takes the song out at once, with Undo. Liked songs: unlikes it.
    func remove(_ song: PlaylistSong) {
        guard let index = songs.firstIndex(where: { $0.amId == song.amId }) else { return }
        let before = songs
        let afterId = index > 0 ? songs[index - 1].amId : nil
        songs.remove(at: index)
        let id = self.id
        let liked = isLiked
        removals[song.amId] = Task {
            do {
                if liked {
                    guard await likes?.set(song.track, liked: false) != false else { throw APIError(status: 0, message: "") }
                } else {
                    try await API.call("DELETE", API.playlistPath(id, "/tracks/\(song.amId)"))
                }
                library?.reload()
            } catch {
                songs = before
                toaster.show("Couldn’t remove “\(song.name)”")
            }
            removals[song.amId] = nil
        }
        toaster.show("Removed “\(song.name)”", seconds: 2.6) { [weak self] in
            Task { await self?.restore(song, after: afterId, before: before) }
        }
    }

    // Undo: puts the song back where it was (Liked songs: likes it again, at the top).
    private func restore(_ song: PlaylistSong, after afterId: String?, before: [PlaylistSong]) async {
        await removals[song.amId]?.value
        songs = before
        do {
            if isLiked {
                guard await likes?.set(song.track, liked: true) != false else { throw APIError(status: 0, message: "") }
            } else {
                let _: AddSongsResult = try await API.post(API.playlistPath(id, "/tracks"), body: AddSongsRequest(amIds: [song.amId]))
                try await API.call("POST", API.playlistPath(id, "/tracks/\(song.amId)/move"), body: MoveSongRequest(afterAmId: afterId))
            }
            library?.reload()
        } catch {
            toaster.show("Couldn’t put “\(song.name)” back")
            await reloadSongs()
        }
    }

    // A drag in edit mode. The server puts it after the song now above it.
    func move(from source: IndexSet, to destination: Int) {
        guard canReorder else { return }
        let before = songs
        songs.move(fromOffsets: source, toOffset: destination)
        guard let moved = source.first.map({ before[$0] }),
              let newIndex = songs.firstIndex(where: { $0.amId == moved.amId }) else { return }
        let afterId = newIndex > 0 ? songs[newIndex - 1].amId : nil
        Task {
            do {
                try await API.call("POST", API.playlistPath(id, "/tracks/\(moved.amId)/move"), body: MoveSongRequest(afterAmId: afterId))
                library?.reload()
            } catch {
                songs = before
                toaster.show("Couldn’t move “\(moved.name)”")
            }
        }
    }

    // Adds a song to the end of this playlist (a suggestion, or from search).
    func add(_ track: Track) async {
        guard !songs.contains(where: { $0.amId == track.id }) else {
            toaster.show("Already in \(title)")
            return
        }
        let placeholder = PlaylistSong(track: track)
        songs.append(placeholder)
        suggestions.removeAll { $0.id == track.id }
        toaster.show("Added to \(title)", seconds: 2.6)
        do {
            let result: AddSongsResult = try await API.post(API.playlistPath(id, "/tracks"), body: AddSongsRequest(amIds: [track.id]))
            if let added = result.added?.first, let index = songs.firstIndex(where: { $0.amId == added.amId }) {
                songs[index] = added
            } else if result.skipped?.first?.reason == "not_found" {
                songs.removeAll { $0.amId == track.id }
                toaster.show("\(track.title) can’t be added yet")
            }
            library?.reload()
            if suggestions.count < 4 { await topUpSuggestions() }
        } catch {
            songs.removeAll { $0.amId == track.id }
            toaster.show(LibraryStore.message(for: error, fallback: "Couldn’t update. Try again."))
        }
    }

    // Saves the edit panel's name and description.
    func save(title newTitle: String, description newDescription: String) async {
        guard let before = playlist, before.isMine, !before.isLiked else { return }
        let trimmedTitle = String(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        let trimmedDescription = String(newDescription.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        let title = trimmedTitle.isEmpty || trimmedTitle == before.title ? nil : trimmedTitle
        let description = trimmedDescription == (before.description ?? "") ? nil : trimmedDescription
        guard title != nil || description != nil else { return }

        var changed = before
        if let title { changed.title = title }
        if let description { changed.description = description }
        playlist = changed
        library?.update(changed)
        do {
            let saved: Playlist = try await API.patch(API.playlistPath(id), body: PlaylistChangeRequest(title: title, description: description))
            playlist = saved
            library?.update(saved)
        } catch {
            playlist = before
            library?.update(before)
            toaster.show("Couldn’t update. Try again.")
        }
    }

    // The library's copy changed (invite link on or off): use it here too.
    func refreshFromLibrary() {
        if let known = library?.playlist(id) { playlist = known }
    }

    func reloadSongs() async {
        if let loaded = try? await API.allSongs(in: id) {
            songs = loaded
            songsLoaded = true
        }
    }

    // MARK: - Suggestions

    // The next few: songs like ones in the playlist (GET /api/v1/tracks/similar), or, for an empty
    // playlist, the charts. Refresh drops the three at the top.
    func refreshSuggestions() async {
        suggestions.removeFirst(min(3, suggestions.count))
        await topUpSuggestions()
    }

    private func topUpSuggestions() async {
        guard !loadingSuggestions else { return }
        loadingSuggestions = true
        defer { loadingSuggestions = false }
        let inPlaylist = Set(songs.map(\.amId))
        var attempts = 0
        while suggestions.count < 7, attempts < 3 {
            attempts += 1
            let found: [Track]
            if songs.isEmpty {
                guard let trending: Trending = try? await API.get("/api/v1/trending") else { break }
                found = (trending.songs ?? []).map { Track($0) }
            } else {
                if seeds.isEmpty { seeds = songs.map(\.amId).shuffled() }
                let seed = seeds.removeFirst()
                let exclude = Array(suggested.union(inPlaylist).prefix(60)).joined(separator: ",")
                let similar: [SongResult]? = try? await API.get(
                    "/api/v1/tracks/similar",
                    query: [URLQueryItem(name: "am_id", value: seed), URLQueryItem(name: "exclude", value: exclude)]
                )
                found = (similar ?? []).map { Track($0) }
            }
            for track in found where !inPlaylist.contains(track.id) && !suggested.contains(track.id) {
                suggested.insert(track.id)
                suggestions.append(track)
            }
            if songs.isEmpty { break }
        }
    }
}

enum PlaylistSort: String, CaseIterable, Identifiable {
    case custom = "Custom order"
    case recent = "Recently added"
    case title = "Title"
    case artist = "Artist"

    var id: String { rawValue }
}

extension PlaylistSong {
    // A song just added here, until the server's copy comes back.
    init(track: Track) {
        self.init(
            amId: track.id,
            albumId: track.albumId,
            artistId: track.artistId,
            artistIds: nil,
            name: track.title,
            artistName: track.artist,
            albumName: track.album,
            image: track.image,
            durationMs: track.durationSec.map { Int($0 * 1000) },
            addedBy: nil,
            addedAt: ISO8601DateFormatter().string(from: .now)
        )
    }
}
