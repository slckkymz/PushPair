import Foundation

enum FileStatus: String, Sendable {
    case modified = "M"
    case added = "A"
    case deleted = "D"
    case renamed = "R"
    case untracked = "?"
    case conflicted = "U"

    /// Listede gösterilen tek harf. Takip edilmeyen dosyalar da "eklendi" sayılır.
    var letter: String { self == .untracked ? "A" : rawValue }

    var label: String {
        switch self {
        case .modified: "Değiştirildi"
        case .added, .untracked: "Eklendi"
        case .deleted: "Silindi"
        case .renamed: "Yeniden adlandırıldı"
        case .conflicted: "Çakışma"
        }
    }
}

struct FileChange: Identifiable, Hashable, Sendable {
    let path: String
    let originalPath: String?
    let status: FileStatus

    var id: String { path }
}

struct RepoStatus: Sendable, Equatable {
    var branch: String?
    var upstream: String?
    var ahead = 0
    var behind = 0
    var hasCommits = true
    var files: [FileChange] = []
}

struct Commit: Identifiable, Hashable, Sendable {
    let sha: String
    let shortSHA: String
    let authorName: String
    let authorEmail: String
    let date: Date
    let subject: String
    let body: String

    var id: String { sha }
}

struct DiffLine: Identifiable, Hashable, Sendable {
    enum Kind: Sendable { case context, addition, deletion, hunk }

    let id: Int
    let kind: Kind
    let oldNumber: Int?
    let newNumber: Int?
    let text: String
}

struct FileDiff: Identifiable, Hashable, Sendable {
    var path: String
    var oldPath: String?
    var status: FileStatus = .modified
    var isBinary = false
    var additions = 0
    var deletions = 0
    var lines: [DiffLine] = []

    var id: String { path }
}

struct RemoteInfo: Equatable, Sendable {
    let host: String
    let owner: String
    let name: String
    let isSSH: Bool

    var isGitHub: Bool { host.lowercased() == "github.com" }
}
