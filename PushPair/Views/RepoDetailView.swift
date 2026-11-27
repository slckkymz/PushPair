import SwiftUI

struct RepoDetailView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: RepoViewModel

    @State private var isCreatingBranch = false
    @State private var newBranchName = ""
    @State private var isRenamingBranch = false
    @State private var renamedBranchName = ""
    @State private var branchToDelete: String?
    @Namespace private var tabSpace
    @AppStorage("sidebarHidden") private var isSidebarHidden = false

    private var lane: Lane { Theme.lane(model.account?.colorIndex) }

    var body: some View {
        VStack(spacing: 0) {
            header

            PushTrack(model: model)
                .padding(.horizontal, 20)

            tabs

            Rectangle().fill(Theme.line).frame(height: 1)

            if model.account == nil {
                unassignedBanner
            }

            Group {
                if model.isMissing {
                    ContentUnavailableView {
                        Label("Klasör bulunamadı", systemImage: "folder.badge.questionmark")
                    } description: {
                        Text("\(model.git.directory.path) şu an açılamıyor. Disk takılı değilse takıp tekrar dene.")
                    } actions: {
                        Button("Tekrar dene") { Task { await model.refreshAll() } }
                        if let repository = model.repository {
                            Button("Listeden kaldır", role: .destructive) { app.removeRepository(repository) }
                        }
                    }
                } else {
                    switch model.tab {
                    case .changes: ChangesView(model: model)
                    case .history: HistoryView(model: model)
                    case .pullRequests: PullRequestsView(model: model)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(model.tab)
            .transition(.opacity)
        }
        .background(Theme.ground)
        .environment(\.lane, lane)
        .tint(lane.fill)
        .animation(.snappy(duration: 0.28), value: model.tab)
        .navigationTitle(model.repository?.name ?? "PushPair")
        .task {
            await model.refreshAll()
            // Arka planda düzenli fetch: uzak depodaki yeni commit'ler kendiliğinden görünsün.
            while !Task.isCancelled {
                await model.backgroundFetch(minimumInterval: 240)
                try? await Task.sleep(for: .seconds(300))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await model.refresh()
                await model.backgroundFetch(minimumInterval: 120)
            }
        }
        .alert("Branch'i yeniden adlandır", isPresented: $isRenamingBranch) {
            TextField("Yeni ad", text: $renamedBranchName)
            Button("Yeniden adlandır") {
                let name = renamedBranchName
                Task { await model.renameCurrentBranch(to: name) }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Branch GitHub'a gönderildiyse oradaki adı değişmez; yeni adıyla tekrar yayınlaman gerekir.")
        }
        .confirmationDialog(
            "\(branchToDelete ?? "") branch'i silinsin mi?",
            isPresented: Binding(get: { branchToDelete != nil }, set: { if !$0 { branchToDelete = nil } }),
            presenting: branchToDelete
        ) { branch in
            Button("Branch'i sil", role: .destructive) { Task { await model.deleteBranch(branch) } }
        } message: { _ in
            Text("Yalnızca bu bilgisayardaki branch silinir; GitHub'daki branch yerinde kalır.")
        }
        .confirmationDialog(
            "\(model.forceDeleteCandidate ?? "") branch'inde merge edilmemiş commit'ler var",
            isPresented: Binding(get: { model.forceDeleteCandidate != nil }, set: { if !$0 { model.forceDeleteCandidate = nil } }),
            presenting: model.forceDeleteCandidate
        ) { branch in
            Button("Yine de sil", role: .destructive) { Task { await model.deleteBranch(branch, force: true) } }
        } message: { _ in
            Text("Bu commit'ler başka hiçbir branch'te yok. Branch'i silersen onlar da silinir.")
        }
        .overlay {
            if let message = model.errorMessage {
                ZStack {
                    Color.black.opacity(0.4)
                        .onTapGesture { model.errorMessage = nil }
                        .accessibilityHidden(true)
                    ProblemSheet(problem: GitErrorExplainer.explain(message)) { model.errorMessage = nil }
                        .environment(\.lane, lane)
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.22), value: model.errorMessage)
        .sheet(isPresented: pendingSwitchBinding) {
            if let target = model.pendingBranchSwitch {
                BranchSwitchSheet(model: model, target: target)
                    .environment(\.lane, lane)
                    .tint(lane.fill)
            }
        }
        .alert("Yeni branch", isPresented: $isCreatingBranch) {
            TextField("Branch adı", text: $newBranchName)
            Button("Oluştur") {
                let name = newBranchName
                newBranchName = ""
                Task { await model.createBranch(name) }
            }
            Button("Vazgeç", role: .cancel) { newBranchName = "" }
        } message: {
            Text("Yeni branch, şu anki \(model.status.branch ?? "HEAD") branch'inden açılır.")
        }
    }

    private var pendingSwitchBinding: Binding<Bool> {
        Binding(
            get: { model.pendingBranchSwitch != nil },
            set: { if !$0 { model.pendingBranchSwitch = nil } }
        )
    }

    // MARK: Üst şerit

    private var header: some View {
        HStack(spacing: 12) {
            Text(model.repository?.name ?? "")
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.5)
                .lineLimit(1)

            branchMenu

            Spacer(minLength: 12)

            if let activity = model.activity {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(activity).foregroundStyle(Theme.textSecondary)
                }
                .transition(.opacity)
            }

            identityMenu
        }
        .padding(.trailing, 20)
        // Kenar çubuğu gizliyken pencere düğmelerine ve göster düğmesine yer bırak.
        .padding(.leading, isSidebarHidden ? 116 : 20)
        .frame(height: 62)
        .background(Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()))
        .animation(.easeOut(duration: 0.15), value: model.activity)
    }

    private var branchMenu: some View {
        Menu {
            ForEach(model.branches, id: \.self) { branch in
                Button {
                    Task { await model.requestBranchSwitch(branch) }
                } label: {
                    Text(branch == model.status.branch ? "✓ \(branch)" : branch)
                }
                .disabled(branch == model.status.branch)
            }
            if !model.remoteOnlyBranches.isEmpty {
                // Az sayıdaysa doğrudan listede, çoksa alt menüde gösterilir.
                if model.remoteOnlyBranches.count <= 15 {
                    Section("GitHub'daki diğer branch'ler") { remoteBranchButtons }
                } else {
                    Menu("GitHub'daki diğer branch'ler (\(model.remoteOnlyBranches.count))") { remoteBranchButtons }
                }
            }
            Divider()
            Button("Yeni branch…") { isCreatingBranch = true }
            if let current = model.status.branch {
                Button("Bu branch'i yeniden adlandır…") {
                    renamedBranchName = current
                    isRenamingBranch = true
                }
                let others = model.branches.filter { $0 != current }
                if !others.isEmpty {
                    Menu("\(current) içine merge et") {
                        ForEach(others, id: \.self) { branch in
                            Button(branch) { Task { await model.merge(branch) } }
                        }
                    }
                    Menu("Branch sil") {
                        ForEach(others, id: \.self) { branch in
                            Button(branch, role: .destructive) { branchToDelete = branch }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 11, weight: .medium))
                Text(model.status.branch ?? "Branch yok")
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(model.isBusy)
        .help("Branch değiştir")
    }

    /// Seçilince branch bu bilgisayarda açılır ve GitHub'daki karşılığını izler.
    private var remoteBranchButtons: some View {
        ForEach(model.remoteOnlyBranches, id: \.self) { branch in
            Button(branch) { Task { await model.requestBranchSwitch(branch) } }
        }
    }

    /// Hangi hesapla çalışıldığını söyleyen, tıklanınca hesabı değiştiren hap.
    private var identityMenu: some View {
        accountMenu {
            HStack(spacing: 8) {
                if let account = model.account {
                    AccountMark(colorIndex: account.colorIndex, size: 11)
                    Text("@\(account.login) hesabıyla çalışıyorsun")
                } else {
                    Text("Hesap seç")
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(lane.text)
            .padding(.leading, 9)
            .padding(.trailing, 12)
            .frame(height: 28)
            .background(lane.soft, in: Capsule())
            .contentShape(Capsule())
        }
        .help(model.account.map { "Bu repo \($0.label) hesabına bağlı. Değiştirmek için tıkla." } ?? "Bu repoya bir hesap bağla")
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
                Button("Hesap bağlantısını kaldır") { Task { await model.setAccount(nil) } }
            }
        } label: {
            label()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: Sekmeler

    private var tabs: some View {
        HStack(spacing: 22) {
            ForEach(Array(RepoTab.allCases.enumerated()), id: \.element) { index, tab in
                let isSelected = model.tab == tab
                Button {
                    model.tab = tab
                } label: {
                    VStack(spacing: 0) {
                        HStack(spacing: 5) {
                            Text(tab.title)
                                .foregroundStyle(isSelected ? Color.primary : Theme.textSecondary)
                            if let count = count(for: tab) {
                                Text("\(count)")
                                    .foregroundStyle(Theme.textSecondary)
                                    .contentTransition(.numericText())
                            }
                        }
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .frame(height: 32)

                        ZStack {
                            if isSelected {
                                Capsule()
                                    .fill(lane.fill)
                                    .matchedGeometryEffect(id: "underline", in: tabSpace)
                            }
                        }
                        .frame(height: 2)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
    }

    private func count(for tab: RepoTab) -> Int? {
        switch tab {
        case .changes: model.status.files.isEmpty ? nil : model.status.files.count
        case .pullRequests: model.pullRequests.isEmpty ? nil : model.pullRequests.count
        case .history: nil
        }
    }

    private var unassignedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.statusModified)
                .accessibilityHidden(true)
            Text(app.accounts.isEmpty
                ? "Bu repo bir hesaba bağlı değil. Push ve pull, bilgisayarındaki varsayılan git hesabıyla yapılır."
                : "Bu repo bir hesaba bağlı değil. Hangi hesapla çalışacağını sağ üstten seç.")
            Spacer()
            if app.accounts.isEmpty {
                SettingsLink { Text("Hesap ekle") }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .background(Theme.statusModified.opacity(0.12))
    }
}

/// Commit edilmemiş değişiklik varken dal değiştirilince, değişikliklere ne olacağını sorar.
private struct BranchSwitchSheet: View {
    let model: RepoViewModel
    let target: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.lane) private var lane
    @State private var choice = RepoViewModel.ChangeHandling.leave

    private var current: String { model.status.branch ?? "HEAD" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(target) branch'ine geç")
                    .font(.system(size: 18, weight: .bold))
                Text("\(current) branch'inde commit edilmemiş \(model.status.files.count) değişiklik var. Bunları ne yapalım?")
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 6) {
                option(
                    .leave,
                    title: "\(current) branch'inde beklet",
                    detail: "Değişikliklerin kenara alınır. \(current) branch'ine döndüğünde tek tıkla geri getirirsin."
                )
                option(
                    .bring,
                    title: "\(target) branch'ine taşı",
                    detail: "Değişikliklerin seninle birlikte yeni branch'e gelir. İki branch'te aynı satırlar farklıysa çakışma çıkabilir."
                )
            }

            HStack(spacing: 8) {
                Spacer()
                Button("Vazgeç", role: .cancel) { dismiss() }
                    .buttonStyle(.quiet)
                    .keyboardShortcut(.cancelAction)
                Button("Geç") {
                    let selected = choice
                    dismiss()
                    Task { await model.switchBranch(target, changes: selected) }
                }
                .buttonStyle(.lane)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 460)
        .background(Theme.ground)
    }

    private func option(_ value: RepoViewModel.ChangeHandling, title: String, detail: String) -> some View {
        let isSelected = choice == value
        return Button {
            choice = value
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isSelected ? lane.fill : Theme.textTertiary)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? lane.text : Color.primary)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(isSelected ? lane.soft : Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
