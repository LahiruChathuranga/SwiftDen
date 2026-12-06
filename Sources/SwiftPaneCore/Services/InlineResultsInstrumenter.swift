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

    /// Instruments single-line `let`/`var` bindings in a Swift script without shifting any line numbers.
    /// Appends the `__gpEmit` helper at the bottom of the file so lines `1...N` map 1:1 to user code.
    public static func instrument(source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var instrumented: [String] = []
        instrumented.reserveCapacity(lines.count + 12)

        var inMultilineString = false
        var inBlockComment = false

        // Matches: `let foo = expr` or `var foo: Type = expr` (simple identifier, single-line RHS)
        let bindingRegex = try! NSRegularExpression(
            pattern: #"^(\s*)(?:let|var)\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*(?::\s*[^=]+)?=\s*(.+)$"#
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

            // Strip trailing line comment before checking syntax suitability
            let codePart = stripTrailingComment(from: rawLine)
            let codeTrimmed = codePart.trimmingCharacters(in: .whitespaces)

            guard !codeTrimmed.isEmpty,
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
                    instrumented.append("\(codePart); __gpEmit(\(lineNumber), \(varName))")
                    continue
                }
            }

            instrumented.append(rawLine)
        }

        let helper = """

        // MARK: - SwiftPane Inline Results Helper
        func __gpEmit(_ __line: Int, _ __val: Any) {
            let __raw = String(describing: __val).split(separator: "\\n", omittingEmptySubsequences: false).joined(separator: " ")
            let __short = __raw.count > 44 ? String(__raw.prefix(41)) + "…" : __raw
            Swift.print("\(markerPrefix)\\(__line)|\\(__short)")
        }
        """

        return instrumented.joined(separator: "\n") + "\n" + helper
    }

    /// Separates `__GP_RES__|<line>|<value>` markers from normal console output.
    public static func extractResults(
        from rawOutput: String
    ) -> (cleanOutput: String, results: [Int: InlineLineResult]) {
        var cleanLines: [String] = []
        var results: [Int: InlineLineResult] = [:]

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
            cleanLines.append(line)
        }

        return (cleanLines.joined(separator: "\n"), results)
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
