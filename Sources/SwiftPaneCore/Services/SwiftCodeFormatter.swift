import Foundation

public enum SwiftCodeFormatter {
    public enum FormatError: LocalizedError, Sendable {
        case failed(String)

        public var errorDescription: String? {
            switch self {
            case .failed(let msg): return msg
            }
        }
    }

    /// Formats Swift source code using the installed Xcode toolchain's `xcrun swift format`.
    public static func format(_ source: String) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            process.arguments = ["swift", "format"]

            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            try process.run()

            if let inputData = source.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(inputData)
            }
            try? stdinPipe.fileHandleForWriting.close()

            let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            guard process.terminationStatus == 0,
                  let formatted = String(data: outData, encoding: .utf8),
                  !formatted.isEmpty else {
                let errText = String(data: errData, encoding: .utf8) ?? "Formatting failed"
                throw FormatError.failed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return formatted
        }.value
    }
}
