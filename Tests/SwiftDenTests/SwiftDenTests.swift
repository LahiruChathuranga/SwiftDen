import Testing
import Foundation
import AppKit
@testable import SwiftDenCore

// MARK: - 1. Root View Detection & Execution Mode Tests

@Suite("View Struct Detection")
struct ViewStructDetectionTests {

    @Test("Prioritizes PlaygroundView over earlier helper structs")
    func prioritizesPlaygroundView() {
        let code = """
        import SwiftUI
        struct BadgeRow: View {
            let title: String
            var body: some View { Text(title) }
        }
        struct PlaygroundView: View {
            var body: some View { BadgeRow(title: "Hi") }
        }
        """
        #expect(PlaygroundNotebook.firstViewStructName(in: code) == "PlaygroundView")
    }

    @Test("Falls back to ContentView when PlaygroundView is absent")
    func fallsBackToContentView() {
        let code = """
        import SwiftUI
        struct HelperTile: View { var body: some View { EmptyView() } }
        struct ContentView: View { var body: some View { Text("Main") } }
        """
        #expect(PlaygroundNotebook.firstViewStructName(in: code) == "ContentView")
    }

    @Test("Prefers non-private View struct over private helper")
    func prefersNonPrivateView() {
        let code = """
        import SwiftUI
        private struct SecretHelper: View { var body: some View { EmptyView() } }
        struct CustomDashboard: View { var body: some View { Text("Dashboard") } }
        """
        #expect(PlaygroundNotebook.firstViewStructName(in: code) == "CustomDashboard")
    }

    @Test("Ignores View structs inside line and block comments")
    func ignoresCommentedViews() {
        let code = """
        import Foundation
        // struct CommentedView: View { var body: some View { Text("nope") } }
        /*
         struct BlockCommentView: View {
             var body: some View { Text("nope") }
         }
        */
        print("Pure script")
        """
        #expect(PlaygroundNotebook.firstViewStructName(in: code) == nil)
        let nb = PlaygroundNotebook(title: "Script", mode: .auto, code: code)
        #expect(nb.resolvesToSwiftUIPreview == false)
    }

    @Test("Explicit mode overrides auto-detection")
    func explicitModeOverrides() {
        let viewCode = "import SwiftUI\nstruct PlaygroundView: View { var body: some View { Text(\"Hi\") } }"
        let forcedScript = PlaygroundNotebook(title: "Forced Script", mode: .script, code: viewCode)
        #expect(forcedScript.resolvesToSwiftUIPreview == false)

        let scriptCode = "print(123)"
        let forcedPreview = PlaygroundNotebook(title: "Forced View", mode: .swiftUI, code: scriptCode)
        #expect(forcedPreview.resolvesToSwiftUIPreview == true)
    }
}

// MARK: - 2. Compiler Diagnostic Parser Tests

@Suite("Compiler Diagnostic Parser")
struct DiagnosticParserTests {

    @Test("Parses errors and warnings, ignores notes and unrelated files")
    func parsesMixedOutput() {
        let output = """
        /tmp/OtherFile.swift:5:1: error: should be ignored
        /tmp/GPPreview_123.swift:12:9: error: cannot find 'unknownVar' in scope
        /tmp/GPPreview_123.swift:12:9: note: did you mean 'knownVar'?
        /tmp/GPPreview_123.swift:18:5: warning: immutable value 'x' was never used
        """

        let diags = SwiftExecutionEngine.parseDiagnostics(
            from: output,
            sourceFilename: "GPPreview_123.swift",
            maxLine: 30
        )

        #expect(diags.count == 2)
        #expect(diags[0].line == 12)
        #expect(diags[0].column == 9)
        #expect(diags[0].severity == .error)
        #expect(diags[0].message == "cannot find 'unknownVar' in scope")

        #expect(diags[1].line == 18)
        #expect(diags[1].severity == .warning)
    }

    @Test("Clamps out-of-range bridge lines to user maxLine")
    func clampsLinesFromGeneratedBridge() {
        let output = "/tmp/GPPreview_abc.swift:42:17: error: cannot find 'PlaygroundView' in scope"
        let diags = SwiftExecutionEngine.parseDiagnostics(
            from: output,
            sourceFilename: "GPPreview_abc.swift",
            maxLine: 15
        )
        #expect(diags.count == 1)
        #expect(diags[0].line == 15)
    }
}

// MARK: - 3. WorkspaceStore CRUD, Filtering & Persistence Tests

@Suite("WorkspaceStore")
@MainActor
struct WorkspaceStoreTests {

    private func makeTempStorageURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenTests_\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("notebooks.json")
    }

    @Test("Seeds starter notebooks and persists edits across reload")
    func seedsAndPersists() throws {
        let url = makeTempStorageURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store1 = WorkspaceStore(storageURL: url, autoStart: false)
        #expect(store1.notebooks.count == PlaygroundNotebook.starterNotebooks.count)
        #expect(store1.currentNotebook != nil)

        store1.updateCurrentTitle("My Custom Experiment")
        store1.updateCurrentCode("print(\"persisted\")")
        store1.saveImmediately()

        let store2 = WorkspaceStore(storageURL: url, autoStart: false)
        #expect(store2.notebooks.first?.title == "My Custom Experiment")
        #expect(store2.notebooks.first?.code == "print(\"persisted\")")
    }

    @Test("Supports create, duplicate, pin sorting, search, tag filter, and safe delete")
    func crudAndFiltering() throws {
        let url = makeTempStorageURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = WorkspaceStore(storageURL: url, autoStart: false)
        let initialCount = store.notebooks.count

        store.createNewNotebook(isSwiftUI: false)
        #expect(store.notebooks.count == initialCount + 1)
        let created = try #require(store.currentNotebook)
        #expect(created.mode == .script)

        store.duplicateNotebook(created)
        #expect(store.notebooks.count == initialCount + 2)
        let dup = try #require(store.currentNotebook)
        #expect(dup.title == "\(created.title) Copy")

        // Pinning moves notebook to top of filteredNotebooks
        if !dup.isPinned {
            store.togglePin(dup)
        }
        #expect(store.filteredNotebooks.first?.id == dup.id)

        // Tag filtering
        store.selectedTagFilter = "Algorithms"
        #expect(store.filteredNotebooks.allSatisfy { $0.tag == "Algorithms" })
        store.selectedTagFilter = "All"

        // Search filtering
        store.searchQuery = "quicksort"
        #expect(store.filteredNotebooks.count == 1)
        store.searchQuery = ""

        // Delete down to 1 notebook — last notebook must be protected
        while store.notebooks.count > 1 {
            let nb = store.notebooks[0]
            store.deleteNotebook(nb)
        }
        #expect(store.notebooks.count == 1)
        store.deleteNotebook(store.notebooks[0])
        #expect(store.notebooks.count == 1)
    }
}

