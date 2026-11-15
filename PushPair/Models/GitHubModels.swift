import Foundation

struct GHUser: Decodable, Sendable {
    let id: Int
    let login: String
    let name: String?
}

struct GHEmail: Decodable, Sendable {
    let email: String
    let primary: Bool
    let verified: Bool
}

struct GHRepo: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let fullName: String
    let description: String?
    let isPrivate: Bool
    let cloneURL: String
    let defaultBranch: String?
    /// İsteği yapan hesabın bu repodaki yetkileri.
    let permissions: Permissions?

    struct Permissions: Decodable, Hashable, Sendable {
        let push: Bool
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, permissions
        case fullName = "full_name"
        case isPrivate = "private"
        case cloneURL = "clone_url"
        case defaultBranch = "default_branch"
    }
}

struct GHPullRequest: Decodable, Identifiable, Hashable, Sendable {
    struct User: Decodable, Hashable, Sendable { let login: String }
    struct Ref: Decodable, Hashable, Sendable { let ref: String }

    let id: Int
    let number: Int
    let title: String
    let htmlURL: String
    let draft: Bool?
    let user: User
    let head: Ref
    let base: Ref
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, number, title, draft, user, head, base
        case htmlURL = "html_url"
        case createdAt = "created_at"
    }
}
