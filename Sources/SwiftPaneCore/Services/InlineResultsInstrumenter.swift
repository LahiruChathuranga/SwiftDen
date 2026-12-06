import Foundation

public struct InlineLineResult: Equatable, Sendable {
    public let line: Int
    public let latestValue: String
    public let hitCount: Int

    public init(line: Int, latestValue: String, hitCount: Int) {
        self.line = line
        self.latestValue = latestValue
        self.hitCount = hitCount
    }

    public var displayLabel: String {
        if hitCount > 1 {
            return "\(latestValue) (\(hitCount)×)"
        }
        return latestValue
    }
}

public enum InlineResultsInstrumenter {
    public static let markerPrefix = "__GP_RES__|"
    public static let memoryMarkerPrefix = "__SP_MEM__|"
    public static let eventMarkerPrefix = "__SP_EVT__|"
    public static let leakMarkerPrefix = "__SP_LEAK__|"
    public static let deallocMarkerPrefix = "__SP_DEALLOC__|"

    private enum BraceContext {
        case typeBody
        case codeBody
    }

    /// Instruments single-line `let`/`var` bindings in a Swift script without shifting any line numbers.
    /// Appends runtime inspection & trace helpers at the bottom of the file so lines `1...N` map 1:1 to user code.
    public static func instrument(source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var instrumented: [String] = []
        instrumented.reserveCapacity(lines.count + 40)

        var inMultilineString = false
        var inBlockComment = false
        var braceStack: [BraceContext] = []

        // Matches: `let foo = expr` or `var foo: Type = expr` (simple identifier, single-line RHS)
        let bindingRegex = try! NSRegularExpression(
            pattern: #"^(\s*)(?:let|var)\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*(?::\s*[^=]+)?=\s*(.+)$"#
        )
        let typeDeclRegex = try! NSRegularExpression(
            pattern: #"^\s*(?:(?:public|private|fileprivate|internal|final|open|indirect|nonisolated)\s+)*(?:struct|class|actor|enum|protocol|extension)\b"#
        )

        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            // Track triple-quoted multiline string literals
            let tripleCount = rawLine.components(separatedBy: "\"\"\"").count - 1
            if tripleCount % 2 == 1 {
                inMultilineString.toggle()
                instrumented.append(rawLine)
                continue
            }
            if inMultilineString {
                instrumented.append(rawLine)
                continue
            }

            // Track /* ... */ block comments
            if trimmed.contains("/*") && !trimmed.contains("*/") {
                inBlockComment = true
                instrumented.append(rawLine)
                continue
            }
            if inBlockComment {
                if trimmed.contains("*/") { inBlockComment = false }
                instrumented.append(rawLine)
                continue
            }

            let codePart = stripTrailingComment(from: rawLine)
            let codeTrimmed = codePart.trimmingCharacters(in: .whitespaces)

            let insideTypeDeclaration = (braceStack.last == .typeBody)
            let isScopedLocal = !braceStack.isEmpty
            updateBraceStack(&braceStack, line: codePart, typeDeclRegex: typeDeclRegex)

            guard !insideTypeDeclaration,
                  !codeTrimmed.isEmpty,
                  !codeTrimmed.hasPrefix("//"),
                  !codeTrimmed.hasPrefix("if "),
                  !codeTrimmed.hasPrefix("guard "),
                  !codeTrimmed.hasPrefix("while "),
                  !codeTrimmed.hasPrefix("for "),
                  !codeTrimmed.hasPrefix("case "),
                  !codeTrimmed.contains("{"),
                  !codeTrimmed.hasSuffix("("),
                  !codeTrimmed.hasSuffix("["),
                  !codeTrimmed.hasSuffix(","),
                  !codeTrimmed.hasSuffix("\\"),
                  !codeTrimmed.contains("\"\"\""),
                  balancedDelimiters(in: codeTrimmed) else {
                instrumented.append(rawLine)
                continue
            }

            let nsRange = NSRange(codePart.startIndex..<codePart.endIndex, in: codePart)
            if let match = bindingRegex.firstMatch(in: codePart, range: nsRange),
               match.numberOfRanges >= 4,
               let nameRange = Range(match.range(at: 2), in: codePart) {
                let varName = String(codePart[nameRange])
                if varName != "_" {
                    let scopedArg = isScopedLocal ? ", scoped: true" : ""
                    instrumented.append("\(codePart); __gpEmit(\(lineNumber), \"\(varName)\", \(varName)\(scopedArg))")
                    continue
                }
            }

            instrumented.append(rawLine)
        }

