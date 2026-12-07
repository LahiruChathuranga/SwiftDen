import Foundation
import SwiftUI

// MARK: - Execution Mode & Surface Styles

public enum ExecutionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "Auto"
    case swiftUI = "SwiftUI Preview"
    case script = "Swift Script"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .auto: return "wand.and.stars"
        case .swiftUI: return "macwindow.on.rectangle"
        case .script: return "terminal"
        }
    }
}

public enum StudioTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemTranslucent = "Translucent Glass"
    case graphite = "Neutral Graphite"
    case inkPaper = "High Contrast"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .systemTranslucent: return "macwindow"
        case .graphite: return "square.fill"
        case .inkPaper: return "circle.lefthalf.filled"
        }
    }
}

public enum PreviewFramePreset: String, CaseIterable, Identifiable, Sendable {
    case freeform = "Flexible"
    case card = "Card (420×340)"
    case phone = "iPhone (360×640)"

    public var id: String { rawValue }

    public var targetSize: CGSize? {
        switch self {
        case .freeform: return nil
        case .card: return CGSize(width: 420, height: 340)
        case .phone: return CGSize(width: 360, height: 640)
        }
    }
}

// MARK: - Compiler Diagnostic

public struct SwiftDiagnostic: Identifiable, Equatable, Sendable {
    public enum Severity: String, Equatable, Sendable {
        case error
        case warning
        case note
    }

    public let id: UUID
    public let line: Int
    public let column: Int
    public let severity: Severity
    public let message: String

    public init(id: UUID = UUID(), line: Int, column: Int, severity: Severity, message: String) {
        self.id = id
        self.line = line
        self.column = column
        self.severity = severity
        self.message = message
    }
}

// MARK: - Persistent Notebook Document

public struct PlaygroundNotebook: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var tag: String
    public var isPinned: Bool
    public var mode: ExecutionMode
    public var code: String
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        tag: String = "SwiftUI",
        isPinned: Bool = false,
        mode: ExecutionMode = .auto,
        code: String,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.tag = tag
        self.isPinned = isPinned
        self.mode = mode
        self.code = code
        self.updatedAt = updatedAt
    }

    public var resolvesToSwiftUIPreview: Bool {
        switch mode {
        case .swiftUI:
            return true
        case .script:
            return false
        case .auto:
            return Self.firstViewStructName(in: code) != nil
        }
    }

    /// Detects the root SwiftUI `View` struct name while ignoring comments and prioritizing
    /// `PlaygroundView`, then `ContentView`, then the first non-private `View` struct.
    public static func firstViewStructName(in source: String) -> String? {
        let stripped = stripComments(from: source)
        let pattern = #"(?:(private|fileprivate)\s+)?struct\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:<[^>]+>)?\s*:\s*[^{]*\bView\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(stripped.startIndex..<stripped.endIndex, in: stripped)
        let matches = regex.matches(in: stripped, range: nsRange)

        var candidates: [(name: String, isPrivate: Bool)] = []
        for match in matches {
            guard match.numberOfRanges > 2,
                  let nameRange = Range(match.range(at: 2), in: stripped) else { continue }
            let isPrivate = match.range(at: 1).location != NSNotFound
            candidates.append((String(stripped[nameRange]), isPrivate))
        }

        if let preferred = candidates.first(where: { $0.name == "PlaygroundView" }) {
            return preferred.name
        }
        if let content = candidates.first(where: { $0.name == "ContentView" }) {
            return content.name
        }
        if let nonPrivate = candidates.first(where: { !$0.isPrivate }) {
            return nonPrivate.name
        }
        return candidates.first?.name
    }

    private static func stripComments(from source: String) -> String {
        var result = source
        if let blockRegex = try? NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = blockRegex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
        }
        if let lineRegex = try? NSRegularExpression(pattern: #"//.*"#) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = lineRegex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
        }
        return result
    }
}

// MARK: - Built-in Starter Playgrounds (Clean Native macOS Styling, Zero Gradients)

