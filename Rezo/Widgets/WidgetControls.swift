import ClerkKit
import Foundation

// Does what the widgets' buttons ask (Shared/WidgetIntents). iOS starts the app in the background for
// this if it was closed, so it can't count on any screen being there.
enum WidgetControls {
    static func install() {
        WidgetActions.run = { action in await run(action) }
    }

    private static func run(_ action: WidgetAction) async {
        let player = Player.shared
        // Everything here needs the server, which needs you signed in.
        guard await signedIn() else { return }
        // Closed since: back to where you stopped, for Play, Next and Previous.
        player.restoreLast()
        player.startsQuickly = true
        defer { player.startsQuickly = false }

        switch action {
        case .toggle: player.toggle()
        case .next:
            player.next()
            // At the end of the queue it asks for similar songs first.
            for _ in 0..<50 where player.findingMore && player.status != .playing {
                try? await Task.sleep(for: .milliseconds(200))
            }
        case .previous: player.previous()
        case .shuffleLiked: await shuffleLiked()
        case .play(let source, let resumes): await play(source, resumes: resumes)
        }
        await settled()
        await WidgetBridge.shared.publish()
    }

    // Clerk keeps the sign-in on the phone, but may need a moment to read it when the app has only
    // just started.
    private static func signedIn() async -> Bool {
        for _ in 0..<50 {
            if Clerk.shared.user != nil { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    // Waits for the song to play (or not), so the widget comes back with the right button and iOS
    // doesn't put the app to sleep before there's any music. iOS allows a button about 30 seconds.
    private static func settled() async {
        let player = Player.shared
        let deadline = ContinuousClock.now + .seconds(22)
        repeat {
            try? await Task.sleep(for: .milliseconds(200))
        } while player.status == .loading && ContinuousClock.now < deadline
    }

    private static func shuffleLiked() async {
        guard let playlists: [Playlist] = try? await API.get("/api/v1/playlists"),
              let liked = playlists.first(where: \.isLiked),
              let tracks = try? await SongSource.playlist(liked.id).load()
        else { return }
        let source = PlaySource.playlist(liked.id, title: "Liked songs", image: liked.coverImages.first)
        Player.shared.startList(tracks, shuffled: true, from: source.title, source: source)
    }

    // `resumes`: from the song you left it at, rather than from the top.
    private static func play(_ source: PlaySource, resumes: Bool) async {
        let player = Player.shared
        // It's what's on already: Play means carry on, never pause.
        let isOn = source.kind == .song
            ? player.track?.id == source.id
            : player.track != nil && player.queue.contextSource?.isSame(as: source) == true
        if isOn {
            if player.status != .loading { player.resume() }
            return
        }
        do {
            let tracks = try await tracks(of: source)
            guard !tracks.isEmpty else { return }
            let song = resumes ? Recents.song(of: source) : nil
            let index = song.flatMap { id in tracks.firstIndex { $0.id == id } } ?? 0
            if player.track?.id == tracks[index].id {
                // The same song, from somewhere else.
                player.resume()
                return
            }
            let name = switch source.kind {
            case .artist: "Top songs · \(source.title)"
            case .song: "Jump back in"
            case .album, .playlist: source.title
            }
            player.play(tracks, at: index, from: name, source: source.kind == .song ? nil : source)
        } catch let error as APIError where error.status == 404 || error.status == 403 {
            // Deleted, or no longer yours to see.
            Recents.forget(source.kind, source.id)
            WidgetBridge.shared.recentsChanged()
        } catch {}
    }

    private static func tracks(of source: PlaySource) async throws -> [Track] {
        switch source.kind {
        case .album: return try await SongSource.album(source.id).load()
        case .playlist: return try await SongSource.playlist(source.id).load()
        case .artist: return try await SongSource.artist(source.id).load()
        case .song:
            let song: SongResult = try await API.get("/api/v1/tracks", query: [URLQueryItem(name: "am_id", value: source.id)])
            return [Track(song)]
        }
    }
}
