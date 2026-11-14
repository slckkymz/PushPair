import SwiftUI

/// Ayarlar penceresi: bağlı hesaplar ve hesap ekleme yolları.
struct AccountsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            connectedAccounts
                .frame(width: 400)
            Divider()
            AddAccountPanel()
                .frame(minWidth: 420, maxWidth: .infinity)
        }
        .frame(width: 880, height: 620)
    }

    private var connectedAccounts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bağlı hesaplar")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            if app.accounts.isEmpty {
                ContentUnavailableView("Henüz hesap yok", systemImage: "person.crop.circle.badge.plus", description: Text("Sağdaki yollardan biriyle bir GitHub hesabı ekle."))
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(app.accounts) { account in
                            AccountCard(account: account)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
            Text("Her repo tek bir hesaba bağlanır. Push, pull ve commit kimliği o hesaptan gelir; global git ayarların değişmez.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
    }
}

private struct AccountCard: View {
    @Environment(AppModel.self) private var app
    let account: Account

    @State private var draft: Account
    @State private var isConfirmingRemoval = false

    init(account: Account) {
        self.account = account
        _draft = State(initialValue: account)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                AccountMark(colorIndex: account.colorIndex, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.label).font(.system(size: 14, weight: .semibold))
                    Text("@\(account.login)").foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(app.repositories(for: account.id).count) repo")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Theme.accountColor(account.colorIndex).opacity(0.16), in: Capsule())
            }

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("Etiket").foregroundStyle(.secondary)
                    TextField("Etiket", text: $draft.label)
                }
                GridRow {
                    Text("Commit adı").foregroundStyle(.secondary)
                    TextField("Ad", text: $draft.name)
                }
                GridRow {
                    Text("Commit e-postası").foregroundStyle(.secondary)
                    TextField("E-posta", text: $draft.email)
                }
                GridRow {
                    Text("Renk").foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(Theme.accountColors.indices, id: \.self) { index in
                            Button {
                                draft.colorIndex = index
                                commit()
                            } label: {
                                AccountMark(colorIndex: index, size: 16)
                                    .padding(3)
                                    .overlay {
                                        if draft.colorIndex == index {
                                            RoundedRectangle(cornerRadius: 6).stroke(.primary, lineWidth: 1.5)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Renk \(index + 1)")
                        }
                    }
                }
                GridRow {
                    Text("Giriş yöntemi").foregroundStyle(.secondary)
                    Text(account.source.title)
                }
            }
            .font(.system(size: 12))
            .textFieldStyle(.roundedBorder)
            .onSubmit(commit)

            HStack {
                Button("Kaydet", action: commit)
                    .disabled(draft == account || draft.label.isEmpty || draft.name.isEmpty || draft.email.isEmpty)
                Spacer()
                Button("Hesabı kaldır", role: .destructive) { isConfirmingRemoval = true }
            }
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator))
        .onChange(of: account) { _, newValue in draft = newValue }
        .confirmationDialog("@\(account.login) hesabı kaldırılsın mı?", isPresented: $isConfirmingRemoval) {
            Button("Kaldır", role: .destructive) { app.removeAccount(account) }
        } message: {
            Text("Token Keychain'den silinir. Bu hesaba bağlı repolar listede kalır ama hesapsız olur.")
        }
    }

    private func commit() {
        guard !draft.label.isEmpty, !draft.name.isEmpty, !draft.email.isEmpty else { return }
        app.updateAccount(draft)
    }
}

