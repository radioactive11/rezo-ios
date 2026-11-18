import Foundation
import Observation

// What Recent lists: searches you finished (Search on the keyboard) and results you opened, most
// recent first, up to 8 and no repeats (rezo-web's recents.ts). The backend doesn't keep search
// history yet, so it's kept on the phone, one list per account.
@Observable
final class RecentSearches {
    // A result as Recent shows it.
    struct Opened: Codable, Hashable {
        let id: String
        let title: String
        let subtitle: String
        let image: String?
    }

    enum Item: Codable, Hashable, Identifiable {
        case query(String)
        case artist(Opened)
        case album(Opened)
        // Songs keep what's needed to play them again.
        case song(Opened, Track)

        // Searches are the same whatever their case; results are the same by id.
        var id: String {
            switch self {
            case .query(let text): "query:\(text.lowercased())"
            case .artist(let opened): "artist:\(opened.id)"
            case .album(let opened): "album:\(opened.id)"
            case .song(let opened, _): "song:\(opened.id)"
            }
        }
    }

    private(set) var items: [Item] = []
    private var key: String?

    private static let limit = 8

    // Switches to an account's list (nil when signed out: an empty list that isn't saved).
    func use(account: String?) {
        let next = account.map { "rezo.search.recents.\($0)" }
        guard next != key else { return }
        key = next
        guard let next, let data = UserDefaults.standard.data(forKey: next),
              let saved = try? JSONDecoder().decode([Item].self, from: data)
        else {
            items = []
            return
        }
        items = saved
    }

    func add(_ item: Item) {
        save([item] + items.filter { $0.id != item.id })
    }

    func remove(_ item: Item) {
        save(items.filter { $0.id != item.id })
    }

    func clear() {
        save([])
    }

    private func save(_ next: [Item]) {
        items = Array(next.prefix(Self.limit))
        guard let key, let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
