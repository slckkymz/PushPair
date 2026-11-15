import AppKit
import SwiftUI

/// Çakışan bir dosyada, her çakışma için hangi halin kalacağını seçtiren ekran.
struct ConflictView: View {
    let model: RepoViewModel
    let file: FileChange

    @Environment(\.lane) private var lane
    @State private var segments: [ConflictSegment]?
    @State private var choices: [Int: ConflictChoice] = [:]

    private var conflictCount: Int {
        segments.map(ConflictParser.conflictCount(in:)) ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let segments, conflictCount > 0 {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(blocks(in: segments).enumerated()), id: \.offset) { _, block in
                            switch block {
                            case .context(let lines):
                                contextBlock(lines)
                            case .conflict(let index, let ours, let theirs):
                                conflictBlock(index: index, ours: ours, theirs: theirs)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
                }
            } else {
                VStack(spacing: 6) {
                    Text("Bu çakışma burada satır satır çözülemiyor")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Dosya metin değil (ör. resim) ya da taraflardan birinde silinmiş olabilir. Yukarıdan hangi tarafın kalacağını seç.")
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: file.path) { load() }
    }

    private func load() {
        choices = [:]
        segments = model.conflictText(for: file).flatMap(ConflictParser.parse)
    }

    // MARK: Üst şerit

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(file.path)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer()
                if conflictCount > 0 {
                    Text("\(choices.count) / \(conflictCount) çözüldü")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(choices.count == conflictCount ? Theme.additionText : Theme.statusModified)
                        .contentTransition(.numericText())
                }
            }
            HStack(spacing: 8) {
                Button("Tümünde benimkini al") { Task { await model.resolveConflict(file, takingOurs: true) } }
                    .buttonStyle(LaneButtonStyle(prominent: false, height: 30))
                    .help("Bu dosyadaki tüm çakışmalarda kendi değişikliğini kullan")
                Button("Tümünde geleni al") { Task { await model.resolveConflict(file, takingOurs: false) } }
                    .buttonStyle(LaneButtonStyle(prominent: false, height: 30))
                    .help("Bu dosyadaki tüm çakışmalarda gelen değişikliği kullan")
                Button("Dosyayı aç") {
                    NSWorkspace.shared.open(model.git.directory.appendingPathComponent(file.path))
                }
                .buttonStyle(LaneButtonStyle(prominent: false, height: 30))
                Spacer()
                Button("Çakışmayı çöz") { save() }
                    .buttonStyle(LaneButtonStyle(height: 30))
                    .disabled(conflictCount == 0 || choices.count < conflictCount)
                    .help("Seçtiklerini dosyaya uygula; dosya commit'e hazır hale gelir")
            }
            .disabled(model.isBusy)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .animation(.snappy(duration: 0.2), value: choices.count)
    }

    private func save() {
        guard let segments, let content = ConflictParser.resolve(segments, choices: choices) else { return }
        Task { await model.resolveConflict(file, content: content) }
    }

    // MARK: Bloklar

    private enum Block {
        case context([String])
        case conflict(index: Int, ours: [String], theirs: [String])
    }

    /// Çakışmaları numaralandırır; aradaki uzun metinlerden yalnızca çakışmaya komşu satırları bırakır.
    private func blocks(in segments: [ConflictSegment]) -> [Block] {
        var result: [Block] = []
        var index = 0
        for (position, segment) in segments.enumerated() {
            switch segment {
            case .text(let lines):
                let isFirst = position == 0
                let isLast = position == segments.count - 1
                let limit = 3
                if lines.count <= limit * 2 {
                    result.append(.context(lines))
                } else if isFirst {
                    result.append(.context(Array(lines.suffix(limit))))
                } else if isLast {
                    result.append(.context(Array(lines.prefix(limit))))
                } else {
                    result.append(.context(Array(lines.prefix(limit)) + ["⋯"] + Array(lines.suffix(limit))))
                }
            case .conflict(let ours, let theirs):
                result.append(.conflict(index: index, ours: ours, theirs: theirs))
                index += 1
            }
        }
        return result
    }

    private func contextBlock(_ lines: [String]) -> some View {
        Text(lines.joined(separator: "\n"))
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Theme.textTertiary)
            .lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
    }

    private func conflictBlock(index: Int, ours: [String], theirs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Çakışma \(index + 1)")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("İkisini de al") { choices[index] = .both }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: choices[index] == .both ? .bold : .medium))
                    .foregroundStyle(choices[index] == .both ? lane.text : Theme.textSecondary)
            }
            side(
                title: "Benim değişikliğim",
                lines: ours,
                isChosen: choices[index] == .ours || choices[index] == .both,
                isRejected: choices[index] == .theirs
            ) { choices[index] = .ours }
            side(
                title: "Gelen değişiklik",
                lines: theirs,
                isChosen: choices[index] == .theirs || choices[index] == .both,
                isRejected: choices[index] == .ours
            ) { choices[index] = .theirs }
        }
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func side(title: String, lines: [String], isChosen: Bool, isRejected: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isChosen ? lane.fill : Theme.textTertiary)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isChosen ? lane.text : Color.primary)
                }
                Text(lines.isEmpty ? "(Bu tarafta bu satırlar silinmiş)" : lines.joined(separator: "\n"))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(lines.isEmpty ? Theme.textTertiary : Color.primary)
                    .lineSpacing(4)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(isChosen ? lane.soft : Theme.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(isRejected ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isChosen)
        .animation(.easeOut(duration: 0.15), value: isRejected)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
