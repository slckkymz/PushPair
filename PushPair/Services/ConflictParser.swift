import Foundation

/// Çakışma işaretli (<<<<<<< ======= >>>>>>>) bir dosyanın parçaları.
enum ConflictSegment: Equatable, Sendable {
    /// Çakışmayan satırlar.
    case text([String])
    /// Bir çakışma: bu daldaki hali ve gelen hali.
    case conflict(ours: [String], theirs: [String])
}

enum ConflictChoice: Sendable {
    case ours, theirs, both
}

enum ConflictParser {
    /// Dosya metnini çakışan ve çakışmayan parçalara ayırır. İşaretler bozuksa nil döner.
    static func parse(_ text: String) -> [ConflictSegment]? {
        enum Section { case plain, ours, base, theirs }

        var segments: [ConflictSegment] = []
        var plain: [String] = []
        var ours: [String] = []
        var theirs: [String] = []
        var section = Section.plain

        for line in text.components(separatedBy: "\n") {
            switch section {
            case .plain:
                if line.hasPrefix("<<<<<<<") {
                    if !plain.isEmpty { segments.append(.text(plain)) }
                    plain = []
                    section = .ours
                } else {
                    plain.append(line)
                }
            case .ours:
                if line.hasPrefix("|||||||") {
                    section = .base
                } else if line.hasPrefix("=======") {
                    section = .theirs
                } else {
                    ours.append(line)
                }
            case .base:
                // diff3 biçimindeki ortak ata bölümü gösterilmez.
                if line.hasPrefix("=======") { section = .theirs }
            case .theirs:
                if line.hasPrefix(">>>>>>>") {
                    segments.append(.conflict(ours: ours, theirs: theirs))
                    ours = []
                    theirs = []
                    section = .plain
                } else {
                    theirs.append(line)
                }
            }
        }
        guard section == .plain else { return nil }
        if !plain.isEmpty { segments.append(.text(plain)) }
        return segments
    }

    static func conflictCount(in segments: [ConflictSegment]) -> Int {
        segments.reduce(0) { count, segment in
            if case .conflict = segment { count + 1 } else { count }
        }
    }

    /// Her çakışma için yapılan seçime göre dosyanın son halini üretir.
    /// `choices`, çakışmaların sırasıyla (0, 1, 2…) eşleşir; eksik seçim varsa nil döner.
    static func resolve(_ segments: [ConflictSegment], choices: [Int: ConflictChoice]) -> String? {
        var lines: [String] = []
        var index = 0
        for segment in segments {
            switch segment {
            case .text(let text):
                lines += text
            case .conflict(let ours, let theirs):
                guard let choice = choices[index] else { return nil }
                switch choice {
                case .ours: lines += ours
                case .theirs: lines += theirs
                case .both: lines += ours + theirs
                }
                index += 1
            }
        }
        return lines.joined(separator: "\n")
    }
}
