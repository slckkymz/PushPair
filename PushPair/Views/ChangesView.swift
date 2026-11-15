import AppKit
import SwiftUI

struct ChangesView: View {
    @Bindable var model: RepoViewModel
    @Environment(\.lane) private var lane

    /// Atılması için onay beklenen dosyalar.
    @State private var discardTarget: [FileChange] = []
    @State private var isConfirmingDiscard = false

    private var selectedFile: FileChange? {
        model.status.files.first { $0.path == model.selectedPath }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                if model.isMerging {
                    mergeNotice
                }
                if model.stashedReference != nil {
                    stashNotice
                }
                fileList
                if let commit = model.undoableCommit {
                    undoRow(commit)
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                commitForm
            }
            .frame(minWidth: 280, idealWidth: 340, maxWidth: 460, maxHeight: .infinity)
            .background(Theme.ground)
            .animation(.snappy(duration: 0.25), value: model.undoableCommit)
            .animation(.snappy(duration: 0.25), value: model.isMerging)

            detail
                .id(model.selectedPath)
                .transition(.opacity.combined(with: .offset(y: 6)))
                .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.ground)
                .animation(.easeOut(duration: 0.2), value: model.selectedPath)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: model.selectedPath) { await model.loadDiff() }
        .confirmationDialog(discardTitle, isPresented: $isConfirmingDiscard) {
            Button("Değişiklikleri geri al", role: .destructive) {
                let files = discardTarget
                Task { await model.discard(files) }
            }
        } message: {
            Text("Dosyalar son commit'teki haline döner ve bu işlemin geri dönüşü yoktur. Yeni eklediğin dosyalar Çöp Kutusu'na taşınır.")
        }
    }

    private var discardTitle: String {
        discardTarget.count == 1
            ? "\((discardTarget[0].path as NSString).lastPathComponent) dosyasındaki değişiklikler geri alınsın mı?"
            : "\(discardTarget.count) dosyadaki değişiklikler geri alınsın mı?"
    }

    private func askToDiscard(_ files: [FileChange]) {
        discardTarget = files
        isConfirmingDiscard = true
    }

    // MARK: Sağ bölme

    @ViewBuilder
    private var detail: some View {
        if model.status.files.isEmpty {
            Text("Gösterilecek değişiklik yok")
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let file = selectedFile, file.status == .conflicted {
            ConflictView(model: model, file: file)
        } else {
            DiffView(diff: model.fileDiff)
        }
    }

    // MARK: Şeritler

    /// Yarım kalmış birleştirmeyi ve kalan çakışma sayısını bildirir.
    private var mergeNotice: some View {
        let remaining = model.conflictedFiles.count
        return notice(
            remaining > 0
                ? "Merge yarım kaldı: \(remaining) dosyada çakışma var. Dosyayı seçip hangi değişikliğin kalacağına karar ver."
                : "Çakışmalar çözüldü. Merge'i tamamlamak için commit et.",
            tint: Theme.statusModified
        ) {
            Button("Vazgeç") { Task { await model.abortMerge() } }
                .buttonStyle(LaneButtonStyle(prominent: false, height: 28))
                .disabled(model.isBusy)
                .help("Merge'den vazgeç ve önceki haline dön")
        }
    }

    /// Bu dalda daha önce bırakılmış değişiklikler varsa geri yükleme önerisi.
    private var stashNotice: some View {
        notice("Bu branch'te beklettiğin değişiklikler var.", tint: lane.fill) {
            Button("Geri getir") { Task { await model.restoreStash() } }
                .buttonStyle(LaneButtonStyle(height: 28))
                .disabled(model.isBusy)
        }
    }

    private func notice(_ text: String, tint: Color, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            action()
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// Henüz push edilmemiş son commit'i geri alma satırı.
    private func undoRow(_ commit: Commit) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Son commit")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Text(commit.subject)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Geri al") { Task { await model.undoLastCommit() } }
                .buttonStyle(LaneButtonStyle(prominent: false, height: 28))
                .disabled(model.isBusy)
                .help("Son commit'i geri al. Değişikliklerin silinmez, listeye geri döner.")
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    // MARK: Dosya listesi

    private var fileList: some View {
        Group {
            if model.status.files.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Değişiklik yok")
                        .font(.system(size: 16, weight: .bold))
                    Text("Dosyalarda değişiklik yaptığında burada listelenir.")
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.opacity.combined(with: .offset(y: 6)))
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Toggle(isOn: $model.allIncluded) {
                            Text("Tümünü seç")
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .toggleStyle(.checkbox)
                        .disabled(model.isMerging)
                        Spacer()
                        Menu {
                            Button("Tüm değişiklikleri geri al…", role: .destructive) { askToDiscard(model.status.files) }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(width: 26, height: 22)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .disabled(model.isMerging || model.isBusy)
                        .accessibilityLabel("Diğer seçenekler")
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 10)
                    .frame(height: 36)

                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(model.status.files) { file in
                                FileRow(model: model, file: file) { askToDiscard([file]) }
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

            TextField("Commit mesajı", text: $model.summary)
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
            .help("\(model.status.branch ?? "HEAD") branch'ine commit et (⌘↩)")
            .animation(.snappy(duration: 0.2), value: model.includedFiles.count)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    private var commitTitle: String {
        let count = model.includedFiles.count
        if !model.conflictedFiles.isEmpty { return "Önce çakışmaları çöz" }
        if model.isMerging { return "Merge'i tamamla" }
        if model.status.files.isEmpty { return "Commit edilecek değişiklik yok" }
        return count == 0 ? "Commit için dosya seç" : "\(count) dosyayı commit et"
    }

    @ViewBuilder
    private var identity: some View {
        if let account = model.account {
            HStack(spacing: 7) {
                AccountMark(colorIndex: account.colorIndex, size: 9)
                (Text("@\(account.login)").foregroundStyle(lane.text).fontWeight(.semibold)
                    + Text(" hesabıyla commit edilecek").foregroundStyle(Theme.textSecondary))
                    .lineLimit(1)
            }
            .font(.system(size: 12))
            .help(account.email)
        } else {
            Text("Hesap bağlı değil; bilgisayarındaki varsayılan git hesabıyla commit edilecek.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct FileRow: View {
    @Bindable var model: RepoViewModel
    let file: FileChange
    let discard: () -> Void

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
            .disabled(model.isMerging)
            .accessibilityLabel("\(name) dosyasını commit'e ekle")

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
        .contextMenu {
            Button("Finder'da göster") {
                NSWorkspace.shared.activateFileViewerSelecting([model.git.directory.appendingPathComponent(file.path)])
            }
            if !model.isMerging {
                Divider()
                Button("Değişiklikleri geri al…", role: .destructive, action: discard)
            }
        }
    }
}
