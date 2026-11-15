import SwiftUI

/// Yerel depo ile uzak depo arasındaki hat. Gönderilmeyi bekleyen commit'ler solda dolu,
/// alınmayı bekleyenler sağda içi boş nokta olarak durur; push ve pull sırasında hat boyunca akarlar.
struct PushTrack: View {
    let model: RepoViewModel

    @Environment(\.lane) private var lane
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrivals = 0

    private static let dotLimit = 5

    private var status: RepoStatus { model.status }
    private var isPublished: Bool { status.upstream != nil }
    private var isSynced: Bool { isPublished && status.ahead == 0 && status.behind == 0 }
    private var needsPush: Bool { status.branch != nil && (!isPublished || status.ahead > 0) }

    /// Yayınlanmamış dal, gönderilecek tek bir nokta olarak gösterilir.
    private var outgoing: Int {
        guard status.branch != nil else { return 0 }
        return isPublished ? min(status.ahead, Self.dotLimit) : 1
    }

    private var incoming: Int { min(status.behind, Self.dotLimit) }

    var body: some View {
        HStack(spacing: 16) {
            endpoint(title: "Bu bilgisayar", text: localText, color: Theme.textSecondary)
                .frame(width: 190, alignment: .leading)

            track
                .frame(minWidth: 100, maxWidth: .infinity)
                .frame(height: 40)
                .accessibilityHidden(true)

            endpoint(title: remoteTitle, text: remoteText, color: isSynced ? lane.text : Theme.textSecondary)
                .frame(width: 140, alignment: .leading)

            HStack(spacing: 8) {
                Button("Fetch") { Task { await model.fetch() } }
                    .buttonStyle(.quiet)
                    .help("GitHub'da yeni commit var mı diye bak")

                Button(status.behind > 0 ? "Pull \(status.behind)" : "Pull") { Task { await model.pull() } }
                    .buttonStyle(.quiet)
                    .disabled(!isPublished)
                    .help("GitHub'daki yeni commit'leri indir")

                Button {
                    Task { await model.push() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                        Text(pushTitle)
                            .contentTransition(.numericText())
                    }
                    .frame(width: 104)
                }
                .buttonStyle(LaneButtonStyle(prominent: needsPush))
                .disabled(status.branch == nil)
                .help(isPublished ? "Commit'lerini GitHub'a gönder" : "Bu branch'i GitHub'a gönder")
            }
            .disabled(model.isBusy)
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .frame(height: 84)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.easeOut(duration: 0.25), value: isSynced)
        .onChange(of: isSynced) { _, synced in
            if synced { arrivals += 1 }
        }
    }

    private func endpoint(title: String, text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(color)
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    // MARK: Hat

    private var track: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let nodeX = width - 18

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.lineStrong)
                    .frame(width: max(nodeX, 0), height: 2)

                ForEach(0..<incoming, id: \.self) { index in
                    let rest = nodeX - 22 - CGFloat(index) * 20
                    let moving = model.isPulling
                    Circle()
                        .strokeBorder(lane.fill, lineWidth: 2)
                        .frame(width: 12, height: 12)
                        .opacity(moving ? 0 : 1)
                        .animation(fade(order: index), value: moving)
                        .offset(x: moving && !reduceMotion ? 6 : rest)
                        .animation(flight(order: index), value: moving)
                        .transition(.scale.combined(with: .opacity))
                }

                ForEach(0..<outgoing, id: \.self) { index in
                    let rest = 6 + CGFloat(index) * 20
                    let moving = model.isPushing
                    // En öndeki nokta önce kalkar.
                    let order = outgoing - 1 - index
                    Circle()
                        .fill(lane.fill)
                        .frame(width: 12, height: 12)
                        .opacity(moving ? 0 : 1)
                        .animation(fade(order: order), value: moving)
                        .offset(x: moving && !reduceMotion ? nodeX + 3 : rest)
                        .animation(flight(order: order), value: moving)
                        .transition(.scale.combined(with: .opacity))
                }

                node.offset(x: nodeX)
            }
            .frame(width: width, height: proxy.size.height, alignment: .leading)
            .animation(.spring(response: 0.35, dampingFraction: 0.55), value: outgoing)
            .animation(.spring(response: 0.35, dampingFraction: 0.55), value: incoming)
        }
    }

    /// Uzak depoyu temsil eden halka; güncelken dolar, yeni commit ulaşınca bir kez dalga yayar.
    private var node: some View {
        Circle()
            .fill(isSynced ? lane.fill : Theme.panel)
            .overlay(Circle().strokeBorder(isSynced || model.isPushing ? lane.fill : Theme.textTertiary, lineWidth: 2))
            .frame(width: 18, height: 18)
            .background {
                if !reduceMotion {
                    Circle()
                        .stroke(lane.fill, lineWidth: 2)
                        .phaseAnimator([0, 1, 2], trigger: arrivals) { ring, phase in
                            ring
                                .scaleEffect(phase == 2 ? 2.4 : 1)
                                .opacity(phase == 1 ? 0.7 : 0)
                        } animation: { phase in
                            phase == 2 ? .easeOut(duration: 0.7) : .linear(duration: 0.01)
                        }
                }
            }
    }

    private func flight(order: Int) -> Animation {
        .timingCurve(0.5, 0, 0.15, 1, duration: 0.72).delay(Double(order) * 0.11)
    }

    private func fade(order: Int) -> Animation {
        reduceMotion
            ? .easeOut(duration: 0.2)
            : .easeIn(duration: 0.16).delay(0.56 + Double(order) * 0.11)
    }

    // MARK: Metinler

    private var localText: String {
        if status.branch == nil { return "Branch seçili değil" }
        if !isPublished { return "Branch henüz GitHub'da yok" }
        return status.ahead > 0 ? "\(status.ahead) commit push bekliyor" : "Push bekleyen commit yok"
    }

    private var remoteTitle: String {
        guard let remote = model.remote else { return "Remote" }
        return remote.isGitHub ? "GitHub" : remote.host
    }

    private var remoteText: String {
        if model.isPushing { return "Push ediliyor…" }
        if model.isPulling { return "Pull ediliyor…" }
        if !isPublished { return "Branch yayınlanmadı" }
        if status.behind > 0 { return "\(status.behind) yeni commit var" }
        return status.ahead > 0 ? "\(status.ahead) commit eksik" : "Güncel"
    }

    private var pushTitle: String {
        if model.isPushing { return "Push ediliyor" }
        if !isPublished { return "Yayınla" }
        return status.ahead > 0 ? "Push \(status.ahead)" : "Push"
    }
}
