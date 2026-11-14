#if DEBUG
import AppKit
import SwiftUI

/// Yalnızca geliştirme derlemelerinde: `-snapshotDir <klasör>` ile başlatılınca
/// ekranları sırayla gezip pencere görüntülerini PNG olarak kaydeder ve kapanır.
///
/// İsteğe bağlı argümanlar:
/// - `-snapshotRepo <ad>`: gösterilecek repo (listede olmalı)
/// - `-snapshotAddPath <yol>`: geçici olarak listeye eklenip gösterilecek repo; sonunda kaldırılır
/// - `-snapshotDark`: koyu görünümde çek
/// - `-reimportGH`: token'ları gh CLI'dan yeniden aktar
/// - `-checkRemotes`: her reponun uzak deposuna bağlı hesapla erişimi dener, sonucu remotes.txt'ye yazar
@MainActor
enum SnapshotRunner {
    private static var started = false

    static func runIfRequested(app: AppModel) {
        guard !started, let directory = argument("-snapshotDir") else { return }
        started = true
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        Task {
            await run(app: app, directory: url)
            NSApp.terminate(nil)
        }
    }

    private static func argument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static func flag(_ name: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(name)
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private static func run(app: AppModel, directory: URL) async {
        NSApp.appearance = NSAppearance(named: flag("-snapshotDark") ? .darkAqua : .aqua)
        await pause(1.5)
        let mainWindow = NSApp.windows.first { $0.isVisible }
        let originalFrame = mainWindow?.frame
        if let mainWindow, let screen = mainWindow.screen {
            let size = NSSize(width: 1280, height: 800)
            let origin = NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.midY - size.height / 2)
            mainWindow.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        defer {
            NSApp.appearance = nil
            if let mainWindow, let originalFrame { mainWindow.setFrame(originalFrame, display: false) }
        }

        // İmza değiştiğinde eski Keychain kayıtları sorulmadan okunamaz; gh'den yeniden aktar.
        if flag("-reimportGH") {
            for login in await GHCLI.logins() {
                guard let token = await GHCLI.token(for: login) else { continue }
                _ = try? await app.addAccount(token: token, source: .ghCLI)
            }
        }

        if flag("-checkRemotes") {
            await checkRemotes(app: app, directory: directory)
        }

        var temporary: LocalRepository?
        let previousSelection = app.selectedRepoID
        if let path = argument("-snapshotAddPath") {
            let existing = app.repositories.contains { $0.path == path }
            let repository = await app.addRepository(at: URL(fileURLWithPath: path), accountID: nil)
            if !existing { temporary = repository }
        } else if let name = argument("-snapshotRepo"),
                  let repository = app.repositories.first(where: { $0.name == name }) {
            app.selectedRepoID = repository.id
        }
        defer {
            if let temporary {
                app.removeRepository(temporary)
                app.selectedRepoID = previousSelection
            }
        }

        guard let repository = app.selectedRepository else {
            await pause(1)
            capture("empty", in: directory)
            return
        }
        let model = app.viewModel(for: repository)

        await pause(3)
        capture("1-changes", in: directory)

        if let second = model.status.files.dropFirst().first {
            model.selectedPath = second.path
            model.setIncluded(false, for: second)
            model.summary = "Deneme özeti"
            await pause(1.5)
            capture("1b-changes-selected", in: directory)
            model.setIncluded(true, for: second)
            model.summary = ""
        }

        model.tab = .history
        await pause(3)
        capture("2-history", in: directory)

        model.tab = .pullRequests
        await pause(4)
        capture("3-pullrequests", in: directory)
        model.tab = .changes

        model.pendingBranchSwitch = "ornek-dal"
        await pause(2)
        capture("3b-branch-switch", in: directory)
        model.pendingBranchSwitch = nil
        await pause(1)

        model.errorMessage = "error: Your local changes to the following files would be overwritten by checkout:\n\tpackage.json\n\tsrc/payments/checkout.service.ts\nPlease commit your changes or stash them before you switch branches.\nAborting"
        await pause(2)
        capture("3c-problem", in: directory)
        model.errorMessage = nil
        await pause(1)

        app.isAddingRepository = true
        await pause(5)
        capture("4-addrepo", in: directory)
        app.isAddingRepository = false
        await pause(1)

        // Kenar çubuğu camı ve Ayarlar penceresi doğrudan yakalanamıyor; ayrı pencerelerde çiz.
        let extras = [
            hostWindow(SidebarView().environment(app).tint(Theme.brandFill), size: NSSize(width: 280, height: 640)),
            hostWindow(AccountsView().environment(app).tint(Theme.brandFill), size: NSSize(width: 880, height: 620)),
        ]
        await pause(3)
        capture("5-extras", in: directory)
        extras.forEach { $0.close() }
        await pause(0.5)
    }

    /// Her repo için: bağlı hesapla erişim başarılı mı, başka bir hesapla sonuç ne?
    private static func checkRemotes(app: AppModel, directory: URL) async {
        var lines: [String] = []
        for repository in app.repositories {
            let git = GitService(directory: repository.url)
            let remote = await git.remote()
            let kind = remote.map { $0.isSSH ? "ssh" : "https" } ?? "yok"
            var line = "\(repository.name): remote=\(kind)"
            for account in app.accounts {
                let credential = app.credential(for: account.id)
                let result = try? await git.run(["ls-remote", "--heads", "origin"], credential: credential, check: false)
                let role = account.id == repository.accountID ? "bağlı" : "diğer"
                let error = result?.errorOutput.split(separator: "\n").last.map(String.init) ?? ""
                line += " | \(role) hesap #\(account.colorIndex): \(result?.succeeded == true ? "OK" : "HATA \(error)")"
            }
            lines.append(line)
        }
        let text = lines.joined(separator: "\n") + "\n"
        try? text.write(to: directory.appendingPathComponent("remotes.txt"), atomically: true, encoding: .utf8)
    }

    private static func hostWindow(_ view: some View, size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        window.orderFront(nil)
        return window
    }

    private static func capture(_ name: String, in directory: URL) {
        for (index, window) in NSApp.windows.enumerated() where window.isVisible && window.frame.width > 200 {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { continue }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else { continue }
            try? data.write(to: directory.appendingPathComponent("\(name)-w\(index).png"))
        }
    }
}
#endif
