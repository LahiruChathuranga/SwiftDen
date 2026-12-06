import SwiftUI
import AppKit
import SwiftPaneCore

@main
struct SwiftPaneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = WorkspaceStore()

    var body: some Scene {
        WindowGroup("SwiftPane") {
            MainWorkspaceView(store: store)
                .background(TransparentWindowConfigurator())
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands {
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
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

private struct TransparentWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in
            if let window = view.window {
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isMovableByWindowBackground = false
                window.backgroundColor = .clear
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
