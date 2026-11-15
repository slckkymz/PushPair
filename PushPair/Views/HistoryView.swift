import SwiftUI

struct HistoryView: View {
    @Bindable var model: RepoViewModel
    @Environment(\.lane) private var lane

    var body: some View {
        HSplitView {
            commitList
                .frame(minWidth: 260, idealWidth: 360, maxWidth: 480)
            detail
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await model.loadHistory() }
        .task(id: model.selectedCommitID) { await model.loadCommitDetail() }
    }

    @ViewBuilder
    private var commitList: some View {
        if model.commits.isEmpty {
            ContentUnavailableView("Henüz commit yok", systemImage: "clock")
        } else {
            List(model.commits, selection: $model.selectedCommitID) { commit in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(commit.subject)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if model.unpushed.contains(commit.sha) {
                            Label("push edilmedi", systemImage: "arrow.up")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(lane.text)
                                .help("Henüz push edilmedi")
                        }
                    }
                    HStack(spacing: 8) {
                        Text(commit.authorName)
                        Text(commit.shortSHA)
                            .font(.system(size: 11, design: .monospaced))
                        Spacer()
                        Text(commit.date, format: .relative(presentation: .named))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                .padding(.vertical, 3)
                .tag(commit.id)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let commit = model.selectedCommit {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(commit.subject)
                        .font(.title3.weight(.semibold))
                        .textSelection(.enabled)
                    if !commit.body.isEmpty {
                        Text(commit.body)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(6)
                    }
                    HStack(spacing: 10) {
                        Text(commit.authorName).fontWeight(.medium)
                        Text(commit.authorEmail).foregroundStyle(.secondary)
                        Text(commit.shortSHA)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                        Text(commit.date, format: .dateTime.day().month().year().hour().minute())
                            .foregroundStyle(.secondary)
                        Spacer()
                        if model.unpushed.contains(commit.sha) {
                            Text("Henüz push edilmedi")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(lane.text)
                        }
                    }
                    .font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Rectangle().fill(Theme.line).frame(height: 1)

                HSplitView {
                    List(model.commitDiffs, selection: $model.selectedCommitFile) { diff in
                        HStack(spacing: 8) {
                            Text(diff.path)
                                .lineLimit(1)
                                .truncationMode(.head)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            StatusBadge(status: diff.status)
                        }
                        .tag(diff.path)
                        .help(diff.path)
                        .listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .frame(minWidth: 160, idealWidth: 240, maxWidth: 360)

                    DiffView(diff: model.selectedCommitDiff)
                        .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            ContentUnavailableView("Bir commit seç", systemImage: "clock")
        }
    }
}
