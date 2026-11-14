#if DEBUG
import SwiftUI

/// Yalnızca geliştirme derlemelerinde: hata açıklamalarını gerçek bir hata üretmeden görmek için
/// menü çubuğuna "Hata örnekleri" menüsünü ekler. Örnekler git'in gerçek çıktılarıdır.
struct ErrorSampleCommands: Commands {
    let app: AppModel

    private static let samples: [(title: String, raw: String)] = [
        ("Dal değiştirme: üzerine yazılacak dosyalar", """
        error: Your local changes to the following files would be overwritten by checkout:
        \tpackage.json
        \tsrc/payments/checkout.service.ts
        Please commit your changes or stash them before you switch branches.
        Aborting
        """),
        ("Pull: üzerine yazılacak dosyalar", """
        error: Your local changes to the following files would be overwritten by merge:
        \tpackage.json
        Please commit your changes or stash them before you merge.
        Aborting
        """),
        ("Pull: birleştirme çakışması", """
        Auto-merging package.json
        CONFLICT (content): Merge conflict in package.json
        Automatic merge failed; fix conflicts and then commit the result.
        """),
        ("Push: reddedildi", """
        To https://github.com/ornek/repo.git
         ! [rejected]        main -> main (fetch first)
        error: failed to push some refs to 'https://github.com/ornek/repo.git'
        """),
        ("Kimlik kabul edilmedi", """
        remote: Invalid username or token. Password authentication is not supported for Git operations.
        fatal: Authentication failed for 'https://github.com/ornek/repo.git/'
        """),
        ("Repo bulunamadı", """
        remote: Repository not found.
        fatal: repository 'https://github.com/ornek/repo.git/' not found
        """),
        ("Bağlantı yok", "fatal: unable to access 'https://github.com/ornek/repo.git/': Could not resolve host: github.com"),
        ("Dal yayınlanmamış", """
        There is no tracking information for the current branch.
        Please specify which branch you want to merge with.
        """),
        ("Yarım kalmış birleştirme", """
        error: Pulling is not possible because you have unmerged files.
        fatal: Exiting because of an unresolved conflict.
        """),
        ("Tanınmayan hata (ham gösterilir)", "fatal: bad object refs/heads/ornek"),
    ]

    var body: some Commands {
        CommandMenu("Hata örnekleri") {
            ForEach(Self.samples, id: \.title) { sample in
                Button(sample.title) {
                    guard let repository = app.selectedRepository else { return }
                    app.viewModel(for: repository).errorMessage = sample.raw
                }
            }
        }
    }
}
#endif
