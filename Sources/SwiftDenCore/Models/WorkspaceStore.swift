import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

public enum PreviewAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case matchIDE = "Match IDE"
    case light = "Light"
    case dark = "Dark"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .matchIDE: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
}

public enum RightPaneTab: String, CaseIterable, Identifiable, Sendable {
    case livePreview = "Preview"
    case runtimeInspector = "Inspector"

    public var id: String { rawValue }
}

@MainActor
@Observable
public final class WorkspaceStore {
    public var notebooks: [PlaygroundNotebook] = []
    public var selectedNotebookID: UUID?

    // UI Chrome & Studio State
    public var showSidebar: Bool = true
    public var showPreviewPane: Bool = true
    public var showConsoleDrawer: Bool = true
    public var showInlineResults: Bool = true
    public var autoRunEnabled: Bool = false
    public var isFormatting: Bool = false
    public var studioTheme: StudioTheme = WorkspaceStore.loadSavedStudioTheme() {
        didSet {
            UserDefaults.standard.set(studioTheme.rawValue, forKey: Self.studioThemeDefaultsKey)
        }
    }
    public var editorTheme: EditorColorTheme = WorkspaceStore.loadSavedEditorTheme() {
        didSet {
            UserDefaults.standard.set(editorTheme.rawValue, forKey: Self.editorThemeDefaultsKey)
        }
    }
    public var colorSchemeOverride: ColorScheme? = WorkspaceStore.loadSavedColorScheme() {
        didSet {
            Self.saveColorScheme(colorSchemeOverride)
        }
    }
    public var editorFontSize: CGFloat = 13.5

    // Search & Filtering
    public var searchQuery: String = ""
    public var selectedTagFilter: String = "All"

    // Live Preview & Runtime Inspector Settings
    public var rightPaneTab: RightPaneTab = .livePreview
    public var previewFrame: PreviewFramePreset = .freeform
    public var previewAppearance: PreviewAppearanceMode = .matchIDE
    public var previewZoom: CGFloat = 1.0
    public var showCommandPalette: Bool = false
    public var showLearnGuide: Bool = false

    // Execution & Diagnostics State
    public static let maxConsoleCharacters = 120_000
    public var isRunning: Bool = false
    public var consoleOutput: String = "Ready — Press ⌘R or click Run to execute with Swift 6.4.\n"
    public var diagnostics: [SwiftDiagnostic] = []
    public var inlineResults: [Int: InlineLineResult] = [:]
    public var runtimeInspection: RuntimeInspectionSnapshot = .empty
    public var lastDurationMs: Int? = nil
    public var lastExitStatus: Int32? = nil
    public var livePreviewNSView: NSView? = nil
    public var jumpToLineRequest: Int? = nil

    private let engine: SwiftExecutionEngine
    private let stdoutCapture = StdoutCaptureService()
    private let storageURL: URL
    private let autoStartEnabled: Bool
    private var autoRunTask: Task<Void, Never>?
    private var liveCheckTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var pendingConsoleBuffer: String = ""
    private var consoleFlushTask: Task<Void, Never>?

    public init(storageURL: URL? = nil, engine: SwiftExecutionEngine? = nil, autoStart: Bool = true) {
        if let storageURL {
            self.storageURL = storageURL
            try? FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("SwiftDen", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let destination = dir.appendingPathComponent("notebooks_v1.json")
            let legacyURL = appSupport
                .appendingPathComponent("SwiftPane", isDirectory: true)
                .appendingPathComponent("notebooks_v1.json")
            Self.migrateLegacyNotebooksIfNeeded(from: legacyURL, to: destination)
            self.storageURL = destination
        }

        self.engine = engine ?? SwiftExecutionEngine()
        self.autoStartEnabled = autoStart

        loadNotebooks()

        if autoStart {
            stdoutCapture.start { [weak self] chunk in
                self?.appendConsoleOutput(chunk)
            }
            self.engine.warmModuleCacheInBackground()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                runCurrentNotebook()
            }
        }
    }

    // MARK: - Selected Notebook Binding Helpers

    public var currentNotebookIndex: Int? {
        guard let selectedNotebookID else { return notebooks.indices.first }
        return notebooks.firstIndex { $0.id == selectedNotebookID }
    }

    public var currentNotebook: PlaygroundNotebook? {
        guard let idx = currentNotebookIndex else { return nil }
        return notebooks[idx]
    }

