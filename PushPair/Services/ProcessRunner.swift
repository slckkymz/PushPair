import Foundation

struct ProcessResult: Sendable {
    let status: Int32
    let stdout: Data
    let stderr: Data

    var succeeded: Bool { status == 0 }
    var output: String { String(decoding: stdout, as: UTF8.self) }
    var errorOutput: String { String(decoding: stderr, as: UTF8.self) }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}

enum ProcessRunner {
    /// Komutu arka planda çalıştırır; stdout ve stderr'i tamamen okuyup döner.
    static func run(
        _ executable: URL,
        arguments: [String],
        directory: URL? = nil,
        environment: [String: String] = [:]
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.currentDirectoryURL = directory

                var env = ProcessInfo.processInfo.environment
                // Arayüz uygulamalarında PATH kısadır; Homebrew araçları (git-lfs vb.) bulunabilsin.
                let path = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + path
                env.merge(environment) { _, new in new }
                process.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                // İki boruyu aynı anda oku; biri dolarsa süreç kilitlenmesin.
                let errHandle = errPipe.fileHandleForReading
                let errBox = DataBox()
                let group = DispatchGroup()
                DispatchQueue.global(qos: .userInitiated).async(group: group) {
                    errBox.data = errHandle.readDataToEndOfFile()
                }
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()

                continuation.resume(returning: ProcessResult(
                    status: process.terminationStatus,
                    stdout: outData,
                    stderr: errBox.data
                ))
            }
        }
    }
}
