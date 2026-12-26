import AppIntents

// What the widgets' buttons do. iOS runs these inside the app (starting it in the background if it's
// closed), because they play audio; the app says how in WidgetControls. Both the app and the widgets
// have to know them, so they live here.

nonisolated enum WidgetAction: Sendable {
    // Play or pause the song that's on. After the app was closed, picks up where you stopped.
    case toggle
    case next
    case previous
    case shuffleLiked
    // Plays an album, playlist, artist or song. `resumes`: from the song you left it at, rather than
    // from the top.
    case play(PlaySource, resumes: Bool)
}

@MainActor
enum WidgetActions {
    // Set by the app when it starts. Returns once the music is playing (or has stopped), so the
    // widget redraws with the right button.
    static var run: (WidgetAction) async -> Void = { _ in }
}

nonisolated struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or pause"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await WidgetActions.run(.toggle)
        return .result()
    }
}

nonisolated struct NextSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next song"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await WidgetActions.run(.next)
        return .result()
    }
}

nonisolated struct PreviousSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous song"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await WidgetActions.run(.previous)
        return .result()
    }
}

nonisolated struct ShuffleLikedIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Shuffle liked songs"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await WidgetActions.run(.shuffleLiked)
        return .result()
    }
}

struct PlayItemIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play"
    static let isDiscoverable = false

    // RecentItem.Kind, as text.
    @Parameter(title: "Kind") var kind: String
    @Parameter(title: "Id") var itemId: String
    @Parameter(title: "Name") var name: String
    @Parameter(title: "Cover") var image: String
    @Parameter(title: "From where you left it") var resumes: Bool

    init() {}

    init(_ source: PlaySource, resumes: Bool) {
        self.kind = source.kind.rawValue
        self.itemId = source.id
        self.name = source.title
        self.image = source.image ?? ""
        self.resumes = resumes
    }

    func perform() async throws -> some IntentResult {
        if let kind = RecentItem.Kind(rawValue: kind) {
            await WidgetActions.run(.play(PlaySource(kind: kind, id: itemId, title: name, image: image), resumes: resumes))
        }
        return .result()
    }
}
