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

/// Bir hesabın arayüze verdiği renk takımı. Seçili reponun hesabı, pencerenin vurgu rengini belirler.
struct Lane: Sendable {
    /// Dolu düğme ve işaret rengi.
    let fill: Color
    /// `fill` üzerindeki yazı rengi.
    let ink: Color
    /// Zemin üzerinde hesap renginde yazı.
    let text: Color

    /// Seçili satır ve rozet zemini.
    var soft: Color { fill.opacity(0.15) }
}

enum Theme {
    /// Açık ve koyu görünümde farklı değer alan renk.
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }

    // MARK: Yüzeyler

    static let ground = dynamic(light: 0xF4F5F7, dark: 0x16171B)
    static let sidebar = dynamic(light: 0xEBECEF, dark: 0x1B1C21)
    static let panel = dynamic(light: 0xFFFFFF, dark: 0x202127)
    static let deck = dynamic(light: 0xF8F9FA, dark: 0x24262C)
    static let raised = dynamic(light: 0xE3E5EA, dark: 0x2B2D35)
    static let line = dynamic(light: 0xDDDFE4, dark: 0x2A2C33)
    static let lineStrong = dynamic(light: 0xC6C9D1, dark: 0x3A3D46)
    static let textSecondary = dynamic(light: 0x5C606B, dark: 0xA7AAB3)
    static let textTertiary = dynamic(light: 0x6F7480, dark: 0x8D909A)

    // MARK: Hesap renkleri

    /// İlk üçü logodaki mavi, turuncu ve morun sakinleştirilmiş halleri.
    static let lanes: [Lane] = [
        Lane(fill: dynamic(light: 0x4C58C4, dark: 0x7F8BD9), ink: dynamic(light: 0xFFFFFF, dark: 0x0F1230), text: dynamic(light: 0x3F4AB0, dark: 0xA3ADEB)),
        Lane(fill: dynamic(light: 0xC9552F, dark: 0xE27D5A), ink: dynamic(light: 0xFFFFFF, dark: 0x1A0E0A), text: dynamic(light: 0xA94521, dark: 0xF0997B)),
        Lane(fill: dynamic(light: 0x8E3F99, dark: 0xB888C0), ink: dynamic(light: 0xFFFFFF, dark: 0x1E0F21), text: dynamic(light: 0x7E3688, dark: 0xCFA5D6)),
        Lane(fill: dynamic(light: 0x0F766E, dark: 0x6FB5AC), ink: dynamic(light: 0xFFFFFF, dark: 0x06201D), text: dynamic(light: 0x0D675F, dark: 0x93CFC7)),
        Lane(fill: dynamic(light: 0x8F5B06, dark: 0xCFA85E), ink: dynamic(light: 0xFFFFFF, dark: 0x221803), text: dynamic(light: 0x7A4D05, dark: 0xE0C083)),
    ]

    /// Hesap atanmamış repolar için renksiz takım.
    static let neutralLane = Lane(
        fill: dynamic(light: 0x5C606B, dark: 0x8D909A),
        ink: dynamic(light: 0xFFFFFF, dark: 0x16171B),
        text: dynamic(light: 0x5C606B, dark: 0xA7AAB3)
    )

    static func lane(_ colorIndex: Int?) -> Lane {
        guard let colorIndex else { return neutralLane }
        return lanes[abs(colorIndex) % lanes.count]
    }

    static func accountColor(_ index: Int) -> Color { lane(index).fill }

    static let brand = lanes[0].text
    static let brandFill = lanes[0].fill

    // MARK: Fark renkleri

    static let diffAddition = dynamic(light: 0xE6F3EB, dark: 0x202928)
    static let diffDeletion = dynamic(light: 0xFBECEC, dark: 0x2B2227)
    static let diffHunk = dynamic(light: 0xEEF0F8, dark: 0x1E202A)
    static let diffHunkText = dynamic(light: 0x3F4AB0, dark: 0xA3ADEB)
    static let additionText = dynamic(light: 0x1F6B43, dark: 0x7CC79F)
    static let deletionText = dynamic(light: 0xA63A45, dark: 0xE58A94)
    static let statusModified = dynamic(light: 0x7A5A10, dark: 0xD9B36A)
}