// MARK: - 4. Syntax Highlighter Tests

@Suite("SwiftSyntaxHighlighter")
@MainActor
struct SyntaxHighlighterTests {

    @Test("Highlights keywords, strings, multi-line strings, and comments cleanly")
    func highlightsAllTokenTypes() {
        let highlighter = SwiftSyntaxHighlighter()
        let sample = """
        // Comment line
        let title = "Hello"
        let json = \"\"\"
        {"key": "value"}
        \"\"\"
        struct Sample: View {}
        """
        let storage = NSTextStorage(string: sample)
        highlighter.highlight(storage: storage, fontSize: 13.5, isDark: true)

        let ns = sample as NSString
        let commentColor = storage.attribute(.foregroundColor, at: ns.range(of: "Comment").location, effectiveRange: nil) as? NSColor
        let keywordColor = storage.attribute(.foregroundColor, at: ns.range(of: "let").location, effectiveRange: nil) as? NSColor
        let stringColor = storage.attribute(.foregroundColor, at: ns.range(of: "Hello").location, effectiveRange: nil) as? NSColor
        let multilineColor = storage.attribute(.foregroundColor, at: ns.range(of: "value").location, effectiveRange: nil) as? NSColor
        let typeColor = storage.attribute(.foregroundColor, at: ns.range(of: "View").location, effectiveRange: nil) as? NSColor

        #expect(commentColor != nil)
        #expect(keywordColor != nil)
        #expect(stringColor != nil)
        #expect(multilineColor == stringColor)
        #expect(keywordColor != commentColor)
        #expect(typeColor != keywordColor)

        // Empty text must not crash
        let empty = NSTextStorage(string: "")
        highlighter.highlight(storage: empty, fontSize: 13.5, isDark: false)
        #expect(empty.length == 0)
    }
}

// MARK: - 5. Live SwiftExecutionEngine Integration Tests

@Suite("SwiftExecutionEngine Integration", .serialized)
@MainActor
struct SwiftExecutionEngineTests {

