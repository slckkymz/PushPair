import Foundation

/// Kullanıcıya gösterilecek hata: ne oldu, hangi dosyalar etkilendi, ne yapmalı.
struct GitProblem: Equatable, Sendable {
    var title: String
    var message: String
    /// Hatanın dokunduğu dosyalar (varsa).
    var files: [String] = []
    /// Kullanıcının atacağı adım.
    var nextStep: String?
    /// Git'in ham çıktısı; merak eden için.
    var detail: String?
}

/// Git'in İngilizce hata çıktısını, ne olduğunu ve ne yapılacağını söyleyen bir açıklamaya çevirir.
enum GitErrorExplainer {
    static func explain(_ raw: String) -> GitProblem {
        let text = raw.lowercased()

        if text.contains("would be overwritten by checkout") {
            return GitProblem(
                title: "Dal değiştirilemedi",
                message: "Geçmek istediğin dalda bu dosyalar farklı. Dal değişseydi, commit etmediğin değişikliklerin üzerine yazılırdı.",
                files: affectedFiles(in: raw),
                nextStep: "Değişiklikleri commit et ya da dal değiştirirken \"bu dalda bırak\" seçeneğini kullan.",
                detail: raw
            )
        }
        if text.contains("would be overwritten by merge") {
            return GitProblem(
                title: "Pull yapılamadı",
                message: "Uzak depodan gelen commit'ler, commit etmediğin bu dosyalara dokunuyor.",
                files: affectedFiles(in: raw),
                nextStep: "Önce bu değişiklikleri commit et, sonra tekrar Pull yap.",
                detail: raw
            )
        }
        if text.contains("automatic merge failed") || text.contains("conflict (") {
            return GitProblem(
                title: "Çakışma var",
                message: "Uzak depodaki değişiklikler seninkilerle aynı satırlara dokunuyor; git bunları kendisi birleştiremedi.",
                files: conflictedFiles(in: raw),
                nextStep: "Çakışan dosyalar Değişiklikler listesinde \"Çakışma\" olarak işaretli. Dosyaları açıp <<<<<<< ile >>>>>>> arasındaki kısımları düzelt, sonra commit et.",
                detail: raw
            )
        }
        if text.contains("rejected") && (text.contains("non-fast-forward") || text.contains("fetch first")) {
            return GitProblem(
                title: "Push reddedildi",
                message: "Uzak depoda sende olmayan commit'ler var.",
                nextStep: "Önce Pull yap, sonra tekrar Push et.",
                detail: raw
            )
        }
        if text.contains("authentication failed") || text.contains("could not read username") || text.contains("invalid username or") {
            return GitProblem(
                title: "GitHub kimliği kabul etmedi",
                message: "Bu hesabın token'ının süresi dolmuş ya da iptal edilmiş olabilir.",
                nextStep: "Hesaplar'ı açıp hesabı yeniden ekle.",
                detail: raw
            )
        }
        if text.contains("repository not found") {
            return GitProblem(
                title: "Repo bulunamadı",
                message: "Repo silinmiş ya da taşınmış olabilir; ya da bu hesabın repoya erişimi yok.",
                nextStep: "Reponun doğru hesaba bağlı olduğunu sağ üstten kontrol et.",
                detail: raw
            )
        }
        if text.contains("could not resolve host") || text.contains("failed to connect") || text.contains("network is unreachable") {
            return GitProblem(
                title: "Bağlantı kurulamadı",
                message: "Uzak depoya ulaşılamadı.",
                nextStep: "İnternet bağlantını kontrol edip tekrar dene.",
                detail: raw
            )
        }
        if text.contains("no tracking information") || text.contains("has no upstream branch") {
            return GitProblem(
                title: "Dal henüz yayınlanmadı",
                message: "Bu dal yalnızca bu bilgisayarda; uzak depoda karşılığı yok.",
                nextStep: "Önce Yayınla'ya bas.",
                detail: raw
            )
        }
        if text.contains("you have unmerged paths") || text.contains("unmerged files") || text.contains("you have not concluded your merge") {
            return GitProblem(
                title: "Yarım kalmış birleştirme var",
                message: "Önceki bir birleştirmede çakışan dosyalar henüz çözülmedi.",
                nextStep: "Çakışan dosyaları düzeltip commit et, sonra tekrar dene.",
                detail: raw
            )
        }

        // Git'in tanımadığımız çıktısı ham haliyle ayrıntıda durur; uygulamanın kendi mesajları olduğu gibi gösterilir.
        let looksTechnical = text.hasPrefix("fatal:") || text.hasPrefix("error:") || raw.contains("\n")
        return looksTechnical
            ? GitProblem(title: "İşlem tamamlanamadı", message: "Git bu işlemi tamamlayamadı. Ayrıntı aşağıda.", detail: raw)
            : GitProblem(title: "İşlem tamamlanamadı", message: raw)
    }

    /// "following files would be overwritten" mesajındaki dosya adları.
    static func affectedFiles(in raw: String) -> [String] {
        var files: [String] = []
        var isListing = false
        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.lowercased().contains("would be overwritten") {
                isListing = true
            } else if isListing {
                // Dosya satırları sekmeyle başlar; ilk girintisiz satırda liste biter.
                guard line.hasPrefix("\t") || line.hasPrefix(" ") else { break }
                let name = line.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { files.append(name) }
            }
        }
        return files
    }

    /// "CONFLICT (content): Merge conflict in <dosya>" satırlarındaki dosya adları.
    static func conflictedFiles(in raw: String) -> [String] {
        raw.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("CONFLICT"), let range = line.range(of: " in ", options: .backwards) else { return nil }
            return String(line[range.upperBound...])
        }
    }
}