extension EnvironmentValues {
    /// Bulunulan reponun hesap rengi.
    @Entry var lane: Lane = Theme.neutralLane
}

// MARK: Hesap işaretleri

/// Hesabı renk ve şekille ayırt eden küçük işaret (çift indeks daire, tek indeks kare).
struct AccountMark: View {
    let colorIndex: Int
    var size: CGFloat = 9

    var body: some View {
        AccountShape(colorIndex: colorIndex, size: size)
            .fill(Theme.accountColor(colorIndex))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Hesap etiketinin baş harfini taşıyan büyük işaret.
struct AccountBadge: View {
    let account: Account
    var size: CGFloat = 22

    var body: some View {
        let lane = Theme.lane(account.colorIndex)
        Text(account.label.prefix(1).uppercased())
            .font(.system(size: size * 0.55, weight: .bold))
            .foregroundStyle(lane.ink)
            .frame(width: size, height: size)
            .background(lane.fill, in: AccountShape(colorIndex: account.colorIndex, size: size))
            .accessibilityHidden(true)
    }
}

private struct AccountShape: Shape {
    let colorIndex: Int
    let size: CGFloat

    func path(in rect: CGRect) -> Path {
        colorIndex.isMultiple(of: 2)
            ? Circle().path(in: rect)
            : RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).path(in: rect)
    }
}

// MARK: Dosya durumu

/// Dosya durumunu kısa bir kelime ve renkle gösterir.
struct StatusBadge: View {
    let status: FileStatus

    private var color: Color {
        switch status {
        case .added, .untracked: Theme.additionText
        case .deleted, .conflicted: Theme.deletionText
        case .modified, .renamed: Theme.statusModified
        }
    }

    private var word: String {
        switch status {
        case .modified: "Değişti"
        case .added, .untracked: "Yeni"
        case .deleted: "Silindi"
        case .renamed: "Taşındı"
        case .conflicted: "Çakışma"
        }
    }

    var body: some View {
        Text(word)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .fixedSize()
            .help(status.label)
    }
}

// MARK: Düğmeler ve alanlar

/// Hesap renginde dolu (ya da `prominent` kapalıyken sakin) düğme. Basınca hafifçe küçülür.
struct LaneButtonStyle: ButtonStyle {
    @Environment(\.lane) private var lane
    @Environment(\.isEnabled) private var isEnabled
    var prominent = true
    var height: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        let filled = prominent && isEnabled
        configuration.label
            .font(.system(size: 13, weight: filled ? .bold : .medium))
            .lineLimit(1)
            .layoutPriority(1)
            .padding(.horizontal, 14)
            .frame(height: height)
            .foregroundStyle(filled ? lane.ink : (isEnabled ? Color.primary : Theme.textTertiary))
            .background(filled ? lane.fill : Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .brightness(configuration.isPressed ? -0.06 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.22), value: filled)
    }
}

extension ButtonStyle where Self == LaneButtonStyle {
    static var lane: LaneButtonStyle { LaneButtonStyle() }
    static var quiet: LaneButtonStyle { LaneButtonStyle(prominent: false) }
}

private struct FieldChrome: ViewModifier {
    @FocusState private var isFocused: Bool
    @Environment(\.lane) private var lane

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isFocused ? lane.fill : Theme.lineStrong, lineWidth: isFocused ? 1.5 : 1)
            )
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

extension View {
    /// Yuvarlak köşeli, odakta hesap rengini alan metin alanı görünümü.
    func fieldChrome() -> some View { modifier(FieldChrome()) }
}
