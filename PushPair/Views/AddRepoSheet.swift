import AppKit
import SwiftUI

struct AddRepoSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case github = "GitHub'dan klonla"
        case url = "URL ile"
        case local = "Yerel klasör"

        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cloneBaseDirectory") private var baseDirectory = NSHomeDirectory() + "/Developer"

    @State private var mode: Mode = .github
    @State private var accountID: UUID?
    @State private var repositories: [GHRepo] = []
    @State private var isLoading = false
    @State private var query = ""
    @State private var selectedRepoID: GHRepo.ID?
    @State private var cloneURL = ""
    @State private var localFolder: URL?
    @State private var working: String?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Repo ekle").font(.headline)
                Spacer()
                Picker("Yöntem", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                accountPicker
                switch mode {
                case .github: githubList
                case .url: urlForm
                case .local: localForm
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.deletionText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)

            Divider()
            footer
        }
        .frame(width: 880, height: 620)
        .onAppear { if accountID == nil { accountID = app.accounts.first?.id } }
        .task(id: accountID) { await loadRepositories() }
    }

    // MARK: Hesap

    private var accountPicker: some View {
        HStack(spacing: 10) {
            Text("Hesap").foregroundStyle(.secondary)
            if app.accounts.isEmpty {
                Text("Henüz hesap yok.")
                SettingsLink { Text("Hesap ekle") }
            } else {
                ForEach(app.accounts) { account in
                    Toggle(isOn: Binding(
                        get: { accountID == account.id },
                        set: { accountID = $0 ? account.id : (mode == .github ? account.id : nil) }
                    )) {
                        HStack(spacing: 6) {
                            AccountMark(colorIndex: account.colorIndex)
                            Text(account.label)
                        }
                    }
                    .toggleStyle(.button)
                    .controlSize(.large)
                }
            }
            Spacer()
            if mode == .github {
                TextField("Repo ara", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
            }
        }
    }

    private var selectedAccount: Account? { app.account(id: accountID) }

    // MARK: GitHub listesi

    private var filteredRepositories: [GHRepo] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return repositories }
        return repositories.filter { $0.fullName.localizedCaseInsensitiveContains(trimmed) }
    }

    private var clonedNames: Set<String> {
        Set(app.repositories.map { $0.name.lowercased() })
    }

    @ViewBuilder
    private var githubList: some View {
        if isLoading {
            ProgressView("Repolar alınıyor…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if selectedAccount == nil {
            ContentUnavailableView("Önce bir hesap seç", systemImage: "person.crop.circle")
        } else if filteredRepositories.isEmpty {
            ContentUnavailableView("Repo bulunamadı", systemImage: "magnifyingglass")
        } else {
            List(filteredRepositories, selection: $selectedRepoID) { repo in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(repo.fullName).fontWeight(.semibold)
                        if let description = repo.description, !description.isEmpty {
                            Text(description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if clonedNames.contains(repo.name.lowercased()) {
                        Text("Listede var").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(repo.isPrivate ? "Özel" : "Herkese açık")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .overlay(Capsule().stroke(.separator))
                }
                .padding(.vertical, 3)
                .tag(repo.id)
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
        }
    }

    private func loadRepositories() async {
        repositories = []
        selectedRepoID = nil
        guard let token = app.token(for: accountID) else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await GitHubAPI(token: token).repositories()
            guard !Task.isCancelled else { return }
            repositories = loaded
            errorMessage = nil
        } catch is CancellationError {
            // Hesap değişti; yeni istek zaten başladı.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: URL ve yerel klasör

    private var urlForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Repo adresi").fontWeight(.medium)
            TextField("https://github.com/sahip/repo.git", text: $cloneURL)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            Text("HTTPS adreslerinde seçili hesabın token'ı kullanılır. SSH adreslerinde kimliği SSH ayarların belirler.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var localForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Bilgisayarındaki repo").fontWeight(.medium)
            HStack {
                Text(localFolder?.path ?? "Klasör seçilmedi")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(localFolder == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer()
                Button("Klasör seç…") {
                    if let url = chooseFolder(startingAt: nil) { localFolder = url }
                }
            }
            Text("Hesap seçmezsen, remote sahibi bir hesabınla eşleşiyorsa o hesap atanır.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Alt şerit

    private var destination: URL? {
        let name: String?
        switch mode {
        case .github:
            name = repositories.first { $0.id == selectedRepoID }?.name
        case .url:
            name = GitParsers.parseRemote(cloneURL)?.name
        case .local:
            name = nil
        }
        return name.map { URL(fileURLWithPath: baseDirectory).appendingPathComponent($0) }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if mode != .local {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Yerel konum").font(.caption).foregroundStyle(.secondary)
                    Text(destination?.path ?? baseDirectory)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Button("Seç…") {
                    if let url = chooseFolder(startingAt: URL(fileURLWithPath: baseDirectory)) { baseDirectory = url.path }
                }
            }
            Spacer()
            if let working {
                ProgressView().controlSize(.small)
                Text(working).foregroundStyle(.secondary)
            }
            Button("Vazgeç", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(actionTitle) { submit() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
        }
        .padding(16)
    }

    private var actionTitle: String {
        if mode == .local { return "Listeye ekle" }
        return selectedAccount.map { "\($0.label) hesabıyla klonla" } ?? "Klonla"
    }

    private var canSubmit: Bool {
        guard working == nil else { return false }
        switch mode {
        case .github: return selectedRepoID != nil && destination != nil
        case .url: return destination != nil
        case .local: return localFolder != nil
        }
    }

    private func chooseFolder(startingAt directory: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func submit() {
        errorMessage = nil
        let account = accountID
        Task {
            do {
                switch mode {
                case .local:
                    guard let localFolder else { return }
                    working = "Klasör kontrol ediliyor…"
                    guard let root = await GitService.repositoryRoot(for: localFolder) else {
                        throw GitError(message: "Bu klasör bir git reposu değil.")
                    }
                    await app.addRepository(at: root, accountID: account)
                case .github, .url:
                    guard let destination else { return }
                    let url = mode == .github
                        ? repositories.first { $0.id == selectedRepoID }?.cloneURL ?? ""
                        : cloneURL.trimmingCharacters(in: .whitespaces)
                    if FileManager.default.fileExists(atPath: destination.path) {
                        throw GitError(message: "\(destination.path) zaten var. Başka bir konum seç ya da klasörü \"Yerel klasör\" ile ekle.")
                    }
                    working = "Klonlanıyor…"
                    try FileManager.default.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try await GitService.clone(url, to: destination, credential: app.credential(for: account))
                    await app.addRepository(at: destination, accountID: account)
                }
                working = nil
                dismiss()
            } catch {
                working = nil
                errorMessage = error.localizedDescription
            }
        }
    }
}
