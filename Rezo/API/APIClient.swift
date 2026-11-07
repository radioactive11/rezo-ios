import ClerkKit
import Foundation

// A non-2xx response from rezo-srv. Its error bodies are plain text, e.g. "invalid token".
struct APIError: LocalizedError {
    let status: Int
    let message: String

    var errorDescription: String? { message.isEmpty ? "Request failed with \(status)" : message }
}

// Calls rezo-srv (/api/v1) as the signed-in user, like rezo-web's fetchWithClerkToken.
enum API {
    // A 401 right after sign-up usually means the Clerk webhook hasn't created the user in rezo-srv
    // yet, so it's worth trying again after these pauses.
    private static let unauthorizedRetryDelays: [Duration] = [.milliseconds(800), .milliseconds(1600)]

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        // The API's snake_case keys (am_id) become Swift's camelCase (amId).
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    // GET `path` and decode the JSON body. Each try sends a fresh Clerk token (they last a minute).
    static func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        var components = URLComponents(url: AppConfig.apiBaseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        let url = components.url!

        var attempt = 0
        while true {
            var request = URLRequest(url: url)
            let token = try await Clerk.shared.auth.getToken()
            if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) {
                return try decoder.decode(T.self, from: data)
            }

            if status == 401, token != nil, attempt < unauthorizedRetryDelays.count {
                try await Task.sleep(for: unauthorizedRetryDelays[attempt])
                attempt += 1
                continue
            }
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw APIError(status: status, message: message)
        }
    }
}
