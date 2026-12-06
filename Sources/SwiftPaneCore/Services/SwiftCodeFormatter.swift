import Foundation

private final class LockedDataBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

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

            let outBuf = LockedDataBuffer()
            let errBuf = LockedDataBuffer()

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                outBuf.append(handle.availableData)
            }
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                errBuf.append(handle.availableData)
            }

            try process.run()

            if let inputData = source.data(using: .utf8) {
                stdinPipe.fileHandleForWriting.write(inputData)
            }
            try? stdinPipe.fileHandleForWriting.close()

            process.waitUntilExit()
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil

            outBuf.append(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            errBuf.append(stderrPipe.fileHandleForReading.readDataToEndOfFile())

            let outData = outBuf.snapshot()
            let errData = errBuf.snapshot()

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
