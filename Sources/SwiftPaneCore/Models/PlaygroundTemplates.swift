import Foundation

public struct PlaygroundTemplate: Identifiable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let tag: String
    public let icon: String
    public let mode: ExecutionMode
    public let code: String

    public init(
        id: String,
        title: String,
        subtitle: String,
        tag: String,
        icon: String,
        mode: ExecutionMode,
        code: String
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.tag = tag
        self.icon = icon
        self.mode = mode
        self.code = code
    }

    public static let all: [PlaygroundTemplate] = [
        PlaygroundTemplate(
            id: "liquid-glass-card",
            title: "Liquid Glass Card",
            subtitle: "Interactive frosted card with animated state",
            tag: "SwiftUI",
            icon: "sparkles.rectangle.stack",
            mode: .auto,
            code: """
            import SwiftUI

            struct PlaygroundView: View {
                @State private var isBoosted = false
                @State private var progress: Double = 0.72

                var body: some View {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Image(systemName: isBoosted ? "bolt.circle.fill" : "sparkles")
                                .font(.system(size: 28))
                                .foregroundStyle(isBoosted ? .orange : .primary)
                                .symbolEffect(.bounce, value: isBoosted)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("SwiftPane Studio")
                                    .font(.headline)
                                Text(isBoosted ? "Turbo Mode Active" : "Liquid Glass Surface")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\\(Int(progress * 100))%")
                                .font(.title3.monospacedDigit().weight(.bold))
                        }

                        Slider(value: $progress, in: 0.1...1.0)
                            .tint(isBoosted ? .orange : .accentColor)

                        HStack {
                            Button(isBoosted ? "Calm Down" : "Boost") {
                                withAnimation(.bouncy) { isBoosted.toggle() }
                            }
                            .buttonStyle(.glassProminent)

                            Spacer()

                            Button("Reset") {
                                withAnimation(.snappy) {
                                    isBoosted = false
                                    progress = 0.72
                                }
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    .padding(24)
                    .frame(width: 320)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }
            }
            """
        ),
        PlaygroundTemplate(
            id: "morphing-capsule",
            title: "Morphing Glass Capsule",
            subtitle: "GlassEffectContainer with matched glass transitions",
            tag: "SwiftUI",
            icon: "capsule.lefthalf.filled",
            mode: .auto,
            code: """
            import SwiftUI

            struct PlaygroundView: View {
                @Namespace private var ns
                @State private var expanded = false

                var body: some View {
                    GlassEffectContainer(spacing: 14) {
                        HStack(spacing: 10) {
                            Button {
                                withAnimation(.bouncy(duration: 0.45)) { expanded.toggle() }
                            } label: {
                                Label(expanded ? "Collapse" : "Expand", systemImage: expanded ? "xmark" : "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectID("toggle", in: ns)

                            if expanded {
                                ForEach(["swift", "hammer", "wand.and.stars"], id: \\.self) { icon in
                                    Button {
                                        print("Tapped \\(icon)")
                                    } label: {
                                        Image(systemName: icon)
                                            .frame(width: 38, height: 38)
                                    }
                                    .buttonStyle(.plain)
                                    .glassEffect(.regular.interactive(), in: .circle)
                                    .glassEffectID(icon, in: ns)
                                }
                            }
                        }
                    }
                    .padding(32)
                }
            }
            """
        ),
        PlaygroundTemplate(
            id: "canvas-geometry",
            title: "Canvas Orbital Rings",
            subtitle: "Vector drawing & math with SwiftUI Canvas",
            tag: "SwiftUI",
            icon: "atom",
            mode: .auto,
            code: """
            import SwiftUI

            struct PlaygroundView: View {
                @State private var rings = 6.0
                @State private var spread = 0.65

                var body: some View {
                    VStack(spacing: 18) {
                        Canvas { ctx, size in
                            let center = CGPoint(x: size.width / 2, y: size.height / 2)
                            let count = Int(rings)
                            for i in 0..<count {
                                let angle = (Double(i) / Double(count)) * .pi
                                var transform = CGAffineTransform(translationX: center.x, y: center.y)
                                transform = transform.rotated(by: angle)
                                let rect = CGRect(x: -75, y: -75 * spread, width: 150, height: 150 * spread)
                                let path = Path(ellipseIn: rect).applying(transform)
                                let hue = Double(i) / Double(max(1, count))
                                ctx.stroke(
                                    path,
                                    with: .color(Color(hue: hue, saturation: 0.72, brightness: 0.95).opacity(0.8)),
                                    lineWidth: 2.2
                                )
                            }
                        }
                        .frame(width: 220, height: 220)

                        VStack(spacing: 8) {
                            Slider(value: $rings, in: 3...12, step: 1)
                            Slider(value: $spread, in: 0.25...0.95)
                        }
                        .frame(width: 220)
                    }
                    .padding(26)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }
            }
            """
        ),
        PlaygroundTemplate(
            id: "concurrency-taskgroup",
            title: "Swift 6 TaskGroup",
            subtitle: "Parallel structured concurrency benchmark",
            tag: "Concurrency",
            icon: "cpu",
            mode: .script,
            code: """
            import Foundation

            func computeChunk(_ id: Int) async -> (Int, Int) {
                try? await Task.sleep(for: .milliseconds(30 * id))
                let sum = (1...(id * 100)).reduce(0, +)
                return (id, sum)
            }

            let results = await withTaskGroup(of: (Int, Int).self) { group in
                for id in 1...4 {
                    group.addTask { await computeChunk(id) }
                }
                var collected: [(Int, Int)] = []
                for await pair in group {
                    collected.append(pair)
                }
                return collected.sorted { $0.0 < $1.0 }
            }

            for (id, sum) in results {
                print("Task #\\(id) -> \\(sum)")
            }
            """
        ),
        PlaygroundTemplate(
            id: "codable-json",
            title: "JSON & Codable Lab",
            subtitle: "Decode & pretty-print structured JSON payloads",
            tag: "Scripting",
            icon: "curlybraces",
            mode: .script,
            code: """
            import Foundation

            struct Release: Codable {
                let name: String
                let version: String
                let features: [String]
            }

            let release = Release(
                name: "SwiftPane",
                version: "1.1.0",
                features: ["Command Palette", "Inline Diagnostics", "Live Preview Zoom"]
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(release)
            let json = String(decoding: data, as: UTF8.self)
            print(json)
            """
        ),
        PlaygroundTemplate(
            id: "benchmark-timer",
            title: "Algorithm Benchmark",
            subtitle: "Measure execution speed with ContinuousClock",
            tag: "Algorithms",
            icon: "stopwatch",
            mode: .script,
            code: """
            import Foundation

            let clock = ContinuousClock()
            let numbers = (0..<20_000).map { _ in Int.random(in: 0...100_000) }

            var sortedCount = 0
            let elapsed = clock.measure {
                let sorted = numbers.sorted()
                sortedCount = sorted.count
            }

            print("Sorted \\(sortedCount) integers in \\(elapsed)")
            """
        )
    ]
}
