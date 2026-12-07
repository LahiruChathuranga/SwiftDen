import Foundation
import Darwin

/// Captures in-process `STDOUT_FILENO` (`print(...)` from hot-loaded SwiftUI preview views)
/// and forwards chunks on `@MainActor` while also teeing to the original stdout descriptor.
@MainActor
public final class StdoutCaptureService {
    private var readSource: DispatchSourceRead?
    private var pipeWriteFD: Int32 = -1
    private var savedStdoutFD: Int32 = -1
    private var isActive = false

    public var onOutput: (@MainActor (String) -> Void)?

    public init() {}

    public func start(onOutput: @escaping @MainActor (String) -> Void) {
        self.onOutput = onOutput
        guard !isActive else { return }

        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return }

        let saved = dup(STDOUT_FILENO)
        guard saved >= 0 else {
            close(fds[0])
            close(fds[1])
            return
        }

        fflush(stdout)
        setvbuf(stdout, nil, _IONBF, 0)

        guard dup2(fds[1], STDOUT_FILENO) >= 0 else {
            close(saved)
            close(fds[0])
            close(fds[1])
            return
        }

        self.pipeWriteFD = fds[1]
        self.savedStdoutFD = saved
        self.isActive = true

        let source = Self.makeNonisolatedReadSource(readFD: fds[0], originalFD: saved) { [weak self] text in
            Task { @MainActor in
                self?.onOutput?(text)
            }
        }
        self.readSource = source
        source.resume()
    }

    public func stop() {
        guard isActive else { return }
        fflush(stdout)
        if savedStdoutFD >= 0 {
            dup2(savedStdoutFD, STDOUT_FILENO)
            close(savedStdoutFD)
            savedStdoutFD = -1
        }
        if pipeWriteFD >= 0 {
            close(pipeWriteFD)
            pipeWriteFD = -1
        }
        readSource?.cancel()
        readSource = nil
        isActive = false
    }

    private nonisolated static func makeNonisolatedReadSource(
        readFD: Int32,
        originalFD: Int32,
        onChunk: @escaping @Sendable (String) -> Void
    ) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: readFD, queue: .global(qos: .utility))
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(readFD, &buffer, buffer.count)
            guard count > 0 else { return }

            _ = buffer.withUnsafeBytes { ptr in
                write(originalFD, ptr.baseAddress, count)
            }

            let data = Data(buffer[0..<count])
            if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                onChunk(text)
            }
        }
        source.setCancelHandler {
            close(readFD)
        }
        return source
    }
}
