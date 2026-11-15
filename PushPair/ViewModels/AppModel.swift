import Foundation
import Observation

/// Hesapları, repoları ve hangi reponun hangi hesaba bağlı olduğunu tutar.
@MainActor
@Observable
final class AppModel {
    private struct PersistedState: Codable {
        var accounts: [Account] = []
        var repositories: [LocalRepository] = []
    }

    private(set) var accounts: [Account] = []
    private(set) var repositories: [LocalRepository] = []
    var selectedRepoID: UUID?
    var isAddingRepository = false

    @ObservationIgnored private var viewModels: [UUID: RepoViewModel] = [:]
    @ObservationIgnored private var tokenCache: [UUID: String] = [:]

    init() {
        load()
        selectedRepoID = repositories.first?.id
    }

    // MARK: Sorgular

    var selectedRepository: LocalRepository? {
        repositories.first { $0.id == selectedRepoID }
    }

    func repository(id: UUID) -> LocalRepository? {
        repositories.first { $0.id == id }
    }

    func account(id: UUID?) -> Account? {
        guard let id else { return nil }
        return accounts.first { $0.id == id }
    }

    func repositories(for accountID: UUID?) -> [LocalRepository] {
        repositories
            .filter { repo in
                if let accountID { return repo.accountID == accountID }
                return account(id: repo.accountID) == nil
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func viewModel(for repository: LocalRepository) -> RepoViewModel {
        if let existing = viewModels[repository.id] { return existing }
        let model = RepoViewModel(repositoryID: repository.id, directory: repository.url, app: self)
        viewModels[repository.id] = model
        return model
    }

    // MARK: Token

    func token(for accountID: UUID?) -> String? {
        guard let accountID else { return nil }
        if let cached = tokenCache[accountID] { return cached }
        let token = KeychainStore.read(account: accountID.uuidString)
        tokenCache[accountID] = token
        return token
    }

    func credential(for accountID: UUID?) -> GitCredential? {
        guard let account = account(id: accountID), let token = token(for: accountID) else { return nil }
        return GitCredential(username: account.login, token: token)
    }

    // MARK: Hesaplar

    /// Token'ı doğrular, kullanıcı bilgisini alır ve hesabı ekler. Aynı kullanıcı zaten varsa token'ını günceller.
    @discardableResult
    func addAccount(token: String, source: Account.Source) async throws -> Account {
        let api = GitHubAPI(token: token)
        let user = try await api.user()
        let email = await api.primaryEmail() ?? "\(user.id)+\(user.login)@users.noreply.github.com"

        if let index = accounts.firstIndex(where: { $0.login.caseInsensitiveCompare(user.login) == .orderedSame }) {
            let id = accounts[index].id
            try KeychainStore.save(token, account: id.uuidString)
            tokenCache[id] = token
            accounts[index].source = source
            save()
            return accounts[index]
        }

        let account = Account(
            id: UUID(),
            label: user.login,
            login: user.login,
            name: user.name?.isEmpty == false ? user.name! : user.login,
            email: email,
            colorIndex: nextColorIndex(),
            source: source
        )
        try KeychainStore.save(token, account: account.id.uuidString)
        tokenCache[account.id] = token
        accounts.append(account)
        save()
        return account
    }

    func updateAccount(_ account: Account) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        let identityChanged = accounts[index].name != account.name || accounts[index].email != account.email
        accounts[index] = account
        save()
        if identityChanged {
            let linked = repositories.filter { $0.accountID == account.id }
            Task { for repo in linked { await writeIdentity(for: repo) } }
        }
    }

    func removeAccount(_ account: Account) {
        KeychainStore.delete(account: account.id.uuidString)
        tokenCache[account.id] = nil
        accounts.removeAll { $0.id == account.id }
        for index in repositories.indices where repositories[index].accountID == account.id {
            repositories[index].accountID = nil
        }
        save()
    }

    private func nextColorIndex() -> Int {
        let used = Set(accounts.map(\.colorIndex))
        return (0..<Theme.lanes.count).first { !used.contains($0) } ?? accounts.count
    }

    // MARK: Repolar

    /// Klasörü repo listesine ekler. Hesap verilmezse remote sahibine göre tahmin edilir.
    @discardableResult
    func addRepository(at url: URL, accountID: UUID?) async -> LocalRepository {
        let path = url.standardizedFileURL.path
        if let existing = repositories.first(where: { $0.path == path }) {
            selectedRepoID = existing.id
            if let accountID, existing.accountID != accountID { await setAccount(accountID, for: existing.id) }
            return existing
        }

        var resolved = accountID
        if resolved == nil, let remote = await GitService(directory: url).remote() {
            resolved = await matchAccount(for: remote)
        }

        let repository = LocalRepository(id: UUID(), path: path, accountID: resolved)
        repositories.append(repository)
        save()
        selectedRepoID = repository.id
        await writeIdentity(for: repository)
        return repository
    }

    /// Reponun hangi hesaba ait olduğunu bulur. Sahibi hesaplardan biriyse doğrudan o seçilir;
    /// sahibi bir kuruluşsa (ör. şirket organizasyonu) repoya hangi hesabın erişebildiğine bakılır.
    private func matchAccount(for remote: RemoteInfo) async -> UUID? {
        if let owner = accounts.first(where: { $0.login.caseInsensitiveCompare(remote.owner) == .orderedSame }) {
            return owner.id
        }
        guard remote.isGitHub else { return nil }

        var access: [AccountAccess] = []
        for account in accounts {
            guard let token = token(for: account.id),
                  let repo = try? await GitHubAPI(token: token).repository(owner: remote.owner, name: remote.name)
            else { continue }
            access.append(AccountAccess(accountID: account.id, canPush: repo.permissions?.push ?? false))
        }
        return Self.pickAccount(from: access)
    }

    struct AccountAccess: Equatable {
        let accountID: UUID
        let canPush: Bool
    }

    /// Repoya erişebilen hesaplardan birini seçer: tek hesap erişebiliyorsa o,
    /// birden fazlası erişebiliyorsa yazma yetkisi olan tek hesap. Belirsizse seçim kullanıcıya kalır.
    static func pickAccount(from access: [AccountAccess]) -> UUID? {
        if access.count == 1 { return access[0].accountID }
        let writers = access.filter(\.canPush)
        return writers.count == 1 ? writers[0].accountID : nil
    }

    func setAccount(_ accountID: UUID?, for repositoryID: UUID) async {
        guard let index = repositories.firstIndex(where: { $0.id == repositoryID }) else { return }
        repositories[index].accountID = accountID
        save()
        await writeIdentity(for: repositories[index])
    }

    func removeRepository(_ repository: LocalRepository) {
        repositories.removeAll { $0.id == repository.id }
        viewModels[repository.id] = nil
        if selectedRepoID == repository.id { selectedRepoID = repositories.first?.id }
        save()
    }

    /// Bağlı hesabın adını ve e-postasını reponun yerel git ayarına yazar.
    private func writeIdentity(for repository: LocalRepository) async {
        guard let account = account(id: repository.accountID) else { return }
        try? await GitService(directory: repository.url).setIdentity(name: account.name, email: account.email)
    }

    // MARK: Kalıcılık

    private var stateURL: URL? {
        try? AppPaths.supportDirectory().appendingPathComponent("state.json")
    }

    private func load() {
        guard let stateURL, let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data)
        else { return }
        accounts = state.accounts
        repositories = state.repositories
    }

    private func save() {
        guard let stateURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let state = PersistedState(accounts: accounts, repositories: repositories)
        try? encoder.encode(state).write(to: stateURL, options: .atomic)
    }
}
