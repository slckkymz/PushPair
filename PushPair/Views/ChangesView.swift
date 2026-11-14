import SwiftUI

struct ChangesView: View {
    @Bindable var model: RepoViewModel
    @Environment(\.lane) private var lane

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                if model.stashedReference != nil {
                    stashNotice
                }
                fileList
                Rectangle().fill(Theme.line).frame(height: 1)
                commitForm
            }
            .frame(minWidth: 280, idealWidth: 340, maxWidth: 460, maxHeight: .infinity)
            .background(Theme.ground)

            Group {
                if model.status.files.isEmpty {
                    Text("Gösterilecek fark yok")
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    DiffView(diff: model.fileDiff)
                }
            }
                .id(model.fileDiff?.path)
                .transition(.opacity.combined(with: .offset(y: 6)))
                .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.ground)
                .animation(.easeOut(duration: 0.2), value: model.fileDiff?.path)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: model.selectedPath) { await model.loadDiff() }
    }

    /// Bu dalda daha önce bırakılmış değişiklikler varsa geri yükleme önerisi.
    private var stashNotice: some View {
        HStack(spacing: 10) {
            Text("Bu dalda bıraktığın değişiklikler saklanıyor.")
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Geri yükle") { Task { await model.restoreStash() } }
                .buttonStyle(LaneButtonStyle(height: 28))
                .disabled(model.isBusy)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(lane.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: Dosya listesi

    private var fileList: some View {
        Group {
            if model.status.files.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Çalışma dizini temiz")
                        .font(.system(size: 16, weight: .bold))
                    Text("Bir dosyayı değiştirdiğinde burada görünür.")
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.opacity.combined(with: .offset(y: 6)))
            } else {
                VStack(spacing: 0) {
                    Toggle(isOn: $model.allIncluded) {
                        Text("Tümünü dahil et")
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .toggleStyle(.checkbox)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .frame(height: 36)

                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(model.status.files) { file in
                                FileRow(model: model, file: file)
                                    .transition(.opacity)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                    }
                    .focusable()
                    .focusEffectDisabled()
                    .onMoveCommand(perform: moveSelection)
                }
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.35), value: model.status.files)
    }

    /// Ok tuşlarıyla listede gezinme.
    private func moveSelection(_ direction: MoveCommandDirection) {
        let files = model.status.files
        guard let current = files.firstIndex(where: { $0.path == model.selectedPath }) else {
            model.selectedPath = files.first?.path
            return
        }
        switch direction {
        case .up where current > 0: model.selectedPath = files[current - 1].path
        case .down where current < files.count - 1: model.selectedPath = files[current + 1].path
        default: break
        }
    }

    // MARK: Commit formu

    private var commitForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            identity

            TextField("Ne değişti?", text: $model.summary)
                .font(.system(size: 13, weight: .medium))
                .fieldChrome()
                .onSubmit { if model.canCommit { Task { await model.commit() } } }

            TextField("Açıklama (isteğe bağlı)", text: $model.details, axis: .vertical)
                .lineLimit(2...5)
                .fieldChrome()

            Button {
                Task { await model.commit() }
            } label: {
                Text(commitTitle)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LaneButtonStyle(height: 38))
            .disabled(!model.canCommit)
            .keyboardShortcut(.return, modifiers: .command)
            .help("\(model.status.branch ?? "HEAD") dalına commit et (⌘↩)")
            .animation(.snappy(duration: 0.2), value: model.includedFiles.count)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    private var commitTitle: String {
        let count = model.includedFiles.count
        if model.status.files.isEmpty { return "Commit edilecek değişiklik yok" }
        return count == 0 ? "Commit edilecek dosya seçilmedi" : "\(count) dosyayı commit et"
    }

    @ViewBuilder
    private var identity: some View {
        if let account = model.account {
            HStack(spacing: 7) {
                AccountMark(colorIndex: account.colorIndex, size: 9)
                (Text("@\(account.login)").foregroundStyle(lane.text).fontWeight(.semibold)
                    + Text(" adıyla commit edilecek").foregroundStyle(Theme.textSecondary))
                    .lineLimit(1)
            }
            .font(.system(size: 12))
            .help(account.email)
        } else {
            Text("Hesap atanmamış; git'in mevcut kimliği kullanılacak.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct FileRow: View {
    @Bindable var model: RepoViewModel
    let file: FileChange

    @State private var isHovered = false

    private var isSelected: Bool { model.selectedPath == file.path }
    private var isIncluded: Bool { model.isIncluded(file) }

    private var name: String { (file.path as NSString).lastPathComponent }

    private var directory: String {
        let directory = (file.path as NSString).deletingLastPathComponent
        return directory.isEmpty ? "kök dizin" : directory
    }

    var body: some View {
        HStack(spacing: 6) {
            Toggle(file.path, isOn: Binding(
                get: { isIncluded },
                set: { model.setIncluded($0, for: file) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .accessibilityLabel("\(name) dosyasını commit'e dahil et")

            Button {
                model.selectedPath = file.path
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(.system(size: 13, weight: .semibold))
                        Text(directory)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .truncationMode(.head)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    StatusBadge(status: file.status)
                }
                .opacity(isIncluded ? 1 : 0.5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .frame(height: 46)
        .background(
            isSelected ? Theme.raised : (isHovered ? Theme.raised.opacity(0.5) : .clear),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .animation(.easeOut(duration: 0.16), value: isIncluded)
        .help(file.originalPath.map { "\($0) → \(file.path)" } ?? file.path)
    }
}