public extension PlaygroundNotebook {
    static let starterNotebooks: [PlaygroundNotebook] = [
        PlaygroundNotebook(
            title: "Liquid Glass Counter & Morph",
            tag: "SwiftUI",
            isPinned: true,
            mode: .auto,
            code: """
            import SwiftUI

            struct PlaygroundView: View {
                @Namespace private var glassNS
                @State private var count = 3
                @State private var showReset = true

                var body: some View {
                    VStack(spacing: 20) {
                        VStack(spacing: 6) {
                            Text("\\(count)")
                                .font(.system(size: 54, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())

                            Text("Native Liquid Glass")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 40)
                        .padding(.vertical, 24)
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))

                        GlassEffectContainer(spacing: 24) {
                            HStack(spacing: 10) {
                                Button {
                                    withAnimation(.bouncy) { count -= 1 }
                                } label: {
                                    Image(systemName: "minus")
                                        .frame(width: 42, height: 42)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(.regular.interactive(), in: .circle)

                                Button {
                                    withAnimation(.bouncy) { count += 1 }
                                } label: {
                                    Label("Increment", systemImage: "plus")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 18)
                                        .frame(height: 42)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(.regular.interactive(), in: .capsule)
                                .glassEffectID("mainBtn", in: glassNS)

                                if showReset {
                                    Button {
                                        withAnimation(.snappy) { count = 0 }
                                    } label: {
                                        Image(systemName: "arrow.counterclockwise")
                                            .frame(width: 42, height: 42)
                                    }
                                    .buttonStyle(.plain)
                                    .glassEffect(.regular.interactive(), in: .circle)
                                    .glassEffectID("resetBtn", in: glassNS)
                                    .glassEffectTransition(.matchedGeometry)
                                }
                            }
                        }

                        Toggle("Show Reset Button", isOn: $showReset.animation(.bouncy))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(28)
                }
            }
            """
        ),
        PlaygroundNotebook(
            title: "Swift 6.4 Concurrency Lab",
            tag: "Concurrency",
            isPinned: true,
            mode: .script,
            code: """
            import Foundation

            actor MetricAggregator {
                private var samples: [String: Double] = [:]

                func record(_ name: String, milliseconds: Double) {
                    samples[name] = milliseconds
                }

                func summary() -> [(String, Double)] {
                    samples.sorted { $0.value < $1.value }
                }
            }

            let clock = ContinuousClock()
            let aggregator = MetricAggregator()

            let services = ["Auth Edge", "Query Planner", "Index Cache", "Sync Worker", "Event Bus"]

            let elapsed = await clock.measure {
                await withTaskGroup(of: Void.self) { group in
                    for (index, service) in services.enumerated() {
                        group.addTask {
                            let simulatedMs = Double((index + 1) * 18)
                            try? await Task.sleep(for: .milliseconds(Int(simulatedMs)))
                            await aggregator.record(service, milliseconds: simulatedMs)
                            print("✓ Finished \\(service) in \\(Int(simulatedMs)) ms")
                        }
                    }
                }
            }

            print("\\n--- Parallel Summary ---")
            for (name, ms) in await aggregator.summary() {
                let bar = String(repeating: "▪", count: max(1, Int(ms / 6)))
                print(String(format: "%-15@ %@ %.0f ms", (name as NSString), bar, ms))
            }
            print("\\nTotal wall-clock time: \\(elapsed)")
            """
        ),
        PlaygroundNotebook(
            title: "Weekly Activity Card",
            tag: "SwiftUI",
            isPinned: false,
            mode: .auto,
            code: """
            import SwiftUI

            struct PlaygroundView: View {
                @State private var values: [Double] = [0.45, 0.82, 0.64, 0.93, 0.58, 0.76, 0.88]
                private let days = ["M", "T", "W", "T", "F", "S", "S"]

                var body: some View {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("WEEKLY THROUGHPUT")
                                    .font(.caption2.weight(.semibold))
                                    .tracking(1.1)
                                    .foregroundStyle(.secondary)
                                Text("\\(Int(values.reduce(0, +) * 142)) commits")
                                    .font(.title2.weight(.semibold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                            }
                            Spacer()
                            Button("Randomize") {
                                withAnimation(.spring(response: 0.40, dampingFraction: 0.78)) {
                                    values = values.map { _ in Double.random(in: 0.20...1.0) }
                                }
                            }
                            .buttonStyle(.glass)
                        }

                        HStack(alignment: .bottom, spacing: 12) {
                            ForEach(0..<values.count, id: \\.self) { i in
                                VStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(.primary.opacity(values[i] > 0.8 ? 0.88 : 0.35))
                                        .frame(width: 26, height: max(18, values[i] * 126))
                                    Text(days[i])
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(height: 150)
                    }
                    .padding(24)
                    .frame(width: 332)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }
            }
            """
        ),
        PlaygroundNotebook(
            title: "Algorithms & Big-O Bench",
            tag: "Algorithms",
            isPinned: false,
            mode: .script,
            code: """
            import Foundation

            func quicksort<T: Comparable>(_ array: [T]) -> [T] {
                guard array.count > 1 else { return array }
                let pivot = array[array.count / 2]
                let less = array.filter { $0 < pivot }
                let equal = array.filter { $0 == pivot }
                let greater = array.filter { $0 > pivot }
                return quicksort(less) + equal + quicksort(greater)
            }

            let input = (0..<5_000).map { _ in Int.random(in: 1...100_000) }
            let start = CFAbsoluteTimeGetCurrent()
            let sorted = quicksort(input)
            let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000

            print("Sorted \\(sorted.count) integers in \\(String(format: "%.2f", ms)) ms")
            print("First 8:", Array(sorted.prefix(8)))
            print("Last  8:", Array(sorted.suffix(8)))
            """
        ),
        PlaygroundNotebook(
            title: "JSON & Codable Prototyper",
            tag: "Scripting",
            isPinned: false,
            mode: .script,
            code: """
            import Foundation

            struct AppRelease: Codable {
                let name: String
                let version: String
                let downloads: Int
                let rating: Double
            }

            let rawJSON = \"\"\"
            [
                {"name": "MetroGO", "version": "4.2.0", "downloads": 48200, "rating": 4.9},
                {"name": "DropMate", "version": "2.1.3", "downloads": 19400, "rating": 4.8},
                {"name": "Ember", "version": "1.8.0", "downloads": 31500, "rating": 4.85}
            ]
            \"\"\"

            let releases = try JSONDecoder().decode([AppRelease].self, from: Data(rawJSON.utf8))
            let totalDownloads = releases.map(\\.downloads).reduce(0, +)

            print("Portfolio Releases (\\(releases.count) apps):")
            for app in releases {
                print(" • \\(app.name) v\\(app.version) — ★ \\(app.rating) (\\(app.downloads) downloads)")
            }
            print("\\nCombined Downloads: \\(totalDownloads)")
            """
        )
    ]
}
