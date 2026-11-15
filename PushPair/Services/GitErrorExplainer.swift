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
                title: "Branch değiştirilemedi",
                message: "Geçmek istediğin branch'te bu dosyaların farklı bir hali var. Branch değişseydi commit etmediğin değişiklikler kaybolurdu.",
                files: affectedFiles(in: raw),
                nextStep: "Önce değişikliklerini commit et ya da branch değiştirirken \"bu branch'te beklet\" seçeneğini kullan.",
                detail: raw
            )
        }
        if text.contains("would be overwritten by merge") {
            return GitProblem(
                title: "Pull yapılamadı",
                message: "GitHub'dan gelen commit'ler, senin henüz commit etmediğin bu dosyaları da değiştiriyor.",
                files: affectedFiles(in: raw),
                nextStep: "Önce kendi değişikliklerini commit et, sonra tekrar Pull yap.",
                detail: raw
            )
        }
        if text.contains("automatic merge failed") || text.contains("conflict (") {
            return GitProblem(
                title: "Çakışma var",
                message: "Aynı satırlar hem sende hem gelen commit'lerde değişmiş; hangisinin kalacağına senin karar vermen gerekiyor.",
                files: conflictedFiles(in: raw),
                nextStep: "Değişiklikler listesinde \"Çakışma\" yazan dosyaları seç, kalmasını istediğin hali işaretle ve commit et.",
                detail: raw
            )
        }
        if text.contains("rejected") && (text.contains("non-fast-forward") || text.contains("fetch first")) {
            return GitProblem(
                title: "Push yapılamadı",
                message: "GitHub'da sende olmayan yeni commit'ler var.",
                nextStep: "Önce Pull yap, sonra tekrar Push et.",
                detail: raw
            )
        }
        if text.contains("authentication failed") || text.contains("could not read username") || text.contains("invalid username or") {
            return GitProblem(
                title: "GitHub girişi kabul edilmedi",
                message: "Bu hesabın token'ının süresi dolmuş ya da token iptal edilmiş olabilir.",
                nextStep: "Hesaplar ekranından hesabı yeniden ekle.",
                detail: raw
            )
        }
        if text.contains("repository not found") {
            return GitProblem(
                title: "Repo bulunamadı",
                message: "Repo silinmiş ya da taşınmış olabilir. Bu hesabın repoya erişim izni de olmayabilir.",
                nextStep: "Sağ üstten reponun doğru hesaba bağlı olduğunu kontrol et.",
                detail: raw
            )
        }
        if text.contains("could not resolve host") || text.contains("failed to connect") || text.contains("network is unreachable") {
            return GitProblem(
                title: "GitHub'a bağlanılamadı",
                message: "İnternet bağlantısı yok ya da GitHub'a şu an ulaşılamıyor.",
                nextStep: "Bağlantını kontrol edip tekrar dene.",
                detail: raw
            )
        }
        if text.contains("no tracking information") || text.contains("has no upstream branch") {
            return GitProblem(
                title: "Branch henüz yayınlanmadı",
                message: "Bu branch yalnızca senin bilgisayarında; GitHub'da henüz yok.",
                nextStep: "Önce Yayınla'ya bas.",
                detail: raw
            )
        }
        if text.contains("is not fully merged") {
            return GitProblem(
                title: "Branch silinmedi",
                message: "Bu branch'teki bazı commit'ler başka hiçbir branch'te yok; branch silinirse onlar da silinir.",
                nextStep: "Önce branch'i merge et. Commit'lere ihtiyacın yoksa \"Yine de sil\" diyebilirsin.",
                detail: raw
            )
        }
        if text.contains("already exists") && text.contains("branch") {
            return GitProblem(
                title: "Bu adda bir branch zaten var",
                message: "Aynı adı kullanan başka bir branch var.",
                nextStep: "Farklı bir ad yaz.",
                detail: raw
            )
        }
        if text.contains("you have unmerged paths") || text.contains("unmerged files") || text.contains("you have not concluded your merge") {
            return GitProblem(
                title: "Yarım kalmış bir merge var",
                message: "Önceki merge'de çıkan çakışmalar henüz çözülmedi.",
                nextStep: "Önce çakışmaları çözüp commit et, sonra tekrar dene.",
                detail: raw
            )
        }

        // Git'in tanımadığımız çıktısı ham haliyle ayrıntıda durur; uygulamanın kendi mesajları olduğu gibi gösterilir.
        let looksTechnical = text.hasPrefix("fatal:") || text.hasPrefix("error:") || raw.contains("\n")
        return looksTechnical
            ? GitProblem(title: "İşlem yapılamadı", message: "Git bu işlemi tamamlayamadı. Teknik ayrıntı aşağıda.", detail: raw)
            : GitProblem(title: "İşlem yapılamadı", message: raw)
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
