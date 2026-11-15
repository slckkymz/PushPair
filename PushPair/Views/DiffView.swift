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
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .padding(.horizontal, 18)
                .frame(height: 44)

                content(for: diff)
            }
        } else {
            ContentUnavailableView("Bir dosya seç", systemImage: "doc.text", description: Text("Değişiklikleri görmek için soldan bir dosya seç."))
        }
    }

    @ViewBuilder
    private func content(for diff: FileDiff) -> some View {
        if diff.isBinary {
            ContentUnavailableView("Bu dosya önizlenemiyor", systemImage: "doc.zipper", description: Text("Resim, arşiv gibi dosyaların içeriği burada gösterilemez."))
        } else if diff.lines.isEmpty {
            ContentUnavailableView("Gösterilecek değişiklik yok", systemImage: "equal.circle")
        } else {
            GeometryReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(diff.lines.prefix(Self.lineLimit)) { line in
                            DiffLineRow(line: line, minWidth: proxy.size.width)
                        }
                        if diff.lines.count > Self.lineLimit {
                            Text("Dosya çok uzun; yalnızca ilk \(Self.lineLimit) satır gösteriliyor.")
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
    /// Satır arka planı, görünür alanın tamamını kaplasın.
    let minWidth: CGFloat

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

    private var signColor: Color {
        switch line.kind {
        case .addition: Theme.additionText
        case .deletion: Theme.deletionText
        default: Theme.textTertiary
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            number(line.oldNumber)
            number(line.newNumber)
            Text(sign)
                .foregroundStyle(signColor)
                .frame(width: 26)
            Text(line.text)
                .foregroundStyle(line.kind == .hunk ? Theme.diffHunkText : Color.primary)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 16)
        }
        .font(.system(size: 12, design: .monospaced))
        .frame(minWidth: minWidth, minHeight: 22, maxHeight: 22, alignment: .leading)
        .background(background)
    }

    private func number(_ value: Int?) -> some View {
        Text(value.map(String.init) ?? "")
            .foregroundStyle(Theme.textTertiary)
            .frame(width: 40, alignment: .trailing)
    }
}
