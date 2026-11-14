import SwiftUI

struct PullRequestsView: View {
    @Bindable var model: RepoViewModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        HSplitView {
            list
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            form
                .frame(minWidth: 320, idealWidth: 420, maxWidth: 520)
        }
        .task { await model.loadPullRequests() }
    }

    // MARK: Liste

    @ViewBuilder
    private var list: some View {
        if let notice = model.pullRequestNotice {
            ContentUnavailableView("Pull request'ler alınamadı", systemImage: "exclamationmark.bubble", description: Text(notice))
        } else if model.pullRequests.isEmpty {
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
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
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
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("GitHub'da aç")
            }
            .listStyle(.plain)
        }
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bu dal için pull request aç")
                .font(.headline)

            if let existing = model.existingPullRequest {
                Label("Bu dal için zaten açık bir pull request var: #\(existing.number)", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                Button("GitHub'da aç") {
                    if let url = URL(string: existing.htmlURL) { openURL(url) }
                }
                Spacer()
            } else {
                HStack(spacing: 8) {
                    TextField("Hedef dal", text: $model.baseBranch)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Image(systemName: "arrow.left")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("hedef dal, kaynak daldan alır")
                    Text(model.status.branch ?? "Dal yok")
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                }

                TextField("Başlık", text: $model.prTitle)
                    .textFieldStyle(.roundedBorder)

                Text("Açıklama").font(.subheadline.weight(.medium))
                TextEditor(text: $model.prBody)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.background, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
                    .frame(minHeight: 120, maxHeight: .infinity)

                Toggle("Taslak olarak aç", isOn: $model.prDraft)
                    .toggleStyle(.checkbox)

                if let account = model.account {
                    HStack(spacing: 8) {
                        AccountMark(colorIndex: account.colorIndex, size: 18)
                        Text(noticeText(for: account))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accountColor(account.colorIndex).opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    Task {
                        if let url = await model.createPullRequest() { openURL(url) }
                    }
                } label: {
                    Text(needsPush ? "Push et ve pull request aç" : "Pull request aç")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canCreatePullRequest)
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.background.secondary)
    }

    private var needsPush: Bool {
        model.status.upstream == nil || model.status.ahead > 0
    }

    private func noticeText(for account: Account) -> String {
        var text = "PR, @\(account.login) adına açılacak."
        if model.status.upstream == nil {
            text += " Önce dal uzak depoya yayınlanır."
        } else if model.status.ahead > 0 {
            text += " Önce \(model.status.ahead) yerel commit push edilir."
        }
        return text
    }
}
