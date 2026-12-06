import SwiftUI

public struct LearningLesson: Identifiable, Hashable, Sendable {
    public let id: String
    public let category: String
    public let title: String
    public let icon: String
    public let summary: String
    public let keyPoints: [String]
    public let whatToWatch: String
    public let templateTag: String
    public let code: String

    public static let all: [LearningLesson] = [
        LearningLesson(
            id: "stack-vs-heap",
            category: "Memory & ARC",
            title: "Stack vs. Heap (Struct vs. Class)",
            icon: "square.split.2x1",
            summary: "Value types (struct, enum, Int) live inline on the Stack and copy independently. Reference types (class, actor) live on the Heap and share an 8-byte pointer managed by ARC.",
            keyPoints: [
                "Assigning a struct copies all its bytes — mutating one copy never affects the other.",
                "Assigning a class copies only the 8-byte heap address (0x…) and increments ARC retain count (+1).",
                "Stack allocations have zero ARC retain/release overhead."
            ],
            whatToWatch: "In the Inspector, p1 and p2 appear only on the Stack (value badge), while boxA and boxB share ONE Heap card at the exact same hex address with ARC RC: 2.",
            templateTag: "Memory",
            code: """
            import Foundation

            struct PointValue {
                var x: Int
                var y: Int
            }

            final class CounterBox {
                var count: Int
                init(count: Int) { self.count = count }
            }

            // Stack value copy (independent)
            var p1 = PointValue(x: 10, y: 20)
            var p2 = p1
            p2.x = 99
            inspect("p2", p2)

            // Heap reference copy (shared pointer!)
            let boxA = CounterBox(count: 1)
            let boxB = boxA
            boxB.count = 42
            inspect("boxA", boxA)

            print("Struct p1.x = \\(p1.x), p2.x = \\(p2.x)")
            print("Class boxA.count = \\(boxA.count), boxB.count = \\(boxB.count)")
            """
        ),
        LearningLesson(
            id: "arc-retain-cycles",
            category: "Memory & ARC",
            title: "ARC Retain Cycles & weak Fix",
            icon: "exclamationmark.triangle",
            summary: "Swift frees a class instance when its strong reference count hits 0. When two objects hold strong references to each other, neither can reach 0 — causing a memory leak where deinit never runs.",
            keyPoints: [
                "Strong (default): increments ARC retain count (+1).",
                "weak var: does NOT increment retain count; automatically becomes nil when deallocated.",
                "unowned: does NOT increment retain count; non-optional, crashes if accessed after dealloc."
            ],
            whatToWatch: "Run as-is to see the red MEMORY LEAK DETECTED banner and cycle path (john:Person.apartment → unit4A:Apartment.tenant → john:Person). Then change `var tenant: Person?` to `weak var tenant: Person?` and watch both cards flip to green Deallocated!",
            templateTag: "Memory",
            code: """
            import Foundation

            class Person {
                let name: String
                var apartment: Apartment?
                init(name: String) { self.name = name }
                deinit { print("\\(name) deinitialized") }
            }

            class Apartment {
                let unit: String
                var tenant: Person? // Change to `weak var tenant: Person?` to fix!
                init(unit: String) { self.unit = unit }
                deinit { print("Apartment \\(unit) deinitialized") }
            }

            do {
                let john = Person(name: "John")
                let unit4A = Apartment(unit: "4A")
                john.apartment = unit4A
                unit4A.tenant = john
            }
            """
        ),
        LearningLesson(
            id: "copy-on-write",
            category: "Memory & ARC",
            title: "Copy-on-Write (Array Buffers)",
            icon: "doc.on.doc",
            summary: "Swift's Array, Dictionary, and Set are value types backed by a shared heap buffer. Copying an Array is O(1) — Swift delays copying elements until one copy actually mutates.",
            keyPoints: [
                "original and sharedCopy point to the exact same underlying buffer address (CoW Shared ×2).",
                "Calling append() checks isKnownUniquelyReferenced and allocates a new heap buffer only when needed.",
                "Gives you value-type safety with reference-type copy performance."
            ],
            whatToWatch: "In the Inspector, original and sharedCopy share ONE teal CoW Shared ×2 heap card, while mutatedCopy splits onto a brand-new Unique Buffer address!",
            templateTag: "Memory",
            code: """
            import Foundation

            let original = [10, 20, 30, 40]
            var sharedCopy = original

            var mutatedCopy = original
            mutatedCopy.append(50)
            inspect("mutatedCopy", mutatedCopy)

            print("original:", original)
            print("sharedCopy:", sharedCopy)
            print("mutatedCopy:", mutatedCopy)
            """
        ),
        LearningLesson(
            id: "gcd-serial-concurrent",
            category: "Concurrency & Threads",
            title: "GCD Serial vs. Concurrent Queues",
            icon: "arrow.left.arrow.right",
            summary: "A Serial DispatchQueue runs tasks one at a time in FIFO order. A Concurrent DispatchQueue runs multiple tasks simultaneously across worker threads.",
            keyPoints: [
                "Serial queues guarantee mutual exclusion without locks — Task #2 waits for Task #1.",
                "Concurrent queues maximize throughput by running independent work in parallel.",
                "Use SwiftPane's sync span(\"label\") { ... } inside GCD closures to visualize exact execution bars."
            ],
            whatToWatch: "In Concurrency & Thread Swimlanes, Serial #1/#2/#3 line up end-to-end with zero overlap, while Concurrent #1/#2/#3 overlap in parallel across Worker #1, #2, and #3!",
            templateTag: "Concurrency",
            code: """
            import Foundation

            let serialQueue = DispatchQueue(label: "com.swiftpane.serial")
            let concurrentQueue = DispatchQueue(label: "com.swiftpane.concurrent", attributes: .concurrent)
            let group = DispatchGroup()

            trace("Start Serial Queue")
            for i in 1...3 {
                group.enter()
                serialQueue.async {
                    span("Serial #\\(i)") {
                        Thread.sleep(forTimeInterval: 0.05)
                    }
                    group.leave()
                }
            }
            group.wait()

            trace("Start Concurrent Queue")
            for i in 1...3 {
                group.enter()
                concurrentQueue.async {
                    span("Concurrent #\\(i)") {
                        Thread.sleep(forTimeInterval: 0.06)
                    }
                    group.leave()
                }
            }
            group.wait()
            trace("All Queues Done")
            """
        ),
        LearningLesson(
            id: "swift-taskgroup",
            category: "Concurrency & Threads",
            title: "Swift 6 async/await & TaskGroup",
            icon: "waveform.path.ecg",
            summary: "Swift's Cooperative Thread Pool sizes itself to your CPU cores. When an async function hits await, it suspends without blocking its OS thread so other tasks keep running.",
            keyPoints: [
                "withTaskGroup creates structured child tasks that all complete before the scope exits.",
                "Task.sleep yields the thread cooperatively (unlike Thread.sleep, which blocks the OS thread).",
                "Total wall-clock time matches the slowest task rather than the sum of all tasks."
            ],
            whatToWatch: "Watch the 4 Worker Task bars run concurrently across Cooperative Pool workers and finish in ~180 ms total instead of ~450 ms.",
            templateTag: "Concurrency",
            code: """
            import Foundation

            trace("Start on Main")

            let results = await withTaskGroup(of: String.self) { group in
                for id in 1...4 {
                    group.addTask {
                        await span("Worker Task \\(id)") {
                            try? await Task.sleep(for: .milliseconds(45 * id))
                            let total = (1...(id * 500)).reduce(0, +)
                            return "Task \\(id) = \\(total)"
                        }
                    }
                }
                var out: [String] = []
                for await item in group { out.append(item) }
                return out.sorted()
            }

            trace("All Tasks Joined")
            for line in results { print(line) }
            """
        ),
        LearningLesson(
            id: "actor-mainactor",
            category: "Concurrency & Threads",
            title: "Actor Isolation & @MainActor Hops",
            icon: "arrow.triangle.branch",
            summary: "Actors eliminate data races at compile time by allowing only one task at a time to access their mutable state. @MainActor pins UI work safely onto the Main Thread.",
            keyPoints: [
                "Calling an actor method from outside requires `await` because execution may hop to the actor's executor.",
                "MainActor.run { ... } hops back onto the Main Thread for UI updates.",
                "Swift 6 enforces Sendable & isolation checks at compile time."
            ],
            whatToWatch: "Watch the Thread Swimlane hop from Main Thread → Worker #1 (inside Actor Deposit) → back to Main Thread!",
            templateTag: "Concurrency",
            code: """
            import Foundation

            actor Ledger {
                private var balance = 100
                func deposit(_ amount: Int) -> Int {
                    balance += amount
                    return balance
                }
            }

            let ledger = Ledger()
            trace("Before async work")

            let updated = await span("Actor Deposit") {
                try? await Task.sleep(for: .milliseconds(40))
                return await ledger.deposit(250)
            }

            await MainActor.run {
                trace("Back on MainActor")
                print("Final balance: \\(updated)")
            }
            """
        ),
        LearningLesson(
            id: "power-helpers",
            category: "SwiftPane Power Guide",
            title: "Built-In Helpers & Package Imports",
            icon: "wand.and.stars",
            summary: "SwiftPane injects zero-import helpers (inspect, trace, span) into every script and supports 1-line Swift Package imports with `// package:` directives.",
            keyPoints: [
                "inspect(\"name\", value): re-snapshots Stack/Heap address & ARC count after a mutation.",
                "trace(\"label\") & span(\"label\") { ... }: plot markers and bars on Thread Swimlanes.",
                "// package: https://github.com/apple/swift-algorithms.git @ 1.2.0 product: Algorithms",
                "Press ⌃Space (or type `.`) for live sourcekit-lsp autocomplete, and ⌘K for Command Palette."
            ],
            whatToWatch: "Run this example to see inspect(), trace(), and span() working together in one script.",
            templateTag: "Scripting",
            code: """
            import Foundation

            trace("Start Benchmark")
            var items = [3, 1, 4, 1, 5, 9]

            span("Sort & Append") {
                items.sort()
                items.append(26)
            }

            inspect("items", items)
            trace("Done")
            print("Result:", items)
            """
        )
    ]

