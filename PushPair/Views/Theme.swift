import AppKit
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

enum Theme {
    /// Açık ve koyu görünümde farklı değer alan renk.
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }

    static let brand = dynamic(light: 0x3241BB, dark: 0x7C8AFF)
    static let brandFill = dynamic(light: 0x3241BB, dark: 0x4C5BDB)

    /// Hesap renkleri; ilk üçü logodaki mavi, turuncu ve mor.
    static let accountColors: [Color] = [
        brand,
        dynamic(light: 0xFD6341, dark: 0xFD6341),
        dynamic(light: 0x9F42AB, dark: 0xC77DD2),
        dynamic(light: 0x0F766E, dark: 0x5EEAD4),
        dynamic(light: 0xA16207, dark: 0xFBBF24),
    ]

    static func accountColor(_ index: Int) -> Color {
        accountColors[abs(index) % accountColors.count]
    }

    static let diffAddition = dynamic(light: 0xE7F5EC, dark: 0x173322)
    static let diffDeletion = dynamic(light: 0xFDECEA, dark: 0x3A1C19)
    static let diffHunk = dynamic(light: 0xEEF0FB, dark: 0x262B4D)
    static let diffHunkText = dynamic(light: 0x27348F, dark: 0xC3CAFF)
    static let additionText = dynamic(light: 0x1B6B3A, dark: 0x7FD99B)
    static let deletionText = dynamic(light: 0xA8321F, dark: 0xFF9C8C)

    static let statusModified = dynamic(light: 0x7A4A00, dark: 0xFFD88A)
}

/// Hesabı renk ve şekille ayırt eden küçük işaret (çift indeks daire, tek indeks kare).
struct AccountMark: View {
    let colorIndex: Int
    var size: CGFloat = 9

    var body: some View {
        let shape = colorIndex.isMultiple(of: 2)
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: size * 0.25))
        shape
            .fill(Theme.accountColor(colorIndex))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Dosya durumunu harf ve renkle gösteren rozet.
struct StatusBadge: View {
    let status: FileStatus

    private var color: Color {
        switch status {
        case .added, .untracked: Theme.additionText
        case .deleted, .conflicted: Theme.deletionText
        case .modified, .renamed: Theme.statusModified
        }
    }

    var body: some View {
        Text(status.letter)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 18, height: 18)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
            .help(status.label)
            .accessibilityLabel(status.label)
    }
}
