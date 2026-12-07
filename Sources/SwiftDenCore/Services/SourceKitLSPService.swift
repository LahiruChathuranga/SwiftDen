import Foundation
import os

public struct LSPHoverInfo: Equatable, Sendable {
    public let declaration: String
    public let documentation: String
    public let rawMarkdown: String

    public init(declaration: String, documentation: String, rawMarkdown: String) {
        self.declaration = declaration
        self.documentation = documentation
        self.rawMarkdown = rawMarkdown
    }
}

public struct LSPCompletionItem: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case method
        case function
        case property
        case variable
        case type
        case enumCase
        case keyword
        case module
        case other

        public var badgeLetter: String {
            switch self {
            case .method, .function: return "f"
            case .property, .variable: return "v"
            case .type: return "T"
            case .enumCase: return "e"
            case .keyword: return "k"
            case .module: return "M"
            case .other: return "•"
            }
        }
    }

    public let id: String
    public let label: String
    public let detail: String
    public let insertText: String
    public let kind: Kind

    public init(label: String, detail: String, insertText: String, kind: Kind) {
        self.id = "\(label)|\(detail)"
        self.label = label
        self.detail = detail
        self.insertText = insertText
        self.kind = kind
    }

    /// Returns clean Swift code with LSP snippet placeholders (`${1:foo}` or `<#T##foo#>`) stripped to readable defaults.
    public var cleanInsertText: String {
        var text = insertText
        // Replace LSP snippet placeholders like `${1:text}` -> `text` or `$0` -> ``
        if let regex = try? NSRegularExpression(pattern: #"\$\{\d+:([^}]*)\}"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1")
        }
        if let regex = try? NSRegularExpression(pattern: #"\$\d+"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        return text
    }
}

private final class LSPFrameReader: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func append(_ data: Data) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)

        var frames: [Data] = []
        let separator = Data("\r\n\r\n".utf8)

        while let headerRange = buffer.range(of: separator) {
            let headerData = buffer[buffer.startIndex..<headerRange.lowerBound]
            guard let headerStr = String(data: headerData, encoding: .ascii) else {
                buffer.removeSubrange(buffer.startIndex..<headerRange.upperBound)
                continue
            }

            var contentLength = 0
            for line in headerStr.components(separatedBy: "\r\n") {
                if line.lowercased().hasPrefix("content-length:") {
                    let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                    contentLength = Int(val) ?? 0
                }
            }

            guard contentLength > 0 else {
                buffer.removeSubrange(buffer.startIndex..<headerRange.upperBound)
                continue
            }

            let bodyStart = headerRange.upperBound
            guard buffer.endIndex - bodyStart >= contentLength else {
                break // Wait for more bytes
            }

            let bodyEnd = bodyStart + contentLength
            let bodyData = Data(buffer[bodyStart..<bodyEnd])
            buffer.removeSubrange(buffer.startIndex..<bodyEnd)
            frames.append(bodyData)
        }
        return frames
    }
}

