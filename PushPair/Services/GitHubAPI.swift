import Foundation

struct GitHubError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

/// Tek bir hesabın token'ıyla GitHub REST API çağrıları.
struct GitHubAPI: Sendable {
    let token: String

    private static let base = URL(string: "https://api.github.com")!

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private struct APIMessage: Decodable {
        struct Detail: Decodable { let message: String? }
        let message: String
        let errors: [Detail]?
    }

    private func request<T: Decodable>(
        _ path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> T {
        var components = URLComponents(url: Self.base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }

        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("PushPair", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError(message: "GitHub'dan beklenmeyen bir yanıt geldi.")
        }
        guard (200..<300).contains(http.statusCode) else {
            if let api = try? Self.decoder.decode(APIMessage.self, from: data) {
                let details = api.errors?.compactMap(\.message).joined(separator: " ") ?? ""
                throw GitHubError(message: details.isEmpty ? api.message : "\(api.message) \(details)")
            }
            throw GitHubError(message: "GitHub isteği yapılamadı (HTTP \(http.statusCode)).")
        }
        return try Self.decoder.decode(T.self, from: data)
    }

    func user() async throws -> GHUser {
        try await request("user")
    }

    /// Birincil e-posta. Token'ın `user:email` izni yoksa nil döner.
    func primaryEmail() async -> String? {
        let emails: [GHEmail]? = try? await request("user/emails")
        return emails?.first { $0.primary && $0.verified }?.email
    }

    /// Hesabın erişebildiği repolar, son push'a göre sıralı (en fazla 300).
    func repositories() async throws -> [GHRepo] {
        var all: [GHRepo] = []
        for page in 1...3 {
            let batch: [GHRepo] = try await request("user/repos", query: [
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "sort", value: "pushed"),
                URLQueryItem(name: "page", value: String(page)),
            ])
            all += batch
            if batch.count < 100 { break }
        }
        return all
    }

    func repository(owner: String, name: String) async throws -> GHRepo {
        try await request("repos/\(owner)/\(name)")
    }

    func pullRequests(owner: String, name: String) async throws -> [GHPullRequest] {
        try await request("repos/\(owner)/\(name)/pulls", query: [
            URLQueryItem(name: "state", value: "open"),
            URLQueryItem(name: "per_page", value: "50"),
        ])
    }

    private struct NewPullRequest: Encodable {
        let title: String
        let body: String
        let head: String
        let base: String
        let draft: Bool
    }

    func createPullRequest(
        owner: String,
        name: String,
        title: String,
        body: String,
        head: String,
        base: String,
        draft: Bool
    ) async throws -> GHPullRequest {
        try await request(
            "repos/\(owner)/\(name)/pulls",
            method: "POST",
            body: try JSONEncoder().encode(NewPullRequest(title: title, body: body, head: head, base: base, draft: draft))
        )
    }
}
