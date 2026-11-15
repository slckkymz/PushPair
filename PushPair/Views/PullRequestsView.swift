import SwiftUI

struct PullRequestsView: View {
    @Bindable var model: RepoViewModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if let notice = model.pullRequestNotice {
                ContentUnavailableView("Pull request açılamıyor", systemImage: "exclamationmark.bubble", description: Text(notice))
            } else {
                HSplitView {
                    list
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    form
                        .frame(minWidth: 320, idealWidth: 420, maxWidth: 520, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await model.loadPullRequests() }
    }

    // MARK: Liste

    @ViewBuilder
    private var list: some View {
        if model.pullRequests.isEmpty {
            ContentUnavailableView("Açık pull request yok", systemImage: "arrow.triangle.pull")
        } else {
            List(model.pullRequests) { pullRequest in
                Button {
                    if let url = URL(string: pullRequest.htmlURL) { openURL(url) }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "arrow.triangle.pull")
                            .foregroundStyle(Theme.additionText)
                            .accessibilityLabel("Açık")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pullRequest.title)
                                .font(.system(size: 14, weight: .semibold))
                            HStack(spacing: 8) {
                                Text("#\(pullRequest.number)")
                                Text(pullRequest.user.login)
                                Text(pullRequest.head.ref)
                                    .font(.system(size: 11, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 4))
                                Text(pullRequest.createdAt, format: .relative(presentation: .named))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if pullRequest.draft == true {
                            Text("Taslak")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Theme.raised, in: Capsule())
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("GitHub'da aç")
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bu branch için pull request aç")
                .font(.headline)

            if let existing = model.existingPullRequest {
                Label("Bu branch için zaten açık bir pull request var: #\(existing.number)", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                Button("GitHub'da aç") {
                    if let url = URL(string: existing.htmlURL) { openURL(url) }
                }
                .buttonStyle(.lane)
                Spacer()
            } else {
                HStack(spacing: 8) {
                    TextField("Hedef branch", text: $model.baseBranch)
                        .font(.system(size: 12, design: .monospaced))
                        .fieldChrome()
                    Image(systemName: "arrow.left")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("hedef branch, bu branch'teki değişiklikleri alır")
                    Text(model.status.branch ?? "Branch yok")
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                TextField("Başlık", text: $model.prTitle)
                    .font(.system(size: 13, weight: .medium))
                    .fieldChrome()

                Text("Açıklama").font(.subheadline.weight(.medium))
                TextEditor(text: $model.prBody)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Theme.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.lineStrong))
                    .frame(minHeight: 120, maxHeight: .infinity)

                Toggle("Taslak olarak aç", isOn: $model.prDraft)
                    .toggleStyle(.checkbox)

                if model.status.branch == model.baseBranch {
                    Label("Şu an hedef branch'in üzerindesin. Pull request açmak için önce başka bir branch'e geç ya da yeni branch oluştur.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let account = model.account {
                    HStack(spacing: 8) {
                        AccountMark(colorIndex: account.colorIndex, size: 18)
                        Text(noticeText(for: account))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.lane(account.colorIndex).soft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button {
                    Task {
                        if let url = await model.createPullRequest() { openURL(url) }
                    }
                } label: {
                    Text(needsPush ? "Push et ve pull request aç" : "Pull request aç")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LaneButtonStyle(height: 38))
                .disabled(!model.canCreatePullRequest)
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.panel)
    }

    private var needsPush: Bool {
        model.status.upstream == nil || model.status.ahead > 0
    }

    private func noticeText(for account: Account) -> String {
        var text = "Pull request @\(account.login) hesabıyla açılacak."
        if model.status.upstream == nil {
            text += " Önce branch GitHub'a gönderilir."
        } else if model.status.ahead > 0 {
            text += " Önce \(model.status.ahead) commit push edilir."
        }
        return text
    }
}
