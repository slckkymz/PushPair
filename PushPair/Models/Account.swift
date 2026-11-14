import Foundation

struct Account: Codable, Identifiable, Hashable, Sendable {
    enum Source: String, Codable, Sendable {
        case ghCLI, token, browser

        var title: String {
            switch self {
            case .ghCLI: "gh CLI'dan aktarıldı"
            case .token: "Personal Access Token"
            case .browser: "Tarayıcı ile giriş"
            }
        }
    }

    var id: UUID
    /// Kullanıcının verdiği kısa ad, ör. "Kişisel" veya "Şirket".
    var label: String
    var login: String
    /// Commit yazarı olarak kullanılan ad.
    var name: String
    /// Commit yazarı olarak kullanılan e-posta.
    var email: String
    var colorIndex: Int
    var source: Source
}

struct LocalRepository: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var path: String
    var accountID: UUID?

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
}
