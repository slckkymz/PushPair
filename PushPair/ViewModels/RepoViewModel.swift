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
    /// GitHub'da olup bu bilgisayarda henüz açılmamış branch'ler.
    var remoteOnlyBranches: [String] = []
    /// Commit edilmemiş değişiklik varken geçilmek istenen dal; kullanıcıya ne yapılacağı sorulur.
    var pendingBranchSwitch: String?
    /// Bu dalda daha önce bırakılmış (saklanmış) değişiklikler varsa stash adı.
    var stashedReference: String?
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
    /// Push ve pull sürerken push hattındaki noktaları hareket ettirmek için.
    var isPushing = false
    var isPulling = false
    var errorMessage: String?
    /// Repo klasörü diskte bulunamıyor (silinmiş, taşınmış ya da disk bağlı değil).
    var isMissing = false
    /// Yarım kalmış bir birleştirme var (çakışmalar çözülüp commit edilene kadar sürer).
    var isMerging = false
    /// Henüz push edilmemiş son commit; geri alınabilir.
    var undoableCommit: Commit?
    /// Birleştirilmediği için silinemeyen dal; kullanıcıya "yine de sil" sorulur.
    var forceDeleteCandidate: String?
    @ObservationIgnored private var lastFetch = Date.distantPast

    init(repositoryID: UUID, directory: URL, app: AppModel) {
        self.repositoryID = repositoryID
        self.git = GitService(directory: directory)
        self.app = app
    }

    // MARK: Türetilmiş değerler

    var repository: LocalRepository? { app.repository(id: repositoryID) }
    var account: Account? { app.account(id: repository?.accountID) }
    var isBusy: Bool { activity != nil }

    /// Bağlı hesabın kimliği. Hesap atanmamışsa nil döner (git'in kendi kimliği kullanılır);
    /// hesap atanmış ama token okunamıyorsa, yanlış hesapla işlem yapmamak için hata verir.
    private func credential() throws -> GitCredential? {
        guard let account else { return nil }
        guard let credential = app.credential(for: account.id) else {
            throw GitError(message: "@\(account.login) hesabının token'ı Keychain'den okunamadı. Hesaplar ekranından hesabı yeniden ekle.")
        }
        return credential
    }

    var includedFiles: [FileChange] {
        status.files.filter { !excludedPaths.contains($0.path) }
    }

    var conflictedFiles: [FileChange] {
        status.files.filter { $0.status == .conflicted }
    }

    var canCommit: Bool {
        !isBusy && !includedFiles.isEmpty && conflictedFiles.isEmpty
            && !summary.trimmingCharacters(in: .whitespaces).isEmpty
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
        guard !isMissing else { return }
        remote = await git.remote()
        await loadBranches()
        await loadStash()
    }

    /// Çalışma dizini durumunu yeniler; açık sekmeye göre geçmişi de günceller.
    func refresh() async {
        isMissing = !FileManager.default.fileExists(atPath: git.directory.path)
        guard !isMissing else { return }
        do {
            let newStatus = try await git.status()
            status = newStatus
            let paths = Set(newStatus.files.map(\.path))
            excludedPaths.formIntersection(paths)
            if let selectedPath, !paths.contains(selectedPath) { self.selectedPath = nil }
            if selectedPath == nil { selectedPath = newStatus.files.first?.path }
            isMerging = await git.isMerging()
            // Birleştirme commit'i tüm dosyaları içerir; dışarıda bırakılan dosya olamaz.
            if isMerging {
                excludedPaths = []
                if summary.isEmpty { summary = "Merge" }
            }
            await loadUndoableCommit()
            await loadDiff()
            if tab == .history { await loadHistory() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Son commit henüz push edilmediyse ve bir öncesi varsa geri alınabilir.
    private func loadUndoableCommit() async {
        guard !isMerging, status.upstream == nil || status.ahead > 0,
              let latest = try? await git.log(limit: 1).first,
              await git.hasParentCommit(),
              await git.unpushedCommits().contains(latest.sha)
        else {
            undoableCommit = nil
            return
        }
        undoableCommit = latest
    }

    /// Arka planda sessizce fetch eder; hata göstermez, başka bir işlem sürüyorsa bekler.
    func backgroundFetch(minimumInterval: TimeInterval) async {
        guard !isBusy, !isMissing, remote != nil,
              Date().timeIntervalSince(lastFetch) >= minimumInterval else { return }
        lastFetch = Date()
        guard let credential = try? credential() else { return }
        try? await git.fetch(credential: credential)
        await refreshStatusQuietly()
        await loadBranches()
    }

    /// Kenar çubuğundaki sayılar için yalnızca durumu yeniler; hata göstermez.
    func refreshStatusQuietly() async {
        guard FileManager.default.fileExists(atPath: git.directory.path),
              let newStatus = try? await git.status() else { return }
        status = newStatus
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

    func loadStash() async {
        guard let branch = status.branch else {
            stashedReference = nil
            return
        }
        stashedReference = await git.stashReference(message: GitService.stashMessage(for: branch))
    }

    func loadBranches() async {
        branches = (try? await git.branches()) ?? []
        let local = Set(branches)
        remoteOnlyBranches = await git.remoteBranches().filter { !local.contains($0) }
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
        await perform("Commit ediliyor…") {
            try await git.commit(files: files, summary: message, body: details)
            summary = ""
            details = ""
        }
    }

    func fetch() async {
        lastFetch = Date()
        await perform("Fetch…") { try await git.fetch(credential: try credential()) }
        await loadBranches()
    }

    // MARK: Geri alma

    func undoLastCommit() async {
        guard let commit = undoableCommit else { return }
        await perform("Commit geri alınıyor…") {
            try await git.undoLastCommit()
            if summary.isEmpty {
                summary = commit.subject
                details = commit.body
            }
        }
    }

    func discard(_ files: [FileChange]) async {
        guard !files.isEmpty else { return }
        await perform("Değişiklikler geri alınıyor…") { try await git.discard(files) }
    }

    // MARK: Birleştirme ve çakışmalar

    func merge(_ branch: String) async {
        await perform("Merge ediliyor…") { try await git.merge(branch) }
    }

    func abortMerge() async {
        await perform("Merge'den vazgeçiliyor…") { try await git.abortMerge() }
    }

    func resolveConflict(_ file: FileChange, takingOurs: Bool) async {
        await perform("Çakışma çözülüyor…") { try await git.resolveConflict(file.path, takingOurs: takingOurs) }
    }

    func resolveConflict(_ file: FileChange, content: String) async {
        await perform("Çakışma çözülüyor…") { try await git.resolveConflict(file.path, content: content) }
    }

    /// Çakışan dosyanın çalışma dizinindeki metni; okunamıyorsa (ikili dosya, silinmiş) nil.
    func conflictText(for file: FileChange) -> String? {
        try? String(contentsOf: git.directory.appendingPathComponent(file.path), encoding: .utf8)
    }

    // MARK: Dal yönetimi

    func renameCurrentBranch(to newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard let current = status.branch, !trimmed.isEmpty, trimmed != current else { return }
        await perform("Branch yeniden adlandırılıyor…") { try await git.renameBranch(current, to: trimmed) }
        await loadBranches()
        await loadStash()
    }

    func deleteBranch(_ name: String, force: Bool = false) async {
        guard !isBusy else { return }
        activity = "Branch siliniyor…"
        do {
            try await git.deleteBranch(name, force: force)
        } catch {
            let message = error.localizedDescription
            if !force, message.lowercased().contains("is not fully merged") {
                forceDeleteCandidate = name
            } else {
                errorMessage = message
            }
        }
        activity = nil
        await loadBranches()
    }

    func pull() async {
        isPulling = true
        await perform("Pull…") { try await git.pull(credential: try credential()) }
        isPulling = false
    }

    func push() async {
        guard let branch = status.branch else {
            errorMessage = "Şu an bir branch üzerinde değilsin. Push etmek için önce bir branch'e geç."
            return
        }
        isPushing = true
        await perform("Push…") {
            try await git.push(branch: branch, hasUpstream: status.upstream != nil, credential: try credential())
        }
        isPushing = false
    }

    enum ChangeHandling {
        /// Değişiklikleri bulunulan dalda sakla.
        case leave
        /// Değişiklikleri yeni dala taşı.
        case bring
    }

    /// Commit edilmemiş değişiklik yoksa doğrudan geçer; varsa önce ne yapılacağını sordurur.
    func requestBranchSwitch(_ name: String) async {
        await refresh()
        if status.files.isEmpty {
            await switchBranch(name, changes: .bring)
        } else {
            pendingBranchSwitch = name
        }
    }

    func switchBranch(_ name: String, changes: ChangeHandling) async {
        let current = status.branch ?? "HEAD"
        await perform("Branch değiştiriliyor…") {
            switch changes {
            case .leave:
                if !status.files.isEmpty {
                    try await git.stashChanges(message: GitService.stashMessage(for: current))
                }
                try await git.switchBranch(name)
            case .bring:
                try await bringChanges(to: name)
            }
        }
        await loadBranches()
        await loadStash()
        resetPullRequestForm()
    }

    /// Önce düz geçişi dener; değişiklikler engel oluyorsa saklayıp geçer ve yeni dalda geri açar.
    private func bringChanges(to name: String) async throws {
        do {
            try await git.switchBranch(name)
            return
        } catch {
            guard error.localizedDescription.lowercased().contains("would be overwritten") else { throw error }
        }
        let message = "PushPair taşıma: \(name)"
        try await git.stashChanges(message: message)
        do {
            try await git.switchBranch(name)
        } catch {
            if let reference = await git.stashReference(message: message) { try? await git.popStash(reference) }
            throw error
        }
        guard let reference = await git.stashReference(message: message) else { return }
        do {
            try await git.popStash(reference)
        } catch {
            throw GitError(message: "Değişikliklerin \(name) branch'ine taşındı ama bazı dosyalarda çakışma çıktı. Listede \"Çakışma\" yazan dosyaları seçip hangi değişikliğin kalacağına karar ver. Değişikliklerinin bir kopyası ayrıca saklanıyor.")
        }
    }

    /// Bu dalda daha önce bırakılan değişiklikleri geri açar.
    func restoreStash() async {
        guard let reference = stashedReference else { return }
        await perform("Değişiklikler geri getiriliyor…") { try await git.popStash(reference) }
        await loadStash()
    }

    func createBranch(_ name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        await perform("Branch oluşturuluyor…") { try await git.createBranch(trimmed) }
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
            pullRequestNotice = "Bu repo GitHub'a bağlı değil (origin tanımlı değil)."
            return
        }
        guard remote.isGitHub else {
            pullRequestNotice = "Pull request yalnızca GitHub'daki repolarda açılabilir."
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
                try await git.push(branch: branch, hasUpstream: status.upstream != nil, credential: try credential())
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
