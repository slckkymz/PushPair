import AppKit
import SwiftUI

/// Repo ekleme penceresi: hesabı seç, repoyu ara ya da adres yapıştır, klonla.
/// Bilgisayardaki bir klasör, üstteki düğmeyle doğrudan eklenir.
struct AddRepoSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cloneBaseDirectory") private var baseDirectory = NSHomeDirectory() + "/Developer"

    @State private var accountID: UUID?
    @State private var repositories: [GHRepo] = []
    @State private var isLoading = false
    @State private var query = ""
    @State private var selectedRepoID: GHRepo.ID?
    @State private var working: String?
    @State private var errorMessage: String?
    @FocusState private var isSearchFocused: Bool

    private var selectedAccount: Account? { app.account(id: accountID) }
    private var lane: Lane { Theme.lane(selectedAccount?.colorIndex) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Repo ekle")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Button("Bilgisayarımdan ekle…") { addLocalFolder() }
                    .buttonStyle(LaneButtonStyle(prominent: false, height: 30))
                    .disabled(working != nil)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            VStack(alignment: .leading, spacing: 12) {
                accountChips

                TextField("Repo ara ya da repo adresini yapıştır", text: $query)
                    .focused($isSearchFocused)
                    .fieldChrome()

                results
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity, alignment: .top)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.deletionText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }

            footer
        }
        .frame(width: 620, height: 600)
        .background(Theme.ground)
        .environment(\.lane, lane)
        .tint(lane.fill)
        .animation(.easeOut(duration: 0.2), value: accountID)
        .onAppear {
            if accountID == nil { accountID = app.accounts.first?.id }
            isSearchFocused = true
        }
        .task(id: accountID) { await loadRepositories() }
    }

    // MARK: Hesap

    @ViewBuilder
    private var accountChips: some View {
        if app.accounts.isEmpty {
            HStack(spacing: 8) {
                Text("Klonlamak için önce bir hesap ekle.")
                    .foregroundStyle(Theme.textSecondary)
                SettingsLink { Text("Hesap ekle") }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(app.accounts) { account in
                    let isSelected = account.id == accountID
                    let chipLane = Theme.lane(account.colorIndex)
                    Button {
                        accountID = account.id
                    } label: {
                        HStack(spacing: 8) {
                            AccountBadge(account: account, size: 20)
                            Text(account.label)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? chipLane.text : Color.primary)
                        }
                        .padding(.leading, 8)
                        .padding(.trailing, 12)
                        .frame(height: 36)
                        .background(isSelected ? chipLane.soft : Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .help("@\(account.login) hesabının repoları")
                }
                Spacer()
            }
        }
    }

    // MARK: Sonuçlar

    /// Arama kutusuna yapıştırılan klon adresi (https://… ya da git@…).
    private var pastedRemote: RemoteInfo? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("://") || trimmed.hasPrefix("git@") else { return nil }
        return GitParsers.parseRemote(trimmed)
    }

    private var filteredRepositories: [GHRepo] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return repositories }
        return repositories.filter { $0.fullName.localizedCaseInsensitiveContains(trimmed) }
    }

    private var listedNames: Set<String> {
        Set(app.repositories.map { $0.name.lowercased() })
    }

    private var results: some View {
        Group {
            if let pastedRemote {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(pastedRemote.owner)/\(pastedRemote.name)")
                        .font(.system(size: 14, weight: .semibold))
                    Text(pastedRemote.isSSH
                        ? "SSH adresi: hangi hesabın kullanılacağını SSH ayarların belirler."
                        : "Bu repo \(selectedAccount.map { "@\($0.login) hesabıyla" } ?? "varsayılan git hesabıyla") klonlanacak.")
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if isLoading {
                ProgressView("Repolar yükleniyor…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if selectedAccount == nil {
                message("Repoları görmek için bir hesap seç.")
            } else if filteredRepositories.isEmpty {
                message(query.isEmpty ? "Bu hesapta repo bulunamadı." : "“\(query)” adında bir repo bulunamadı.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredRepositories) { repo in
                            RepoResultRow(
                                repo: repo,
                                isSelected: repo.id == selectedRepoID,
                                isListed: listedNames.contains(repo.name.lowercased())
                            ) {
                                selectedRepoID = repo.id
                            }
                        }
                    }
                    .padding(6)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    // MARK: Alt şerit

    private var selectedRepo: GHRepo? {
        repositories.first { $0.id == selectedRepoID }
    }

    private var destination: URL? {
        let name = pastedRemote?.name ?? selectedRepo?.name
        return name.map { URL(fileURLWithPath: baseDirectory).appendingPathComponent($0) }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("İndirileceği klasör")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Text(((destination?.path ?? baseDirectory) as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Button("Değiştir") {
                if let url = chooseFolder(startingAt: URL(fileURLWithPath: baseDirectory)) { baseDirectory = url.path }
            }
            .buttonStyle(.plain)
            .foregroundStyle(lane.text)

            Spacer(minLength: 12)

            if let working {
                ProgressView().controlSize(.small)
                Text(working).foregroundStyle(Theme.textSecondary)
            }
            Button("Vazgeç", role: .cancel) { dismiss() }
                .buttonStyle(.quiet)
                .keyboardShortcut(.cancelAction)
            Button("Klonla") { clone() }
                .buttonStyle(.lane)
                .keyboardShortcut(.defaultAction)
                .disabled(working != nil || destination == nil)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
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

    // MARK: İşlemler

    private func clone() {
        guard let destination else { return }
        let url = pastedRemote != nil ? query.trimmingCharacters(in: .whitespaces) : selectedRepo?.cloneURL ?? ""
        let account = accountID
        run("Klonlanıyor…") {
            if FileManager.default.fileExists(atPath: destination.path) {
                throw GitError(message: "\(destination.path) klasörü zaten var. Başka bir klasör seç ya da bu klasörü \"Bilgisayarımdan ekle\" ile ekle.")
            }
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try await GitService.clone(url, to: destination, credential: app.credential(for: account))
            await app.addRepository(at: destination, accountID: account)
        }
    }

    /// Klasörü seçtirir ve listeye ekler; hesap, remote sahibine göre kendiliğinden atanır.
    private func addLocalFolder() {
        guard let folder = chooseFolder(startingAt: nil) else { return }
        run("Klasör kontrol ediliyor…") {
            guard let root = await GitService.repositoryRoot(for: folder) else {
                throw GitError(message: "Bu klasör bir git reposu değil.")
            }
            await app.addRepository(at: root, accountID: nil)
        }
    }

    private func run(_ label: String, _ work: @escaping () async throws -> Void) {
        errorMessage = nil
        working = label
        Task {
            do {
                try await work()
                working = nil
                dismiss()
            } catch {
                working = nil
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct RepoResultRow: View {
    let repo: GHRepo
    let isSelected: Bool
    let isListed: Bool
    let select: () -> Void

    @Environment(\.lane) private var lane
    @State private var isHovered = false

    private var owner: String {
        repo.fullName.split(separator: "/").first.map(String.init) ?? ""
    }

    var body: some View {
        Button(action: select) {
            HStack(spacing: 8) {
                Text(repo.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? lane.text : Color.primary)
                Text(owner)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 8)
                if isListed {
                    Text("Zaten ekli")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                } else if !repo.isPrivate {
                    Text("Herkese açık")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                isSelected ? lane.soft : (isHovered ? Theme.raised.opacity(0.6) : .clear),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(isListed && !isSelected ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(repo.description ?? repo.fullName)
    }
}
