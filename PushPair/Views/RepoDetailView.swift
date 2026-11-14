import SwiftUI

struct RepoDetailView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: RepoViewModel

    @State private var isCreatingBranch = false
    @State private var newBranchName = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.account == nil {
                unassignedBanner
                Divider()
            }
            switch model.tab {
            case .changes: ChangesView(model: model)
            case .history: HistoryView(model: model)
            case .pullRequests: PullRequestsView(model: model)
            }
        }
        .navigationTitle(model.repository?.name ?? "")
        .navigationSubtitle(model.status.branch ?? "Dal yok")
        .toolbar { toolbarContent }
        .task { await model.refreshAll() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
        .alert("İşlem tamamlanamadı", isPresented: errorBinding) {
            Button("Tamam", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("Yeni dal", isPresented: $isCreatingBranch) {
            TextField("Dal adı", text: $newBranchName)
            Button("Oluştur") {
                let name = newBranchName
                newBranchName = ""
                Task { await model.createBranch(name) }
            }
            Button("Vazgeç", role: .cancel) { newBranchName = "" }
        } message: {
            Text("Dal, şu anki \(model.status.branch ?? "HEAD") üzerinden oluşturulur.")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }

    // MARK: Üst şerit

    private var header: some View {
        HStack(spacing: 12) {
            Picker("Görünüm", selection: $model.tab) {
                ForEach(RepoTab.allCases) { tab in
                    Text(title(for: tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Spacer()

            if let activity = model.activity {
                ProgressView().controlSize(.small)
                Text(activity).foregroundStyle(.secondary)
            }

            if let account = model.account {
                accountMenu {
                    HStack(spacing: 6) {
                        AccountMark(colorIndex: account.colorIndex)
                        Text(account.label).fontWeight(.medium)
                    }
                }
                .help("Bu repo @\(account.login) hesabına bağlı")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func title(for tab: RepoTab) -> String {
        switch tab {
        case .changes where !model.status.files.isEmpty:
            "\(tab.title) (\(model.status.files.count))"
        case .pullRequests where !model.pullRequests.isEmpty:
            "\(tab.title) (\(model.pullRequests.count))"
        default:
            tab.title
        }
    }

    private var unassignedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(app.accounts.isEmpty
                ? "Bu repoya hesap atanmamış. Push ve pull sistemdeki varsayılan kimlikle çalışır."
                : "Bu repoya hesap atanmamış. Hangi hesapla çalışacağını seç.")
            Spacer()
            if app.accounts.isEmpty {
                SettingsLink { Text("Hesap ekle") }
            } else {
                accountMenu { Text("Hesap seç") }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.12))
    }

    private func accountMenu(@ViewBuilder label: () -> some View) -> some View {
        Menu {
            ForEach(app.accounts) { account in
                Button {
                    Task { await model.setAccount(account.id) }
                } label: {
                    Text(model.account?.id == account.id ? "✓ \(account.label) (@\(account.login))" : "\(account.label) (@\(account.login))")
                }
            }
            if model.account != nil {
                Divider()
                Button("Hesap atama") { Task { await model.setAccount(nil) } }
            }
        } label: {
            label()
        }
        .menuStyle(.button)
        .fixedSize()
    }

    // MARK: Araç çubuğu

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                ForEach(model.branches, id: \.self) { branch in
                    Button {
                        Task { await model.switchBranch(branch) }
                    } label: {
                        Text(branch == model.status.branch ? "✓ \(branch)" : branch)
                    }
                    .disabled(branch == model.status.branch)
                }
                Divider()
                Button("Yeni dal…") { isCreatingBranch = true }
            } label: {
                Label(model.status.branch ?? "Dal yok", systemImage: "arrow.triangle.branch")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(model.isBusy)
            .help("Dal değiştir")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                Task { await model.fetch() }
            } label: {
                Label("Fetch", systemImage: "arrow.triangle.2.circlepath")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(model.isBusy)
            .help("Uzak depodaki değişiklikleri kontrol et")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                Task { await model.pull() }
            } label: {
                Label(model.status.behind > 0 ? "Pull \(model.status.behind)" : "Pull", systemImage: "arrow.down")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(model.isBusy || model.status.upstream == nil)
            .help("Uzak depodaki commit'leri al")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                Task { await model.push() }
            } label: {
                Label(pushTitle, systemImage: "arrow.up")
                    .labelStyle(.titleAndIcon)
            }
            .disabled(model.isBusy || model.status.branch == nil)
            .help(model.status.upstream == nil ? "Dalı uzak depoya yayınla" : "Yerel commit'leri gönder")
        }
    }

    private var pushTitle: String {
        if model.status.upstream == nil { return "Yayınla" }
        return model.status.ahead > 0 ? "Push \(model.status.ahead)" : "Push"
    }
}
