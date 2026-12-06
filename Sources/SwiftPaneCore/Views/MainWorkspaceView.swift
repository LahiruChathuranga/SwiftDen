import SwiftUI

public struct MainWorkspaceView: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Namespace private var toolbarNS

    public init(store: WorkspaceStore) {
        self.store = store
    }

    private var effectiveIsDark: Bool {
        (store.colorSchemeOverride ?? systemColorScheme) == .dark
    }

    public var body: some View {
        ZStack {
            AmbientStudioBackdrop(theme: store.studioTheme)

            VStack(spacing: 12) {
                // Top Liquid Glass Command Bar (leaves room for macOS window traffic lights on top-left)
                topCommandBar
                    .padding(.leading, 74)
                    .padding(.trailing, 14)
                    .padding(.top, 8)

                // Main Split IDE Workspace
                HStack(spacing: 12) {
                    if store.showSidebar {
                        NotebookSidebarView(store: store)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    // Center Draggable Vertical Split: (Editor <-> Live Preview) over Console Drawer
                    VSplitView {
                        HSplitView {
                            editorSurfaceCard
                                .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)

                            if store.showPreviewPane {
                                LivePreviewStageView(store: store)
                                    .frame(minWidth: 300, idealWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 280, maxHeight: .infinity)

                        if store.showConsoleDrawer {
                            ConsoleDrawerView(store: store)
                                .padding(.top, 8)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
        }
        .preferredColorScheme(store.colorSchemeOverride)
        .frame(minWidth: 960, minHeight: 620)
    }

    // MARK: - Top Liquid Glass Command Bar

    private var topCommandBar: some View {
        GlassEffectContainer(spacing: 18) {
            HStack(spacing: 10) {
                // Sidebar Toggle Orb
                Button {
                    withAnimation(.bouncy(duration: 0.42)) {
                        store.showSidebar.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .overlay(
                    Circle()
                        .strokeBorder(.primary.opacity(store.showSidebar ? 0.28 : 0.0), lineWidth: 1)
                )
                .help("Toggle Playgrounds Sidebar")

                // Editable Playground Title + Execution Mode Pill
                if let current = store.currentNotebook {
                    HStack(spacing: 8) {
                        Image(systemName: current.resolvesToSwiftUIPreview ? "macwindow.on.rectangle" : "terminal")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        TextField(
                            "Playground Title",
                            text: Binding(
                                get: { store.currentNotebook?.title ?? "" },
                                set: { store.updateCurrentTitle($0) }
                            )
                        )
                        .textFieldStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 140, maxWidth: 220)

                        Divider()
                            .frame(height: 16)
                            .opacity(0.3)

                        Menu {
                            Picker(
                                "Mode",
                                selection: Binding(
                                    get: { store.currentNotebook?.mode ?? .auto },
                                    set: { store.updateCurrentMode($0) }
                                )
                            ) {
                                ForEach(ExecutionMode.allCases) { mode in
                                    Label(mode.rawValue, systemImage: mode.icon).tag(mode)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(current.mode.rawValue)
                                    .font(.caption2.weight(.bold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .foregroundStyle(.secondary)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .glassEffect(.regular, in: .capsule)
                }

                Spacer(minLength: 8)

                // Center Run / Stop + Auto-Run Liquid Glass Cluster
                HStack(spacing: 8) {
                    if store.isRunning {
                        Button {
                            store.stopExecution()
                        } label: {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Stop")
                                    .font(.subheadline.weight(.bold))
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.tint(.red.opacity(0.42)).interactive(), in: .capsule)
                        .glassEffectID("runButton", in: toolbarNS)
                    } else {
                        Button {
                            store.runCurrentNotebook()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                Text("Run")
                                    .font(.subheadline.weight(.bold))
                            }
                            .padding(.horizontal, 18)
                            .frame(height: 36)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.tint(.accentColor.opacity(0.22)).interactive(), in: .capsule)
                        .glassEffectID("runButton", in: toolbarNS)
                        .help("Compile & Run Playground (⌘R)")
                    }

                    Button {
                        withAnimation(.snappy) {
                            store.autoRunEnabled.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.autoRunEnabled ? "bolt.fill" : "bolt")
                                .foregroundStyle(store.autoRunEnabled ? .primary : .secondary)
                            Text("Auto")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .overlay(
                        Capsule()
                            .strokeBorder(.primary.opacity(store.autoRunEnabled ? 0.30 : 0.0), lineWidth: 1)
                    )
                    .help("Automatically run 0.85s after typing pauses")
                }

                Spacer(minLength: 8)

                // Right Workspace Controls
                HStack(spacing: 8) {
                    // Console Drawer Toggle
                    Button {
                        withAnimation(.bouncy(duration: 0.4)) {
                            store.showConsoleDrawer.toggle()
                        }
                    } label: {
                        Image(systemName: "rectangle.bottomhalf.inset.filled")
                            .font(.subheadline)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .overlay(
                        Circle()
                            .strokeBorder(.primary.opacity(store.showConsoleDrawer ? 0.28 : 0.0), lineWidth: 1)
                    )
                    .help("Toggle Console Drawer (⇧⌘Y)")

                    // Live Preview Split Toggle
                    Button {
                        withAnimation(.bouncy(duration: 0.42)) {
                            store.showPreviewPane.toggle()
                        }
                    } label: {
                        Image(systemName: "rectangle.righthalf.inset.filled")
                            .font(.subheadline)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .overlay(
                        Circle()
                            .strokeBorder(.primary.opacity(store.showPreviewPane ? 0.28 : 0.0), lineWidth: 1)
                    )
                    .help("Toggle Live SwiftUI Preview Pane (⌥⌘P)")

                    // Studio Theme Picker
                    Menu {
                        Picker("Studio Backdrop", selection: $store.studioTheme) {
                            ForEach(StudioTheme.allCases) { theme in
                                Label(theme.rawValue, systemImage: theme.symbol).tag(theme)
                            }
                        }
                        Divider()
                        Button {
                            store.colorSchemeOverride = effectiveIsDark ? .light : .dark
                        } label: {
                            Label(effectiveIsDark ? "Switch to Light Mode" : "Switch to Dark Mode", systemImage: effectiveIsDark ? "sun.max" : "moon")
                        }
                    } label: {
                        Image(systemName: "paintpalette")
                            .font(.subheadline)
                            .frame(width: 34, height: 34)
                    }
                    .menuStyle(.borderlessButton)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("Studio Backdrop & Appearance")

                    // Export .swift File
                    Button {
                        store.exportCurrentSwiftFile()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("Export .swift File (⇧⌘E)")
                }
            }
        }
    }

    // MARK: - Syntax-Highlighted Liquid Glass Editor Surface

    private var editorSurfaceCard: some View {
        VStack(spacing: 0) {
            // Subtle Editor Header Strip
            HStack(spacing: 8) {
                Image(systemName: "swift")
                    .foregroundStyle(.orange)
                    .font(.caption.weight(.bold))
                Text("\( (store.currentNotebook?.title ?? "Playground").replacingOccurrences(of: " ", with: "") ).swift")
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    Task { await store.formatCurrentCode() }
                } label: {
                    HStack(spacing: 4) {
                        if store.isFormatting {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "text.alignleft")
                        }
                        Text("Format")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.primary.opacity(0.06), in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(store.isFormatting)
                .help("Format Swift code with swift-format (⌘I)")

                Button {
                    withAnimation(.snappy) {
                        store.showInlineResults.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(store.showInlineResults ? .primary : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.primary.opacity(store.showInlineResults ? 0.12 : 0.05), in: .capsule)
                }
                .buttonStyle(.plain)
                .help("Toggle Inline Results Margin (⌥⌘I)")

                Text("Swift 6.4")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.07), in: .capsule)

                HStack(spacing: 2) {
                    Button {
                        store.editorFontSize = max(11, store.editorFontSize - 1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 20)
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.editorFontSize = min(24, store.editorFontSize + 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 20)
                    }
                    .buttonStyle(.plain)
                }
                .background(.white.opacity(0.07), in: .capsule)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.white.opacity(0.04))

            Divider().opacity(0.22)

            SwiftCodeEditorView(
                text: Binding(
                    get: { store.currentNotebook?.code ?? "" },
                    set: { store.updateCurrentCode($0) }
                ),
                diagnostics: store.diagnostics,
                inlineResults: store.inlineResults,
                showInlineResults: store.showInlineResults,
                fontSize: store.editorFontSize,
                isDark: effectiveIsDark,
                jumpToLine: $store.jumpToLineRequest
            )
            .background(
                effectiveIsDark
                    ? Color(red: 0.03, green: 0.04, blue: 0.08).opacity(0.56)
                    : Color.white.opacity(0.62)
            )
        }
        .background {
            Color.clear
                .glassEffect(.clear, in: .rect(cornerRadius: 22))
        }
        .clipShape(.rect(cornerRadius: 22))
    }
}