    public var availableTags: [String] {
        let unique = Set(notebooks.map(\.tag))
        return ["All"] + unique.sorted()
    }

    public var filteredNotebooks: [PlaygroundNotebook] {
        notebooks
            .filter { nb in
                let matchesTag = (selectedTagFilter == "All") || (nb.tag == selectedTagFilter)
                let matchesQuery = searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
                    || nb.title.localizedCaseInsensitiveContains(searchQuery)
                    || nb.code.localizedCaseInsensitiveContains(searchQuery)
                return matchesTag && matchesQuery
            }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned {
                    return lhs.isPinned && !rhs.isPinned
                }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    public func updateCurrentCode(_ newCode: String) {
        guard let idx = currentNotebookIndex else { return }
        guard notebooks[idx].code != newCode else { return }
        notebooks[idx].code = newCode
        notebooks[idx].updatedAt = Date()
        scheduleSave()

        if autoRunEnabled {
            liveCheckTask?.cancel()
            engine.stopTypecheck()
            autoRunTask?.cancel()
            autoRunTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(850))
                guard !Task.isCancelled else { return }
                runCurrentNotebook()
            }
        } else if autoStartEnabled {
            scheduleLiveTypecheck()
        }
    }

    private func scheduleLiveTypecheck() {
        liveCheckTask?.cancel()
        engine.stopTypecheck()
        // Use a gentler debounce in Low Power Mode to reduce background CPU wakeups.
        let delayMs = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1500 : 700
        liveCheckTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, !isRunning else { return }
            runLiveTypecheck()
        }
    }

    /// Coalesces rapid streaming stdout chunks (~60ms) and caps memory at `maxConsoleCharacters`.
    public func appendConsoleOutput(_ chunk: String, immediate: Bool = false) {
        guard !chunk.isEmpty else { return }
        pendingConsoleBuffer += chunk
        if immediate {
            flushPendingConsoleOutput()
            return
        }
        guard consoleFlushTask == nil else { return }
        consoleFlushTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            flushPendingConsoleOutput()
        }
    }

    private func flushPendingConsoleOutput() {
        consoleFlushTask?.cancel()
        consoleFlushTask = nil
        guard !pendingConsoleBuffer.isEmpty else { return }
        let combined = consoleOutput + pendingConsoleBuffer
        pendingConsoleBuffer = ""
        if combined.count > Self.maxConsoleCharacters {
            let notice = "… (earlier console output trimmed to conserve memory)\n"
            let keepCount = max(1000, Self.maxConsoleCharacters - notice.count)
            consoleOutput = notice + String(combined.suffix(keepCount))
        } else {
            consoleOutput = combined
        }
    }

    /// Runs a fast background `swiftc -typecheck` on the current notebook without executing it,
    /// updating inline diagnostics before the user clicks Run.
    public func runLiveTypecheck() {
        guard let notebook = currentNotebook, !isRunning else { return }
        let targetID = notebook.id
        let snapshotCode = notebook.code
        engine.typecheck(code: snapshotCode, isSwiftUI: notebook.resolvesToSwiftUIPreview) { [weak self] diags in
            guard let self,
                  !self.isRunning,
                  self.currentNotebook?.id == targetID,
                  self.currentNotebook?.code == snapshotCode else { return }
            self.diagnostics = diags
        }
    }

    public func updateCurrentTitle(_ newTitle: String) {
        guard let idx = currentNotebookIndex else { return }
        notebooks[idx].title = newTitle
        notebooks[idx].updatedAt = Date()
        scheduleSave()
    }

    public func updateCurrentMode(_ mode: ExecutionMode) {
        guard let idx = currentNotebookIndex else { return }
        notebooks[idx].mode = mode
        notebooks[idx].updatedAt = Date()
        scheduleSave()
        if autoStartEnabled {
            runCurrentNotebook()
        }
    }

    // MARK: - Notebook Library CRUD

    public func createNewNotebook(isSwiftUI: Bool = true) {
        let newDoc = PlaygroundNotebook(
            title: isSwiftUI ? "Untitled Glass View" : "Untitled Swift Script",
            tag: isSwiftUI ? "SwiftUI" : "Scripting",
            mode: isSwiftUI ? .auto : .script,
            code: isSwiftUI ? """
            import SwiftUI

            struct PlaygroundView: View {
                @State private var active = false

                var body: some View {
                    VStack(spacing: 16) {
                        Image(systemName: active ? "checkmark.circle.fill" : "circle.dashed")
                            .font(.system(size: 38))
                            .foregroundStyle(.primary)
                            .symbolEffect(.bounce, value: active)

                        Text("Liquid Glass View")
                            .font(.title3.weight(.semibold))

                        Button(active ? "Reset" : "Toggle State") {
                            withAnimation(.bouncy) { active.toggle() }
                        }
                        .buttonStyle(.glass)
                    }
                    .padding(32)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }
            }
            """ : """
            import Foundation

            let greeting = "Hello from Swift 6.4!"
            print(greeting)

            for i in 1...5 {
                print("Step \\(i): \\(i * i)")
            }
            """
        )
        notebooks.insert(newDoc, at: 0)
        selectedNotebookID = newDoc.id
        if selectedTagFilter != "All", selectedTagFilter != newDoc.tag {
            selectedTagFilter = "All"
        }
        autoRunTask?.cancel()
        autoRunTask = nil
        liveCheckTask?.cancel()
        engine.stopTypecheck()
        diagnostics = []
        inlineResults = [:]
        runtimeInspection = .empty
        if !newDoc.resolvesToSwiftUIPreview {
            livePreviewNSView = nil
        }
        saveImmediately()
        if autoStartEnabled {
            runCurrentNotebook()
        }
    }

    public func createNotebook(from template: PlaygroundTemplate) {
        let newDoc = PlaygroundNotebook(
            title: template.title,
            tag: template.tag,
            mode: template.mode,
            code: template.code
        )
        notebooks.insert(newDoc, at: 0)
        selectedNotebookID = newDoc.id
        if selectedTagFilter != "All", selectedTagFilter != newDoc.tag {
            selectedTagFilter = "All"
        }
        autoRunTask?.cancel()
        autoRunTask = nil
        liveCheckTask?.cancel()
        engine.stopTypecheck()
        diagnostics = []
        inlineResults = [:]
        runtimeInspection = .empty
        if newDoc.resolvesToSwiftUIPreview {
            showPreviewPane = true
        } else {
            livePreviewNSView = nil
        }
        saveImmediately()
        if autoStartEnabled {
            runCurrentNotebook()
        }
    }

    public func duplicateNotebook(_ notebook: PlaygroundNotebook) {
        var copy = notebook
        copy.id = UUID()
        copy.title = "\(notebook.title) Copy"
        copy.updatedAt = Date()
        notebooks.insert(copy, at: 0)
        selectedNotebookID = copy.id
        saveImmediately()
    }

    public func togglePin(_ notebook: PlaygroundNotebook) {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebook.id }) else { return }
        notebooks[idx].isPinned.toggle()
        saveImmediately()
    }

    public func deleteNotebook(_ notebook: PlaygroundNotebook) {
        guard notebooks.count > 1 else { return }
        let wasSelected = (selectedNotebookID == notebook.id)
        notebooks.removeAll { $0.id == notebook.id }
        if wasSelected {
            autoRunTask?.cancel()
            autoRunTask = nil
            liveCheckTask?.cancel()
            engine.stopTypecheck()
            engine.stopCurrentRun()
            isRunning = false
            selectedNotebookID = notebooks.first?.id
            diagnostics = []
            inlineResults = [:]
            runtimeInspection = .empty
            if currentNotebook?.resolvesToSwiftUIPreview == false {
                livePreviewNSView = nil
            }
        }
        saveImmediately()
    }

    public func selectNotebook(_ notebook: PlaygroundNotebook) {
        guard selectedNotebookID != notebook.id else { return }
        autoRunTask?.cancel()
        autoRunTask = nil
        liveCheckTask?.cancel()
        engine.stopTypecheck()
        selectedNotebookID = notebook.id
        diagnostics = []
        inlineResults = [:]
        runtimeInspection = .empty
        if notebook.resolvesToSwiftUIPreview {
            showPreviewPane = true
        } else {
            livePreviewNSView = nil
        }
        if autoStartEnabled {
            runCurrentNotebook()
        }
    }

    public func formatCurrentCode() async {
        guard let idx = currentNotebookIndex, !isFormatting else { return }
        isFormatting = true
        defer { isFormatting = false }
        let targetID = notebooks[idx].id
        let source = notebooks[idx].code
        do {
            let formatted = try await SwiftCodeFormatter.format(source)
            // Only apply if the user hasn't switched notebooks or edited the file mid-format
            if let liveIdx = notebooks.firstIndex(where: { $0.id == targetID }),
               notebooks[liveIdx].code == source {
                notebooks[liveIdx].code = formatted
                notebooks[liveIdx].updatedAt = Date()
                saveImmediately()
            }
        } catch {
            appendConsoleOutput("\nFormat error: \(error.localizedDescription)\n", immediate: true)
        }
    }

    // MARK: - Execution Dispatch

    public func runCurrentNotebook() {
        guard let notebook = currentNotebook else { return }
        autoRunTask?.cancel()
        autoRunTask = nil
        liveCheckTask?.cancel()
        engine.stopTypecheck()
        consoleFlushTask?.cancel()
        consoleFlushTask = nil
        pendingConsoleBuffer = ""
        diagnostics = []
        inlineResults = [:]
        runtimeInspection = .empty
        lastExitStatus = nil
        isRunning = true

        let timestamp = Date().formatted(date: .omitted, time: .standard)
        consoleOutput = "[\(timestamp)] Building \"\(notebook.title)\"...\n"

        if notebook.resolvesToSwiftUIPreview {
            showPreviewPane = true
            rightPaneTab = .livePreview
            engine.compileSwiftUIPreview(
                code: notebook.code,
                onLog: { [weak self] text in
                    self?.appendConsoleOutput(text)
                },
                onResult: { [weak self] view, ms, diags in
                    guard let self else { return }
                    self.flushPendingConsoleOutput()
                    self.isRunning = false
                    self.lastDurationMs = ms
                    self.diagnostics = diags
                    if let view {
                        self.livePreviewNSView = view
                        self.lastExitStatus = 0
                    } else {
                        self.lastExitStatus = 1
                        self.showConsoleDrawer = true
                    }
                }
            )
        } else {
            engine.runSwiftScript(
                code: notebook.code,
                captureInlineResults: true,
                onOutput: { [weak self] chunk in
                    self?.appendConsoleOutput(chunk)
                },
                onInspection: { [weak self] snapshot in
                    guard let self else { return }
                    self.runtimeInspection = snapshot
                    if !snapshot.isEmpty {
                        self.rightPaneTab = .runtimeInspector
                    }
                },
                onComplete: { [weak self] status, ms, diags, results in
                    guard let self else { return }
                    self.flushPendingConsoleOutput()
                    self.isRunning = false
                    self.lastDurationMs = ms
                    self.lastExitStatus = status
                    self.diagnostics = diags
                    self.inlineResults = results
                    self.showConsoleDrawer = true
                    if status == 0 {
                        self.appendConsoleOutput("\n✓ Finished in \(ms) ms (exit 0)\n", immediate: true)
                    } else {
                        self.appendConsoleOutput("\n✗ Exited with code \(status) (\(ms) ms)\n", immediate: true)
                    }
                }
            )
        }
    }

    public func stopExecution() {
        engine.stopCurrentRun()
        isRunning = false
        appendConsoleOutput("\n⏹ Execution stopped by user.\n", immediate: true)
    }

    /// Synchronously cancels background tasks, flushes pending notebook edits, and terminates
    /// any running Swift script or typecheck child processes before the app exits.
    public func shutdownForAppTermination() {
        autoRunTask?.cancel()
        liveCheckTask?.cancel()
        saveTask?.cancel()
        consoleFlushTask?.cancel()
        engine.stopCurrentRun()
        engine.stopTypecheck()
        stdoutCapture.stop()
        isRunning = false
        saveImmediately()
    }

    public func exportCurrentSwiftFile() {
        guard let notebook = currentNotebook else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.swiftSource]
        let sanitized = notebook.title
            .replacingOccurrences(of: " ", with: "")
            .filter { $0.isLetter || $0.isNumber || $0 == "_" }
        panel.nameFieldStringValue = "\(sanitized.isEmpty ? "Playground" : sanitized).swift"
        if panel.runModal() == .OK, let url = panel.url {
            try? notebook.code.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Renders the currently mounted live SwiftUI preview view to high-resolution `@2x` PNG data.
    public func renderLivePreviewPNGData(scale: CGFloat = 2.0) -> Data? {
        guard let view = livePreviewNSView else { return nil }
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1 else { return nil }

        let pixelW = max(1, Int((bounds.width * scale).rounded()))
        let pixelH = max(1, Int((bounds.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = bounds.size

        view.cacheDisplay(in: bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    @discardableResult
    public func copyLivePreviewImage() -> Bool {
        guard let pngData = renderLivePreviewPNGData(),
              let image = NSImage(data: pngData) else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        return true
    }

    public func exportLivePreviewPNG() {
        guard let pngData = renderLivePreviewPNGData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let baseName = (currentNotebook?.title ?? "SwiftDenPreview")
            .replacingOccurrences(of: " ", with: "")
            .filter { $0.isLetter || $0.isNumber || $0 == "_" }
        panel.nameFieldStringValue = "\(baseName.isEmpty ? "SwiftDenPreview" : baseName)@2x.png"
        if panel.runModal() == .OK, let url = panel.url {
            try? pngData.write(to: url)
        }
    }

    // MARK: - Local JSON Persistence

    private static let appearanceDefaultsKey = "SwiftDenAppearance"
    private static let editorThemeDefaultsKey = "SwiftDenEditorTheme"
    private static let studioThemeDefaultsKey = "SwiftDenStudioTheme"

    private static let legacyAppearanceDefaultsKey = "SwiftPaneAppearance"
    private static let legacyEditorThemeDefaultsKey = "SwiftPaneEditorTheme"
    private static let legacyStudioThemeDefaultsKey = "SwiftPaneStudioTheme"

    /// One-time migration for users upgrading from SwiftPane to SwiftDen.
    /// Copies legacy `notebooks_v1.json` only when no SwiftDen notebook file exists yet.
    @discardableResult
    public static func migrateLegacyNotebooksIfNeeded(from legacyURL: URL, to currentURL: URL) -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: currentURL.path),
              fm.fileExists(atPath: legacyURL.path) else {
            return false
        }
        try? fm.createDirectory(at: currentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try fm.copyItem(at: legacyURL, to: currentURL)
            return true
        } catch {
            return false
        }
    }

    private static func loadSavedEditorTheme() -> EditorColorTheme {
        if let raw = UserDefaults.standard.string(forKey: editorThemeDefaultsKey),
           let theme = EditorColorTheme(rawValue: raw) {
            return theme
        }
        if let legacyRaw = UserDefaults.standard.string(forKey: legacyEditorThemeDefaultsKey) {
            let migratedRaw = legacyRaw == "SwiftPane Default" ? EditorColorTheme.swiftDenDefault.rawValue : legacyRaw
            if let theme = EditorColorTheme(rawValue: migratedRaw) {
                UserDefaults.standard.set(theme.rawValue, forKey: editorThemeDefaultsKey)
                return theme
            }
        }
        return .swiftDenDefault
    }

    private static func loadSavedStudioTheme() -> StudioTheme {
        if let raw = UserDefaults.standard.string(forKey: studioThemeDefaultsKey),
           let theme = StudioTheme(rawValue: raw) {
            return theme
        }
        if let legacyRaw = UserDefaults.standard.string(forKey: legacyStudioThemeDefaultsKey),
           let theme = StudioTheme(rawValue: legacyRaw) {
            UserDefaults.standard.set(theme.rawValue, forKey: studioThemeDefaultsKey)
            return theme
        }
        return .systemTranslucent
    }

    private static func loadSavedColorScheme() -> ColorScheme? {
        let raw = UserDefaults.standard.string(forKey: appearanceDefaultsKey)
            ?? UserDefaults.standard.string(forKey: legacyAppearanceDefaultsKey)
        if UserDefaults.standard.string(forKey: appearanceDefaultsKey) == nil, let raw {
            UserDefaults.standard.set(raw, forKey: appearanceDefaultsKey)
        }
        switch raw {
        case "light": return .light
        case "dark": return .dark
        case "system": return nil
        default: return nil
        }
    }

    private static func saveColorScheme(_ scheme: ColorScheme?) {
        let value: String
        switch scheme {
        case .light: value = "light"
        case .dark: value = "dark"
        case nil: value = "system"
        @unknown default: value = "system"
        }
        UserDefaults.standard.set(value, forKey: appearanceDefaultsKey)
    }

    private func loadNotebooks() {
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode([PlaygroundNotebook].self, from: data),
           !decoded.isEmpty {
            self.notebooks = decoded
        } else {
            self.notebooks = PlaygroundNotebook.starterNotebooks
            saveImmediately()
        }
        self.selectedNotebookID = notebooks.first?.id
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            saveImmediately()
        }
    }

    public func saveImmediately() {
        if let data = try? JSONEncoder().encode(notebooks) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
