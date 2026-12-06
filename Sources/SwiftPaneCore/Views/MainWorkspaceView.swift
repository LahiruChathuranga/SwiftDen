import SwiftUI

public struct MainWorkspaceView: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Namespace private var toolbarNS
    @State private var showThemePopover = false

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
                                    .frame(minWidth: 360, idealWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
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

            if store.showCommandPalette {
                CommandPaletteView(store: store, isPresented: $store.showCommandPalette)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(50)
            }
        }
        .preferredColorScheme(store.colorSchemeOverride)
        .frame(minWidth: 960, minHeight: 620)
        .sheet(isPresented: $store.showLearnGuide) {
            LearnGuideView(store: store, isPresented: $store.showLearnGuide)
        }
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
                }
                .buttonStyle(LiquidGlassOrbButtonStyle(isActive: store.showSidebar))
                .help("Toggle Playgrounds Sidebar (⌘0)")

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
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .contentShape(.capsule)
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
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
                        }
                        .buttonStyle(LiquidGlassCapsuleButtonStyle(tint: .red.opacity(0.42), horizontalPadding: 16))
                        .glassEffectID("runButton", in: toolbarNS)
                        .help("Stop Running Execution (⌘.)")
                    } else {
                        Button {
                            store.runCurrentNotebook()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                Text("Run")
                                    .font(.subheadline.weight(.bold))
                            }
                        }
                        .buttonStyle(LiquidGlassCapsuleButtonStyle(tint: .accentColor.opacity(0.26), horizontalPadding: 18))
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
                                .foregroundStyle(store.autoRunEnabled ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(LiquidGlassCapsuleButtonStyle(isActive: store.autoRunEnabled, horizontalPadding: 12))
                    .help("Automatically run 0.85s after typing pauses (⇧⌘R)")
                }

                Spacer(minLength: 8)

                // Right Workspace Controls (3 grouped Liquid Glass controls)
                HStack(spacing: 8) {
                    // Unified Layout Toggle Capsule (Console | Preview)
                    HStack(spacing: 2) {
                        Button {
                            withAnimation(.bouncy(duration: 0.4)) {
                                store.showConsoleDrawer.toggle()
                            }
                        } label: {
                            Image(systemName: "rectangle.bottomhalf.inset.filled")
                                .font(.subheadline)
                        }
                        .buttonStyle(LiquidGlassSegmentButtonStyle(isActive: store.showConsoleDrawer))
                        .help("Toggle Console Drawer (⇧⌘Y)")

                        Divider()
                            .frame(height: 14)
                            .opacity(0.25)

                        Button {
                            withAnimation(.bouncy(duration: 0.42)) {
                                store.showPreviewPane.toggle()
                            }
                        } label: {
                            Image(systemName: "rectangle.righthalf.inset.filled")
                                .font(.subheadline)
                        }
                        .buttonStyle(LiquidGlassSegmentButtonStyle(isActive: store.showPreviewPane))
                        .help("Toggle Live SwiftUI Preview Pane (⌥⌘P)")
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 34)
                    .glassEffect(.regular, in: .capsule)

                    // Visual Theme Studio Popover (1-Click Live Preview)
                    Button {
                        showThemePopover.toggle()
                    } label: {
                        Image(systemName: "paintpalette")
                            .font(.subheadline)
                    }
                    .buttonStyle(LiquidGlassOrbButtonStyle(isActive: showThemePopover))
                    .popover(isPresented: $showThemePopover, arrowEdge: .bottom) {
                        ThemeStudioPopoverView(store: store, effectiveIsDark: effectiveIsDark)
                    }
                    .help("Themes & Appearance")

                    // More Tools & Shortcuts Menu
                    Menu {
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                store.showCommandPalette.toggle()
                            }
                        } label: {
                            Label("Command Palette…", systemImage: "command")
                        }
                        .keyboardShortcut("k", modifiers: .command)

                        Button {
                            store.showLearnGuide = true
                        } label: {
                            Label("Learn Swift Guide…", systemImage: "book")
                        }
                        .keyboardShortcut("l", modifiers: [.command, .shift])

                        Divider()

                        Button {
                            store.exportCurrentSwiftFile()
                        } label: {
                            Label("Export .swift File…", systemImage: "square.and.arrow.up")
                        }
                        .keyboardShortcut("e", modifiers: [.command, .shift])

                        Button {
                            Task { await store.formatCurrentCode() }
                        } label: {
                            Label("Format Code", systemImage: "text.alignleft")
                        }
                        .keyboardShortcut("i", modifiers: .command)
                        .disabled(store.isFormatting)

                        Divider()

                        Button {
                            withAnimation(.snappy) {
                                store.showInlineResults.toggle()
                            }
                        } label: {
                            Label(
                                store.showInlineResults ? "Hide Inline Results" : "Show Inline Results",
                                systemImage: "sidebar.right"
                            )
                        }
                        .keyboardShortcut("i", modifiers: [.command, .option])
                    } label: {
                        LiquidGlassOrbMenuLabel(systemImage: "ellipsis")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("More Tools & Shortcuts")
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
                    .lineLimit(1)
                    .truncationMode(.middle)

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
                }
                .buttonStyle(SurfacePillButtonStyle(horizontalPadding: 9, verticalPadding: 4))
                .disabled(store.isFormatting)
                .help("Format Swift code with swift-format (⌘I)")

                Button {
                    withAnimation(.snappy) {
                        store.showInlineResults.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(SurfaceIconButtonStyle(isActive: store.showInlineResults, size: 24))
                .help("Toggle Inline Results Margin (⌥⌘I)")

                Text("Swift 6.4")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.primary.opacity(0.06), in: .capsule)

                HStack(spacing: 2) {
                    Button {
                        store.editorFontSize = max(11, store.editorFontSize - 1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 22))
                    .help("Decrease Font Size (⌘-)")

                    Button {
                        store.editorFontSize = min(24, store.editorFontSize + 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 22))
                    .help("Increase Font Size (⌘=)")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.primary.opacity(0.03))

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
                editorTheme: store.editorTheme,
                jumpToLine: $store.jumpToLineRequest
            )
            .background(store.editorTheme.palette(forSystemDark: effectiveIsDark).canvasColor)
        }
        .background {
            Color.clear
                .glassEffect(.clear, in: .rect(cornerRadius: 22))
        }
        .clipShape(.rect(cornerRadius: 22))
    }
}
