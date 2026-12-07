import SwiftUI
import AppKit
import Darwin
import SwiftDenCore

@main
struct SwiftDenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = WorkspaceStore()

    var body: some Scene {
        WindowGroup("SwiftDen") {
            MainWorkspaceView(store: store)
                .background(TransparentWindowConfigurator(colorScheme: store.colorSchemeOverride))
                .onAppear {
                    appDelegate.onWillTerminate = { [store] in
                        store.shutdownForAppTermination()
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    Task { await UpdateCheckerService.presentUpdateCheckAlert() }
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("New SwiftUI Playground") {
                    store.createNewNotebook(isSwiftUI: true)
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("New Swift Script") {
                    store.createNewNotebook(isSwiftUI: false)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("Export as .swift…") {
                    store.exportCurrentSwiftFile()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }

            CommandMenu("Playground") {
                Button(store.isRunning ? "Rebuild & Run" : "Run Playground") {
                    store.runCurrentNotebook()
                }
                .keyboardShortcut("r", modifiers: [.command])

                Button("Stop Execution") {
                    store.stopExecution()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!store.isRunning)

                Toggle("Auto-Run on Edit", isOn: $store.autoRunEnabled)
                    .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Format Code") {
                    Task { await store.formatCurrentCode() }
                }
                .keyboardShortcut("i", modifiers: [.command])

                Button("Command Palette…") {
                    withAnimation(.snappy(duration: 0.18)) {
                        store.showCommandPalette.toggle()
                    }
                }
                .keyboardShortcut("k", modifiers: [.command])

                Button("Learn Swift Guide…") {
                    store.showLearnGuide.toggle()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Toggle("Show Inline Results", isOn: $store.showInlineResults)
                    .keyboardShortcut("i", modifiers: [.command, .option])

                Divider()

                Toggle("Show Playgrounds Sidebar", isOn: $store.showSidebar)
                    .keyboardShortcut("0", modifiers: [.command])

                Toggle("Show Live Preview Pane", isOn: $store.showPreviewPane)
                    .keyboardShortcut("p", modifiers: [.command, .option])

                Toggle("Show Console Drawer", isOn: $store.showConsoleDrawer)
                    .keyboardShortcut("y", modifiers: [.command, .shift])

                Divider()

                Button("Increase Font Size") {
                    store.editorFontSize = min(24, store.editorFontSize + 1)
                }
                .keyboardShortcut("=", modifiers: [.command])

                Button("Decrease Font Size") {
                    store.editorFontSize = max(11, store.editorFontSize - 1)
                }
                .keyboardShortcut("-", modifiers: [.command])
            }

            CommandMenu("Editor") {
                Button("Duplicate Line or Selection") {
                    postEditorAction(.duplicateLine)
                }
                .keyboardShortcut("d", modifiers: [.command])

                Button("Move Line Up") {
                    postEditorAction(.moveLineUp)
                }
                .keyboardShortcut(.upArrow, modifiers: [.option])

                Button("Move Line Down") {
                    postEditorAction(.moveLineDown)
                }
                .keyboardShortcut(.downArrow, modifiers: [.option])

                Button("Delete Line") {
                    postEditorAction(.deleteLine)
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Divider()

                Button("Insert Line Below") {
                    postEditorAction(.insertLineBelow)
                }
                .keyboardShortcut(.return, modifiers: [.command])

                Button("Insert Line Above") {
                    postEditorAction(.insertLineAbove)
                }
                .keyboardShortcut(.return, modifiers: [.command, .shift])

                Button("Select Line") {
                    postEditorAction(.selectLine)
                }
                .keyboardShortcut("l", modifiers: [.command])

                Divider()

                Button("Indent") {
                    postEditorAction(.indentLines)
                }
                .keyboardShortcut("]", modifiers: [.command])

                Button("Outdent") {
                    postEditorAction(.outdentLines)
                }
                .keyboardShortcut("[", modifiers: [.command])

                Button("Toggle Comment") {
                    postEditorAction(.toggleComment)
                }
                .keyboardShortcut("/", modifiers: [.command])

                Divider()

                Button("Add Next Occurrence") {
                    postEditorAction(.addNextOccurrence)
                }
                .keyboardShortcut("e", modifiers: [.command, .option])

                Button("Add Cursor Above") {
                    postEditorAction(.addCursorAbove)
                }
                .keyboardShortcut(.upArrow, modifiers: [.control, .shift])

                Button("Add Cursor Below") {
                    postEditorAction(.addCursorBelow)
                }
                .keyboardShortcut(.downArrow, modifiers: [.control, .shift])

                Divider()

                Button("Quick Help") {
                    postEditorAction(.showQuickHelp)
                }
                .keyboardShortcut("/", modifiers: [.control, .command])
            }
        }
    }

    private func postEditorAction(_ action: EditorCommandAction) {
        NotificationCenter.default.post(name: .swiftDenEditorAction, object: action.rawValue)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (@MainActor () -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ignore SIGPIPE so writes to exited child pipes (sourcekit-lsp / swift format) return EPIPE instead of killing the IDE
        signal(SIGPIPE, SIG_IGN)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
        SourceKitLSPService.shared.terminateProcessSynchronously()
    }
}

private struct TransparentWindowConfigurator: NSViewRepresentable {
    let colorScheme: ColorScheme?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        applyWindowStyle(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        applyWindowStyle(to: nsView)
    }

    private func applyWindowStyle(to view: NSView) {
        let scheme = colorScheme
        Task { @MainActor in
            guard let window = view.window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = false
            window.backgroundColor = .clear
            switch scheme {
            case .light:
                window.appearance = NSAppearance(named: .aqua)
            case .dark:
                window.appearance = NSAppearance(named: .darkAqua)
            case nil:
                window.appearance = nil
            @unknown default:
                window.appearance = nil
            }
        }
    }
}
