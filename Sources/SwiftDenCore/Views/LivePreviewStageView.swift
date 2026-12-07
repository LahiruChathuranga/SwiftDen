import SwiftUI
import AppKit

struct LivePreviewStageView: View {
    @Bindable var store: WorkspaceStore
    @State private var showGrid = true
    @State private var copiedSnapshot = false

    var body: some View {
        VStack(spacing: 0) {
            // Preview & Runtime Inspector Header Bar
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                        .padding(.trailing, 2)

                    ForEach(RightPaneTab.allCases) { tab in
                        let active = store.rightPaneTab == tab
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                store.rightPaneTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.caption2.weight(active ? .bold : .semibold))
                        }
                        .buttonStyle(SurfacePillButtonStyle(isActive: active, horizontalPadding: 8, verticalPadding: 4))
                    }
                }
                .fixedSize()

                if let ms = store.lastDurationMs {
                    Text("\(ms) ms")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.07), in: .capsule)
                }

                Spacer(minLength: 4)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if store.rightPaneTab == .livePreview {
                            Picker("Frame", selection: $store.previewFrame) {
                                ForEach(PreviewFramePreset.allCases) { preset in
                                    Text(preset.rawValue).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 96)

                            // Independent Preview Appearance (Match IDE / Light / Dark)
                            Button {
                                let all = PreviewAppearanceMode.allCases
                                if let idx = all.firstIndex(of: store.previewAppearance) {
                                    store.previewAppearance = all[(idx + 1) % all.count]
                                }
                            } label: {
                                Image(systemName: store.previewAppearance.icon)
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(SurfaceIconButtonStyle(isActive: store.previewAppearance != .matchIDE, size: 24))
                            .help("Preview Appearance: \(store.previewAppearance.rawValue) (click to cycle)")

                            // Interactive Zoom Controls (50% - 200%)
                            HStack(spacing: 2) {
                                Button {
                                    withAnimation(.snappy(duration: 0.16)) {
                                        store.previewZoom = max(0.5, (store.previewZoom - 0.25).roundedToQuarter)
                                    }
                                } label: {
                                    Image(systemName: "minus")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(SurfaceIconButtonStyle(size: 20))
                                .help("Zoom Out Preview")

                                Button {
                                    withAnimation(.snappy(duration: 0.16)) {
                                        store.previewZoom = 1.0
                                    }
                                } label: {
                                    Text("\(Int((store.previewZoom * 100).rounded()))%")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                }
                                .buttonStyle(SurfacePillButtonStyle(isActive: store.previewZoom != 1.0, horizontalPadding: 5, verticalPadding: 3))
                                .help("Reset Preview Zoom to 100%")

                                Button {
                                    withAnimation(.snappy(duration: 0.16)) {
                                        store.previewZoom = min(2.0, (store.previewZoom + 0.25).roundedToQuarter)
                                    }
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(SurfaceIconButtonStyle(size: 20))
                                .help("Zoom In Preview")
                            }

                            // Export / Copy @2x PNG Snapshot
                            Menu {
                                Button {
                                    if store.copyLivePreviewImage() {
                                        copiedSnapshot = true
                                        Task {
                                            try? await Task.sleep(for: .seconds(1.4))
                                            copiedSnapshot = false
                                        }
                                    }
                                } label: {
                                    Label("Copy Preview Image (@2x)", systemImage: "doc.on.clipboard")
                                }
                                Button {
                                    store.exportLivePreviewPNG()
                                } label: {
                                    Label("Export Preview as PNG (@2x)…", systemImage: "square.and.arrow.down")
                                }
                            } label: {
                                SurfaceIconMenuLabel(systemImage: copiedSnapshot ? "checkmark" : "camera", size: 24)
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .disabled(store.livePreviewNSView == nil)
                            .help("Copy or Export Preview Snapshot (@2x PNG)")

                            Button {
                                withAnimation(.snappy) { showGrid.toggle() }
                            } label: {
                                Image(systemName: showGrid ? "grid" : "square")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(SurfaceIconButtonStyle(isActive: showGrid, size: 24))
                            .help("Toggle alignment grid")
                        }

                        Button {
                            store.runCurrentNotebook()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(SurfaceIconButtonStyle(size: 24))
                        .help("Rebuild & Run (⌘R)")
                    }
                    .padding(.vertical, 1)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.primary.opacity(0.03))

            Divider().opacity(0.22)

            // Interactive Canvas Area or Memory & Concurrency Runtime Inspector
            if store.rightPaneTab == .runtimeInspector {
                RuntimeInspectorView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ZStack {
                    previewCanvasBackdrop

                    if let notebook = store.currentNotebook, !notebook.resolvesToSwiftUIPreview {
                        VStack(spacing: 12) {
                            Image(systemName: "terminal")
                                .font(.system(size: 30))
                                .foregroundStyle(.secondary)
                            Text("Script Mode Active")
                                .font(.headline.weight(.semibold))
                            Text("This playground runs as a top-level Swift 6.4 script.\nSwitch to Memory & Threads to inspect Stack/Heap & Concurrency.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    Button("Run Script (⌘R)") {
                                        store.runCurrentNotebook()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(SurfacePillButtonStyle(isActive: true, horizontalPadding: 14, verticalPadding: 7))

                                    Button("Memory & Threads") {
                                        withAnimation(.snappy) {
                                            store.rightPaneTab = .runtimeInspector
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(SurfacePillButtonStyle(isActive: false, horizontalPadding: 12, verticalPadding: 7))
                                }

                                VStack(spacing: 8) {
                                    Button("Run Script (⌘R)") {
                                        store.runCurrentNotebook()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(SurfacePillButtonStyle(isActive: true, horizontalPadding: 14, verticalPadding: 7))

                                    Button("Memory & Threads") {
                                        withAnimation(.snappy) {
                                            store.rightPaneTab = .runtimeInspector
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(SurfacePillButtonStyle(isActive: false, horizontalPadding: 12, verticalPadding: 7))
                                }
                            }
                        }
                        .padding(28)
                        .glassEffect(.regular, in: .rect(cornerRadius: 22))
                } else if let nsView = store.livePreviewNSView {
                    Group {
                        if let fixed = store.previewFrame.targetSize {
                            ScrollView([.horizontal, .vertical]) {
                                DynamicHostedNSView(hostedView: nsView, appearanceMode: store.previewAppearance)
                                    .frame(width: fixed.width, height: fixed.height)
                                    .clipShape(.rect(cornerRadius: 24))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 24)
                                            .strokeBorder(.primary.opacity(0.14), lineWidth: 1)
                                    )
                                    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                                    .scaleEffect(store.previewZoom)
                                    .padding(20)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        } else {
                            DynamicHostedNSView(hostedView: nsView, appearanceMode: store.previewAppearance)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .scaleEffect(store.previewZoom)
                                .padding(16)
                        }
                    }
                } else if store.isRunning {
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("Compiling SwiftUI View…")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(24)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "play.rectangle.on.rectangle")
                            .font(.system(size: 30))
                            .foregroundStyle(.secondary)
                        Text("Ready to Preview")
                            .font(.headline)
                        Button("Build & Preview (⌘R)") {
                            store.runCurrentNotebook()
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(SurfacePillButtonStyle(isActive: true, horizontalPadding: 14, verticalPadding: 7))
                    }
                    .padding(26)
                    .glassEffect(.regular, in: .rect(cornerRadius: 22))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            }
        }
        .background {
            Color.clear
                .glassEffect(.clear, in: .rect(cornerRadius: 22))
        }
        .clipShape(.rect(cornerRadius: 22))
    }

    private var statusColor: Color {
        if store.isRunning { return .orange }
        if store.diagnostics.contains(where: { $0.severity == .error }) { return .red }
        if store.livePreviewNSView != nil { return .green }
        return .secondary
    }

    @ViewBuilder
    private var previewCanvasBackdrop: some View {
        if showGrid {
            Canvas { context, size in
                let step: CGFloat = 24
                let dotColor = Color.primary.opacity(0.10)
                var y: CGFloat = step * 0.5
                while y < size.height {
                    var x: CGFloat = step * 0.5
                    while x < size.width {
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)),
                            with: .color(dotColor)
                        )
                        x += step
                    }
                    y += step
                }
            }
        } else {
            Color.clear
        }
    }
}

// MARK: - NSView Container Mounting Hot-Loaded NSHostingView

private extension CGFloat {
    var roundedToQuarter: CGFloat {
        (self * 4).rounded() / 4
    }
}

private struct DynamicHostedNSView: NSViewRepresentable {
    let hostedView: NSView
    let appearanceMode: PreviewAppearanceMode

    func makeNSView(context: Context) -> PreviewMountNSView {
        let mount = PreviewMountNSView()
        mount.install(hostedView)
        mount.applyAppearance(appearanceMode)
        return mount
    }

    func updateNSView(_ nsView: PreviewMountNSView, context: Context) {
        nsView.install(hostedView)
        nsView.applyAppearance(appearanceMode)
    }
}

@MainActor
private final class PreviewMountNSView: NSView {
    private weak var currentChild: NSView?

    func applyAppearance(_ mode: PreviewAppearanceMode) {
        switch mode {
        case .matchIDE:
            appearance = nil
        case .light:
            appearance = NSAppearance(named: .aqua)
        case .dark:
            appearance = NSAppearance(named: .darkAqua)
        }
    }

    func install(_ view: NSView) {
        guard currentChild !== view else { return }
        subviews.forEach { $0.removeFromSuperview() }
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        currentChild = view
    }
}