        let helper = """

        // MARK: - SwiftPane Inline Results, Memory, Leak & Concurrency Inspector Helper
        import Foundation
        import CoreFoundation
        import Darwin

        private enum __SPRuntime {
            static let startTime: Double = CFAbsoluteTimeGetCurrent()
            static let lock = NSLock()
            nonisolated(unsafe) static var tracked: [__SPWeakTrackedObject] = []
        }

        private final class __SPWeakTrackedObject {
            weak var ref: AnyObject?
            let line: Int
            let name: String
            let typeName: String
            let address: String
            let isScoped: Bool
            init(ref: AnyObject, line: Int, name: String, typeName: String, address: String, isScoped: Bool) {
                self.ref = ref
                self.line = line
                self.name = name
                self.typeName = typeName
                self.address = address
                self.isScoped = isScoped
            }
        }

        private func __spUnwrapOptional(_ value: Any) -> Any? {
            let m = Mirror(reflecting: value)
            if m.displayStyle == .optional {
                return m.children.first?.value
            }
            return value
        }

        private func __spDirectObjectEdges(from obj: AnyObject, knownAddresses: Set<String>) -> [(field: String, targetAddr: String)] {
            var edges: [(String, String)] = []
            let mirror = Mirror(reflecting: obj)
            for child in mirror.children {
                let fieldName = child.label ?? "field"
                guard let unwrapped = __spUnwrapOptional(child.value) else { continue }
                let cm = Mirror(reflecting: unwrapped)
                if cm.displayStyle == .class {
                    let target = unwrapped as AnyObject
                    let addr = String(describing: Unmanaged.passUnretained(target).toOpaque())
                    if knownAddresses.contains(addr) {
                        edges.append((fieldName, addr))
                    }
                }
            }
            return edges
        }

        private func __spFinalizeLeaks() {
            __SPRuntime.lock.lock()
            let tracked = __SPRuntime.tracked
            __SPRuntime.lock.unlock()
            guard !tracked.isEmpty else { return }

            // Deduplicate by address (keep first declaration metadata)
            var byAddr: [String: __SPWeakTrackedObject] = [:]
            var order: [String] = []
            for item in tracked {
                if byAddr[item.address] == nil {
                    byAddr[item.address] = item
                    order.append(item.address)
                }
            }

            // Snapshot exact retain counts BEFORE populating aliveByAddr so only 2 temporary refs (`obj` + CFGetRetainCount bridge) exist.
            var rcByAddr: [String: Int] = [:]
            for addr in order {
                if let obj = byAddr[addr]?.ref {
                    rcByAddr[addr] = max(1, Int(CFGetRetainCount(obj)) - 2)
                }
            }

            // Build strong reference graph among still-alive objects
            var aliveByAddr: [String: AnyObject] = [:]
            for addr in order {
                if let item = byAddr[addr], let live = item.ref {
                    aliveByAddr[addr] = live
                } else {
                    Swift.print("\(deallocMarkerPrefix)\\(addr)")
                }
            }

            let aliveAddrs = Set(aliveByAddr.keys)
            var adj: [String: [(field: String, targetAddr: String)]] = [:]
            for (addr, obj) in aliveByAddr {
                adj[addr] = __spDirectObjectEdges(from: obj, knownAddresses: aliveAddrs)
            }

            // Detect cycles via DFS from each alive object.
            // For root-scope objects (isScoped == false), every node in the cycle must have
            // retainCount >= 2 (root variable + strong back-reference) so `weak var` never false-positives.
            func findCyclePath(start: String) -> String? {
                var visited = Set<String>()
                var path: [(addr: String, edge: String)] = []
                func dfs(_ curr: String) -> Bool {
                    for (field, next) in adj[curr] ?? [] {
                        if next == start {
                            path.append((curr, field))
                            return true
                        }
                        if !visited.contains(next) {
                            visited.insert(next)
                            path.append((curr, field))
                            if dfs(next) { return true }
                            path.removeLast()
                        }
                    }
                    return false
                }
                if dfs(start) {
                    // Verify strong cycle if all participants are root-scoped
                    let cycleAddrs = path.map(\\.addr)
                    let anyScoped = cycleAddrs.contains { byAddr[$0]?.isScoped == true }
                    if !anyScoped {
                        let allStronglyRetained = cycleAddrs.allSatisfy { addr in
                            (rcByAddr[addr] ?? 0) >= 2
                        }
                        if !allStronglyRetained {
                            return nil
                        }
                    }
                    var segments: [String] = []
                    for step in path {
                        let label = byAddr[step.addr].map { "\\($0.name):\\($0.typeName)" } ?? step.addr
                        segments.append("\\(label).\\(step.edge)")
                    }
                    let startLabel = byAddr[start].map { "\\($0.name):\\($0.typeName)" } ?? start
                    segments.append(startLabel)
                    return segments.joined(separator: " → ")
                }
                return nil
            }

            for addr in order {
                guard let item = byAddr[addr], aliveByAddr[addr] != nil else { continue }
                let cycle = findCyclePath(start: addr)
                if cycle != nil || item.isScoped {
                    let rc = rcByAddr[addr] ?? 1
                    let desc = __spSanitize(cycle ?? "", maxLen: 96)
                    Swift.print("\(leakMarkerPrefix)\\(addr)|\\(item.name)|\\(item.typeName)|\\(item.line)|\\(rc)|\\(desc)")
                }
            }
        }

        private protocol __SPCowBufferAddressable {
            var __spCowBufferHex: String? { get }
        }

        extension Array: __SPCowBufferAddressable {
            fileprivate var __spCowBufferHex: String? {
                self.withUnsafeBufferPointer { buf in
                    guard let base = buf.baseAddress else { return nil }
                    return String(describing: base)
                }
            }
        }

        private func __spElapsedMs() -> String {
            let ms = max(0.0, (CFAbsoluteTimeGetCurrent() - __SPRuntime.startTime) * 1000.0)
            return String(format: "%.2f", ms)
        }

        private func __spThreadMeta() -> (id: String, isMain: String) {
            let tid = pthread_mach_thread_np(pthread_self())
            return (String(tid), Thread.isMainThread ? "1" : "0")
        }

        private func __spSanitize(_ text: String, maxLen: Int = 44) -> String {
            let single = text
                .replacingOccurrences(of: "|", with: "¦")
                .split(separator: "\\n", omittingEmptySubsequences: false)
                .joined(separator: " ")
            return single.count > maxLen ? String(single.prefix(maxLen - 1)) + "…" : single
        }

        func __gpEmit<T>(_ __line: Int, _ __name: String, _ __val: T, scoped: Bool = false) {
            let __short = __spSanitize(String(describing: __val))
            Swift.print("\(markerPrefix)\\(__line)|\\(__short)")

            let __size = MemoryLayout<T>.size
            let __stride = MemoryLayout<T>.stride
            let __type = __spSanitize(String(describing: T.self), maxLen: 36)
            let __mirror = Mirror(reflecting: __val)
            let __thread = __spThreadMeta()
            let __ms = __spElapsedMs()

            var __storage = "stack"
            var __addr = ""
            var __rc = ""

            if __mirror.displayStyle == .class {
                let __obj = __val as AnyObject
                __storage = "heap"
                __addr = String(describing: Unmanaged.passUnretained(__obj).toOpaque())
                let __rawRC = Int(CFGetRetainCount(__obj))
                // Subtract temporary references held by this helper's parameter + __obj
                __rc = String(max(1, __rawRC - 2))
                __SPRuntime.lock.lock()
                __SPRuntime.tracked.append(__SPWeakTrackedObject(
                    ref: __obj,
                    line: __line,
                    name: __name,
                    typeName: __type,
                    address: __addr,
                    isScoped: scoped
                ))
                __SPRuntime.lock.unlock()
            } else if let __cow = __val as? __SPCowBufferAddressable, let __hex = __cow.__spCowBufferHex {
                __storage = "cow"
                __addr = __hex
            }

            Swift.print("\(memoryMarkerPrefix)\\(__line)|\\(__name)|\\(__type)|\\(__storage)|\\(__size)|\\(__stride)|\\(__addr)|\\(__rc)|\\(__thread.id)|\\(__thread.isMain)|\\(__ms)|\\(__short)")
            Swift.print("\(eventMarkerPrefix)\\(__line)|step|\\(__name)|\\(__thread.id)|\\(__thread.isMain)|\\(__ms)|")
        }

        func __gpEmit(_ __line: Int, _ __val: Any) {
            let __short = __spSanitize(String(describing: __val))
            Swift.print("\(markerPrefix)\\(__line)|\\(__short)")
        }

        /// Manually inspect any variable's current Stack/Heap address and ARC retain count at a point in time.
        func inspect<T>(_ name: String, _ value: T, line: Int = #line) {
            __gpEmit(line, name, value)
        }

        /// Record a named concurrency event on the current thread's swimlane.
        func trace(_ label: String, line: Int = #line) {
            let t = __spThreadMeta()
            Swift.print("\(eventMarkerPrefix)\\(line)|step|\\(__spSanitize(label, maxLen: 40))|\\(t.id)|\\(t.isMain)|\\(__spElapsedMs())|")
        }

        /// Measure a synchronous work block (e.g. GCD DispatchQueue serial/concurrent tasks) on the Thread Swimlane timeline.
        @discardableResult
        func span<T>(_ label: String, line: Int = #line, _ body: () throws -> T) rethrows -> T {
            let cleanLabel = __spSanitize(label, maxLen: 40)
            let startT = __spThreadMeta()
            let t0 = CFAbsoluteTimeGetCurrent()
            let startMs = String(format: "%.2f", max(0.0, (t0 - __SPRuntime.startTime) * 1000.0))
            Swift.print("\(eventMarkerPrefix)\\(line)|spanStart|\\(cleanLabel)|\\(startT.id)|\\(startT.isMain)|\\(startMs)|")
            let result = try body()
            let endT = __spThreadMeta()
            let t1 = CFAbsoluteTimeGetCurrent()
            let endMs = String(format: "%.2f", max(0.0, (t1 - __SPRuntime.startTime) * 1000.0))
            let durMs = String(format: "%.2f", max(0.01, (t1 - t0) * 1000.0))
            Swift.print("\(eventMarkerPrefix)\\(line)|spanEnd|\\(cleanLabel)|\\(endT.id)|\\(endT.isMain)|\\(endMs)|\\(durMs)")
            return result
        }

        /// Measure an async work block on the Concurrency & Thread Swimlane timeline.
        @discardableResult
        func span<T>(_ label: String, line: Int = #line, _ body: () async throws -> T) async rethrows -> T {
            let cleanLabel = __spSanitize(label, maxLen: 40)
            let startT = __spThreadMeta()
            let t0 = CFAbsoluteTimeGetCurrent()
            let startMs = String(format: "%.2f", max(0.0, (t0 - __SPRuntime.startTime) * 1000.0))
            Swift.print("\(eventMarkerPrefix)\\(line)|spanStart|\\(cleanLabel)|\\(startT.id)|\\(startT.isMain)|\\(startMs)|")
            let result = try await body()
            let endT = __spThreadMeta()
            let t1 = CFAbsoluteTimeGetCurrent()
            let endMs = String(format: "%.2f", max(0.0, (t1 - __SPRuntime.startTime) * 1000.0))
            let durMs = String(format: "%.2f", max(0.01, (t1 - t0) * 1000.0))
            Swift.print("\(eventMarkerPrefix)\\(line)|spanEnd|\\(cleanLabel)|\\(endT.id)|\\(endT.isMain)|\\(endMs)|\\(durMs)")
            return result
        }

        __spFinalizeLeaks()
        """

