import Foundation
import Observation

enum RepoTab: String, CaseIterable, Identifiable {
    case changes, history, pullRequests

    var id: String { rawValue }

    var title: String {
        switch self {
        case .changes: "Değişiklikler"
        case .history: "Geçmiş"
        case .pullRequests: "Pull Request"
        }
    }
}

/// Tek bir reponun ekran durumu ve git işlemleri.
@MainActor
@Observable
final class RepoViewModel {
    let repositoryID: UUID
    let git: GitService
    @ObservationIgnored private unowned let app: AppModel

    var tab: RepoTab = .changes

    // Değişiklikler
    var status = RepoStatus()
    var excludedPaths: Set<String> = []
    var selectedPath: String?
    var fileDiff: FileDiff?
    var summary = ""
    var details = ""

    // Geçmiş
    var commits: [Commit] = []
    var unpushed: Set<String> = []
    var selectedCommitID: String?
    var commitDiffs: [FileDiff] = []
    var selectedCommitFile: String?

    // Dallar ve uzak depo
    var branches: [String] = []
    var remote: RemoteInfo?

    // Pull request
    var pullRequests: [GHPullRequest] = []
    var pullRequestNotice: String?
    var baseBranch = ""
    var prTitle = ""
    var prBody = ""
    var prDraft = false

    // Genel
    var activity: String?
    var errorMessage: String?

    init(repositoryID: UUID, directory: URL, app: AppModel) {
        self.repositoryID = repositoryID
        self.git = GitService(directory: directory)
        self.app = app
    }

    // MARK: Türetilmiş değerler

    var repository: LocalRepository? { app.repository(id: repositoryID) }
    var account: Account? { app.account(id: repository?.accountID) }
    var isBusy: Bool { activity != nil }

    private var credential: GitCredential? { app.credential(for: repository?.accountID) }

    var includedFiles: [FileChange] {
        status.files.filter { !excludedPaths.contains($0.path) }
    }

