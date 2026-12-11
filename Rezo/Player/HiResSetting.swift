import Foundation
import Network
import Observation

// The hi-res choices, which decide what quality the player asks for. "Hi-res audio" is the
// listener's setting, kept on their account and shared with the website (GET/PUT
// /api/v1/me/quality); it's looked up once per sign-in. "Only on Wi-Fi" is this phone's own, so
// mobile data isn't spent on FLAC files (6–12 times the size of the 320 kbps ones).
@Observable
final class HiResSetting {
    // Hi-res audio is on. A change shows at once and goes back if it can't be saved.
    private(set) var on = false
    // The account's setting has been looked up (the switch waits for it).
    private(set) var loaded = false
    // The last look-up failed (the next song, or the next time Home opens, tries again).
    private(set) var loadFailed = false
    // Hi-res only on Wi-Fi: on mobile data or a phone's hotspot, songs stream at 320 kbps.
    var wifiOnly: Bool {
        didSet { UserDefaults.standard.set(wifiOnly, forKey: Self.wifiOnlyKey) }
    }

    private static let wifiOnlyKey = "rezo.hiRes.wifiOnly"
    // The first song waits at most this long for the setting before playing at 320 kbps.
    private static let loadWait = Duration.milliseconds(1500)

    // What the server has saved, to go back to when a change fails.
    @ObservationIgnored private var saved = false
    @ObservationIgnored private var lookup: Task<Void, Never>?
    // Bumped by every change, so a slower look-up or save can't undo a newer choice.
    @ObservationIgnored private var changes = 0
    // Bumped on log out, so an answer for the last account can't land on the next one.
    @ObservationIgnored private var account = 0
    // Says whether the phone is on mobile data (or a hotspot) right now.
    @ObservationIgnored private let network = NWPathMonitor()

    init() {
        // On unless the listener turned it off: FLAC files are big.
        wifiOnly = UserDefaults.standard.object(forKey: Self.wifiOnlyKey) as? Bool ?? true
        network.start(queue: DispatchQueue(label: "rezo.network"))
    }

    // What the player should ask for now: hi-res when it's on, unless it's Wi-Fi only and the phone
    // isn't on Wi-Fi. The first song after sign-in waits briefly for the setting, so a hi-res
    // listener's first song is asked for in hi-res too.
    func qualityToAsk() async -> AudioQuality {
        if !loaded {
            let lookup = startLookup()
            let wait = Self.loadWait
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await lookup.value }
                group.addTask { try? await Task.sleep(for: wait) }
                await group.next()
                group.cancelAll()
            }
        }
        guard on else { return .standard }
        // isExpensive: mobile data, or Wi-Fi from a phone's hotspot.
        if wifiOnly, network.currentPath.isExpensive { return .standard }
        return .hiRes
    }

    // Looks up the account's setting, if it hasn't been yet.
    func load() async {
        guard !loaded else { return }
        await startLookup().value
    }

    // Turns hi-res on or off for the account. Returns false if it couldn't be saved (and it's been
    // put back).
    func set(_ on: Bool) async -> Bool {
        guard on != self.on else { return true }
        changes += 1
        let change = changes
        let account = account
        self.on = on
        do {
            try await API.call("PUT", "/api/v1/me/quality", body: QualitySetting(quality: on ? .hiRes : .standard))
            guard account == self.account else { return true }
            saved = on
            loaded = true
            return true
        } catch {
            guard account == self.account else { return false }
            // A newer change is still on its way; it decides what shows.
            if change == changes { self.on = saved }
            return false
        }
    }

    // Forgets the account's setting (on log out). Wi-Fi only stays: it's the phone's.
    func reset() {
        account += 1
        changes += 1
        lookup = nil
        loaded = false
        loadFailed = false
        on = false
        saved = false
    }

    // The look-up under way, or a new one.
    private func startLookup() -> Task<Void, Never> {
        if let lookup { return lookup }
        let account = account
        let change = changes
        let task = Task {
            let setting = try? await API.qualitySetting()
            guard account == self.account else { return }
            lookup = nil
            guard let setting else {
                loadFailed = true
                return
            }
            loaded = true
            loadFailed = false
            // A change saved meanwhile is newer than this.
            if change == changes {
                saved = setting == .hiRes
                on = saved
            }
        }
        lookup = task
        return task
    }
}
