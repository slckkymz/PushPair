# PushPair tasarım notu

Tarih: 2026-11-14

## Amaç

GitHub Desktop tek hesapla çalışıyor. PushPair, aynı Mac'te birden fazla GitHub hesabını (kişisel ve şirket) yan yana kullanmayı sağlar. Her repo tek bir hesaba bağlanır; push, pull, clone ve commit kimliği o hesaptan gelir.

## Kararlar

- **Teknoloji:** Native SwiftUI, macOS 15+, Swift 6. Üçüncü parti bağımlılık yok.
- **Git:** Sistemdeki `git` komutu `Process` ile çalıştırılır.
- **Kimlik doğrulama:** Token, yalnızca ilgili komuta `GIT_ASKPASS` yardımcısı ve ortam değişkeniyle verilir. `-c credential.helper=` ile sistemdeki kayıtlı kimlik devre dışı kalır. Global git ayarları ve `gh` oturumu değişmez.
- **Commit kimliği:** Repo bir hesaba bağlanınca `user.name` ve `user.email` reponun yerel ayarına yazılır.
- **Saklama:** Token'lar Keychain'de; hesap listesi ve repo–hesap eşlemesi `~/Library/Application Support/PushPair/state.json` içinde.
- **Giriş yolları:** gh CLI'dan içe aktarma, Personal Access Token, tarayıcı ile giriş (OAuth device flow; kullanıcının kendi OAuth App Client ID'si gerekir).
- **App Sandbox kapalı:** `git` çalıştırmak ve keyfi klasörlere erişmek için. Uygulama kişisel kullanım içindir.

## Katmanlar

1. **Arayüz:** Kenar çubuğu, Değişiklikler, Geçmiş, Pull Request, Hesaplar, Repo ekle.
2. **Servisler:** `AppModel` (hesaplar, repolar), `RepoViewModel`, `GitService`, `GitParsers`, `GitHubAPI`, `GHCLI`, `DeviceFlow`.
3. **Sistem:** Keychain, Application Support, `/usr/bin/git`, `api.github.com`.

## İlk sürümde olmayanlar

Satır bazında staging, merge conflict arayüzü, stash, GitHub Enterprise. SSH remote'lu repolarda hesap seçimi kimlik doğrulamayı etkilemez.
