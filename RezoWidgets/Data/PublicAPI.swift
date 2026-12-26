import Foundation

// The parts of rezo-srv anyone can read, signed in or not: charts, genres and new releases. The
// widgets load these themselves, so they stay fresh even when Rezo hasn't been opened. (Widgets don't
// have your sign-in; what needs it, the app leaves in SharedStore.)
nonisolated enum PublicAPI {
    struct Failure: Error {
        let status: Int
    }

    static func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], timeout: TimeInterval = 12) async throws -> T {
        var components = URLComponents(url: AppConfig.apiBaseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        let request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Failure(status: status) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }
}

// Days as "2026-12-25", in this phone's own time.
nonisolated enum Day {
    static func text(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // How many days ago `text` was. Nil if it isn't a full date.
    static func ago(_ text: String, now: Date = .now) -> Int? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        let calendar = Calendar(identifier: .gregorian)
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day
    }

    // Just after the next midnight.
    static func next(after now: Date = .now) -> Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        return tomorrow.addingTimeInterval(120)
    }
}
