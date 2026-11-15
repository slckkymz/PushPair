import SwiftUI

/// Hatanın ne olduğunu, hangi dosyaları etkilediğini ve ne yapılacağını ayrı ayrı gösteren kart.
/// Sistem sheet'i yerine pencere içinde katman olarak gösterilir; başka bir sheet kapanırken de güvenle açılır.
struct ProblemSheet: View {
    let problem: GitProblem
    let close: () -> Void

    @State private var showsDetail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.statusModified)
                    .frame(width: 36, height: 36)
                    .background(Theme.statusModified.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text(problem.title)
                        .font(.system(size: 18, weight: .bold))
                    Text(problem.message)
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !problem.files.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(problem.files.count == 1 ? "Etkilenen dosya" : "Etkilenen \(problem.files.count) dosya")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(problem.files, id: \.self) { file in
                                Text(file)
                                    .font(.system(size: 12, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.head)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(12)
                        .textSelection(.enabled)
                    }
                    .frame(maxHeight: 132)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if let nextStep = problem.nextStep {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ne yapmalısın?")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(nextStep)
                        .font(.system(size: 14, weight: .medium))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let detail = problem.detail, showsDetail {
                ScrollView {
                    Text(detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(maxHeight: 120)
                .fixedSize(horizontal: false, vertical: true)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .transition(.opacity)
            }

            HStack(spacing: 8) {
                if problem.detail != nil {
                    Button(showsDetail ? "Teknik ayrıntıyı gizle" : "Teknik ayrıntıyı göster") {
                        showsDetail.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Tamam", action: close)
                    .buttonStyle(.lane)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(Theme.ground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.lineStrong))
        .shadow(color: .black.opacity(0.28), radius: 30, y: 12)
        .onExitCommand(perform: close)
        .accessibilityAddTraits(.isModal)
        .animation(.easeOut(duration: 0.18), value: showsDetail)
        .onAppear { showsDetail = problem.nextStep == nil && problem.detail != nil }
    }
}
