import Foundation

// The storage the app and its widgets share: small JSON files (and covers, see CoverStore) in their
// App Group's folder. The app writes what's playing, who you follow and what you played lately; the
// widgets read it, and keep the charts they loaded there.
nonisolated enum SharedStore {
    // The files' names.
    enum File: String {
        // NowPlayingState: the song that's on, or that you stopped at.
        case nowPlaying = "now-playing"
        // LyricLineState: the Lyric widget's line.
        case lyric
        // [RecentItem]: what Jump back in shows, newest first.
        case recents
        // [FollowedArtist].
        case following
        // [String: ReleaseCheck]: each followed artist's latest release, by artist id.
        case releases
        // [GenreName]: the charts the Trending widget can show.
        case genres
    }

    // Where the files live. If the App Group is missing (Rezo was installed without its widgets, or
    // signed without it), the app's own folder: everything still works, the widgets just stay empty.
    static let folder: URL = {
        let files = FileManager.default
        let shared = groups.lazy.compactMap { files.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first
        let folder = (shared ?? URL.applicationSupportDirectory).appending(path: "Widgets", directoryHint: .isDirectory)
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    // The App Group's name. SideStore and AltStore give it a new one when they sign the app, and
    // leave that in ALTAppGroups; otherwise it's the one from the project's settings.
    private static var groups: [String] {
        let info = Bundle.main.infoDictionary ?? [:]
        let renamed = info["ALTAppGroups"] as? [String] ?? []
        return renamed + [info["RezoAppGroup"] as? String].compactMap { $0 }
    }

    static func read<Value: Decodable>(_ file: File, as type: Value.Type = Value.self) -> Value? {
        read(named: file.rawValue)
    }

    static func write(_ value: some Encodable, to file: File) {
        write(value, named: file.rawValue)
    }

    // A file per chart, on top of the ones above.
    static func read<Value: Decodable>(named name: String) -> Value? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    static func write(_ value: some Encodable, named name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    static func remove(_ file: File) {
        try? FileManager.default.removeItem(at: url(file.rawValue))
    }

    private static func url(_ name: String) -> URL {
        folder.appending(path: "\(name).json")
    }
}