    @Test("Executes valid Swift script and captures stdout")
    func runsValidScript() async {
        let engine = SwiftExecutionEngine()
        var output = ""
        let result: (Int32, Int, [SwiftDiagnostic], [Int: InlineLineResult]) = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: "print(\"SWIFTDEN_OK_42\")",
                onOutput: { chunk in output += chunk },
                onComplete: { status, ms, diags, inline in
                    cont.resume(returning: (status, ms, diags, inline))
                }
            )
        }

        #expect(result.0 == 0)
        #expect(result.1 >= 0)
        #expect(result.2.isEmpty)
        #expect(output.contains("SWIFTDEN_OK_42"))
    }

    @Test("Reports structured diagnostic on invalid Swift script")
    func reportsScriptCompileError() async {
        let engine = SwiftExecutionEngine()
        let broken = """
        let a = 1
        let b = nonexistentSymbol + a
        print(b)
        """
        let result: (Int32, [SwiftDiagnostic]) = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: broken,
                onOutput: { _ in },
                onComplete: { status, _, diags, _ in
                    cont.resume(returning: (status, diags))
                }
            )
        }

        #expect(result.0 != 0)
        #expect(result.1.contains { $0.line == 2 && $0.severity == .error })
    }

    @Test("Rapid re-run cancels earlier slow script without clobbering second run")
    func cancelsPreviousRunCleanly() async {
        let engine = SwiftExecutionEngine()
        var firstCompleted = false
        var secondOutput = ""

        engine.runSwiftScript(
            code: "import Foundation\nThread.sleep(forTimeInterval: 3.0)\nprint(\"FIRST_SHOULD_NOT_WIN\")",
            onOutput: { _ in },
            onComplete: { _, _, _, _ in firstCompleted = true }
        )

        try? await Task.sleep(for: .milliseconds(80))

        let secondStatus: Int32 = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: "print(\"SECOND_WINS\")",
                onOutput: { chunk in secondOutput += chunk },
                onComplete: { status, _, _, _ in
                    cont.resume(returning: status)
                }
            )
        }

        #expect(secondStatus == 0)
        #expect(secondOutput.contains("SECOND_WINS"))
        #expect(firstCompleted == false)
    }

    @Test("Compiles and hot-loads a real SwiftUI View into an NSView")
    func compilesAndMountsSwiftUIView() async {
        let engine = SwiftExecutionEngine()
        let code = """
        import SwiftUI

        struct PlaygroundView: View {
            var body: some View {
                Text("Live Unit Test View")
                    .padding()
            }
        }
        """

        let result: (NSView?, [SwiftDiagnostic]) = await withCheckedContinuation { cont in
            engine.compileSwiftUIPreview(
                code: code,
                onLog: { _ in },
                onResult: { view, _, diags in
                    cont.resume(returning: (view, diags))
                }
            )
        }

        #expect(result.0 != nil)
        #expect(result.1.isEmpty)
    }

    @Test("Captures inline results on exact lines without leaking markers to stdout")
    func capturesInlineResultsEndToEnd() async {
        let engine = SwiftExecutionEngine()
        let code = """
        let base = 21
        var total = 0
        for i in 1...4 {
            let step = i * 2
            total += step
        }
        let finalValue = base + total
        print("CLEAN_OUT=\\(finalValue)")
        """

        var console = ""
        let outcome: (Int32, [Int: InlineLineResult]) = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: code,
                captureInlineResults: true,
                onOutput: { chunk in console += chunk },
                onComplete: { status, _, _, inline in
                    cont.resume(returning: (status, inline))
                }
            )
        }

        #expect(outcome.0 == 0)
        #expect(console.contains("CLEAN_OUT=41"))
        #expect(!console.contains(InlineResultsInstrumenter.markerPrefix))
        #expect(outcome.1[1]?.latestValue == "21")
        #expect(outcome.1[4]?.latestValue == "8")
        #expect(outcome.1[4]?.hitCount == 4)
        #expect(outcome.1[4]?.displayLabel == "8 (4×)")
        #expect(outcome.1[7]?.latestValue == "41")
    }

    @Test("Runtime inspector captures real Stack vs Heap addresses, ARC retain counts, CoW buffers, and Thread swimlanes")
    func runtimeInspectorCapturesMemoryAndThreads() async {
        let engine = SwiftExecutionEngine()
        let code = """
        import Foundation

        struct Point { var x: Int }
        final class Box { var v: Int; init(_ v: Int) { self.v = v } }

        let pt = Point(x: 7)
        let boxA = Box(1)
        let boxB = boxA

        let arr1 = [1, 2, 3]
        var arr2 = arr1
        var arr3 = arr1
        arr3.append(4)
        inspect("arr3", arr3)

        await span("Async Work") {
            try? await Task.sleep(for: .milliseconds(35))
        }
        print("INSPECT_DONE")
        """

        var console = ""
        var capturedInspection: RuntimeInspectionSnapshot = .empty
        let exitCode: Int32 = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: code,
                captureInlineResults: true,
                onOutput: { chunk in console += chunk },
                onInspection: { snapshot in capturedInspection = snapshot },
                onComplete: { status, _, _, _ in
                    cont.resume(returning: status)
                }
            )
        }

        #expect(exitCode == 0)
        #expect(console.contains("INSPECT_DONE"))
        #expect(!console.contains(InlineResultsInstrumenter.memoryMarkerPrefix))
        #expect(!console.contains(InlineResultsInstrumenter.eventMarkerPrefix))

        let vars = capturedInspection.latestVariables
        let ptVar = vars.first { $0.name == "pt" }
        let boxAVar = vars.first { $0.name == "boxA" }
        let boxBVar = vars.first { $0.name == "boxB" }
        let arr1Var = vars.first { $0.name == "arr1" }
        let arr2Var = vars.first { $0.name == "arr2" }
        let arr3Var = vars.first { $0.name == "arr3" }

        // Stack value type
        #expect(ptVar?.storage == .stackValue)
        #expect(ptVar?.heapAddress == nil)

        // Reference type: boxA & boxB share the exact same heap address, RC rises to 2
        #expect(boxAVar?.storage == .heapReference)
        #expect(boxBVar?.storage == .heapReference)
        #expect(boxAVar?.heapAddress != nil)
        #expect(boxAVar?.heapAddress == boxBVar?.heapAddress)
        #expect((boxBVar?.retainCount ?? 0) >= 2)

        // Copy-on-Write: arr1 & arr2 share a buffer, arr3 splits after append()
        #expect(arr1Var?.storage == .cowBuffer)
        #expect(arr1Var?.heapAddress != nil)
        #expect(arr1Var?.heapAddress == arr2Var?.heapAddress)
        #expect(arr3Var?.heapAddress != nil)
        #expect(arr3Var?.heapAddress != arr1Var?.heapAddress)

        // Concurrency span recorded
        #expect(capturedInspection.events.contains { $0.kind == .spanEnd && $0.label == "Async Work" })
    }

    @Test("Runtime inspector detects Person <-> Apartment retain cycle leak and confirms deinit when fixed with weak")
    func runtimeInspectorDetectsRetainCycleAndWeakFix() async {
        let engine = SwiftExecutionEngine()

        let leakingCode = """
        import Foundation

        class Person {
            let name: String
            var apartment: Apartment?
            init(name: String) { self.name = name }
            deinit { print("\\(name) deinitialized") }
        }

        class Apartment {
            let unit: String
            var tenant: Person?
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

        var leakSnapshot: RuntimeInspectionSnapshot = .empty
        let leakStatus: Int32 = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: leakingCode,
                captureInlineResults: true,
                onOutput: { _ in },
                onInspection: { snap in leakSnapshot = snap },
                onComplete: { status, _, _, _ in cont.resume(returning: status) }
            )
        }

        #expect(leakStatus == 0)
        #expect(leakSnapshot.leaks.count == 2)
        #expect(leakSnapshot.leaks.allSatisfy { $0.cycleDescription != nil })
        #expect(leakSnapshot.heapGroups.allSatisfy { $0.lifecycle == .leakedCycle })

        let fixedCode = leakingCode.replacingOccurrences(of: "var tenant: Person?", with: "weak var tenant: Person?")
        var fixedSnapshot: RuntimeInspectionSnapshot = .empty
        var fixedConsole = ""
        let fixedStatus: Int32 = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: fixedCode,
                captureInlineResults: true,
                onOutput: { chunk in fixedConsole += chunk },
                onInspection: { snap in fixedSnapshot = snap },
                onComplete: { status, _, _, _ in cont.resume(returning: status) }
            )
        }

        #expect(fixedStatus == 0)
        #expect(fixedConsole.contains("John deinitialized"))
        #expect(fixedConsole.contains("Apartment 4A deinitialized"))
        #expect(fixedSnapshot.leaks.isEmpty)
        #expect(fixedSnapshot.deallocatedAddresses.count == 2)
        #expect(fixedSnapshot.heapGroups.allSatisfy { $0.lifecycle == .deallocated })
    }

    @Test("Root-scope weak reference does not false-positive as a retain cycle")
    func rootScopeWeakReferenceDoesNotFalsePositive() async {
        let engine = SwiftExecutionEngine()
        let code = """
        import Foundation

        class Owner { var pet: Pet? }
        class Pet { weak var owner: Owner? }

        let owner = Owner()
        let pet = Pet()
        owner.pet = pet
        pet.owner = owner
        print("ROOT_WEAK_OK")
        """

        var snap: RuntimeInspectionSnapshot = .empty
        let status: Int32 = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: code,
                captureInlineResults: true,
                onOutput: { _ in },
                onInspection: { snap = $0 },
                onComplete: { st, _, _, _ in cont.resume(returning: st) }
            )
        }

        #expect(status == 0)
        #expect(snap.leaks.isEmpty)
    }

    @Test("All built-in templates and starter notebooks compile and run cleanly")
    func allTemplatesAndStartersCompileAndRun() async {
        let engine = SwiftExecutionEngine()

        // 1. Typecheck every SwiftUI template & starter view
        let swiftUISources: [(String, String)] =
            PlaygroundTemplate.all.filter { $0.mode != .script }.map { ($0.title, $0.code) } +
            PlaygroundNotebook.starterNotebooks.filter { $0.resolvesToSwiftUIPreview }.map { ($0.title, $0.code) }

        for (title, code) in swiftUISources {
            let diags: [SwiftDiagnostic] = await withCheckedContinuation { cont in
                engine.typecheck(code: code, isSwiftUI: true) { cont.resume(returning: $0) }
            }
            let errors = diags.filter { $0.severity == .error }
            #expect(errors.isEmpty, "SwiftUI template '\(title)' failed typecheck: \(errors.map(\.message))")
        }

        // 2. Execute every Script template, starter script, and in-app learning lesson
        let scriptSources: [(String, String)] =
            PlaygroundTemplate.all.filter { $0.mode == .script }.map { ($0.title, $0.code) } +
            PlaygroundNotebook.starterNotebooks.filter { !$0.resolvesToSwiftUIPreview }.map { ($0.title, $0.code) } +
            LearningLesson.all.map { ("Lesson: \($0.title)", $0.code) }

        for (title, code) in scriptSources {
            let status: Int32 = await withCheckedContinuation { cont in
                engine.runSwiftScript(
                    code: code,
                    captureInlineResults: true,
                    onOutput: { _ in },
                    onComplete: { st, _, _, _ in cont.resume(returning: st) }
                )
            }
            #expect(status == 0, "Script template '\(title)' exited with status \(status)")
        }
    }

    @Test("Live typecheck detects errors before running and clears when fixed")
    func liveTypecheckDetectsErrorsBeforeRunning() async {
        let engine = SwiftExecutionEngine()

        let brokenCode = """
        import Foundation
        let count: Int = "not a number"
        print(count)
        """
        let errorDiags: [SwiftDiagnostic] = await withCheckedContinuation { cont in
            engine.typecheck(code: brokenCode, isSwiftUI: false) { diags in
                cont.resume(returning: diags)
            }
        }
        #expect(errorDiags.contains { $0.severity == .error && $0.line == 2 })

        let fixedCode = """
        import Foundation
        let count: Int = 42
        print(count)
        """
        let cleanDiags: [SwiftDiagnostic] = await withCheckedContinuation { cont in
            engine.typecheck(code: fixedCode, isSwiftUI: false) { diags in
                cont.resume(returning: diags)
            }
        }
        #expect(cleanDiags.isEmpty)
    }

    @Test("Resolves and executes a real local Swift Package dependency directive")
    func executesScriptWithLocalSwiftPackageDependency() async throws {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenPkgTest_\(UUID().uuidString)", isDirectory: true)
        let pkgDir = tmpRoot.appendingPathComponent("DemoMath", isDirectory: true)
        let srcDir = pkgDir.appendingPathComponent("Sources/DemoMath", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let manifest = """
        // swift-tools-version: 6.0
        import PackageDescription
        let package = Package(
            name: "DemoMath",
            platforms: [.macOS("26.0")],
            products: [.library(name: "DemoMath", targets: ["DemoMath"])],
            targets: [.target(name: "DemoMath")]
        )
        """
        try manifest.write(to: pkgDir.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try "public func triple(_ n: Int) -> Int { n * 3 }\n"
            .write(to: srcDir.appendingPathComponent("DemoMath.swift"), atomically: true, encoding: .utf8)

        let engine = SwiftExecutionEngine(cacheRootURL: tmpRoot.appendingPathComponent("Cache"))
        let script = """
        // package: \(pkgDir.path)
        import DemoMath
        let computed = triple(14)
        print("PKG_TRIPLE=\\(computed)")
        """

        var console = ""
        let outcome: (Int32, [Int: InlineLineResult]) = await withCheckedContinuation { cont in
            engine.runSwiftScript(
                code: script,
                captureInlineResults: true,
                onOutput: { chunk in console += chunk },
                onComplete: { status, _, _, inline in
                    cont.resume(returning: (status, inline))
                }
            )
        }

        #expect(outcome.0 == 0)
        #expect(console.contains("PKG_TRIPLE=42"))
        #expect(outcome.1[3]?.latestValue == "42")
    }
}

// MARK: - 6. Inline Results Instrumenter Unit Tests

@Suite("InlineResultsInstrumenter")
struct InlineResultsInstrumenterTests {

    @Test("Preserves 1:1 line numbers and skips comments, multiline strings, and control-flow bindings")
    func preservesLinesAndSkipsUnsafeLines() {
        let source = """
        // let commented = 1
        let value = 10
        if let opt = Optional(5) {
            print(opt)
        }
        let multi = \"\"\"
        let inside = 99
        \"\"\"
        """
        let instrumented = InlineResultsInstrumenter.instrument(source: source)
        let lines = instrumented.components(separatedBy: "\n")

        #expect(lines[0] == "// let commented = 1")
        #expect(lines[1].contains("__gpEmit(2, \"value\", value)"))
        #expect(!lines[2].contains("__gpEmit"))
        #expect(!lines[6].contains("__gpEmit"))
    }

    @Test("Extracts markers and tracks multi-hit counts")
    func extractsResultsAndHitCounts() {
        let raw = """
        Hello
        __GP_RES__|2|10
        __GP_RES__|4|2
        __GP_RES__|4|4
        __GP_RES__|4|6
        World
        """
        let (clean, results) = InlineResultsInstrumenter.extractResults(from: raw)
        #expect(clean == "Hello\nWorld")
        #expect(results[2] == InlineLineResult(line: 2, latestValue: "10", hitCount: 1))
        #expect(results[4] == InlineLineResult(line: 4, latestValue: "6", hitCount: 3))
        #expect(results[4]?.displayLabel == "6 (3×)")
    }
}

// MARK: - 7. Package Dependency Resolver Unit Tests

@Suite("PackageDependencyResolver")
struct PackageDependencyResolverTests {

    @Test("Parses local, remote, and explicit product directives")
    func parsesDirectives() {
        let source = """
        // package: /tmp/MyLocalLib
        // package: https://github.com/apple/swift-algorithms.git @ 1.2.0 product: Algorithms
        import Algorithms
        """
        let directives = PackageDependencyResolver.parseDirectives(from: source)
        #expect(directives.count == 2)
        #expect(directives[0].packageName == "MyLocalLib")
        #expect(directives[0].productName == "MyLocalLib")
        #expect(directives[1].packageName == "swift-algorithms")
        #expect(directives[1].productName == "Algorithms")

        let manifest = PackageDependencyResolver.generateManifest(for: directives)
        #expect(manifest.contains(".package(path: \"/tmp/MyLocalLib\")"))
        #expect(manifest.contains(".package(url: \"https://github.com/apple/swift-algorithms.git\", from: \"1.2.0\")"))
        #expect(manifest.contains(".product(name: \"Algorithms\", package: \"swift-algorithms\")"))
    }
}

// MARK: - 8. Swift Code Formatter & Editor Capabilities Tests

@Suite("SwiftCodeFormatter & Editor Capabilities")
@MainActor
struct FormatterAndEditorTests {

    @Test("Formats unindented Swift code via xcrun swift format")
    func formatsSwiftSource() async throws {
        let messy = "struct   Foo{let   x:Int=1\nfunc bar()->Int{return x+1}}"
        let formatted = try await SwiftCodeFormatter.format(messy)
        #expect(formatted.contains("struct Foo"))
        #expect(formatted.contains("return x + 1"))
    }

    @Test("WorkspaceStore.formatCurrentCode updates active notebook")
    func storeFormatsCurrentNotebook() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenFmt_\(UUID().uuidString)/notebooks.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = WorkspaceStore(storageURL: url, autoStart: false)
        store.updateCurrentCode("let   a=1+2")
        await store.formatCurrentCode()
        #expect(store.currentNotebook?.code.contains("let a = 1 + 2") == true)
    }

    @Test("Editor enables native Find bar and toggles inline results margin")
    func editorEnablesFindBarAndResultsMargin() {
        final class DummyDelegate: NSObject, NSTextViewDelegate {}
        let delegate = DummyDelegate()
        let editor = EditorContainerNSView(initialText: "let x = 42", fontSize: 13.5, isDark: true, delegate: delegate)

        #expect(editor.textView.usesFindBar == true)
        #expect(editor.textView.isIncrementalSearchingEnabled == true)
        #expect(editor.resultsMarginView.results.isEmpty)

        editor.updateInlineResults([1: InlineLineResult(line: 1, latestValue: "42", hitCount: 1)], visible: true)
        #expect(editor.resultsMarginView.results[1]?.latestValue == "42")
    }

    @Test("Editor forwards diagnostics to inline text view and gutter")
    func editorForwardsInlineDiagnostics() {
        final class DummyDelegate: NSObject, NSTextViewDelegate {}
        let delegate = DummyDelegate()
        let editor = EditorContainerNSView(
            initialText: "let x: Int = \"oops\"\nprint(x)",
            fontSize: 13.5,
            isDark: true,
            delegate: delegate
        )
        editor.frame = NSRect(x: 0, y: 0, width: 640, height: 320)
        editor.layoutSubtreeIfNeeded()

        let diags = [
            SwiftDiagnostic(line: 1, column: 14, severity: .error, message: "cannot convert value of type 'String' to specified type 'Int'"),
            SwiftDiagnostic(line: 2, column: 1, severity: .warning, message: "result of call is unused")
        ]
        editor.updateDiagnostics(diags)

        #expect(editor.gutterView.diagnostics.count == 2)
        #expect(editor.textView.diagnostics.count == 2)
        #expect(editor.textView.diagnostics.first?.severity == .error)
    }

    @Test("WorkspaceStore caps console output to bound memory usage")
    func workspaceStoreCapsConsoleMemory() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenMem_\(UUID().uuidString)/notebooks.json")
        defer { try? FileManager.default.removeItem(at: tmp.deletingLastPathComponent()) }

        let store = WorkspaceStore(storageURL: tmp, autoStart: false)
        let hugeChunk = String(repeating: "A", count: WorkspaceStore.maxConsoleCharacters + 25_000)
        store.appendConsoleOutput(hugeChunk, immediate: true)

        #expect(store.consoleOutput.count <= WorkspaceStore.maxConsoleCharacters)
        #expect(store.consoleOutput.contains("trimmed to conserve memory"))
    }

    @Test("Switching to script clears livePreviewNSView and deleting active notebook stops running state")
    func workspaceStoreLifecycleCleanup() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenLifecycle_\(UUID().uuidString)/notebooks.json")
        defer { try? FileManager.default.removeItem(at: tmp.deletingLastPathComponent()) }

        let store = WorkspaceStore(storageURL: tmp, autoStart: false)
        store.livePreviewNSView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))

        // Creating a script notebook clears the old SwiftUI preview view
        store.createNewNotebook(isSwiftUI: false)
        #expect(store.livePreviewNSView == nil)

        // Switching from a SwiftUI notebook back to a script notebook also clears livePreviewNSView
        let scriptNB = store.currentNotebook!
        store.createNewNotebook(isSwiftUI: true)
        store.livePreviewNSView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        store.selectNotebook(scriptNB)
        #expect(store.livePreviewNSView == nil)

        // Deleting a running notebook resets isRunning cleanly
        store.isRunning = true
        store.deleteNotebook(scriptNB)
        #expect(store.isRunning == false)
    }

    @Test("Editor toggles single and multi-line comments cleanly")
    func editorTogglesComments() {
        final class DummyDelegate: NSObject, NSTextViewDelegate {}
        let delegate = DummyDelegate()
        let editor = EditorContainerNSView(
            initialText: "let a = 1\n    let b = 2\nprint(a + b)",
            fontSize: 13.5,
            isDark: true,
            delegate: delegate
        )

        // Select first two lines and toggle comments on
        editor.textView.setSelectedRange(NSRange(location: 0, length: 16))
        editor.textView.toggleCommentSelection()
        #expect(editor.textView.string.hasPrefix("// let a = 1\n    // let b = 2\n"))

        // Toggle comments back off
        editor.textView.toggleCommentSelection()
        #expect(editor.textView.string == "let a = 1\n    let b = 2\nprint(a + b)")
    }

    @Test("Editor line-editing shortcuts: duplicate, move, delete, indent/outdent, insert above/below, select line")
    func editorLineEditingShortcuts() {
        final class DummyDelegate: NSObject, NSTextViewDelegate {}
        let delegate = DummyDelegate()
        let editor = EditorContainerNSView(
            initialText: "let first = 1\nlet second = 2\nlet third = 3",
            fontSize: 13.5,
            isDark: true,
            delegate: delegate
        )
        let tv = editor.textView

        // 1. Duplicate current line (caret on line 1)
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        tv.performEditorAction(.duplicateLine)
        #expect(tv.string == "let first = 1\nlet first = 1\nlet second = 2\nlet third = 3")

        // 2. Delete duplicated line (⇧⌘K)
        tv.performEditorAction(.deleteLine)
        #expect(tv.string == "let first = 1\nlet second = 2\nlet third = 3")

        // 3. Duplicate inline partial selection ("first")
        tv.setSelectedRange(NSRange(location: 4, length: 5))
        tv.performEditorAction(.duplicateLine)
        #expect(tv.string == "let firstfirst = 1\nlet second = 2\nlet third = 3")

        // Reset to clean 3-line buffer
        tv.string = "alpha\nbeta\ngamma"

        // 4. Move line down (line 1 -> line 2) and back up
        tv.setSelectedRange(NSRange(location: 2, length: 0))
        tv.performEditorAction(.moveLineDown)
        #expect(tv.string == "beta\nalpha\ngamma")
        tv.performEditorAction(.moveLineUp)
        #expect(tv.string == "alpha\nbeta\ngamma")

        // 5. Move last line up (handles missing trailing newline cleanly)
        tv.setSelectedRange(NSRange(location: 12, length: 0))
        tv.performEditorAction(.moveLineUp)
        #expect(tv.string == "alpha\ngamma\nbeta")

        // 6. Indent & outdent multi-line selection
        tv.string = "line1\nline2\nline3"
        tv.setSelectedRange(NSRange(location: 0, length: 11)) // "line1\nline2"
        tv.performEditorAction(.indentLines)
        #expect(tv.string == "    line1\n    line2\nline3")
        tv.performEditorAction(.outdentLines)
        #expect(tv.string == "line1\nline2\nline3")

        // 7. Insert line below (auto-indents after `{`) and insert line above
        tv.string = "    func run() {\n    }"
        tv.setSelectedRange(NSRange(location: 6, length: 0)) // mid-line on line 1
        tv.performEditorAction(.insertLineBelow)
        #expect(tv.string == "    func run() {\n        \n    }")

        tv.setSelectedRange(NSRange(location: 6, length: 0))
        tv.performEditorAction(.insertLineAbove)
        #expect(tv.string == "    \n    func run() {\n        \n    }")

        // 8. Select line & extend to next line on repeated ⌘L
        tv.string = "one\ntwo\nthree"
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        tv.performEditorAction(.selectLine)
        #expect(tv.selectedRange() == NSRange(location: 0, length: 4)) // "one\n"
        tv.performEditorAction(.selectLine)
        #expect(tv.selectedRange() == NSRange(location: 0, length: 8)) // "one\ntwo\n"

        // 9. Delete last line removes preceding newline cleanly
        tv.setSelectedRange(NSRange(location: 10, length: 0))
        tv.performEditorAction(.deleteLine)
        #expect(tv.string == "one\ntwo")
    }

    @Test("Editor multi-cursor: add next occurrence, cursor above/below, multi-insert, and multi-delete")
    func editorMultiCursorEditing() {
        final class DummyDelegate: NSObject, NSTextViewDelegate {}
        let delegate = DummyDelegate()
        let editor = EditorContainerNSView(
            initialText: "let score = 10\nprint(score)\nlet next = score + 1",
            fontSize: 13.5,
            isDark: true,
            delegate: delegate
        )
        let tv = editor.textView

        // 1. Caret inside "score" -> first ⌥⌘E selects word, next two ⌥⌘E add both other occurrences
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        tv.performEditorAction(.addNextOccurrence)
        #expect(tv.activeCursorRanges.count == 1)
        #expect((tv.string as NSString).substring(with: tv.selectedRange()) == "score")

        tv.performEditorAction(.addNextOccurrence)
        tv.performEditorAction(.addNextOccurrence)
        #expect(tv.activeCursorRanges.count == 3)

        // 2. Typing replaces all 3 occurrences simultaneously
        tv.insertText("points", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(tv.string == "let points = 10\nprint(points)\nlet next = points + 1")
        #expect(tv.activeCursorRanges.count == 3)

        // 3. Backspace deletes one char at every cursor simultaneously
        tv.deleteBackward(nil)
        #expect(tv.string == "let point = 10\nprint(point)\nlet next = point + 1")

        // 4. Add cursor below across lines and type prefix simultaneously
        tv.clearMultiCursors()
        tv.string = "alpha\nbeta\ngamma"
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.performEditorAction(.addCursorBelow)
        tv.performEditorAction(.addCursorBelow)
        #expect(tv.activeCursorRanges.count == 3)
        tv.insertText("- ", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(tv.string == "- alpha\n- beta\n- gamma")

        // 5. Wrap-around starting on occurrence #3 of 4 still reaches all 4 occurrences (including #2)
        tv.clearMultiCursors()
        tv.string = "foo 1\nfoo 2\nfoo 3\nfoo 4"
        tv.setSelectedRange(NSRange(location: 13, length: 0)) // inside "foo" on line 3
        tv.performEditorAction(.addNextOccurrence) // selects #3
        tv.performEditorAction(.addNextOccurrence) // adds #4
        tv.performEditorAction(.addNextOccurrence) // wraps to #1
        tv.performEditorAction(.addNextOccurrence) // reaches #2
        #expect(tv.activeCursorRanges.count == 4)
        tv.insertText("bar", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(tv.string == "bar 1\nbar 2\nbar 3\nbar 4")

        // 6. Adjacent cursors collapsing onto the same offset merge cleanly without double-inserting
        tv.clearMultiCursors()
        tv.string = "ab"
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        tv.toggleMultiCursor(at: 2)
        #expect(tv.activeCursorRanges.count == 2)
        tv.deleteBackward(nil) // deletes 'a' and 'b' -> both cursors collapse to offset 0
        #expect(tv.string == "")
        #expect(tv.activeCursorRanges.count == 1)
        tv.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(tv.string == "X")
    }

    @Test("Templates create notebooks and UpdateChecker compares semantic versions")
    func templatesAndVersionComparison() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenTpl_\(UUID().uuidString)/notebooks.json")
        defer { try? FileManager.default.removeItem(at: tmp.deletingLastPathComponent()) }

        let store = WorkspaceStore(storageURL: tmp, autoStart: false)
        let template = PlaygroundTemplate.all.first!
        store.createNotebook(from: template)
        #expect(store.currentNotebook?.title == template.title)
        #expect(store.currentNotebook?.code == template.code)

        #expect(UpdateCheckerService.isNewerVersion("v1.2.0", than: "1.1.0") == true)
        #expect(UpdateCheckerService.isNewerVersion("1.1.0", than: "1.1.0") == false)
        #expect(UpdateCheckerService.isNewerVersion("1.0.9", than: "1.1.0") == false)
        #expect(UpdateCheckerService.isNewerVersion("2.0.0", than: "1.9.9") == true)
    }

    @Test("Live preview PNG exporter renders valid Retina PNG data")
    func livePreviewPNGExporterProducesValidPNG() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenPNG_\(UUID().uuidString)/notebooks.json")
        defer { try? FileManager.default.removeItem(at: tmp.deletingLastPathComponent()) }

        let store = WorkspaceStore(storageURL: tmp, autoStart: false)
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 80))
        store.livePreviewNSView = host

        let png = store.renderLivePreviewPNGData(scale: 2.0)
        #expect(png != nil)
        // Verify standard PNG magic bytes: 89 50 4E 47
        #expect(png?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    }

    @Test("PackageDependencyResolver handles SSH git@ URLs with @ version cleanly")
    func packageResolverHandlesSSHGitURLs() {
        let source = "// package: git@github.com:apple/swift-algorithms.git @ 1.2.0 product: Algorithms"
        let directives = PackageDependencyResolver.parseDirectives(from: source)
        #expect(directives.count == 1)
        #expect(directives[0].source == .remoteURL(url: "git@github.com:apple/swift-algorithms.git", version: "1.2.0"))
        #expect(directives[0].productName == "Algorithms")
    }

    @Test("Security: PackageDependencyResolver blocks manifest injection and plaintext HTTP, UpdateChecker validates GitHub HTTPS URLs")
    func securityHardeningChecks() {
        // 1. Plaintext HTTP and quote-escape injection payloads are rejected
        let malicious = """
        // package: http://insecure.example.com/pkg.git @ 1.0.0
        // package: https://github.com/evil/repo.git") + system("id") // @ 1.0.0
        // package: /tmp/local") + evil()
        // package: https://github.com/apple/swift-algorithms.git @ 1.2.0 product: Bad"Name
        // package: https://github.com/apple/swift-algorithms.git @ 1.2.0 product: Algorithms
        """
        let directives = PackageDependencyResolver.parseDirectives(from: malicious)
        #expect(directives.count == 1)
        #expect(directives[0].productName == "Algorithms")

        // 2. Direct manifest generation still escapes quotes/backslashes if constructed programmatically
        let crafted = PackageDependencyDirective(
            source: .localPath("/tmp/a\"b\\c"),
            explicitProductName: "Prod\"X"
        )
        let manifest = PackageDependencyResolver.generateManifest(for: [crafted])
        #expect(manifest.contains(#"/tmp/a\"b\\c"#))
        #expect(manifest.contains(#"Prod\"X"#))

        // 3. UpdateCheckerService only trusts HTTPS URLs under LahiruChathuranga/SwiftDen on github.com
        #expect(UpdateCheckerService.isTrustedReleaseURL(URL(string: "https://github.com/LahiruChathuranga/SwiftDen/releases/tag/v1.6.3")!) == true)
        #expect(UpdateCheckerService.isTrustedReleaseURL(URL(string: "http://github.com/LahiruChathuranga/SwiftDen/releases/tag/v1.6.3")!) == false)
        #expect(UpdateCheckerService.isTrustedReleaseURL(URL(string: "https://evil.example.com/LahiruChathuranga/SwiftDen/releases")!) == false)
        #expect(UpdateCheckerService.isTrustedReleaseURL(URL(string: "https://github.com/otheruser/otherrepo/releases/tag/v1.0.0")!) == false)
        #expect(UpdateCheckerService.isTrustedReleaseURL(URL(string: "file:///Applications/Calculator.app")!) == false)
    }

    @Test("All EditorColorThemes produce distinct syntax palettes and apply cleanly to editor")
    func allEditorColorThemesApplyCleanly() {
        let highlighter = SwiftSyntaxHighlighter()
        let storage = NSTextStorage(string: "import SwiftUI\nlet count = 42 // comment")

        for theme in EditorColorTheme.allCases {
            let darkPalette = theme.palette(forSystemDark: true)
            let lightPalette = theme.palette(forSystemDark: false)
            #expect(darkPalette.keyword != darkPalette.comment)
            #expect(lightPalette.keyword != lightPalette.comment)

            highlighter.highlight(storage: storage, fontSize: 13.5, isDark: true, theme: theme)
            let kwColor = storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            #expect(kwColor == darkPalette.keyword)
        }

        // Dedicated dark/light themes keep their intended canvas polarity
        #expect(EditorColorTheme.xcodeCivic.palette(forSystemDark: false).isDarkCanvas == true)
        #expect(EditorColorTheme.dracula.palette(forSystemDark: false).isDarkCanvas == true)
        #expect(EditorColorTheme.xcodeSunset.palette(forSystemDark: true).isDarkCanvas == false)
        #expect(EditorColorTheme.xcodePresentation.palette(forSystemDark: true).isDarkCanvas == false)
        // Adaptive themes follow system polarity
        #expect(EditorColorTheme.solarized.palette(forSystemDark: true).isDarkCanvas == true)
        #expect(EditorColorTheme.solarized.palette(forSystemDark: false).isDarkCanvas == false)
    }

    @Test("SourceKitLSPService returns real Swift standard library completions")
    func sourceKitLSPReturnsSwiftCompletions() async {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenLSPTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let lsp = SourceKitLSPService(workspaceRoot: tmpRoot)
        let code = """
        import Foundation
        let greeting = "Hello SwiftDen"
        greeting.
        """

        let items = await lsp.completions(for: code, line: 2, character: 9, prefix: "low", maxResults: 20)
        await lsp.shutdown()

        #expect(!items.isEmpty)
        #expect(items.contains { $0.label.lowercased().hasPrefix("lowercased") })
    }

    @Test("SourceKitLSPService returns real Quick-Help hover declaration and docs")
    func sourceKitLSPReturnsHoverQuickHelp() async {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenLSPHoverTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let lsp = SourceKitLSPService(workspaceRoot: tmpRoot)
        let code = """
        import Foundation
        let greeting = "Hello SwiftDen"
        let lower = greeting.lowercased()
        """

        // Character 13 on line 2 is inside `greeting` (or 24 is inside `lowercased`)
        let info = await lsp.hover(for: code, line: 2, character: 24)
        await lsp.shutdown()

        #expect(info != nil)
        #expect(info?.declaration.contains("lowercased") == true || info?.rawMarkdown.contains("lowercased") == true)
    }
}

// MARK: - 9. Live Preview Stdout Capture Tests

@Suite("StdoutCaptureService", .serialized)
@MainActor
struct StdoutCaptureTests {

    @Test("Captures in-process print() output and restores stdout cleanly")
    func capturesPrintOutput() async {
        let service = StdoutCaptureService()
        var captured = ""

        service.start { chunk in
            captured += chunk
        }

        Swift.print("SWIFTDEN_LIVE_STDOUT_777")
        try? await Task.sleep(for: .milliseconds(120))
        service.stop()

        #expect(captured.contains("SWIFTDEN_LIVE_STDOUT_777"))
    }
}

// MARK: - 10. Legacy Migration & Shutdown Tests

@Suite("Legacy Migration & App Shutdown")
@MainActor
struct LegacyMigrationAndShutdownTests {

    @Test("Migrates legacy SwiftPane notebooks only when SwiftDen file does not exist")
    func migratesLegacyNotebooksWithoutOverwriting() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenMigration_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let legacyURL = tmpDir.appendingPathComponent("SwiftPane/notebooks_v1.json")
        let currentURL = tmpDir.appendingPathComponent("SwiftDen/notebooks_v1.json")
        try FileManager.default.createDirectory(at: legacyURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let legacyPayload = Data("{\"migrated\":true}".utf8)
        try legacyPayload.write(to: legacyURL)

        // First launch copies legacy file
        let didMigrate = WorkspaceStore.migrateLegacyNotebooksIfNeeded(from: legacyURL, to: currentURL)
        #expect(didMigrate == true)
        #expect((try? Data(contentsOf: currentURL)) == legacyPayload)

        // Subsequent launch does not overwrite existing SwiftDen notebooks
        let updatedPayload = Data("{\"migrated\":false,\"newer\":true}".utf8)
        try updatedPayload.write(to: currentURL)
        let didOverwrite = WorkspaceStore.migrateLegacyNotebooksIfNeeded(from: legacyURL, to: currentURL)
        #expect(didOverwrite == false)
        #expect((try? Data(contentsOf: currentURL)) == updatedPayload)
    }

    @Test("shutdownForAppTermination stops execution and flushes notebooks synchronously")
    func shutdownForAppTerminationFlushesAndStops() {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDenShutdown_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let storageURL = tmpDir.appendingPathComponent("notebooks_v1.json")
        let store = WorkspaceStore(storageURL: storageURL, autoStart: false)
        store.createNewNotebook(isSwiftUI: false)
        store.shutdownForAppTermination()

        #expect(store.isRunning == false)
        #expect(FileManager.default.fileExists(atPath: storageURL.path))
    }

    @Test("UTF8StreamDecoder preserves multi-byte UTF-8 characters split across pipe chunks")
    func utf8StreamDecoderPreservesSplitSequences() {
        let decoder = UTF8StreamDecoder()
        let full = "Hello → SwiftDen 🚀✓"
        let bytes = Array(full.utf8)

        var output = ""
        // Feed 1 byte at a time to force every multi-byte sequence to split across reads
        for byte in bytes {
            output += decoder.decode(Data([byte]))
        }
        output += decoder.flush()

        #expect(output == full)
    }

    @Test("UpdateCheckerService rejects path-traversal segments in GitHub release URLs")
    func updateCheckerRejectsPathTraversal() {
        let traversal = URL(string: "https://github.com/LahiruChathuranga/SwiftDen/../../attacker/repo/releases")!
        #expect(UpdateCheckerService.isTrustedReleaseURL(traversal) == false)
    }

    @Test("Isolated SwiftDenPreviewProbe catches fatalError in SwiftUI View without crashing host process")
    func previewProbeIsolatesCrashingSwiftUIView() async {
        // Ensure the probe binary is located next to the build products
        #expect(SwiftExecutionEngine.locatePreviewProbeBinary() != nil)

        let engine = SwiftExecutionEngine()
        let crashingCode = """
        import SwiftUI

        struct PlaygroundView: View {
            var body: some View {
                let items: [Int] = []
                let _ = items[99] // intentional runtime bounds trap
                return Text("Should never render")
            }
        }
        """

        let (view, log) = await withCheckedContinuation { (continuation: CheckedContinuation<(NSView?, String), Never>) in
            var capturedLog = ""
            engine.compileSwiftUIPreview(
                code: crashingCode,
                onLog: { chunk in
                    capturedLog += chunk
                },
                onResult: { view, _, _ in
                    continuation.resume(returning: (view, capturedLog))
                }
            )
        }

        #expect(view == nil)
        #expect(log.contains("Preview crashed safely in isolated probe"))
    }
}
