import Foundation

// The newest release from the artists you follow. The app leaves who they are in SharedStore; the
// widget asks rezo-srv for each one's latest release (GET /api/v1/artists/latest-release).

nonisolated enum ReleaseNews {
    case release(NewRelease)
    case followsNobody
    // Nothing could be loaded, now or before.
    case unavailable
}

nonisolated struct NewRelease {
    let id: String
    let title: String
    let artist: String
    let image: String
    // The artist's photo.
    let artistImage: String?
    // "New today".
    let when: String
    // Out within the last month.
    let isNew: Bool

    var link: URL { URL(string: "\(AppConfig.linkScheme)://album/\(id)")! }
}

// An artist's latest release, as last looked up.
nonisolated struct ReleaseCheck: Codable {
    struct Found: Codable {
        let id: String
        let title: String
        let image: String
        // "2026-12-25".
        let date: String
    }

    let checkedAt: Date
    // Nil: they have none.
    let found: Found?
}

nonisolated enum NewReleases {
    // Each artist is asked about at most this often, and this many at a time. A look-up takes the
    // server a few seconds and iOS gives a widget about 30 to update, so new ones stop being sent
    // after `timeLimit`; the rest are for next time.
    private static let fresh: TimeInterval = 3 * 3600
    private static let atOnce = 8
    private static let timeLimit: TimeInterval = 12

    // The newest one, after asking the server about artists not asked about lately. `complete`: there
    // was time for all of them.
    static func latest() async -> (news: ReleaseNews, complete: Bool) {
        let complete = await refresh(SharedStore.read(.following) ?? [])
        return (known(), complete)
    }

    // The newest one from what was found before, straight away.
    static func known() -> ReleaseNews {
        let follows: [FollowedArtist] = SharedStore.read(.following) ?? []
        guard !follows.isEmpty else { return .followsNobody }
        let checks = saved()
        let today = Day.text(.now)
        let out = follows.compactMap { artist in
            checks[artist.id]?.found.map { (artist: artist, release: $0) }
        }
        // Announced albums can have a date still to come.
        .filter { $0.release.date.count == 10 && $0.release.date <= today }
        guard let newest = out.max(by: { $0.release.date < $1.release.date }) else { return .unavailable }
        let days = Day.ago(newest.release.date) ?? .max
        return .release(NewRelease(
            id: newest.release.id,
            title: Release.plainTitle(newest.release.title),
            artist: newest.artist.name,
            image: newest.release.image,
            artistImage: newest.artist.image,
            when: label(days),
            isNew: days <= 30
        ))
    }

    static func label(_ days: Int) -> String {
        switch days {
        case ...0: "New today"
        case 1: "New yesterday"
        case 2...6: "New this week"
        case 7...30: "New this month"
        default: "Latest release"
        }
    }

    private static func saved() -> [String: ReleaseCheck] {
        SharedStore.read(.releases) ?? [:]
    }

    // The artists to ask about again, longest ago first.
    private static func stale(_ follows: [FollowedArtist], _ checks: [String: ReleaseCheck]) -> [String] {
        follows.map(\.id)
            .filter { abs(checks[$0]?.checkedAt.timeIntervalSinceNow ?? .infinity) > fresh }
            .sorted { (checks[$0]?.checkedAt ?? .distantPast) < (checks[$1]?.checkedAt ?? .distantPast) }
    }

    private static func refresh(_ follows: [FollowedArtist]) async -> Bool {
        // Artists no longer followed drop out.
        let ids = Set(follows.map(\.id))
        var checks = saved().filter { ids.contains($0.key) }
        let stale = stale(follows, checks)
        guard !stale.isEmpty else { return true }
        let deadline = Date.now.addingTimeInterval(timeLimit)
        return await withTaskGroup(of: (String, ReleaseCheck?).self) { group in
            var waiting = stale[...]
            func addNext() {
                guard Date.now < deadline, let id = waiting.popFirst() else { return }
                group.addTask { (id, await look(up: id)) }
            }
            for _ in 0..<atOnce { addNext() }
            for await (id, check) in group {
                // One that failed keeps what it had, and is tried again next time.
                if let check {
                    checks[id] = check
                    // Kept as they come, in case iOS stops the widget before the last.
                    SharedStore.write(checks, to: .releases)
                }
                addNext()
            }
            return waiting.isEmpty
        }
    }

    private static func look(up artist: String) async -> ReleaseCheck? {
        do {
            let release: LatestRelease = try await PublicAPI.get(
                "/api/v1/artists/latest-release",
                query: [URLQueryItem(name: "am_id", value: artist)],
                timeout: 11
            )
            return ReleaseCheck(checkedAt: .now, found: .init(
                id: release.amId, title: release.title, image: release.image, date: release.releaseDate ?? ""
            ))
        } catch let error as PublicAPI.Failure where error.status == 404 {
            return ReleaseCheck(checkedAt: .now, found: nil)
        } catch {
            return nil
        }
    }

    // GET /api/v1/artists/latest-release?am_id=…: only what's needed.
    private struct LatestRelease: Decodable {
        let amId: String
        let title: String
        let image: String
        let releaseDate: String?
    }
}
