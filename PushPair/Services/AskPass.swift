import Foundation

/// git'in kullanıcı adı ve parola sorduğunda çağırdığı küçük yardımcı betik.
/// Değerler betiğe yazılmaz; yalnızca o komutun ortam değişkenlerinden okunur.
enum AskPass {
    static let usernameKey = "PUSHPAIR_USERNAME"
    static let tokenKey = "PUSHPAIR_TOKEN"

    private static let script = """
    #!/bin/sh
    case "$1" in
    Username*) printf '%s\\n' "$\(usernameKey)" ;;
    *) printf '%s\\n' "$\(tokenKey)" ;;
    esac

    """

    static func scriptPath() throws -> String {
        let url = try AppPaths.supportDirectory().appendingPathComponent("askpass.sh")
        let fileManager = FileManager.default
        let existing = try? String(contentsOf: url, encoding: .utf8)
        if existing != script {
            try script.write(to: url, atomically: true, encoding: .utf8)
        }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url.path
    }
}

enum AppPaths {
    static func supportDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = base.appendingPathComponent("PushPair", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
