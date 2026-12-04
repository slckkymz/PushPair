<p align="center">
  <img src="pushpair_logo.svg" alt="PushPair" height="72">
</p>

# PushPair

macOS için, birden fazla GitHub hesabıyla çalışanlara yönelik git istemcisi.

İş ve kişisel hesabını aynı bilgisayarda kullanıyorsan hangi reponun hangi hesapla push edeceğini PushPair takip eder. Her repo tek bir hesaba bağlanır; commit kimliği, push, pull ve fetch o hesapla yapılır. SSH ayarı ya da `gh auth switch` gerekmez.

## Neler yapar

- **Birden fazla hesap:** Hesapları tarayıcıyla giriş yaparak, token ile ya da `gh` CLI'dan aktararak ekle. Token'lar Keychain'de saklanır.
- **Hesabı kendisi bulur:** Bir repo eklediğinde, o repoya push yetkisi olan hesap kendiliğinden seçilir; kuruluş repolarında da çalışır.
- **Günlük git işleri:** Değişiklikleri gör, dosya seçerek commit et, push, pull, fetch. Son commit'i ya da bir dosyadaki değişiklikleri geri al.
- **Branch'ler:** Oluştur, değiştir, yeniden adlandır, sil, merge et. Commit edilmemiş değişiklikle branch değiştirirken değişiklikleri yanında götürebilir ya da eski branch'te bırakabilirsin.
- **Çakışma çözme:** Merge çakışmalarını dosya dosya, uygulamanın içinde çöz.
- **Pull request:** Açık PR'ları gör, yeni PR aç.
- **Anlaşılır hatalar:** Git'in hata çıktısı yerine ne olduğunu ve ne yapman gerektiğini söyler.

## Kurulum

1. [Son sürümü indir](https://github.com/slckkymz/PushPair/releases/latest) (`PushPair-x.y.z.dmg`).
2. DMG'yi aç ve PushPair'i Uygulamalar klasörüne sürükle.

Uygulama Apple tarafından onaylıdır (notarized); Intel ve Apple Silicon Mac'lerde çalışır.

**Gereksinim:** macOS 15 ya da üstü ve kurulu bir git (Xcode Command Line Tools yeterli).

## Kaynaktan derleme

Xcode 16 ya da üstü gerekir. Üçüncü taraf bağımlılık yoktur.

```bash
xcodebuild -project PushPair.xcodeproj -scheme PushPair -configuration Debug -derivedDataPath build build
```

Testler:

```bash
xcodebuild -project PushPair.xcodeproj -scheme PushPair -configuration Debug -derivedDataPath build -destination 'platform=macOS' test
```

Kendi makinende imzalamak için Xcode'da hedefin "Signing & Capabilities" bölümünden kendi takımını seç.

## Lisans

[MIT](LICENSE)
