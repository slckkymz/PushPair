import Foundation
import Testing
@testable import PushPair

struct StatusParsingTests {
    @Test func parsesBranchHeaders() {
        let output = [
            "# branch.oid 1234567890abcdef",
            "# branch.head feature/odeme",
            "# branch.upstream origin/feature/odeme",
            "# branch.ab +2 -1",
        ].joined(separator: "\0") + "\0"

        let status = GitParsers.parseStatus(output)
        #expect(status.branch == "feature/odeme")
        #expect(status.upstream == "origin/feature/odeme")
        #expect(status.ahead == 2)
        #expect(status.behind == 1)
        #expect(status.hasCommits)
        #expect(status.files.isEmpty)
    }

    @Test func detectsInitialAndDetachedState() {
        let status = GitParsers.parseStatus("# branch.oid (initial)\0# branch.head (detached)\0")
        #expect(!status.hasCommits)
        #expect(status.branch == nil)
        #expect(status.upstream == nil)
    }

    @Test func parsesFileEntries() {
        let output = [
            "# branch.head main",
            "1 .M N... 100644 100644 100644 aaa bbb src/dosya adı.swift",
            "1 A. N... 000000 100644 100644 000 ccc yeni.swift",
            "1 .D N... 100644 100644 000000 ddd ddd silinen.swift",
            "2 R. N... 100644 100644 100644 eee eee R100 yeni/ad.swift",
            "eski/ad.swift",
            "u UU N... 100644 100644 100644 100644 f1 f2 f3 cakisma.swift",
            "? takipsiz.txt",
        ].joined(separator: "\0") + "\0"

        let files = GitParsers.parseStatus(output).files
        let byPath = Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0) })

        #expect(files.count == 6)
        #expect(byPath["src/dosya adı.swift"]?.status == .modified)
        #expect(byPath["yeni.swift"]?.status == .added)
        #expect(byPath["silinen.swift"]?.status == .deleted)
        #expect(byPath["yeni/ad.swift"]?.status == .renamed)
        #expect(byPath["yeni/ad.swift"]?.originalPath == "eski/ad.swift")
        #expect(byPath["cakisma.swift"]?.status == .conflicted)
        #expect(byPath["takipsiz.txt"]?.status == .untracked)
    }
}

struct LogParsingTests {
    @Test func parsesCommits() {
        let first = ["abc123def", "abc123d", "Ada", "ada@example.com", "2026-11-14T15:40:00+03:00", "İlk satır", "Gövde\nikinci satır"]
            .joined(separator: "\u{1f}")
        let second = ["fff000", "fff0", "Bora", "bora@example.com", "2026-11-13T09:00:00Z", "Gövdesiz", ""]
            .joined(separator: "\u{1f}")
        let output = first + "\u{1e}\n" + second + "\u{1e}"

        let commits = GitParsers.parseLog(output)
        #expect(commits.count == 2)
        #expect(commits[0].sha == "abc123def")
        #expect(commits[0].shortSHA == "abc123d")
        #expect(commits[0].subject == "İlk satır")
        #expect(commits[0].body == "Gövde\nikinci satır")
        #expect(commits[0].date != .distantPast)
        #expect(commits[1].authorName == "Bora")
        #expect(commits[1].body.isEmpty)
    }

    @Test func emptyOutputGivesNoCommits() {
        #expect(GitParsers.parseLog("").isEmpty)
    }
}

