import SwiftUI

struct DiffView: View {
    let diff: FileDiff?

    /// Çok büyük farklarda arayüzü yormamak için gösterilen satır sınırı.
    private static let lineLimit = 5000

    var body: some View {
        if let diff {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(diff.path)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer()
                    Text("+\(diff.additions)")
                        .foregroundStyle(Theme.additionText)
                    Text("−\(diff.deletions)")
                        .foregroundStyle(Theme.deletionText)
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14)
                .frame(height: 34)

                Divider()
                content(for: diff)
            }
        } else {
            ContentUnavailableView("Bir dosya seç", systemImage: "doc.text", description: Text("Farkı görmek için listeden bir dosya seç."))
        }
    }

    @ViewBuilder
    private func content(for diff: FileDiff) -> some View {
        if diff.isBinary {
            ContentUnavailableView("İkili dosya", systemImage: "doc.zipper", description: Text("Bu dosyanın farkı metin olarak gösterilemiyor."))
        } else if diff.lines.isEmpty {
            ContentUnavailableView("Gösterilecek fark yok", systemImage: "equal.circle")
        } else {
            GeometryReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(diff.lines.prefix(Self.lineLimit)) { line in
                            DiffLineRow(line: line)
                                .frame(minWidth: proxy.size.width, alignment: .leading)
                        }
                        if diff.lines.count > Self.lineLimit {
                            Text("Fark çok uzun; ilk \(Self.lineLimit) satır gösteriliyor.")
                                .foregroundStyle(.secondary)
                                .padding(12)
                        }
                    }
                }
            }
        }
    }
}

private struct DiffLineRow: View {
    let line: DiffLine

    private var background: Color {
        switch line.kind {
        case .addition: Theme.diffAddition
        case .deletion: Theme.diffDeletion
        case .hunk: Theme.diffHunk
        case .context: .clear
        }
    }

    private var sign: String {
        switch line.kind {
        case .addition: "+"
        case .deletion: "−"
        default: ""
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            number(line.oldNumber)
            number(line.newNumber)
            Text(sign)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(line.text)
                .foregroundStyle(line.kind == .hunk ? Theme.diffHunkText : Color.primary)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 16)
        }
        .font(.system(size: 12, design: .monospaced))
        .frame(height: 20)
        .background(background)
    }

    private func number(_ value: Int?) -> some View {
        Text(value.map(String.init) ?? "")
            .foregroundStyle(.secondary)
            .frame(width: 44, alignment: .trailing)
            .padding(.trailing, 6)
    }
}
