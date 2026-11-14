import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 248, max: 340)
        } detail: {
            if let repository = app.selectedRepository {
                RepoDetailView(model: app.viewModel(for: repository))
                    .id(repository.id)
            } else {
                ContentUnavailableView {
                    Label("Repo seçili değil", systemImage: "folder")
                } description: {
                    Text(app.accounts.isEmpty
                        ? "Önce bir GitHub hesabı ekle, sonra repo klonla ya da yerel bir klasör seç."
                        : "Kenar çubuğundan bir repo seç ya da yeni bir repo ekle.")
                } actions: {
                    if app.accounts.isEmpty {
                        SettingsLink { Text("Hesap ekle") }
                    } else {
                        Button("Repo ekle veya klonla") { app.isAddingRepository = true }
                    }
                }
            }
        }
        .sheet(isPresented: $app.isAddingRepository) {
            AddRepoSheet()
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        let unassigned = app.repositories(for: nil)

        List(selection: $app.selectedRepoID) {
            ForEach(app.accounts) { account in
                Section {
                    ForEach(app.repositories(for: account.id)) { repository in
                        RepoRow(repository: repository)
                    }
                } header: {
                    HStack(spacing: 6) {
                        AccountMark(colorIndex: account.colorIndex, size: 8)
                        Text(account.label)
                        Spacer()
                        Text("@\(account.login)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }
                }
            }

            if !unassigned.isEmpty {
                Section("Hesap atanmamış") {
                    ForEach(unassigned) { repository in
                        RepoRow(repository: repository)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 20)
                    .accessibilityHidden(true)
                Text("PushPair")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                Button {
                    app.isAddingRepository = true
                } label: {
                    Label("Repo ekle veya klonla", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)

                SettingsLink {
                    Text("Hesapları yönet")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.link)
            }
            .padding(12)
        }
    }
}

private struct RepoRow: View {
    @Environment(AppModel.self) private var app
    let repository: LocalRepository

    var body: some View {
        Label(repository.name, systemImage: "folder")
            .tag(repository.id)
            .help(repository.path)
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
}