struct DiffParsingTests {
    @Test func parsesModifiedFile() throws {
        let output = """
        diff --git a/src/a.swift b/src/a.swift
        index 111..222 100644
        --- a/src/a.swift
        +++ b/src/a.swift
        @@ -10,4 +10,5 @@ func demo() {
         let x = 1
        -let y = 2
        +let y = 3
        +let z = 4
         print(x)
        \\ No newline at end of file

        """

        let diffs = GitParsers.parseDiff(output)
        let diff = try #require(diffs.first)
        #expect(diffs.count == 1)
        #expect(diff.path == "src/a.swift")
        #expect(diff.status == .modified)
        #expect(diff.additions == 2)
        #expect(diff.deletions == 1)

        let kinds = diff.lines.map(\.kind)
        #expect(kinds == [.hunk, .context, .deletion, .addition, .addition, .context])
        #expect(diff.lines[1].oldNumber == 10)
        #expect(diff.lines[1].newNumber == 10)
        #expect(diff.lines[2].oldNumber == 11)
        #expect(diff.lines[2].newNumber == nil)
        #expect(diff.lines[3].newNumber == 11)
        #expect(diff.lines[5].oldNumber == 12)
        #expect(diff.lines[5].newNumber == 13)
        #expect(diff.lines[3].text == "let y = 3")
    }

    @Test func parsesMultipleFilesWithAddDeleteRenameBinary() {
        let output = """
        diff --git a/yeni.txt b/yeni.txt
        new file mode 100644
        index 000..111
        --- /dev/null
        +++ b/yeni.txt
        @@ -0,0 +1,2 @@
        +bir
        +iki
        diff --git a/eski.txt b/eski.txt
        deleted file mode 100644
        index 111..000
        --- a/eski.txt
        +++ /dev/null
        @@ -1 +0,0 @@
        -silindi
        diff --git a/a/once.txt b/b/sonra.txt
        similarity index 100%
        rename from a/once.txt
        rename to b/sonra.txt
        diff --git a/logo.png b/logo.png
        index 111..222 100644
        Binary files a/logo.png and b/logo.png differ

        """

        let diffs = GitParsers.parseDiff(output)
        #expect(diffs.map(\.path) == ["yeni.txt", "eski.txt", "b/sonra.txt", "logo.png"])
        #expect(diffs[0].status == .added)
        #expect(diffs[0].additions == 2)
        #expect(diffs[1].status == .deleted)
        #expect(diffs[1].deletions == 1)
        #expect(diffs[2].status == .renamed)
        #expect(diffs[2].oldPath == "a/once.txt")
        #expect(diffs[3].isBinary)
    }

    @Test func treatsDashedContentInsideHunkAsContent() throws {
        let output = """
        diff --git a/notlar.md b/notlar.md
        --- a/notlar.md
        +++ b/notlar.md
        @@ -1,2 +1,2 @@
        --- eski başlık
        +++ yeni başlık
         metin

        """

        let diff = try #require(GitParsers.parseDiff(output).first)
        #expect(diff.path == "notlar.md")
        #expect(diff.deletions == 1)
        #expect(diff.additions == 1)
        #expect(diff.lines[1].text == "-- eski başlık")
        #expect(diff.lines[2].text == "++ yeni başlık")
    }
}

struct RemoteParsingTests {
    @Test(arguments: [
        ("https://github.com/sahip/repo.git", false),
        ("https://kullanici@github.com/sahip/repo", false),
        ("git@github.com:sahip/repo.git", true),
        ("ssh://git@github.com/sahip/repo.git", true),
        ("https://github.com/sahip/repo/\n", false),
    ])
    func parsesGitHubRemotes(url: String, isSSH: Bool) throws {
        let remote = try #require(GitParsers.parseRemote(url))
        #expect(remote.host == "github.com")
        #expect(remote.owner == "sahip")
        #expect(remote.name == "repo")
        #expect(remote.isSSH == isSSH)
        #expect(remote.isGitHub)
    }

    @Test func rejectsInvalidRemotes() {
        #expect(GitParsers.parseRemote("") == nil)
        #expect(GitParsers.parseRemote("repo") == nil)
        #expect(GitParsers.parseRemote("https://github.com/yalniz-sahip") == nil)
    }

    @Test func recognizesOtherHosts() throws {
        let remote = try #require(GitParsers.parseRemote("https://gitlab.com/grup/proje.git"))
        #expect(!remote.isGitHub)
    }
}