        return instrumented.joined(separator: "\n") + "\n" + helper
    }

    /// Separates `__GP_RES__|`, `__SP_MEM__|`, and `__SP_EVT__|` markers from normal console output.
    public static func extractResults(
        from rawOutput: String
    ) -> (cleanOutput: String, results: [Int: InlineLineResult]) {
        let extracted = extractInspection(from: rawOutput)
        return (extracted.cleanOutput, extracted.results)
    }

    /// Extracts clean console stdout, inline results, and full Runtime Inspection snapshot (Memory Map + Thread Swimlanes).
    public static func extractInspection(
        from rawOutput: String,
        telemetry: [ProcessTelemetrySample] = [],
        totalDurationMs: Double = 0
    ) -> (cleanOutput: String, results: [Int: InlineLineResult], inspection: RuntimeInspectionSnapshot) {
        var cleanLines: [String] = []
        var results: [Int: InlineLineResult] = [:]
        var variables: [MemoryVariableSnapshot] = []
        var events: [ThreadTraceEvent] = []
        var leaks: [MemoryLeakReport] = []
        var deallocatedAddresses: Set<String> = []
        var workerNumberByThreadID: [String: Int] = [:]
        var nextWorkerNumber = 1

        func resolveThreadName(threadID: String, isMain: Bool) -> String {
            if isMain { return "Main Thread" }
            if let existing = workerNumberByThreadID[threadID] {
                return "Worker #\(existing)"
            }
            let assigned = nextWorkerNumber
            nextWorkerNumber += 1
            workerNumberByThreadID[threadID] = assigned
            return "Worker #\(assigned)"
        }

        let lines = rawOutput.components(separatedBy: "\n")
        for line in lines {
            if line.hasPrefix(markerPrefix) {
                let payload = line.dropFirst(markerPrefix.count)
                if let sep = payload.firstIndex(of: "|"),
                   let lineNum = Int(payload[..<sep]) {
                    let val = String(payload[payload.index(after: sep)...])
                    if let existing = results[lineNum] {
                        results[lineNum] = InlineLineResult(
                            line: lineNum,
                            latestValue: val,
                            hitCount: existing.hitCount + 1
                        )
                    } else {
                        results[lineNum] = InlineLineResult(
                            line: lineNum,
                            latestValue: val,
                            hitCount: 1
                        )
                    }
                    continue
                }
            }

            if line.hasPrefix(memoryMarkerPrefix) {
                let parts = line.dropFirst(memoryMarkerPrefix.count).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                if parts.count >= 12, let lineNum = Int(parts[0]) {
                    let name = parts[1]
                    let typeName = parts[2]
                    let storage = MemoryStorageKind(rawValue: parts[3]) ?? .stackValue
                    let sizeBytes = Int(parts[4]) ?? 0
                    let strideBytes = Int(parts[5]) ?? 0
                    let addr = parts[6].isEmpty ? nil : parts[6]
                    let rc = Int(parts[7])
                    let threadID = parts[8]
                    let isMain = parts[9] == "1"
                    let ms = Double(parts[10]) ?? 0
                    let summary = parts[11]
                    let threadName = resolveThreadName(threadID: threadID, isMain: isMain)

                    variables.append(
                        MemoryVariableSnapshot(
                            line: lineNum,
                            name: name,
                            typeName: typeName,
                            storage: storage,
                            sizeBytes: sizeBytes,
                            strideBytes: strideBytes,
                            heapAddress: addr,
                            retainCount: rc,
                            valueSummary: summary,
                            threadName: threadName,
                            timestampMs: ms
                        )
                    )
                    continue
                }
            }

            if line.hasPrefix(eventMarkerPrefix) {
                let parts = line.dropFirst(eventMarkerPrefix.count).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                if parts.count >= 7, let lineNum = Int(parts[0]) {
                    let kind = ThreadTraceEventKind(rawValue: parts[1]) ?? .step
                    let label = parts[2]
                    let threadID = parts[3]
                    let isMain = parts[4] == "1"
                    let ms = Double(parts[5]) ?? 0
                    let duration = Double(parts[6])
                    let threadName = resolveThreadName(threadID: threadID, isMain: isMain)

                    events.append(
                        ThreadTraceEvent(
                            line: lineNum,
                            label: label,
                            kind: kind,
                            threadID: threadID,
                            threadName: threadName,
                            isMainThread: isMain,
                            timestampMs: ms,
                            durationMs: duration
                        )
                    )
                    continue
                }
            }

            if line.hasPrefix(leakMarkerPrefix) {
                let parts = line.dropFirst(leakMarkerPrefix.count).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                if parts.count >= 6, let lineNum = Int(parts[3]), let rc = Int(parts[4]) {
                    let cycle = parts[5].isEmpty ? nil : parts[5]
                    leaks.append(
                        MemoryLeakReport(
                            address: parts[0],
                            name: parts[1],
                            typeName: parts[2],
                            line: lineNum,
                            finalRetainCount: rc,
                            cycleDescription: cycle
                        )
                    )
                    continue
                }
            }

            if line.hasPrefix(deallocMarkerPrefix) {
                let addr = String(line.dropFirst(deallocMarkerPrefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !addr.isEmpty {
                    deallocatedAddresses.insert(addr)
                    continue
                }
            }

            cleanLines.append(line)
        }

        let maxEventMs = events.map(\.timestampMs).max() ?? 0
        let effectiveTotalMs = max(totalDurationMs, maxEventMs, 1.0)
        let inspection = RuntimeInspectionSnapshot(
            variables: variables,
            events: events,
            telemetry: telemetry,
            leaks: leaks,
            deallocatedAddresses: deallocatedAddresses,
            totalDurationMs: effectiveTotalMs
        )
        return (cleanLines.joined(separator: "\n"), results, inspection)
    }

    private static func updateBraceStack(
        _ stack: inout [BraceContext],
        line: String,
        typeDeclRegex: NSRegularExpression
    ) {
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        let isTypeDecl = typeDeclRegex.firstMatch(in: line, range: nsRange) != nil
        var inString = false
        var escaped = false
        for ch in line {
            if escaped { escaped = false; continue }
            if ch == "\\" && inString { escaped = true; continue }
            if ch == "\"" { inString.toggle(); continue }
            if inString { continue }
            if ch == "{" {
                stack.append(isTypeDecl ? .typeBody : .codeBody)
            } else if ch == "}" {
                if !stack.isEmpty { stack.removeLast() }
            }
        }
    }

    private static func stripTrailingComment(from line: String) -> String {
        var inString = false
        var escaped = false
        let chars = Array(line)
        for i in 0..<chars.count {
            let c = chars[i]
            if escaped {
                escaped = false
                continue
            }
            if c == "\\" && inString {
                escaped = true
                continue
            }
            if c == "\"" {
                inString.toggle()
                continue
            }
            if !inString && c == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                return String(chars[0..<i])
            }
        }
        return line
    }

    private static func balancedDelimiters(in text: String) -> Bool {
        var parens = 0
        var brackets = 0
        var inString = false
        var escaped = false
        for ch in text {
            if escaped { escaped = false; continue }
            if ch == "\\" && inString { escaped = true; continue }
            if ch == "\"" { inString.toggle(); continue }
            if inString { continue }
            switch ch {
            case "(": parens += 1
            case ")": parens -= 1
            case "[": brackets += 1
            case "]": brackets -= 1
            default: break
            }
            if parens < 0 || brackets < 0 { return false }
        }
        return !inString && parens == 0 && brackets == 0
    }
}
