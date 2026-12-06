import SwiftUI

struct CommandPaletteView: View {
    @Bindable var store: WorkspaceStore
    @Binding var isPresented: Bool

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var searchFocused: Bool

    private struct PaletteItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let shortcut: String?
        let category: String
        let action: () -> Void
    }

    private var allItems: [PaletteItem] {
        var items: [PaletteItem] = []

        // 1. Notebooks (Quick Open)
        for nb in store.notebooks {
            items.append(
                PaletteItem(
                    id: "nb-\(nb.id.uuidString)",
                    title: nb.title,
                    subtitle: "\(nb.tag) • \(nb.resolvesToSwiftUIPreview ? "SwiftUI Preview" : "Swift Script")",
                    icon: nb.resolvesToSwiftUIPreview ? "macwindow.on.rectangle" : "terminal",
                    shortcut: nil,
                    category: "Notebooks",
                    action: {
                        store.selectNotebook(nb)
                    }
                )
            )
        }

        // 2. Quick Actions
        items.append(contentsOf: [
            PaletteItem(
                id: "act-run",
                title: store.isRunning ? "Stop Execution" : "Run Playground",
                subtitle: "Compile and run the active notebook",
                icon: store.isRunning ? "stop.fill" : "play.fill",
                shortcut: store.isRunning ? "⌘." : "⌘R",
                category: "Actions",
                action: {
                    if store.isRunning { store.stopExecution() } else { store.runCurrentNotebook() }
                }
            ),
            PaletteItem(
                id: "act-format",
                title: "Format Swift Code",
                subtitle: "Format active file with swift-format",
                icon: "text.alignleft",
                shortcut: "⌘I",
                category: "Actions",
                action: { Task { await store.formatCurrentCode() } }
            ),
            PaletteItem(
                id: "act-comment",
                title: "Toggle Line Comment",
                subtitle: "Comment or uncomment selected lines",
                icon: "text.quote",
                shortcut: "⌘/",
                category: "Actions",
                action: {
                    NotificationCenter.default.post(
                        name: .swiftPaneEditorAction,
                        object: EditorCommandAction.toggleComment.rawValue,
                        userInfo: ["focusEditor": true]
                    )
                }
            ),
            PaletteItem(
                id: "act-duplicate-line",
                title: "Duplicate Line or Selection",
                subtitle: "Duplicate the current line or inline selection",
                icon: "plus.square.on.square",
                shortcut: "⌘D",
                category: "Actions",
                action: {
                    NotificationCenter.default.post(
                        name: .swiftPaneEditorAction,
                        object: EditorCommandAction.duplicateLine.rawValue,
                        userInfo: ["focusEditor": true]
                    )
                }
            ),
            PaletteItem(
                id: "act-next-occurrence",
                title: "Add Next Occurrence (Multi-Cursor)",
                subtitle: "Select word or add next match for simultaneous editing",
                icon: "character.cursor.ibeam",
                shortcut: "⌥⌘E",
                category: "Actions",
                action: {
                    NotificationCenter.default.post(
                        name: .swiftPaneEditorAction,
                        object: EditorCommandAction.addNextOccurrence.rawValue,
                        userInfo: ["focusEditor": true]
                    )
                }
            ),
            PaletteItem(
                id: "act-quick-help",
                title: "Show Quick Help (sourcekit-lsp)",
                subtitle: "Inspect Swift type signature & docs at cursor",
                icon: "questionmark.circle",
                shortcut: "⌃⌘/",
                category: "Actions",
                action: {
                    NotificationCenter.default.post(
                        name: .swiftPaneEditorAction,
                        object: EditorCommandAction.showQuickHelp.rawValue,
                        userInfo: ["focusEditor": true]
                    )
                }
            ),
            PaletteItem(
                id: "act-autorun",
                title: store.autoRunEnabled ? "Disable Auto-Run" : "Enable Auto-Run on Edit",
                subtitle: "Automatically compile after typing pauses",
                icon: store.autoRunEnabled ? "bolt.slash" : "bolt.fill",
                shortcut: "⇧⌘R",
                category: "Actions",
                action: { store.autoRunEnabled.toggle() }
            ),
            PaletteItem(
                id: "act-export-swift",
                title: "Export as .swift File",
                subtitle: "Save active playground to disk",
                icon: "square.and.arrow.up",
                shortcut: "⇧⌘E",
                category: "Actions",
                action: { store.exportCurrentSwiftFile() }
            ),
            PaletteItem(
                id: "act-export-png",
                title: "Export Live Preview as PNG (@2x)",
                subtitle: "Save high-resolution Retina snapshot of preview",
                icon: "photo",
                shortcut: nil,
                category: "Actions",
                action: { store.exportLivePreviewPNG() }
            ),
            PaletteItem(
                id: "act-copy-png",
                title: "Copy Live Preview Image",
                subtitle: "Copy @2x Retina preview snapshot to clipboard",
                icon: "doc.on.clipboard",
                shortcut: nil,
                category: "Actions",
                action: { _ = store.copyLivePreviewImage() }
            ),
            PaletteItem(
                id: "act-light",
                title: "Switch to Light Mode",
                subtitle: "Set app & window appearance to Light",
                icon: "sun.max",
                shortcut: nil,
                category: "Appearance",
                action: { store.colorSchemeOverride = .light }
            ),
            PaletteItem(
                id: "act-dark",
                title: "Switch to Dark Mode",
                subtitle: "Set app & window appearance to Dark",
                icon: "moon",
                shortcut: nil,
                category: "Appearance",
                action: { store.colorSchemeOverride = .dark }
            ),
            PaletteItem(
                id: "act-system",
                title: "Use System Appearance",
                subtitle: "Follow macOS Light/Dark appearance automatically",
                icon: "circle.lefthalf.filled",
                shortcut: nil,
                category: "Appearance",
                action: { store.colorSchemeOverride = nil }
            ),
            PaletteItem(
                id: "act-learn",
                title: "Learn Swift: Memory, ARC & Concurrency Guide",
                subtitle: "Open interactive in-app developer guides with runnable examples",
                icon: "book",
                shortcut: "⇧⌘L",
                category: "Actions",
                action: { store.showLearnGuide = true }
            ),
            PaletteItem(
                id: "act-inspector",
                title: store.rightPaneTab == .runtimeInspector ? "Switch to Live SwiftUI Preview" : "Open Memory & Threads Inspector",
                subtitle: "Inspect Stack vs. Heap, ARC retain counts, and Thread swimlanes",
                icon: "memorychip",
                shortcut: nil,
                category: "Actions",
                action: {
                    store.showPreviewPane = true
                    store.rightPaneTab = (store.rightPaneTab == .runtimeInspector) ? .livePreview : .runtimeInspector
                }
            ),
            PaletteItem(
                id: "act-updates",
                title: "Check for Updates…",
                subtitle: "Check GitHub Releases for a newer version of SwiftPane",
                icon: "arrow.down.circle",
                shortcut: nil,
                category: "Actions",
                action: { Task { await UpdateCheckerService.presentUpdateCheckAlert() } }
            )
        ])

        // 3. Editor Color Themes
        for theme in EditorColorTheme.allCases {
            items.append(
                PaletteItem(
                    id: "theme-\(theme.id)",
                    title: "Editor Theme: \(theme.rawValue)",
                    subtitle: "\(theme.badgeLabel) syntax highlighting palette",
                    icon: theme.symbol,
                    shortcut: store.editorTheme == theme ? "Active" : nil,
                    category: "Themes",
                    action: {
                        store.editorTheme = theme
                    }
                )
            )
        }

        // 4. Templates
        for tpl in PlaygroundTemplate.all {
            items.append(
                PaletteItem(
                    id: "tpl-\(tpl.id)",
                    title: "New from Template: \(tpl.title)",
                    subtitle: tpl.subtitle,
                    icon: tpl.icon,
                    shortcut: nil,
                    category: "Templates",
                    action: {
                        store.createNotebook(from: tpl)
                    }
                )
            )
        }

        return items
    }

    private var filteredItems: [PaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allItems }
        return allItems.filter { item in
            item.title.localizedCaseInsensitiveContains(trimmed)
                || item.subtitle.localizedCaseInsensitiveContains(trimmed)
                || item.category.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    dismiss()
                }

            VStack(spacing: 0) {
                // Search Header
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    TextField("Search notebooks, actions, or templates…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .medium))
                        .focused($searchFocused)
                        .onSubmit {
                            executeSelected()
                        }

                    Text("ESC")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 5))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                Divider().opacity(0.22)

                // Results List
                if filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("No matching commands or notebooks")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 3) {
                                ForEach(Array(filteredItems.enumerated()), id: \.element.id) { idx, item in
                                    paletteRow(item: item, isSelected: idx == selectedIndex)
                                        .id(idx)
                                        .onTapGesture {
                                            selectedIndex = idx
                                            executeSelected()
                                        }
                                }
                            }
                            .padding(8)
                        }
                        .frame(maxHeight: 340)
                        .onChange(of: selectedIndex) { _, newValue in
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }
            }
            .frame(width: 540)
            .background {
                Color.clear
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
            }
            .clipShape(.rect(cornerRadius: 20))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(.primary.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.32), radius: 28, y: 12)
            .padding(.bottom, 80)
        }
        .onAppear {
            selectedIndex = 0
            searchFocused = true
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.upArrow) {
            if !filteredItems.isEmpty {
                selectedIndex = (selectedIndex - 1 + filteredItems.count) % filteredItems.count
            }
            return .handled
        }
        .onKeyPress(.downArrow) {
            if !filteredItems.isEmpty {
                selectedIndex = (selectedIndex + 1) % filteredItems.count
            }
            return .handled
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private func paletteRow(item: PaletteItem, isSelected: Bool) -> some View {
        HStack(spacing: 11) {
            Image(systemName: item.icon)
                .font(.subheadline)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .frame(width: 26, height: 26)
                .background(.primary.opacity(isSelected ? 0.14 : 0.06), in: .rect(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(item.category)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.primary.opacity(0.06), in: .capsule)

            if let shortcut = item.shortcut {
                Text(shortcut)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.primary.opacity(0.08), in: .rect(cornerRadius: 5))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color.primary.opacity(0.11) : Color.clear)
        )
        .contentShape(.rect(cornerRadius: 10))
    }

    private func executeSelected() {
        guard filteredItems.indices.contains(selectedIndex) else { return }
        let action = filteredItems[selectedIndex].action
        dismiss()
        action()
    }

    private func dismiss() {
        withAnimation(.snappy(duration: 0.18)) {
            isPresented = false
        }
    }
}