struct GHCLIParsingTests {
    @Test func extractsLogins() {
        let text = """
        github.com
          ✓ Logged in to github.com account birinci (keyring)
          - Active account: true
          ✓ Logged in to github.com account ikinci-hesap (keyring)
          - Active account: false
        """
        #expect(GHCLI.parseLogins(text) == ["birinci", "ikinci-hesap"])
    }
}

struct GitErrorExplainerTests {
    private let checkoutError = """
    error: Your local changes to the following files would be overwritten by checkout:
    \tpackage.json
    \tsrc/app.ts
    Please commit your changes or stash them before you switch branches.
    Aborting
    """

    @Test func listsFilesBlockingCheckout() {
        let problem = GitErrorExplainer.explain(checkoutError)
        #expect(problem.title == "Branch değiştirilemedi")
        #expect(problem.files == ["package.json", "src/app.ts"])
        #expect(problem.nextStep != nil)
        #expect(problem.detail == checkoutError)
    }

    @Test func explainsRejectedPush() {
        let raw = " ! [rejected]        main -> main (fetch first)\nerror: failed to push some refs"
        #expect(GitErrorExplainer.explain(raw).title == "Push yapılamadı")
    }

    @Test func listsConflictedFiles() {
        let raw = "Auto-merging a.txt\nCONFLICT (content): Merge conflict in a.txt\nAutomatic merge failed; fix conflicts and then commit the result."
        #expect(GitErrorExplainer.explain(raw).files == ["a.txt"])
    }

    @Test func keepsUnknownGitOutputAsDetail() {
        let problem = GitErrorExplainer.explain("fatal: something odd")
        #expect(problem.detail == "fatal: something odd")
        #expect(problem.nextStep == nil)
    }

    @Test func showsAppMessagesAsIs() {
        let problem = GitErrorExplainer.explain("Dal seçili değil.")
        #expect(problem.message == "Dal seçili değil.")
        #expect(problem.detail == nil)
    }
}

struct ConflictParserTests {
    @Test func splitsTextAndConflicts() throws {
        let text = "bir\n<<<<<<< HEAD\nbenim\n=======\ngelen\n>>>>>>> dal\nson"
        let segments = try #require(ConflictParser.parse(text))
        #expect(segments == [.text(["bir"]), .conflict(ours: ["benim"], theirs: ["gelen"]), .text(["son"])])
        #expect(ConflictParser.resolve(segments, choices: [0: .theirs]) == "bir\ngelen\nson")
        #expect(ConflictParser.resolve(segments, choices: [:]) == nil)
    }

    @Test func skipsBaseSectionInDiff3Style() throws {
        let text = "<<<<<<< HEAD\nbenim\n||||||| ata\neski\n=======\ngelen\n>>>>>>> dal"
        let segments = try #require(ConflictParser.parse(text))
        #expect(segments == [.conflict(ours: ["benim"], theirs: ["gelen"])])
    }

    @Test func rejectsUnterminatedMarkers() {
        #expect(ConflictParser.parse("<<<<<<< HEAD\nbenim\n=======\ngelen") == nil)
    }
}

@MainActor
struct AccountMatchingTests {
    private let personal = UUID()
    private let company = UUID()

    @Test func picksTheOnlyAccountWithAccess() {
        #expect(AppModel.pickAccount(from: [.init(accountID: company, canPush: false)]) == company)
    }

    @Test func prefersTheOnlyAccountThatCanPush() {
        let access: [AppModel.AccountAccess] = [.init(accountID: personal, canPush: false), .init(accountID: company, canPush: true)]
        #expect(AppModel.pickAccount(from: access) == company)
    }

    @Test func leavesAmbiguousCasesToTheUser() {
        let both: [AppModel.AccountAccess] = [.init(accountID: personal, canPush: true), .init(accountID: company, canPush: true)]
        #expect(AppModel.pickAccount(from: both) == nil)
        #expect(AppModel.pickAccount(from: []) == nil)
    }
}
