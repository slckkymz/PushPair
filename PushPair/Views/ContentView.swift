import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        HStack(spacing: 0) {
            // Üstteki boşluk pencere düğmelerine (kapat, küçült, büyüt) yer bırakır.
            SidebarView(topInset: 40)
                .frame(width: 236)

            Group {
                if let repository = app.selectedRepository {
                    RepoDetailView(model: app.viewModel(for: repository))
                        .id(repository.id)
                        .transition(.opacity)
                } else {
                    ContentUnavailableView {
                        Label("Repo seçili değil", systemImage: "folder")
                    } description: {
                        Text(app.accounts.isEmpty
                            ? "Önce bir GitHub hesabı ekle, sonra repo klonla ya da yerel bir klasör seç."
                            : "Soldan bir repo seç ya da yeni bir repo ekle.")
                    } actions: {
                        if app.accounts.isEmpty {
                            SettingsLink { Text("Hesap ekle") }
                        } else {
                            Button("Repo ekle veya klonla") { app.isAddingRepository = true }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
        }
        .ignoresSafeArea(.container, edges: .top)
        .animation(.easeOut(duration: 0.22), value: app.selectedRepoID)
        .sheet(isPresented: $app.isAddingRepository) {
            AddRepoSheet()
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var app
    var topInset: CGFloat = 14

    var body: some View {
        let unassigned = app.repositories(for: nil)

        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 22)
                    .accessibilityHidden(true)
                Text("PushPair")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(-0.3)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, topInset)
            .padding(.bottom, 16)

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(app.accounts) { account in
                        AccountDeck(account: account, repositories: app.repositories(for: account.id))
                    }
                    if !unassigned.isEmpty {
                        AccountDeck(account: nil, repositories: unassigned)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }

            HStack(spacing: 6) {
                Button {
                    app.isAddingRepository = true
                } label: {
                    Text("Repo ekle").frame(maxWidth: .infinity)
                }
                .buttonStyle(LaneButtonStyle(prominent: false, height: 32))
                .help("Repo ekle veya klonla (⌘O)")

                SettingsLink {
                    Text("Hesaplar")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(12)
        }
        .background(Theme.sidebar)
    }
}

/// Bir hesabın başlığı ve o hesaba bağlı repolar. Seçili repo bu hesaptaysa zemini belirginleşir.
private struct AccountDeck: View {
    @Environment(AppModel.self) private var app
    let account: Account?
    let repositories: [LocalRepository]

    private var isActive: Bool {
        repositories.contains { $0.id == app.selectedRepoID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if let account {
                    AccountBadge(account: account, size: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(account.label)
                            .font(.system(size: 13, weight: .semibold))
                        if account.label != account.login {
                            Text("@\(account.login)")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .lineLimit(1)
                } else {
                    Text("Hesap atanmamış")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if repositories.isEmpty {
                Text("Henüz repo yok")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            ForEach(repositories) { repository in
                RepoRow(repository: repository, lane: Theme.lane(account?.colorIndex))
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(isActive ? Theme.deck : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct RepoRow: View {
    @Environment(AppModel.self) private var app
    let repository: LocalRepository
    let lane: Lane

    @State private var isHovered = false

    var body: some View {
        let model = app.viewModel(for: repository)
        let isSelected = app.selectedRepoID == repository.id

        Button {
            app.selectedRepoID = repository.id
        } label: {
            HStack(spacing: 8) {
                Text(repository.name)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(summary(for: model))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(isSelected ? lane.text : Theme.textSecondary)
                    .contentTransition(.numericText())
            }
            .foregroundStyle(isSelected ? lane.text : Color.primary)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(height: 32)
            .background(
                isSelected ? lane.soft : (isHovered ? Theme.raised.opacity(0.6) : .clear),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(repository.path)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: repository.id) { await model.refreshStatusQuietly() }
        .contextMenu {
            Menu("Hesap") {
                ForEach(app.accounts) { account in
                    Button {
                        Task { await app.setAccount(account.id, for: repository.id) }
                    } label: {
                        Text(repository.accountID == account.id ? "✓ \(account.label)" : account.label)
                    }
                }
                Divider()
                Button("Hesap atama") {
                    Task { await app.setAccount(nil, for: repository.id) }
                }
            }
            Button("Finder'da göster") {
                NSWorkspace.shared.activateFileViewerSelecting([repository.url])
            }
            Divider()
            Button("Listeden kaldır", role: .destructive) {
                app.removeRepository(repository)
            }
        }
    }

    /// Değişen dosya sayısı ve gönderilmeyi bekleyen commit sayısı, ör. "5 ↑2".
    private func summary(for model: RepoViewModel) -> String {
        var parts: [String] = []
        if !model.status.files.isEmpty { parts.append("\(model.status.files.count)") }
        if model.status.ahead > 0 { parts.append("↑\(model.status.ahead)") }
        if model.status.behind > 0 { parts.append("↓\(model.status.behind)") }
        return parts.joined(separator: " ")
    }
}