private struct AddAccountPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @AppStorage("oauthClientID") private var clientID = ""

    @State private var ghLogins: [String] = []
    @State private var hasCheckedGH = false
    @State private var token = ""
    @State private var deviceCode: DeviceFlow.Code?
    @State private var browserTask: Task<Void, Never>?
    @State private var working: String?
    @State private var message: String?
    @State private var isError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hesap ekle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            ghSection
            browserSection
            tokenSection

            if let message {
                Label(message, systemImage: isError ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(isError ? Theme.deletionText : Theme.additionText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.background.secondary)
        .task {
            ghLogins = await GHCLI.logins()
            hasCheckedGH = true
        }
        .onDisappear { browserTask?.cancel() }
    }

    // MARK: gh CLI

    private var ghSection: some View {
        card {
            HStack {
                Text("gh CLI'dan içe aktar").fontWeight(.semibold)
                Spacer()
                if hasCheckedGH {
                    Text(ghLogins.isEmpty ? "Hesap bulunamadı" : "\(ghLogins.count) hesap bulundu")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ghLogins.isEmpty ? Color.secondary : Theme.additionText)
                }
            }
            Text(ghLogins.isEmpty
                ? "Bilgisayarında gh ile giriş yapılmış hesap varsa burada görünür."
                : "Bulunan hesaplar: " + ghLogins.map { "@\($0)" }.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("İçe aktar") { importFromGH() }
                .buttonStyle(.borderedProminent)
                .disabled(ghLogins.isEmpty || working != nil)
        }
    }

    private func importFromGH() {
        run("gh hesapları aktarılıyor…") {
            var added: [String] = []
            for login in ghLogins {
                guard let token = await GHCLI.token(for: login) else { continue }
                let account = try await app.addAccount(token: token, source: .ghCLI)
                added.append("@\(account.login)")
            }
            guard !added.isEmpty else { throw GitHubError(message: "gh CLI'dan token okunamadı.") }
            return "Eklendi: " + added.joined(separator: ", ")
        }
    }

    // MARK: Tarayıcı

    private var browserSection: some View {
        card {
            Text("Tarayıcı ile giriş").fontWeight(.semibold)
            Text("GitHub'da açılan sayfaya tek kullanımlık kodu girersin. Kendi OAuth App'inin Client ID'si gerekir; uygulamada \"Enable Device Flow\" açık olmalı.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let deviceCode {
                HStack(spacing: 10) {
                    Text(deviceCode.userCode)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .textSelection(.enabled)
                    Button("Kopyala") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(deviceCode.userCode, forType: .string)
                    }
                    Spacer()
                    ProgressView().controlSize(.small)
                    Button("Vazgeç") { cancelBrowserLogin() }
                }
                Text("Kodu tarayıcıda açılan sayfaya gir; onayladığında hesap kendiliğinden eklenir.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    TextField("OAuth Client ID", text: $clientID)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button("Tarayıcıda aç") { startBrowserLogin() }
                        .disabled(clientID.trimmingCharacters(in: .whitespaces).isEmpty || working != nil)
                }
            }
        }
    }

    private func startBrowserLogin() {
        let id = clientID.trimmingCharacters(in: .whitespaces)
        message = nil
        browserTask = Task {
            do {
                let code = try await DeviceFlow.start(clientID: id)
                deviceCode = code
                if let url = URL(string: code.verificationURI) { openURL(url) }
                let token = try await DeviceFlow.waitForToken(clientID: id, code: code)
                let account = try await app.addAccount(token: token, source: .browser)
                show("Eklendi: @\(account.login)", error: false)
            } catch is CancellationError {
                // Kullanıcı vazgeçti.
            } catch {
                show(error.localizedDescription, error: true)
            }
            deviceCode = nil
        }
    }

    private func cancelBrowserLogin() {
        browserTask?.cancel()
        browserTask = nil
        deviceCode = nil
    }

    // MARK: Token

    private var tokenSection: some View {
        card {
            Text("Personal Access Token").fontWeight(.semibold)
            Text("GitHub ayarlarından oluşturduğun token'ı yapıştır. Gerekli izinler: repo, read:user, user:email.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                SecureField("ghp_…", text: $token)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addToken)
                Button("Doğrula ve ekle", action: addToken)
                    .disabled(token.trimmingCharacters(in: .whitespaces).isEmpty || working != nil)
            }
        }
    }

    private func addToken() {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        run("Token doğrulanıyor…") {
            let account = try await app.addAccount(token: value, source: .token)
            token = ""
            return "Eklendi: @\(account.login)"
        }
    }

    // MARK: Yardımcılar

    private func run(_ label: String, _ work: @escaping () async throws -> String) {
        working = label
        message = nil
        Task {
            do {
                show(try await work(), error: false)
            } catch {
                show(error.localizedDescription, error: true)
            }
            working = nil
        }
    }

    private func show(_ text: String, error: Bool) {
        message = text
        isError = error
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator))
    }
}