/// Lightweight persistent JSON-RPC 2.0 client for `xcrun sourcekit-lsp`.
/// Provides real Swift 6 / SwiftUI code completions in the editor without blocking the main thread.
public actor SourceKitLSPService {
    public static let shared = SourceKitLSPService()

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var isInitialized = false
    private var isDocumentOpen = false
    private var startupTask: Task<Bool, Never>?
    private var documentVersion = 0
    private var nextRequestID = 1
    private var pendingRequests: [Int: CheckedContinuation<Data?, Never>] = [:]
    private let frameReader = LSPFrameReader()
    private let activePIDLock = OSAllocatedUnfairLock<pid_t>(initialState: 0)

    private let workspaceURL: URL
    private let documentURL: URL

    public init(workspaceRoot: URL? = nil) {
        let base: URL
        if let workspaceRoot {
            base = workspaceRoot
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            base = caches.appendingPathComponent("SwiftDen/LSPWorkspace", isDirectory: true)
        }
        self.workspaceURL = base
        self.documentURL = base.appendingPathComponent("Sources/Playground.swift")
    }

    public func shutdown() {
        for (_, cont) in pendingRequests {
            cont.resume(returning: nil)
        }
        pendingRequests.removeAll()
        activePIDLock.withLock { $0 = 0 }
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        stdinHandle = nil
        isInitialized = false
        isDocumentOpen = false
        startupTask = nil
    }

    /// Synchronously terminates any running `sourcekit-lsp` child process.
    /// Safe to invoke directly from `NSApplicationDelegate.applicationWillTerminate(_:)`.
    nonisolated public func terminateProcessSynchronously() {
        let pid = activePIDLock.withLock { current -> pid_t in
            let captured = current
            current = 0
            return captured
        }
        if pid > 0 {
            _ = kill(pid, SIGTERM)
        }
    }

    private func ensureStarted() async -> Bool {
        if let proc = process, proc.isRunning, isInitialized {
            return true
        }
        if let existingTask = startupTask {
            return await existingTask.value
        }

        let task = Task { [weak self] () -> Bool in
            guard let self else { return false }
            return await self.performStart()
        }
        startupTask = task
        let started = await task.value
        if startupTask == task {
            startupTask = nil
        }
        return started
    }

    private func performStart() async -> Bool {
        if let proc = process, proc.isRunning, isInitialized {
            return true
        }
        shutdown()

        // Create a minimal SwiftPM workspace so sourcekit-lsp has full macOS 26 SDK + SwiftUI context
        let sourcesDir = workspaceURL.appendingPathComponent("Sources", isDirectory: true)
        let manifestURL = workspaceURL.appendingPathComponent("Package.swift")
        do {
            try FileManager.default.createDirectory(at: sourcesDir, withIntermediateDirectories: true)
            let manifest = """
            // swift-tools-version: 6.0
            import PackageDescription
            let package = Package(
                name: "SwiftDenLSP",
                platforms: [.macOS("26.0")],
                targets: [.executableTarget(name: "SwiftDenLSP", path: "Sources")]
            )
            """
            if (try? String(contentsOf: manifestURL, encoding: .utf8)) != manifest {
                try manifest.write(to: manifestURL, atomically: true, encoding: .utf8)
            }
            if !FileManager.default.fileExists(atPath: documentURL.path) {
                try "import Foundation\n".write(to: documentURL, atomically: true, encoding: .utf8)
            }
        } catch {
            return false
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["sourcekit-lsp"]
        proc.qualityOfService = .utility

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        let reader = self.frameReader
        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let frames = reader.append(data)
            guard !frames.isEmpty else { return }
            Task { [weak self] in
                await self?.handleIncomingFrames(frames)
            }
        }
        // Drain stderr silently so pipe never blocks
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            }
        }

        proc.terminationHandler = { [weak self] _ in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            Task { [weak self] in
                await self?.handleProcessExit()
            }
        }

        do {
            try proc.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            try? stdinPipe.fileHandleForReading.close()
            try? stdinPipe.fileHandleForWriting.close()
            try? stdoutPipe.fileHandleForReading.close()
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForReading.close()
            try? stderrPipe.fileHandleForWriting.close()
            return false
        }

        // Close unused parent ends of pipes so EOF propagates cleanly on process exit
        try? stdinPipe.fileHandleForReading.close()
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()

        self.process = proc
        self.activePIDLock.withLock { $0 = proc.processIdentifier }
        self.stdinHandle = stdinPipe.fileHandleForWriting

        // LSP initialize handshake
        let initParams: [String: Any] = [
            "processId": Int(ProcessInfo.processInfo.processIdentifier),
            "rootUri": workspaceURL.absoluteString,
            "capabilities": [
                "textDocument": [
                    "completion": [
                        "completionItem": [
                            "snippetSupport": true
                        ]
                    ],
                    "hover": [
                        "contentFormat": ["markdown", "plaintext"]
                    ]
                ]
            ]
        ]

        let response = await sendRequest(method: "initialize", params: initParams, timeoutSeconds: 8.0)
        guard response != nil else {
            shutdown()
            return false
        }

        sendNotification(method: "initialized", params: [:])
        isInitialized = true
        isDocumentOpen = false
        documentVersion = 0
        return true
    }

    private func handleProcessExit() {
        for (_, cont) in pendingRequests {
            cont.resume(returning: nil)
        }
        pendingRequests.removeAll()
        activePIDLock.withLock { $0 = 0 }
        process = nil
        stdinHandle = nil
        isInitialized = false
        isDocumentOpen = false
        startupTask = nil
    }

    private func handleIncomingFrames(_ frames: [Data]) {
        for frame in frames {
            if let msg = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any],
               let id = msg["id"] as? Int,
               let cont = pendingRequests.removeValue(forKey: id) {
                cont.resume(returning: frame)
            }
        }
    }

    private func writeMessage(_ payload: [String: Any]) {
        guard let stdinHandle,
              let body = try? JSONSerialization.data(withJSONObject: payload),
              let header = "Content-Length: \(body.count)\r\n\r\n".data(using: .ascii) else {
            return
        }
        var packet = Data(capacity: header.count + body.count)
        packet.append(header)
        packet.append(body)
        try? stdinHandle.write(contentsOf: packet)
    }

    private func sendNotification(method: String, params: [String: Any]) {
        writeMessage([
            "jsonrpc": "2.0",
            "method": method,
            "params": params
        ])
    }

    private func sendRequest(method: String, params: [String: Any], timeoutSeconds: Double = 3.0) async -> [String: Any]? {
        let id = nextRequestID
        nextRequestID += 1

        let rawData: Data? = await withCheckedContinuation { cont in
            pendingRequests[id] = cont
            writeMessage([
                "jsonrpc": "2.0",
                "id": id,
                "method": method,
                "params": params
            ])

            Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                await self?.timeoutRequest(id: id)
            }
        }
        guard let rawData else { return nil }
        return (try? JSONSerialization.jsonObject(with: rawData)) as? [String: Any]
    }

    private func timeoutRequest(id: Int) {
        if let cont = pendingRequests.removeValue(forKey: id) {
            cont.resume(returning: nil)
        }
    }

    private func syncDocument(_ text: String) -> String {
        let uri = documentURL.absoluteString
        documentVersion += 1
        if !isDocumentOpen {
            sendNotification(method: "textDocument/didOpen", params: [
                "textDocument": [
                    "uri": uri,
                    "languageId": "swift",
                    "version": documentVersion,
                    "text": text
                ]
            ])
            isDocumentOpen = true
        } else {
            sendNotification(method: "textDocument/didChange", params: [
                "textDocument": [
                    "uri": uri,
                    "version": documentVersion
                ],
                "contentChanges": [
                    ["text": text]
                ]
            ])
        }
        return uri
    }

    /// Requests Quick-Help hover documentation and type signature from `sourcekit-lsp` at the given 0-based line and UTF-16 character column.
    public func hover(for text: String, line: Int, character: Int) async -> LSPHoverInfo? {
        guard await ensureStarted() else { return nil }
        let uri = syncDocument(text)

        let response = await sendRequest(
            method: "textDocument/hover",
            params: [
                "textDocument": ["uri": uri],
                "position": ["line": max(0, line), "character": max(0, character)]
            ],
            timeoutSeconds: 3.0
        )

        guard let response,
              let result = response["result"] as? [String: Any],
              let rawContents = result["contents"] else {
            return nil
        }

        let markdown: String
        if let dict = rawContents as? [String: Any], let value = dict["value"] as? String {
            markdown = value
        } else if let str = rawContents as? String {
            markdown = str
        } else if let arr = rawContents as? [Any] {
            markdown = arr.compactMap { item -> String? in
                if let s = item as? String { return s }
                if let d = item as? [String: Any], let v = d["value"] as? String { return v }
                return nil
            }.joined(separator: "\n\n")
        } else {
            return nil
        }

        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        return Self.parseHoverMarkdown(trimmed)
    }

    private static func parseHoverMarkdown(_ markdown: String) -> LSPHoverInfo {
        var declaration = ""
        var docLines: [String] = []
        var inCodeFence = false
        var capturedFirstFence = false
        var fenceBuffer: [String] = []

        for line in markdown.components(separatedBy: "\n") {
            let stripped = line.trimmingCharacters(in: .whitespaces)
            if stripped.hasPrefix("```") {
                if !inCodeFence {
                    inCodeFence = true
                    fenceBuffer = []
                } else {
                    inCodeFence = false
                    if !capturedFirstFence {
                        declaration = fenceBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                        capturedFirstFence = true
                    } else {
                        docLines.append(contentsOf: fenceBuffer)
                    }
                }
                continue
            }

            if inCodeFence {
                fenceBuffer.append(line)
            } else {
                // Skip horizontal rules used as separators by sourcekit-lsp
                if stripped == "---" || stripped == "***" { continue }
                docLines.append(line)
            }
        }

        let documentation = docLines
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if declaration.isEmpty {
            let lines = documentation.components(separatedBy: "\n")
            declaration = lines.first ?? markdown
            let rest = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return LSPHoverInfo(declaration: declaration, documentation: rest, rawMarkdown: markdown)
        }

        return LSPHoverInfo(declaration: declaration, documentation: documentation, rawMarkdown: markdown)
    }

    /// Requests real Swift completions from `sourcekit-lsp` at the given 0-based line and UTF-16 character column.
    public func completions(
        for text: String,
        line: Int,
        character: Int,
        prefix: String = "",
        maxResults: Int = 14
    ) async -> [LSPCompletionItem] {
        guard await ensureStarted() else { return [] }
        let uri = syncDocument(text)

        let response = await sendRequest(
            method: "textDocument/completion",
            params: [
                "textDocument": ["uri": uri],
                "position": ["line": max(0, line), "character": max(0, character)]
            ],
            timeoutSeconds: 3.0
        )

        guard let response else { return [] }
        let rawItems: [[String: Any]]
        if let resultDict = response["result"] as? [String: Any],
           let list = resultDict["items"] as? [[String: Any]] {
            rawItems = list
        } else if let list = response["result"] as? [[String: Any]] {
            rawItems = list
        } else {
            return []
        }

        let lowerPrefix = prefix.lowercased()
        let sortedRaw = rawItems.sorted { lhs, rhs in
            let a = (lhs["sortText"] as? String) ?? (lhs["label"] as? String) ?? ""
            let b = (rhs["sortText"] as? String) ?? (rhs["label"] as? String) ?? ""
            return a < b
        }

        var parsed: [LSPCompletionItem] = []
        var seen = Set<String>()

        for raw in sortedRaw {
            guard let label = raw["label"] as? String, !label.isEmpty else { continue }
            let filterText = (raw["filterText"] as? String) ?? label
            if !lowerPrefix.isEmpty && !filterText.lowercased().hasPrefix(lowerPrefix) && !label.lowercased().hasPrefix(lowerPrefix) {
                continue
            }
            let detail = (raw["detail"] as? String) ?? ""
            let insertText = (raw["insertText"] as? String) ?? label
            let kindNum = (raw["kind"] as? Int) ?? 0
            let kind = Self.mapKind(kindNum)

            let dedupKey = "\(label)|\(detail)"
            if seen.insert(dedupKey).inserted {
                parsed.append(LSPCompletionItem(label: label, detail: detail, insertText: insertText, kind: kind))
            }
            if parsed.count >= maxResults { break }
        }

        return parsed
    }

    private static func mapKind(_ lspKind: Int) -> LSPCompletionItem.Kind {
        switch lspKind {
        case 2: return .method
        case 3, 4: return .function
        case 5, 10: return .property
        case 6: return .variable
        case 7, 8, 22, 23, 25: return .type
        case 9: return .module
        case 13, 20: return .enumCase
        case 14: return .keyword
        default: return .other
        }
    }
}
