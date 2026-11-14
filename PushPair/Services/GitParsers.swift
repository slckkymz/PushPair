import Foundation

/// git çıktısını modele çeviren saf fonksiyonlar.
enum GitParsers {
    // MARK: Status

    /// `git status --porcelain=v2 --branch -z` çıktısını ayrıştırır.
    static func parseStatus(_ output: String) -> RepoStatus {
        var status = RepoStatus()
        var tokens = output.split(separator: "\0", omittingEmptySubsequences: true).makeIterator()

        while let token = tokens.next() {
            if token.hasPrefix("# ") {
                parseHeader(token, into: &status)
            } else if token.hasPrefix("1 ") {
                let parts = token.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: false)
                guard parts.count == 9 else { continue }
                status.files.append(FileChange(path: String(parts[8]), originalPath: nil, status: fileStatus(xy: parts[1])))
            } else if token.hasPrefix("2 ") {
                let parts = token.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: false)
                let original = tokens.next().map(String.init)
                guard parts.count == 10 else { continue }
                status.files.append(FileChange(path: String(parts[9]), originalPath: original, status: .renamed))
            } else if token.hasPrefix("u ") {
                let parts = token.split(separator: " ", maxSplits: 10, omittingEmptySubsequences: false)
                guard parts.count == 11 else { continue }
                status.files.append(FileChange(path: String(parts[10]), originalPath: nil, status: .conflicted))
            } else if token.hasPrefix("? ") {
                status.files.append(FileChange(path: String(token.dropFirst(2)), originalPath: nil, status: .untracked))
            }
        }

        status.files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return status
    }

    private static func parseHeader(_ token: Substring, into status: inout RepoStatus) {
        let parts = token.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else { return }
        let value = parts[2]
        switch parts[1] {
        case "branch.oid":
            status.hasCommits = value != "(initial)"
        case "branch.head":
            status.branch = value == "(detached)" ? nil : String(value)
        case "branch.upstream":
            status.upstream = String(value)
        case "branch.ab":
            for item in value.split(separator: " ") {
                if item.hasPrefix("+") { status.ahead = Int(item.dropFirst()) ?? 0 }
                if item.hasPrefix("-") { status.behind = Int(item.dropFirst()) ?? 0 }
            }
        default:
            break
        }
    }

    private static func fileStatus(xy: Substring) -> FileStatus {
        if xy.contains("D") { return .deleted }
        if xy.contains("A") { return .added }
        if xy.contains("R") { return .renamed }
        return .modified
    }

    // MARK: Log

    static let logFormat = "%H%x1f%h%x1f%an%x1f%ae%x1f%aI%x1f%s%x1f%b%x1e"

    /// `git log --pretty=format:<logFormat>` çıktısını ayrıştırır.
    static func parseLog(_ output: String) -> [Commit] {
        let formatter = ISO8601DateFormatter()
        return output.split(separator: "\u{1e}", omittingEmptySubsequences: true).compactMap { record in
            let fields = record.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: "\u{1f}", omittingEmptySubsequences: false)
            guard fields.count == 7 else { return nil }
            return Commit(
                sha: String(fields[0]),
                shortSHA: String(fields[1]),
                authorName: String(fields[2]),
                authorEmail: String(fields[3]),
                date: formatter.date(from: String(fields[4])) ?? .distantPast,
                subject: String(fields[5]),
                body: fields[6].trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    // MARK: Diff

    /// Birleşik (unified) diff çıktısını dosya bazında ayrıştırır.
    static func parseDiff(_ output: String) -> [FileDiff] {
        var result: [FileDiff] = []
        var current: FileDiff?
        var inHunk = false
        var oldLine = 0
        var newLine = 0
        var nextID = 0

        func flush() {
            if let current { result.append(current) }
            current = nil
        }

        for line in output.components(separatedBy: "\n") {
            if line.hasPrefix("diff --git ") {
                flush()
                current = FileDiff(path: pathFromHeader(line))
                inHunk = false
                continue
            }
            guard current != nil else { continue }

            if line.hasPrefix("@@") {
                let numbers = hunkStart(line)
                oldLine = numbers.old
                newLine = numbers.new
                inHunk = true
                current?.lines.append(DiffLine(id: nextID, kind: .hunk, oldNumber: nil, newNumber: nil, text: line))
                nextID += 1
                continue
            }

            if !inHunk {
                if line.hasPrefix("new file mode") {
                    current?.status = .added
                } else if line.hasPrefix("deleted file mode") {
                    current?.status = .deleted
                } else if line.hasPrefix("rename from ") {
                    current?.oldPath = String(line.dropFirst("rename from ".count))
                    current?.status = .renamed
                } else if line.hasPrefix("rename to ") {
                    current?.path = String(line.dropFirst("rename to ".count))
                } else if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
                    current?.isBinary = true
                } else if line.hasPrefix("+++ b/") {
                    current?.path = String(line.dropFirst(6))
                } else if line.hasPrefix("--- a/"), current?.status == .deleted {
                    current?.path = String(line.dropFirst(6))
                }
                continue
            }

            let text = String(line.dropFirst())
            switch line.first {
            case "+":
                current?.lines.append(DiffLine(id: nextID, kind: .addition, oldNumber: nil, newNumber: newLine, text: text))
                current?.additions += 1
                newLine += 1
            case "-":
                current?.lines.append(DiffLine(id: nextID, kind: .deletion, oldNumber: oldLine, newNumber: nil, text: text))
                current?.deletions += 1
                oldLine += 1
            case " ":
                current?.lines.append(DiffLine(id: nextID, kind: .context, oldNumber: oldLine, newNumber: newLine, text: text))
                oldLine += 1
                newLine += 1
            default:
                // "\ No newline at end of file" ve sondaki boş satır.
                continue
            }
            nextID += 1
        }
        flush()
        return result
    }

    /// "diff --git a/X b/X" satırından yolu çıkarır (yeniden adlandırma olmayan durum).
    private static func pathFromHeader(_ line: String) -> String {
        let rest = line.dropFirst("diff --git a/".count)
        let half = (rest.count - 3) / 2
        guard half > 0 else { return String(rest) }
        return String(rest.prefix(half))
    }

    /// "@@ -12,9 +14,21 @@" satırından başlangıç satır numaralarını çıkarır.
    private static func hunkStart(_ line: String) -> (old: Int, new: Int) {
        var old = 0
        var new = 0
        for part in line.split(separator: " ") {
            if part.hasPrefix("-"), let value = Int(part.dropFirst().split(separator: ",").first ?? "") {
                old = value
            } else if part.hasPrefix("+"), let value = Int(part.dropFirst().split(separator: ",").first ?? "") {
                new = value
                break
            }
        }
        return (old, new)
    }

    // MARK: Remote

    /// GitHub tarzı remote adresini (https veya ssh) ayrıştırır.
    static func parseRemote(_ raw: String) -> RemoteInfo? {
        let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return nil }

        var host: String
        var path: String
        var isSSH = false

        if let range = url.range(of: "://") {
            let scheme = url[..<range.lowerBound].lowercased()
            isSSH = scheme == "ssh"
            var rest = url[range.upperBound...]
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            var authority = rest[..<slash]
            rest = rest[rest.index(after: slash)...]
            if let at = authority.lastIndex(of: "@") { authority = authority[authority.index(after: at)...] }
            if let colon = authority.firstIndex(of: ":") { authority = authority[..<colon] }
            host = String(authority)
            path = String(rest)
        } else if let colon = url.firstIndex(of: ":") {
            // scp biçimi: git@github.com:owner/repo.git
            var authority = url[..<colon]
            if let at = authority.lastIndex(of: "@") { authority = authority[authority.index(after: at)...] }
            host = String(authority)
            path = String(url[url.index(after: colon)...])
            isSSH = true
        } else {
            return nil
        }

        if path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix(".git") { path.removeLast(4) }
        let components = path.split(separator: "/")
        guard components.count >= 2, !host.isEmpty else { return nil }
        host = host.lowercased()
        return RemoteInfo(
            host: host,
            owner: String(components[components.count - 2]),
            name: String(components[components.count - 1]),
            isSSH: isSSH
        )
    }
}
