import AppKit
import SwiftUI

/// Açılış ekranı: logodaki mavi ve turuncu ok iki yandan yükselip buluşur, kesiştikleri yerde mor belirir.
/// Pencere göründükten sonra yaklaşık üç saniye sürer; tıklayınca hemen kapanır.
struct SplashView: View {
    let finish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrowsIn = false
    @State private var joined = false
    @State private var nameIn = false

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                arrow("LogoOrange")
                    .offset(x: arrowsIn ? 0 : 18, y: arrowsIn ? 0 : 34)
                    .opacity(arrowsIn ? 1 : 0)
                    .animation(rise.delay(0.16), value: arrowsIn)
                arrow("LogoPurple")
                    .opacity(joined ? 1 : 0)
                    .animation(.easeOut(duration: 0.45), value: joined)
                arrow("LogoBlue")
                    .offset(x: arrowsIn ? 0 : -18, y: arrowsIn ? 0 : 34)
                    .opacity(arrowsIn ? 1 : 0)
                    .animation(rise, value: arrowsIn)
            }
            .frame(width: 124, height: 108)
            .accessibilityHidden(true)

            Text("PushPair")
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.6)
                .opacity(nameIn ? 1 : 0)
                .offset(y: nameIn || reduceMotion ? 0 : 8)
                .animation(.easeOut(duration: 0.45), value: nameIn)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground)
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PushPair açılıyor")
        .task { await play() }
    }

    private var rise: Animation {
        reduceMotion ? .easeOut(duration: 0.25) : .spring(response: 0.85, dampingFraction: 0.74)
    }

    private func arrow(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
    }

    private func play() async {
        // Pencere ekrana gelmeden başlarsa animasyon görülmeden biter; görünür olmasını bekle.
        for _ in 0..<60 {
            let isOnScreen = NSApp.windows.contains { $0.isVisible && $0.occlusionState.contains(.visible) }
            if isOnScreen { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .milliseconds(250))
        arrowsIn = true
        try? await Task.sleep(for: .milliseconds(reduceMotion ? 200 : 650))
        joined = true
        try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 250))
        nameIn = true
        #if DEBUG
        // Ekran görüntüsü alınırken açılış ekranı yerinde kalsın.
        if ProcessInfo.processInfo.arguments.contains("-holdSplash") { return }
        #endif
        try? await Task.sleep(for: .milliseconds(1500))
        finish()
    }
}
