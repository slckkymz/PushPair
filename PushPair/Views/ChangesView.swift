import SwiftUI

struct ChangesView: View {
    @Bindable var model: RepoViewModel

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                fileList
                Divider()
                commitForm
            }
            .frame(minWidth: 260, idealWidth: 320, maxWidth: 460)

            DiffView(diff: model.fileDiff)
                .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: model.selectedPath) { await model.loadDiff() }
    }

    // MARK: Dosya listesi

    @ViewBuilder
    private var fileList: some View {
        if model.status.files.isEmpty {
            ContentUnavailableView("Değişiklik yok", systemImage: "checkmark.circle", description: Text("Çalışma dizini temiz."))
        } else {
            VStack(spacing: 0) {
                Toggle(isOn: $model.allIncluded) {
                    Text("\(model.status.files.count) değişen dosya")
                        .foregroundStyle(.secondary)
                }
                .toggleStyle(.checkbox)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .frame(height: 34)

                Divider()

                List(model.status.files, selection: $model.selectedPath) { file in
                    HStack(spacing: 8) {
                        Toggle(file.path, isOn: Binding(
                            get: { model.isIncluded(file) },
                            set: { model.setIncluded($0, for: file) }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()

                        Text(file.path)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        StatusBadge(status: file.status)
                    }
                    .tag(file.path)
                    .help(file.originalPath.map { "\($0) → \(file.path)" } ?? file.path)
                }
                .listStyle(.plain)
            }
        }
    }

    // MARK: Commit formu

    private var commitForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            identity

            TextField("Özet (zorunlu)", text: $model.summary)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if model.canCommit { Task { await model.commit() } } }

            TextField("Açıklama (isteğe bağlı)", text: $model.details, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...6)

            Button {
                Task { await model.commit() }
            } label: {
                Text("\(model.status.branch ?? "HEAD") dalına commit at")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!model.canCommit)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(14)
        .background(.background.secondary)
    }

    @ViewBuilder
    private var identity: some View {
        if let account = model.account {
            HStack(spacing: 8) {
                AccountMark(colorIndex: account.colorIndex, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("@\(account.login) olarak").fontWeight(.semibold)
                    Text(account.email)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            Text("Hesap atanmamış; git'in mevcut kimliği kullanılacak.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
