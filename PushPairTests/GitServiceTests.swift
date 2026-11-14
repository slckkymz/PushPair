import Foundation
import Testing
@testable import PushPair

/// Geçici bir klasörde gerçek git ile uçtan uca denemeler.
struct GitServiceTests {
    private func makeRepository() async throws -> (GitService, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pushpair-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let git = GitService(directory: directory)
        try await git.run(["init", "-q", "-b", "main"])
        try await git.setIdentity(name: "Test Kullanıcı", email: "test@example.com")
        try await git.run(["config", "--local", "commit.gpgsign", "false"])
        return (git, directory)
    }

    private func write(_ text: String, to name: String, in directory: URL) throws {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    @Test func commitsOnlySelectedFiles() async throws {
        let (git, directory) = try await makeRepository()
        defer { try? FileManager.default.removeItem(at: directory) }

        try write("bir\n", to: "a.txt", in: directory)
        try write("iki\n", to: "klasör/b ç.txt", in: directory)

        var status = try await git.status()
        #expect(!status.hasCommits)
        #expect(status.branch == "main")
        #expect(status.files.map(\.path).sorted() == ["a.txt", "klasör/b ç.txt"])
        #expect(status.files.allSatisfy { $0.status == .untracked })

        let untrackedDiff = try #require(try await git.diff(for: status.files[0], hasCommits: false))
        #expect(untrackedDiff.additions == 1)
        #expect(untrackedDiff.lines.last?.text == "bir")

        // Yalnızca a.txt seçili: diğer dosya çalışma dizininde kalmalı.
        let selected = status.files.filter { $0.path == "a.txt" }
        try await git.commit(files: selected, summary: "İlk commit", body: "Açıklama satırı")

        status = try await git.status()
        #expect(status.hasCommits)
        #expect(status.files.map(\.path) == ["klasör/b ç.txt"])

        let commits = try await git.log()
        #expect(commits.count == 1)
        #expect(commits[0].subject == "İlk commit")
        #expect(commits[0].body == "Açıklama satırı")
        #expect(commits[0].authorEmail == "test@example.com")

        let shown = try await git.show(commits[0].sha)
        #expect(shown.map(\.path) == ["a.txt"])
        #expect(shown[0].status == .added)
    }

    @Test func reportsModifiedAndDeletedFilesAndBranches() async throws {
        let (git, directory) = try await makeRepository()
        defer { try? FileManager.default.removeItem(at: directory) }

        try write("bir\niki\n", to: "a.txt", in: directory)
        try write("silinecek\n", to: "b.txt", in: directory)
        var status = try await git.status()
        try await git.commit(files: status.files, summary: "Başlangıç", body: "")

        try write("bir\nüç\n", to: "a.txt", in: directory)
        try FileManager.default.removeItem(at: directory.appendingPathComponent("b.txt"))

        status = try await git.status()
        let byPath = Dictionary(uniqueKeysWithValues: status.files.map { ($0.path, $0) })
        #expect(byPath["a.txt"]?.status == .modified)
        #expect(byPath["b.txt"]?.status == .deleted)

        let modified = try #require(byPath["a.txt"])
        let diff = try #require(try await git.diff(for: modified, hasCommits: true))
        #expect(diff.additions == 1)
        #expect(diff.deletions == 1)

        try await git.createBranch("feature/deneme")
        #expect(try await git.status().branch == "feature/deneme")
        #expect(try await git.branches().sorted() == ["feature/deneme", "main"])

        // Silme ve değişiklik birlikte commit edilebilmeli.
        try await git.commit(files: status.files, summary: "Güncelle", body: "")
        #expect(try await git.status().files.isEmpty)
        #expect(try await git.log().count == 2)

        try await git.switchBranch("main")
        #expect(try await git.status().branch == "main")
        #expect(await git.unpushedCommits().isEmpty)
        #expect(await git.remote() == nil)
    }

    @Test func stashesChangesPerBranchAndRestoresThem() async throws {
        let (git, directory) = try await makeRepository()
        defer { try? FileManager.default.removeItem(at: directory) }

        try write("bir\n", to: "a.txt", in: directory)
        var status = try await git.status()
        try await git.commit(files: status.files, summary: "ilk", body: "")
        let first = try #require(try await git.status().branch)

        try write("iki\n", to: "a.txt", in: directory)
        try write("yeni\n", to: "b.txt", in: directory)
        let message = GitService.stashMessage(for: first)
        try await git.stashChanges(message: message)
        status = try await git.status()
        #expect(status.files.isEmpty)

        try await git.createBranch("diger")
        #expect(await git.stashReference(message: GitService.stashMessage(for: "diger")) == nil)

        try await git.switchBranch(first)
        let reference = try #require(await git.stashReference(message: message))
        try await git.popStash(reference)
        status = try await git.status()
        #expect(Set(status.files.map(\.path)) == ["a.txt", "b.txt"])
        #expect(await git.stashReference(message: message) == nil)
    }

    @Test func findsRepositoryRoot() async throws {
        let (_, directory) = try await makeRepository()
        defer { try? FileManager.default.removeItem(at: directory) }

        let nested = directory.appendingPathComponent("alt/klasör", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)

        let root = try #require(await GitService.repositoryRoot(for: nested))
        #expect(root.resolvingSymlinksInPath().path == directory.resolvingSymlinksInPath().path)
        #expect(await GitService.repositoryRoot(for: FileManager.default.temporaryDirectory) == nil)
    }

    @Test func askPassScriptAnswersFromEnvironment() async throws {
        let script = URL(fileURLWithPath: try AskPass.scriptPath())
        let environment = [AskPass.usernameKey: "kullanici", AskPass.tokenKey: "gizli-deger"]

        let username = try await ProcessRunner.run(script, arguments: ["Username for 'https://github.com': "], environment: environment)
        let password = try await ProcessRunner.run(script, arguments: ["Password for 'https://kullanici@github.com': "], environment: environment)

        #expect(username.output == "kullanici\n")
        #expect(password.output == "gizli-deger\n")
    }
}
