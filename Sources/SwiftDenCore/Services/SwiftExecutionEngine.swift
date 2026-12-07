import Foundation
import AppKit
import Darwin

private final class LockedStringBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""

    func append(_ chunk: String) {
        lock.lock()
        text += chunk
        lock.unlock()
    }

    func snapshot() -> String {
        lock.lock()
        defer { lock.unlock() }
        return text
    }
}

private final class LockedTelemetryBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [ProcessTelemetrySample] = []

    func append(_ sample: ProcessTelemetrySample) {
        lock.lock()
        samples.append(sample)
        lock.unlock()
    }

    func snapshot() -> [ProcessTelemetrySample] {
        lock.lock()
        defer { lock.unlock() }
        return samples
    }
}

private func sampleProcessTelemetry(pid: pid_t, elapsedMs: Double) -> ProcessTelemetrySample? {
    var info = proc_taskinfo()
    let size = Int32(MemoryLayout<proc_taskinfo>.size)
    let ret = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size)
    guard ret == size else { return nil }
    let rssMB = Double(info.pti_resident_size) / (1024.0 * 1024.0)
    return ProcessTelemetrySample(
        timestampMs: elapsedMs,
        rssMB: rssMB,
        threadCount: Int(info.pti_threadnum)
    )
}

private final class LockedLineFilter: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = ""

    /// Buffers partial lines across OS pipe read chunks so internal markers split mid-line never leak to Console.
    func push(_ chunk: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        pending += chunk
        var emitted: [String] = []
        while let nl = pending.firstIndex(of: "\n") {
            let line = String(pending[..<nl])
            pending = String(pending[pending.index(after: nl)...])
            if !isInternalMarkerLine(line) {
                emitted.append(line + "\n")
            }
        }
        return emitted.joined()
    }

    func flushRemaining() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard !pending.isEmpty else { return "" }
        let rem = pending
        pending = ""
        return isInternalMarkerLine(rem) ? "" : rem
    }
}

private func isInternalMarkerLine(_ line: String) -> Bool {
    line.hasPrefix(InlineResultsInstrumenter.markerPrefix)
        || line.hasPrefix(InlineResultsInstrumenter.memoryMarkerPrefix)
        || line.hasPrefix(InlineResultsInstrumenter.eventMarkerPrefix)
        || line.hasPrefix(InlineResultsInstrumenter.leakMarkerPrefix)
        || line.hasPrefix(InlineResultsInstrumenter.deallocMarkerPrefix)
}

@MainActor
public final class SwiftExecutionEngine {
    private var activeProcess: Process?
    private var telemetryTask: Task<Void, Never>?
    private var loadedHandles: [UnsafeMutableRawPointer] = []
    private var runGeneration: UInt64 = 0
    private var typecheckProcess: Process?
    private var typecheckGeneration: UInt64 = 0

    public let moduleCacheURL: URL
    public let buildScratchURL: URL
    public let packagesCacheURL: URL

    public init(cacheRootURL: URL? = nil) {
        let root: URL
        if let cacheRootURL {
            root = cacheRootURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            root = caches.appendingPathComponent("SwiftDen", isDirectory: true)
        }
        self.moduleCacheURL = root.appendingPathComponent("ModuleCache", isDirectory: true)
        self.packagesCacheURL = root.appendingPathComponent("Packages", isDirectory: true)
        let buildsRoot = root.appendingPathComponent("Builds", isDirectory: true)
        let sessionID = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        self.buildScratchURL = buildsRoot.appendingPathComponent("Session_\(sessionID)", isDirectory: true)

        try? FileManager.default.createDirectory(at: moduleCacheURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: packagesCacheURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: buildScratchURL, withIntermediateDirectories: true)
        Self.pruneStaleBuildSessions(in: buildsRoot, keeping: buildScratchURL.lastPathComponent)
    }