    public static var categories: [String] {
        var seen: [String] = []
        for item in all where !seen.contains(item.category) {
            seen.append(item.category)
        }
        return seen
    }
}

struct LearnGuideView: View {
    @Bindable var store: WorkspaceStore
    @Binding var isPresented: Bool
    @State private var selectedLessonID: String = LearningLesson.all.first?.id ?? ""

    private var selectedLesson: LearningLesson {
        LearningLesson.all.first { $0.id == selectedLessonID } ?? LearningLesson.all[0]
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "book.pages.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Learn Swift with SwiftPane")
                        .font(.headline.weight(.bold))
                    Text("Interactive Memory, ARC, Concurrency & Power Guides — run any lesson live")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 26))
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(.primary.opacity(0.03))

            Divider().opacity(0.22)

            // Split Content
            HStack(spacing: 0) {
                // Left Lesson List
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(LearningLesson.categories, id: \.self) { category in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(category.uppercased())
                                    .font(.system(size: 10, weight: .heavy))
                                    .tracking(0.9)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)

                                ForEach(LearningLesson.all.filter { $0.category == category }) { lesson in
                                    let active = lesson.id == selectedLesson.id
                                    Button {
                                        selectedLessonID = lesson.id
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: lesson.icon)
                                                .font(.caption)
                                                .foregroundStyle(active ? Color.accentColor : .secondary)
                                                .frame(width: 18)
                                            Text(lesson.title)
                                                .font(.caption.weight(active ? .bold : .medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 9)
                                                .fill(active ? Color.accentColor.opacity(0.15) : Color.clear)
                                        )
                                        .contentShape(.rect(cornerRadius: 9))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(12)
                }
                .frame(width: 230)
                .background(.primary.opacity(0.02))

                Divider().opacity(0.22)

                // Right Lesson Detail
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Text(selectedLesson.category)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.14), in: .capsule)
                            Spacer()
                            Button {
                                runLessonInEditor(selectedLesson)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "play.fill")
                                    Text("Try in SwiftPane")
                                }
                                .font(.caption.weight(.bold))
                            }
                            .buttonStyle(LiquidGlassCapsuleButtonStyle(tint: .accentColor.opacity(0.30), horizontalPadding: 14, height: 30))
                        }

                        Text(selectedLesson.title)
                            .font(.title3.weight(.bold))

                        Text(selectedLesson.summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        // Key Points
                        VStack(alignment: .leading, spacing: 6) {
                            Text("KEY CONCEPTS")
                                .font(.system(size: 10, weight: .heavy))
                                .tracking(0.8)
                                .foregroundStyle(.secondary)
                            ForEach(selectedLesson.keyPoints, id: \.self) { point in
                                HStack(alignment: .top, spacing: 7) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.top, 2)
                                    Text(point)
                                        .font(.caption)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.primary.opacity(0.04), in: .rect(cornerRadius: 12))

                        // What to Watch in Inspector
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "eye.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("WHAT TO WATCH IN THE INSPECTOR")
                                    .font(.system(size: 10, weight: .heavy))
                                    .tracking(0.8)
                                    .foregroundStyle(.orange)
                                Text(selectedLesson.whatToWatch)
                                    .font(.caption)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.09), in: .rect(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(Color.orange.opacity(0.25), lineWidth: 1)
                        )

                        // Runnable Code Preview
                        VStack(alignment: .leading, spacing: 6) {
                            Text("RUNNABLE EXAMPLE")
                                .font(.system(size: 10, weight: .heavy))
                                .tracking(0.8)
                                .foregroundStyle(.secondary)

                            ScrollView(.horizontal, showsIndicators: true) {
                                Text(selectedLesson.code)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(12)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(.primary.opacity(0.10), lineWidth: 1)
                            )
                        }
                    }
                    .padding(18)
                }
            }
        }
        .frame(width: 780, height: 560)
    }

    private func runLessonInEditor(_ lesson: LearningLesson) {
        let tpl = PlaygroundTemplate(
            id: "lesson-\(lesson.id)",
            title: lesson.title,
            subtitle: lesson.summary,
            tag: lesson.templateTag,
            icon: lesson.icon,
            mode: .script,
            code: lesson.code
        )
        store.createNotebook(from: tpl)
        store.showPreviewPane = true
        store.rightPaneTab = .runtimeInspector
        isPresented = false
    }
}