    var canCommit: Bool {
        !isBusy && !includedFiles.isEmpty && !summary.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var selectedCommit: Commit? {
        commits.first { $0.id == selectedCommitID }
    }

    var selectedCommitDiff: FileDiff? {
        commitDiffs.first { $0.path == selectedCommitFile }
    }

    /// Mevcut dal için zaten açık bir PR varsa onu döner.
    var existingPullRequest: GHPullRequest? {
        guard let branch = status.branch else { return nil }
        return pullRequests.first { $0.head.ref == branch }
    }

    var canCreatePullRequest: Bool {
        guard let branch = status.branch, remote?.isGitHub == true, account != nil else { return false }
        return !isBusy && !baseBranch.isEmpty && branch != baseBranch && existingPullRequest == nil
            && !prTitle.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: Yenileme

    func refreshAll() async {
        await refresh()
        remote = await git.remote()
        await loadBranches()
    }

    /// Çalışma dizini durumunu yeniler; açık sekmeye göre geçmişi de günceller.
    func refresh() async {
        do {
            let newStatus = try await git.status()
            status = newStatus
            let paths = Set(newStatus.files.map(\.path))
            excludedPaths.formIntersection(paths)
            if let selectedPath, !paths.contains(selectedPath) { self.selectedPath = nil }
            if selectedPath == nil { selectedPath = newStatus.files.first?.path }
            await loadDiff()
            if tab == .history { await loadHistory() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadDiff() async {
        guard let path = selectedPath, let file = status.files.first(where: { $0.path == path }) else {
            fileDiff = nil
            return
        }
        let diff = try? await git.diff(for: file, hasCommits: status.hasCommits)
        // Bu arada seçim değiştiyse eski sonucu yazma.
        guard selectedPath == path else { return }
        fileDiff = diff ?? FileDiff(path: path)
    }

    func loadBranches() async {
        branches = (try? await git.branches()) ?? []
    }

    func loadHistory() async {
        do {
            commits = try await git.log()
            unpushed = await git.unpushedCommits()
            if selectedCommit == nil { selectedCommitID = commits.first?.id }
            await loadCommitDetail()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadCommitDetail() async {
        guard let sha = selectedCommitID else {
            commitDiffs = []
            selectedCommitFile = nil
            return
        }
        let diffs = (try? await git.show(sha)) ?? []
        guard selectedCommitID == sha else { return }
        commitDiffs = diffs
        if !diffs.contains(where: { $0.path == selectedCommitFile }) {
            selectedCommitFile = diffs.first?.path
        }
    }

    // MARK: Dosya seçimi

    func isIncluded(_ file: FileChange) -> Bool {
        !excludedPaths.contains(file.path)
    }

    func setIncluded(_ included: Bool, for file: FileChange) {
        if included { excludedPaths.remove(file.path) } else { excludedPaths.insert(file.path) }
    }

    var allIncluded: Bool {
        get { excludedPaths.isEmpty }
        set { excludedPaths = newValue ? [] : Set(status.files.map(\.path)) }
    }

    // MARK: İşlemler

    private func perform(_ label: String, _ work: () async throws -> Void) async {
        guard !isBusy else { return }
        activity = label
        do {
            try await work()
        } catch {
            errorMessage = error.localizedDescription
        }
        activity = nil
        await refresh()
    }

    func commit() async {
        let files = includedFiles
        let message = summary.trimmingCharacters(in: .whitespaces)
        guard !files.isEmpty, !message.isEmpty else { return }
        await perform("Commit atılıyor…") {
            try await git.commit(files: files, summary: message, body: details)
            summary = ""
            details = ""
        }
    }

    func fetch() async {
        await perform("Fetch…") { try await git.fetch(credential: credential) }
    }

    func pull() async {
        await perform("Pull…") { try await git.pull(credential: credential) }
    }

    func push() async {
        guard let branch = status.branch else {
            errorMessage = "Dal seçili değil (detached HEAD). Push için bir dala geç."
            return
        }
        await perform("Push…") {
            try await git.push(branch: branch, hasUpstream: status.upstream != nil, credential: credential)
        }
    }

    func switchBranch(_ name: String) async {
        await perform("Dal değiştiriliyor…") { try await git.switchBranch(name) }
        await loadBranches()
        resetPullRequestForm()
    }

    func createBranch(_ name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        await perform("Dal oluşturuluyor…") { try await git.createBranch(trimmed) }
        await loadBranches()
        resetPullRequestForm()
    }

    func setAccount(_ accountID: UUID?) async {
        await app.setAccount(accountID, for: repositoryID)
        pullRequests = []
        await loadPullRequests()
    }

    // MARK: Pull request

    private func resetPullRequestForm() {
        prTitle = ""
        prBody = ""
        prDraft = false
    }

    func loadPullRequests() async {
        pullRequestNotice = nil
        if remote == nil { remote = await git.remote() }
        guard let remote else {
            pullRequestNotice = "Bu reponun origin adında bir uzak deposu yok."
            return
        }
        guard remote.isGitHub else {
            pullRequestNotice = "Pull request yalnızca github.com repolarında desteklenir."
            return
        }
        guard let token = app.token(for: repository?.accountID) else {
            pullRequestNotice = "Pull request'leri görmek için bu repoya bir hesap bağla."
            return
        }

        let api = GitHubAPI(token: token)
        do {
            pullRequests = try await api.pullRequests(owner: remote.owner, name: remote.name)
            if baseBranch.isEmpty {
                baseBranch = (try? await api.repository(owner: remote.owner, name: remote.name).defaultBranch) ?? "main"
            }
        } catch {
            pullRequestNotice = error.localizedDescription
        }
        if prTitle.isEmpty, existingPullRequest == nil, let latest = try? await git.log(limit: 1).first {
            prTitle = latest.subject
        }
    }

    /// Gerekirse önce push eder, sonra PR'ı açar. Açılan PR'ın adresini döner.
    func createPullRequest() async -> URL? {
        guard let branch = status.branch, let remote, let token = app.token(for: repository?.accountID) else { return nil }
        var created: GHPullRequest?
        await perform("Pull request açılıyor…") {
            if status.upstream == nil || status.ahead > 0 {
                try await git.push(branch: branch, hasUpstream: status.upstream != nil, credential: credential)
            }
            created = try await GitHubAPI(token: token).createPullRequest(
                owner: remote.owner,
                name: remote.name,
                title: prTitle.trimmingCharacters(in: .whitespaces),
                body: prBody,
                head: branch,
                base: baseBranch,
                draft: prDraft
            )
        }
        guard let created else { return nil }
        pullRequests.insert(created, at: 0)
        resetPullRequestForm()
        return URL(string: created.htmlURL)
    }
}
