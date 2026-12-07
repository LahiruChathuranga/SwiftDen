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
            // Note: savedStdoutFD is closed inside readSource's cancel handler
            // so the background DispatchSourceRead never writes to a closed/reused FD.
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
        let utf8Buffer = UTF8StreamDecoder()
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(readFD, &buffer, buffer.count)
            if count == 0 {
                let flushed = utf8Buffer.flush()
                if !flushed.isEmpty { onChunk(flushed) }
                source.cancel()
                return
            }
            if count < 0 {
                if errno == EINTR || errno == EAGAIN { return }
                source.cancel()
                return
            }

            _ = buffer.withUnsafeBytes { ptr in
                write(originalFD, ptr.baseAddress, count)
            }

            let text = utf8Buffer.decode(Data(buffer[0..<count]))
            if !text.isEmpty {
                onChunk(text)
            }
        }
        source.setCancelHandler {
            close(readFD)
            if originalFD >= 0 {
                close(originalFD)
            }
        }
        return source
    }
}

/// Thread-safe incremental UTF-8 decoder that buffers incomplete trailing multi-byte sequences
/// (1–3 bytes) across OS pipe read boundaries so characters like `→`, `✓`, emoji, or CJK
/// are never dropped when a read splits a character.
public final class UTF8StreamDecoder: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()

    public init() {}

    public func decode(_ chunk: Data) -> String {
        guard !chunk.isEmpty else { return "" }
        lock.lock()
        defer { lock.unlock() }

        pending.append(chunk)
        let splitIndex = Self.validUTF8PrefixLength(in: pending)
        guard splitIndex > 0 else { return "" }

        let ready = pending.prefix(splitIndex)
        pending.removeFirst(splitIndex)
        return String(decoding: ready, as: UTF8.self)
    }

    public func flush() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard !pending.isEmpty else { return "" }
        let remaining = pending
        pending.removeAll(keepingCapacity: false)
        return String(decoding: remaining, as: UTF8.self)
    }

    /// Returns the number of bytes from the start of `data` that do not end in an incomplete
    /// trailing UTF-8 sequence (at most the last 3 bytes are checked).
    private static func validUTF8PrefixLength(in data: Data) -> Int {
        let count = data.count
        guard count > 0 else { return 0 }

        // Walk back up to 3 bytes to find the start byte of the final sequence
        let maxLookback = min(3, count)
        for back in 1...maxLookback {
            let idx = data.index(data.endIndex, offsetBy: -back)
            let byte = data[idx]
            // Continuation byte: 10xxxxxx
            if (byte & 0xC0) == 0x80 {
                continue
            }
            // Single-byte ASCII: 0xxxxxxx -> complete
            if (byte & 0x80) == 0 {
                return count
            }
            // Multi-byte leading byte: determine expected sequence length
            let expectedLength: Int
            if (byte & 0xE0) == 0xC0 {
                expectedLength = 2
            } else if (byte & 0xF0) == 0xE0 {
                expectedLength = 3
            } else if (byte & 0xF8) == 0xF0 {
                expectedLength = 4
            } else {
                // Invalid leading byte; let String(decoding:as:) replace it immediately
                return count
            }
            return back < expectedLength ? (count - back) : count
        }
        return count
    }
}
