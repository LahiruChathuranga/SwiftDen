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
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                outBuf.append(data)
            }
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                errBuf.append(data)
            }
        }

        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { proc in
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    outBuf.append(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                    errBuf.append(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                    continuation.resume(returning: proc.terminationStatus)
                }

                do {
                    try process.run()
                } catch {
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                    return
                }

                // Close unused child-side pipe ends in parent
                try? stdinPipe.fileHandleForReading.close()
                try? stdoutPipe.fileHandleForWriting.close()
                try? stderrPipe.fileHandleForWriting.close()

                if let inputData = source.data(using: .utf8) {
                    try? stdinPipe.fileHandleForWriting.write(contentsOf: inputData)
                }
                try? stdinPipe.fileHandleForWriting.close()
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }

        let outData = outBuf.snapshot()
        let errData = errBuf.snapshot()

        guard status == 0,
              let formatted = String(data: outData, encoding: .utf8),
              !formatted.isEmpty else {
            let errText = String(data: errData, encoding: .utf8) ?? "Formatting failed"
            throw FormatError.failed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return formatted
    }
}
