import Foundation

struct GitCredential: Sendable {
    let username: String
    let token: String
}

struct GitError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

/// Tek bir çalışma dizini üzerinde git komutlarını çalıştırır.
struct GitService: Sendable {
    let directory: URL

    static let executable = URL(fileURLWithPath: "/usr/bin/git")

    // MARK: Komut çalıştırma

    @discardableResult
    func run(_ arguments: [String], credential: GitCredential? = nil, check: Bool = true) async throws -> ProcessResult {
        try await Self.run(arguments, in: directory, credential: credential, check: check)
    }

    @discardableResult
    static func run(
        _ arguments: [String],
        in directory: URL?,
        credential: GitCredential? = nil,
        check: Bool = true
    ) async throws -> ProcessResult {
        var args = ["-c", "core.quotepath=false"]
        var environment = [
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_OPTIONAL_LOCKS": "0",
            "LC_ALL": "en_US.UTF-8",
        ]

        if let credential {
            // Sistemde kayıtlı kimliği (osxkeychain vb.) devre dışı bırak; yalnızca bu hesabın token'ı kullanılsın.
            args += ["-c", "credential.helper="]
            environment["GIT_ASKPASS"] = try AskPass.scriptPath()
            environment[AskPass.usernameKey] = credential.username
            environment[AskPass.tokenKey] = credential.token
        }

        let result = try await ProcessRunner.run(
            executable,
            arguments: args + arguments,
            directory: directory,
            environment: environment
        )
        if check, !result.succeeded {
            let message = result.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            // Bazı hatalar (ör. birleştirme çakışması) stdout'a yazılır; ikisini de taşı.
            let combined = [message, fallback].filter { !$0.isEmpty }.joined(separator: "\n")
            throw GitError(message: combined.isEmpty ? "git komutu başarısız oldu (\(result.status))." : combined)
        }
        return result
    }

    // MARK: Durum ve fark

    func status() async throws -> RepoStatus {
        let result = try await run(["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all"])
        return GitParsers.parseStatus(result.output)
    }

    func diff(for file: FileChange, hasCommits: Bool) async throws -> FileDiff? {
        let result: ProcessResult
        if file.status == .untracked {
            // --no-index fark bulduğunda 1 ile çıkar; bu bir hata değildir.
            result = try await run(["diff", "--no-index", "--", "/dev/null", file.path], check: false)
        } else if hasCommits {
            var paths = [file.path]
            if let original = file.originalPath { paths.insert(original, at: 0) }
            result = try await run(["diff", "HEAD", "-M", "--"] + paths)
        } else {
            result = try await run(["diff", "--cached", "--", file.path])
        }
        guard var diff = GitParsers.parseDiff(result.output).last else { return nil }
        diff.path = file.path
        return diff
    }

    // MARK: Commit

    func commit(files: [FileChange], summary: String, body: String) async throws {
        var paths: [String] = []
        for file in files {
            if let original = file.originalPath { paths.append(original) }
            paths.append(file.path)
        }
        try await run(["add", "-A", "--"] + paths)

        var args = ["commit", "-m", summary]
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty { args += ["-m", trimmedBody] }
        try await run(args + ["--"] + paths)
    }

    func setIdentity(name: String, email: String) async throws {
        try await run(["config", "--local", "user.name", name])
        try await run(["config", "--local", "user.email", email])
    }

    // MARK: Uzak depo

    func fetch(credential: GitCredential?) async throws {
        try await run(["fetch", "--prune"], credential: credential)
    }

    func pull(credential: GitCredential?) async throws {
        try await run(["pull", "--no-rebase"], credential: credential)
    }

    func push(branch: String, hasUpstream: Bool, credential: GitCredential?) async throws {
        let args = hasUpstream ? ["push"] : ["push", "-u", "origin", branch]
        try await run(args, credential: credential)
    }

    func remote() async -> RemoteInfo? {
        guard let result = try? await run(["remote", "get-url", "origin"], check: false), result.succeeded else { return nil }
        return GitParsers.parseRemote(result.output)
    }

    // MARK: Dallar

    func branches() async throws -> [String] {
        let result = try await run(["for-each-ref", "--format=%(refname:short)", "refs/heads"])
        return result.output.split(separator: "\n").map(String.init)
    }

    func switchBranch(_ name: String) async throws {
        try await run(["switch", name])
    }

    func createBranch(_ name: String) async throws {
        try await run(["switch", "-c", name])
    }

    // MARK: Saklanan değişiklikler

    /// Dal değiştirirken geride bırakılan değişikliklerin stash mesajı.
    static func stashMessage(for branch: String) -> String { "PushPair: \(branch)" }

    /// Çalışma dizinindeki tüm değişiklikleri (takip edilmeyen dosyalar dahil) saklar.
    func stashChanges(message: String) async throws {
        try await run(["stash", "push", "--include-untracked", "-m", message])
    }

    /// Verilen mesajla saklanmış en yeni stash'in adı (ör. "stash@{0}").
    func stashReference(message: String) async -> String? {
        guard let result = try? await run(["stash", "list", "--format=%gd%x1f%gs"], check: false), result.succeeded else { return nil }
        for line in result.output.split(separator: "\n") {
            let parts = line.split(separator: "\u{1f}", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[1].hasSuffix(message) { return parts[0] }
        }
        return nil
    }

    func popStash(_ reference: String) async throws {
        try await run(["stash", "pop", reference])
    }

    // MARK: Geçmiş

    func log(limit: Int = 300) async throws -> [Commit] {
        let result = try await run(["log", "-n", String(limit), "--pretty=format:\(GitParsers.logFormat)"], check: false)
        // Henüz commit yoksa git log hata verir; boş geçmiş olarak ele al.
        guard result.succeeded else { return [] }
        return GitParsers.parseLog(result.output)
    }

    /// Upstream'e henüz gönderilmemiş commit'lerin SHA'ları. Upstream yoksa boş döner.
    func unpushedCommits() async -> Set<String> {
        guard let result = try? await run(["rev-list", "@{upstream}..HEAD"], check: false), result.succeeded else { return [] }
        return Set(result.output.split(separator: "\n").map(String.init))
    }

    func show(_ sha: String) async throws -> [FileDiff] {
        let result = try await run(["show", "--format=", "--patch", "-M", sha])
        return GitParsers.parseDiff(result.output)
    }

    // MARK: Statik yardımcılar

    static func clone(_ url: String, to destination: URL, credential: GitCredential?) async throws {
        try await run(["clone", url, destination.path], in: nil, credential: credential)
    }

    /// Klasör bir git çalışma dizininin içindeyse kök dizinini döner.
    static func repositoryRoot(for url: URL) async -> URL? {
        guard let result = try? await run(["rev-parse", "--show-toplevel"], in: url, check: false), result.succeeded else { return nil }
        let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : URL(fileURLWithPath: path)
    }
}
