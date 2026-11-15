import Foundation

/// Bilgisayarda kurulu gh CLI'daki oturumları okur.
enum GHCLI {
    static var executable: URL? {
        ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    /// github.com'a giriş yapmış hesapların kullanıcı adları.
    static func logins() async -> [String] {
        guard let executable,
              let result = try? await ProcessRunner.run(executable, arguments: ["auth", "status", "--hostname", "github.com"])
        else { return [] }
        return parseLogins(result.output + "\n" + result.errorOutput)
    }

    static func parseLogins(_ text: String) -> [String] {
        let marker = "github.com account "
        var logins: [String] = []
        for line in text.split(separator: "\n") {
            guard let range = line.range(of: marker) else { continue }
            let login = line[range.upperBound...].prefix { !$0.isWhitespace }
            if !login.isEmpty, !logins.contains(String(login)) { logins.append(String(login)) }
        }
        return logins
    }

    static func token(for login: String) async -> String? {
        guard let executable,
              let result = try? await ProcessRunner.run(
                  executable,
                  arguments: ["auth", "token", "--hostname", "github.com", "--user", login]
              ),
              result.succeeded
        else { return nil }
        let token = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }
}

/// GitHub OAuth device flow: tarayıcıda tek kullanımlık kodla giriş.
enum DeviceFlow {
    /// PushPair'in GitHub'daki OAuth App kimliği. Gizli değildir; cihaz akışında secret kullanılmaz.
    static let clientID = "Ov23liWkZ0SezBtN81zq"

    struct Code: Decodable, Sendable {
        let deviceCode: String
        let userCode: String
        let verificationURI: String
        let expiresIn: Int
        let interval: Int

        enum CodingKeys: String, CodingKey {
            case deviceCode = "device_code"
            case userCode = "user_code"
            case verificationURI = "verification_uri"
            case expiresIn = "expires_in"
            case interval
        }
    }

    private struct TokenResponse: Decodable {
        let accessToken: String?
        let error: String?
        let errorDescription: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case error
            case errorDescription = "error_description"
        }
    }

    private static func post<T: Decodable>(_ url: String, form: [String: String]) async throws -> T {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func start(clientID: String) async throws -> Code {
        do {
            return try await post("https://github.com/login/device/code", form: [
                "client_id": clientID,
                "scope": "repo read:user user:email",
            ])
        } catch is DecodingError {
            throw GitHubError(message: "Giriş başlatılamadı. GitHub'daki OAuth uygulamasında \"Enable Device Flow\" açık mı kontrol et.")
        }
    }

    /// Kullanıcı tarayıcıda onaylayana kadar bekler ve token'ı döner.
    static func waitForToken(clientID: String, code: Code) async throws -> String {
        var interval = max(code.interval, 5)
        let deadline = Date.now.addingTimeInterval(TimeInterval(code.expiresIn))

        while Date.now < deadline {
            try await Task.sleep(for: .seconds(interval))
            let response: TokenResponse = try await post("https://github.com/login/oauth/access_token", form: [
                "client_id": clientID,
                "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])
            if let token = response.accessToken { return token }
            switch response.error {
            case "authorization_pending":
                continue
            case "slow_down":
                interval += 5
            case "access_denied":
                throw GitHubError(message: "Tarayıcıda girişe izin verilmedi.")
            case "expired_token":
                throw GitHubError(message: "Kodun süresi doldu. Yeniden dene.")
            default:
                throw GitHubError(message: response.errorDescription ?? "Giriş tamamlanamadı.")
            }
        }
        throw GitHubError(message: "Kodun süresi doldu. Yeniden dene.")
    }
}