    private static func pruneStaleBuildSessions(in buildsRoot: URL, keeping activeName: String) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: buildsRoot,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for item in items where item.lastPathComponent != activeName {
            if let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               modified < cutoff {
                try? fm.removeItem(at: item)
            }
        }
    }

    public var isRunning: Bool {
        activeProcess?.isRunning == true
    }

    public func stopCurrentRun() {
        runGeneration &+= 1
        telemetryTask?.cancel()
        telemetryTask = nil
        if let proc = activeProcess, proc.isRunning {
            proc.terminate()
        }
        activeProcess = nil
    }

    public func stopTypecheck() {
        typecheckGeneration &+= 1
        if let proc = typecheckProcess, proc.isRunning {
            proc.terminate()
        }
        typecheckProcess = nil
    }

    /// Fast, non-executing live typecheck (`swiftc -typecheck`) using the persistent module cache.
    /// Reports syntax and type errors before the user clicks Run.
    public func typecheck(
        code: String,
        isSwiftUI: Bool,
        onResult: @escaping @MainActor ([SwiftDiagnostic]) -> Void
    ) {
        stopTypecheck()
        let generation = typecheckGeneration

        // Skip bare swiftc typecheck when the script declares external Swift Package directives
        // to avoid false "no such module" diagnostics before SwiftPM resolves them.
        if !PackageDependencyResolver.parseDirectives(from: code).isEmpty {
            onResult([])
            return
        }

        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onResult([])
            return
        }

        let shortID = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10)
        let srcURL = buildScratchURL.appendingPathComponent("SPCheck_\(shortID).swift")
        let userLineCount = max(1, code.components(separatedBy: "\n").count)

        do {
            try FileManager.default.createDirectory(at: buildScratchURL, withIntermediateDirectories: true)
            try code.write(to: srcURL, atomically: true, encoding: .utf8)
        } catch {
            return
        }

        var args = [
            "swiftc",
            "-typecheck",
            "-module-cache-path", moduleCacheURL.path
        ]
        if isSwiftUI {
            args.append("-parse-as-library")
        }
        args.append(srcURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = args
        // Run background typechecks on efficiency cores to preserve battery life.
        process.qualityOfService = .utility

        let stderrPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderrPipe

        let errorAccumulator = LockedStringBuffer()
        let stderrDecoder = UTF8StreamDecoder()
        let ioGroup = DispatchGroup()
        ioGroup.enter()

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                let tail = stderrDecoder.flush()
                if !tail.isEmpty { errorAccumulator.append(tail) }
                handle.readabilityHandler = nil
                ioGroup.leave()
                return
            }
            let chunk = stderrDecoder.decode(data)
            if !chunk.isEmpty {
                errorAccumulator.append(chunk)
            }
        }

        let srcFilename = srcURL.lastPathComponent
        process.terminationHandler = { [weak self] _ in
            ioGroup.notify(queue: .global(qos: .utility)) {
                let diags = Self.parseDiagnostics(
                    from: errorAccumulator.snapshot(),
                    sourceFilename: srcFilename,
                    maxLine: userLineCount
                )
                try? FileManager.default.removeItem(at: srcURL)

                Task { @MainActor in
                    guard let self, self.typecheckGeneration == generation else { return }
                    self.typecheckProcess = nil
                    onResult(diags)
                }
            }
        }

        self.typecheckProcess = process
        do {
            try process.run()
            try? stderrPipe.fileHandleForWriting.close()
        } catch {
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            ioGroup.leave()
            try? FileManager.default.removeItem(at: srcURL)
            self.typecheckProcess = nil
        }
    }

    /// Pre-warms SwiftUI & AppKit module caches in the background if not already cached,
    /// avoiding unnecessary compiler CPU spikes on subsequent launches.
    public func warmModuleCacheInBackground() {
        let modCacheURL = moduleCacheURL
        let modCache = modCacheURL.path
        let scratch = buildScratchURL
        Task.detached(priority: .utility) {
            // Skip warmup if the persistent module cache already contains compiled .pcm modules
            if let entries = try? FileManager.default.contentsOfDirectory(atPath: modCache),
               !entries.isEmpty {
                return
            }
            let warmupSrc = scratch.appendingPathComponent("_warmup.swift")
            let warmupOut = scratch.appendingPathComponent("_warmup.dylib")
            let code = """
            import SwiftUI
            import AppKit
            public struct _WarmupView: View { public var body: some View { Text("ok") } }
            """
            try? code.write(to: warmupSrc, atomically: true, encoding: .utf8)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            proc.qualityOfService = .utility
            proc.arguments = [
                "swiftc",
                "-Onone",
                "-module-cache-path", modCache,
                "-emit-library",
                "-module-name", "SPWarmup",
                warmupSrc.path,
                "-o", warmupOut.path
            ]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            try? FileManager.default.removeItem(at: warmupSrc)
            try? FileManager.default.removeItem(at: warmupOut)
        }
    }

    // MARK: - 1. Run Swift Script (Streaming Console Output)

    public func runSwiftScript(
        code: String,
        captureInlineResults: Bool = true,
        onOutput: @escaping @MainActor (String) -> Void,
        onInspection: (@MainActor (RuntimeInspectionSnapshot) -> Void)? = nil,
        onComplete: @escaping @MainActor (_ exitCode: Int32, _ durationMs: Int, _ diagnostics: [SwiftDiagnostic], _ inlineResults: [Int: InlineLineResult]) -> Void
    ) {
        stopCurrentRun()
        let generation = runGeneration

        let directives = PackageDependencyResolver.parseDirectives(from: code)
        let sourceToRun = captureInlineResults ? InlineResultsInstrumenter.instrument(source: code) : code
        let maxUserLine = max(1, code.components(separatedBy: "\n").count)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")

        let sourceFilename: String
        let tempScriptToDelete: URL?

        if !directives.isEmpty {
            tempScriptToDelete = nil
            let pkgDir = PackageDependencyResolver.workspaceDirectory(for: directives, under: packagesCacheURL)
            let sourcesDir = pkgDir.appendingPathComponent("Sources", isDirectory: true)
            let manifestURL = pkgDir.appendingPathComponent("Package.swift")
            let mainSwiftURL = sourcesDir.appendingPathComponent("main.swift")

            do {
                try FileManager.default.createDirectory(at: sourcesDir, withIntermediateDirectories: true)
                let manifest = PackageDependencyResolver.generateManifest(for: directives)
                if (try? String(contentsOf: manifestURL, encoding: .utf8)) != manifest {
                    try manifest.write(to: manifestURL, atomically: true, encoding: .utf8)
                }
                try sourceToRun.write(to: mainSwiftURL, atomically: true, encoding: .utf8)
            } catch {
                onOutput("Failed to prepare Swift package runner: \(error.localizedDescription)\n")
                onComplete(-1, 0, [], [:])
                return
            }

            sourceFilename = "main.swift"
            process.arguments = ["swift", "run", "--package-path", pkgDir.path]
        } else {
            let runID = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10)
            try? FileManager.default.createDirectory(at: buildScratchURL, withIntermediateDirectories: true)
            let scriptURL = buildScratchURL.appendingPathComponent("Script_\(runID).swift")
            do {
                try sourceToRun.write(to: scriptURL, atomically: true, encoding: .utf8)
            } catch {
                onOutput("Failed to write temporary script: \(error.localizedDescription)\n")
                onComplete(-1, 0, [], [:])
                return
            }
            tempScriptToDelete = scriptURL
            sourceFilename = scriptURL.lastPathComponent
            process.arguments = [
                "swift",
                "-module-cache-path", moduleCacheURL.path,
                scriptURL.path
            ]
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdoutAccumulator = LockedStringBuffer()
        let stderrAccumulator = LockedStringBuffer()
        let stdoutLineFilter = LockedLineFilter()
        let telemetryBuffer = LockedTelemetryBuffer()
        let startTime = CFAbsoluteTimeGetCurrent()

        // Use a DispatchGroup to guarantee every byte from stdout & stderr reaches EOF
        // BEFORE we snapshot stdoutAccumulator and parse inline/memory/leak markers.
        let ioGroup = DispatchGroup()
        ioGroup.enter()
        ioGroup.enter()

        let stdoutDecoder = UTF8StreamDecoder()
        let stderrDecoder = UTF8StreamDecoder()

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                let tail = stdoutDecoder.flush()
                if !tail.isEmpty {
                    stdoutAccumulator.append(tail)
                    let filtered = stdoutLineFilter.push(tail)
                    if !filtered.isEmpty {
                        Task { @MainActor in
                            guard let self, self.runGeneration == generation else { return }
                            onOutput(filtered)
                        }
                    }
                }
                handle.readabilityHandler = nil
                ioGroup.leave()
                return
            }
            let chunk = stdoutDecoder.decode(data)
            guard !chunk.isEmpty else { return }
            stdoutAccumulator.append(chunk)
            let filtered = stdoutLineFilter.push(chunk)
            guard !filtered.isEmpty else { return }
            Task { @MainActor in
                guard let self, self.runGeneration == generation else { return }
                onOutput(filtered)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                let tail = stderrDecoder.flush()
                if !tail.isEmpty {
                    stderrAccumulator.append(tail)
                    Task { @MainActor in
                        guard let self, self.runGeneration == generation else { return }
                        onOutput(tail)
                    }
                }
                handle.readabilityHandler = nil
                ioGroup.leave()
                return
            }
            let chunk = stderrDecoder.decode(data)
            guard !chunk.isEmpty else { return }
            stderrAccumulator.append(chunk)
            Task { @MainActor in
                guard let self, self.runGeneration == generation else { return }
                onOutput(chunk)
            }
        }

        process.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            ioGroup.notify(queue: .global(qos: .userInitiated)) {
                let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000.0)
                let fullStdout = stdoutAccumulator.snapshot()
                let fullStderr = stderrAccumulator.snapshot()
                let (_, parsedInline, parsedInspection) = InlineResultsInstrumenter.extractInspection(
                    from: fullStdout,
                    telemetry: telemetryBuffer.snapshot(),
                    totalDurationMs: Double(elapsedMs)
                )
                let diags = Self.parseDiagnostics(from: fullStderr, sourceFilename: sourceFilename, maxLine: maxUserLine)

                if let tempScriptToDelete {
                    try? FileManager.default.removeItem(at: tempScriptToDelete)
                }

                let trailingOut = stdoutLineFilter.flushRemaining()

                Task { @MainActor in
                    guard let self, self.runGeneration == generation else { return }
                    self.telemetryTask?.cancel()
                    self.telemetryTask = nil
                    if self.activeProcess === proc {
                        self.activeProcess = nil
                    }
                    if !trailingOut.isEmpty { onOutput(trailingOut) }
                    onInspection?(parsedInspection)
                    onComplete(status, elapsedMs, diags, parsedInline)
                }
            }
        }

        do {
            activeProcess = process
            try process.run()
            // Close parent copies of write ends so pipes signal EOF promptly when child exits
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()
            let childPID = process.processIdentifier
            telemetryTask?.cancel()
            telemetryTask = Task.detached(priority: .utility) {
                while !Task.isCancelled {
                    let ms = max(0.0, (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0)
                    guard let sample = sampleProcessTelemetry(pid: childPID, elapsedMs: ms) else {
                        break
                    }
                    telemetryBuffer.append(sample)
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            ioGroup.leave()
            ioGroup.leave()
            if let tempScriptToDelete {
                try? FileManager.default.removeItem(at: tempScriptToDelete)
            }
            activeProcess = nil
            onOutput("Failed to launch Swift toolchain: \(error.localizedDescription)\n")
            onComplete(-1, 0, [], [:])
        }
    }

    // MARK: - 2. Compile & Hot-Load SwiftUI Preview (.dylib + dlopen)

    public func compileSwiftUIPreview(
        code: String,
        onLog: @escaping @MainActor (String) -> Void,
        onResult: @escaping @MainActor (_ view: NSView?, _ durationMs: Int, _ diagnostics: [SwiftDiagnostic]) -> Void
    ) {
        stopCurrentRun()
        let generation = runGeneration

        let rootStruct = PlaygroundNotebook.firstViewStructName(in: code) ?? "PlaygroundView"
        let shortID = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        let moduleName = "SPPreview_\(shortID)"
        let entrySymbol = "swiftden_create_view_\(shortID)"

        try? FileManager.default.createDirectory(at: buildScratchURL, withIntermediateDirectories: true)
        let srcURL = buildScratchURL.appendingPathComponent("\(moduleName).swift")
        let dylibURL = buildScratchURL.appendingPathComponent("lib\(moduleName).dylib")

        let userLineCount = max(1, code.components(separatedBy: "\n").count)

        let bridgedSource = """
        \(code)

        // MARK: - Auto-Generated SwiftDen Hosting Entrypoint
        import SwiftUI
        import AppKit

        @_cdecl("\(entrySymbol)")
        public func \(entrySymbol)() -> Int {
            MainActor.assumeIsolated {
                let hosting = NSHostingView(rootView: \(rootStruct)())
                return Int(bitPattern: Unmanaged.passRetained(hosting).toOpaque())
            }
        }
        """

        do {
            try bridgedSource.write(to: srcURL, atomically: true, encoding: .utf8)
        } catch {
            onLog("Failed to write preview source: \(error.localizedDescription)\n")
            onResult(nil, 0, [])
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = [
            "swiftc",
            "-Onone",
            "-module-cache-path", moduleCacheURL.path,
            "-emit-library",
            "-module-name", moduleName,
            srcURL.path,
            "-o", dylibURL.path
        ]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        // Continuously drain pipes to EOF via DispatchGroup so compiler diagnostics are never dropped
        let outputAccumulator = LockedStringBuffer()
        let stdoutDecoder = UTF8StreamDecoder()
        let stderrDecoder = UTF8StreamDecoder()
        let ioGroup = DispatchGroup()
        ioGroup.enter()
        ioGroup.enter()

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                let tail = stdoutDecoder.flush()
                if !tail.isEmpty { outputAccumulator.append(tail) }
                handle.readabilityHandler = nil
                ioGroup.leave()
                return
            }
            let chunk = stdoutDecoder.decode(data)
            if !chunk.isEmpty {
                outputAccumulator.append(chunk)
            }
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                let tail = stderrDecoder.flush()
                if !tail.isEmpty { outputAccumulator.append(tail) }
                handle.readabilityHandler = nil
                ioGroup.leave()
                return
            }
            let chunk = stderrDecoder.decode(data)
            if !chunk.isEmpty {
                outputAccumulator.append(chunk)
            }
        }

        let startTime = CFAbsoluteTimeGetCurrent()
        let srcFilename = srcURL.lastPathComponent

        process.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            ioGroup.notify(queue: .global(qos: .userInitiated)) {
                let combinedLog = outputAccumulator.snapshot()
                let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000.0)
                let diags = Self.parseDiagnostics(from: combinedLog, sourceFilename: srcFilename, maxLine: userLineCount)

                try? FileManager.default.removeItem(at: srcURL)

                // Out-of-process crash-isolation probe: validate that instantiating and laying out
                // the compiled SwiftUI view does not trigger a runtime crash (fatalError, nil!, etc.)
                // before dlopen()ing it into the host SwiftDen process.
                var probeFailure: String? = nil
                if status == 0, let probeURL = Self.locatePreviewProbeBinary() {
                    probeFailure = Self.runPreviewCrashProbe(
                        probeURL: probeURL,
                        dylibURL: dylibURL,
                        entrySymbol: entrySymbol
                    )
                }

                Task { @MainActor in
                    guard let self, self.runGeneration == generation else {
                        try? FileManager.default.removeItem(at: dylibURL)
                        return
                    }
                    if self.activeProcess === proc {
                        self.activeProcess = nil
                    }

                    if !combinedLog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        onLog(combinedLog)
                    }

                    guard status == 0 else {
                        onResult(nil, elapsedMs, diags)
                        return
                    }

                    if let probeFailure {
                        try? FileManager.default.removeItem(at: dylibURL)
                        onLog("⚠️ Preview crashed safely in isolated probe (SwiftDen kept alive):\n\(probeFailure)\n")
                        onResult(nil, elapsedMs, diags)
                        return
                    }

                    guard let handle = dlopen(dylibURL.path, RTLD_NOW | RTLD_LOCAL) else {
                        let dlErr = dlerror().map { String(cString: $0) } ?? "Unknown dlopen error"
                        try? FileManager.default.removeItem(at: dylibURL)
                        onLog("dlopen error: \(dlErr)\n")
                        onResult(nil, elapsedMs, diags)
                        return
                    }

                    // Unlink the temporary dylib once mapped by dyld so disk space is reclaimed on exit
                    try? FileManager.default.removeItem(at: dylibURL)

                    guard let sym = dlsym(handle, entrySymbol) else {
                        onLog("Failed to locate preview entrypoint symbol \(entrySymbol)\n")
                        onResult(nil, elapsedMs, diags)
                        return
                    }
                    self.loadedHandles.append(handle)

                    typealias FactoryFn = @convention(c) () -> Int
                    let factory = unsafeBitCast(sym, to: FactoryFn.self)
                    let rawAddress = factory()

                    guard let rawPtr = UnsafeRawPointer(bitPattern: rawAddress) else {
                        onLog("Preview factory returned null pointer.\n")
                        onResult(nil, elapsedMs, diags)
                        return
                    }

                    let nsView = Unmanaged<NSView>.fromOpaque(rawPtr).takeRetainedValue()
                    onLog("✓ Live view '\(rootStruct)' compiled & mounted in \(elapsedMs) ms\n")
                    onResult(nsView, elapsedMs, diags)
                }
            }
        }

        do {
            activeProcess = process
            try process.run()
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            ioGroup.leave()
            ioGroup.leave()
            try? FileManager.default.removeItem(at: srcURL)
            activeProcess = nil
            onLog("Failed to invoke swiftc: \(error.localizedDescription)\n")
            onResult(nil, 0, [])
        }
    }

    // MARK: - Out-of-Process Preview Crash Probe

    public nonisolated static func locatePreviewProbeBinary() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let mainExecDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(mainExecDir.appendingPathComponent("SwiftDenPreviewProbe"))
        }
        let bundleParent = Bundle(for: SwiftExecutionEngine.self).bundleURL.deletingLastPathComponent()
        candidates.append(bundleParent.appendingPathComponent("SwiftDenPreviewProbe"))
        candidates.append(bundleParent.deletingLastPathComponent().appendingPathComponent("SwiftDenPreviewProbe"))

        for url in candidates where fm.isExecutableFile(atPath: url.path) {
            return url
        }
        return nil
    }

    private nonisolated static func runPreviewCrashProbe(
        probeURL: URL,
        dylibURL: URL,
        entrySymbol: String,
        timeoutSeconds: Double = 3.5
    ) -> String? {
        let probe = Process()
        probe.executableURL = probeURL
        probe.arguments = [dylibURL.path, entrySymbol]
        probe.standardOutput = FileHandle.nullDevice

        let errPipe = Pipe()
        probe.standardError = errPipe

        let errBuffer = LockedStringBuffer()
        let errDecoder = UTF8StreamDecoder()
        let doneSemaphore = DispatchSemaphore(value: 0)

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                let tail = errDecoder.flush()
                if !tail.isEmpty { errBuffer.append(tail) }
                handle.readabilityHandler = nil
                return
            }
            let chunk = errDecoder.decode(data)
            if !chunk.isEmpty { errBuffer.append(chunk) }
        }

        probe.terminationHandler = { _ in
            errPipe.fileHandleForReading.readabilityHandler = nil
            doneSemaphore.signal()
        }

        do {
            try probe.run()
            try? errPipe.fileHandleForWriting.close()
        } catch {
            errPipe.fileHandleForReading.readabilityHandler = nil
            // If probe itself cannot be launched, don't block live preview
            return nil
        }

        let waitResult = doneSemaphore.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            if probe.isRunning {
                probe.terminate()
                usleep(50_000)
                if probe.isRunning {
                    _ = kill(probe.processIdentifier, SIGKILL)
                }
            }
            return "Preview layout timed out after \(String(format: "%.1f", timeoutSeconds))s (possible infinite loop in View body)."
        }

        let remaining = errPipe.fileHandleForReading.readDataToEndOfFile()
        if !remaining.isEmpty {
            let chunk = errDecoder.decode(remaining) + errDecoder.flush()
            if !chunk.isEmpty { errBuffer.append(chunk) }
        }

        if probe.terminationReason == .exit && probe.terminationStatus == 0 {
            return nil
        }

        let stderrText = errBuffer.snapshot().trimmingCharacters(in: .whitespacesAndNewlines)
        if probe.terminationReason == .uncaughtSignal {
            let sig = probe.terminationStatus
            let sigName: String
            switch sig {
            case SIGTRAP: sigName = "SIGTRAP (fatalError / force-unwrap / bounds trap)"
            case SIGILL:  sigName = "SIGILL (illegal instruction / Swift runtime trap)"
            case SIGABRT: sigName = "SIGABRT (abort / assertion failure)"
            case SIGSEGV: sigName = "SIGSEGV (invalid memory access)"
            case SIGBUS:  sigName = "SIGBUS (bus error)"
            default:      sigName = "signal \(sig)"
            }
            return stderrText.isEmpty ? "Runtime crash: \(sigName)" : "\(sigName)\n\(stderrText)"
        }

        return stderrText.isEmpty ? "Probe exited with status \(probe.terminationStatus)." : stderrText
    }

    // MARK: - Diagnostic Parser

    public nonisolated static func parseDiagnostics(
        from compilerOutput: String,
        sourceFilename: String,
        maxLine: Int
    ) -> [SwiftDiagnostic] {
        let pattern = #"([^:\n]+):(\d+):(\d+):\s*(error|warning|note):\s*(.+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(compilerOutput.startIndex..<compilerOutput.endIndex, in: compilerOutput)
        let matches = regex.matches(in: compilerOutput, range: nsRange)

        var results: [SwiftDiagnostic] = []
        for match in matches {
            guard match.numberOfRanges >= 6,
                  let fileRange = Range(match.range(at: 1), in: compilerOutput),
                  let lineRange = Range(match.range(at: 2), in: compilerOutput),
                  let colRange = Range(match.range(at: 3), in: compilerOutput),
                  let sevRange = Range(match.range(at: 4), in: compilerOutput),
                  let msgRange = Range(match.range(at: 5), in: compilerOutput) else {
                continue
            }

            let fileStr = String(compilerOutput[fileRange])
            guard fileStr.hasSuffix(sourceFilename) else { continue }

            let rawLine = Int(compilerOutput[lineRange]) ?? 1
            let clampedLine = min(max(1, rawLine), maxLine)
            let col = Int(compilerOutput[colRange]) ?? 1
            let sevStr = String(compilerOutput[sevRange])
            let msg = String(compilerOutput[msgRange]).trimmingCharacters(in: .whitespacesAndNewlines)

            let severity: SwiftDiagnostic.Severity
            switch sevStr {
            case "error": severity = .error
            case "warning": severity = .warning
            default: severity = .note
            }

            if severity != .note {
                results.append(SwiftDiagnostic(line: clampedLine, column: col, severity: severity, message: msg))
            }
        }
        return results
    }
}
