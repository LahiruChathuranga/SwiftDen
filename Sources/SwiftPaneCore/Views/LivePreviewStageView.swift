import SwiftUI
import AppKit

struct LivePreviewStageView: View {
    @Bindable var store: WorkspaceStore
    @State private var showGrid = true

    var body: some View {
        VStack(spacing: 0) {
            // Preview Stage Header Bar
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text("LIVE PREVIEW")
                        .font(.caption2.weight(.heavy))
                        .tracking(1.2)
                        .foregroundStyle(.secondary)
                }

                if let ms = store.lastDurationMs {
                    Text("\(ms) ms")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.07), in: .capsule)
                }

                Spacer()

                Picker("Frame", selection: $store.previewFrame) {
                    ForEach(PreviewFramePreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 128)

                Button {
                    withAnimation(.snappy) { showGrid.toggle() }
                } label: {
                    Image(systemName: showGrid ? "grid" : "square")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(SurfaceIconButtonStyle(isActive: showGrid, size: 26))
                .help("Toggle alignment grid")

                Button {
                    store.runCurrentNotebook()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 26))
                .help("Rebuild Live Preview (⌘R)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.primary.opacity(0.03))

            Divider().opacity(0.22)

            // Interactive Canvas Area (Clean Solid / Subtle 1px Grid — Zero Gradients)
            ZStack {
                previewCanvasBackdrop

                if let notebook = store.currentNotebook, !notebook.resolvesToSwiftUIPreview {
                    VStack(spacing: 12) {
                        Image(systemName: "terminal")
                            .font(.system(size: 30))
                            .foregroundStyle(.secondary)
                        Text("Script Mode Active")
                            .font(.headline.weight(.semibold))
                        Text("This playground runs as a top-level Swift 6.4 script.\nOutput streams directly into the Console below.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Run Script (⌘R)") {
                            store.runCurrentNotebook()
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(SurfacePillButtonStyle(isActive: true, horizontalPadding: 14, verticalPadding: 7))
                    }
                    .padding(28)
                    .glassEffect(.regular, in: .rect(cornerRadius: 22))
                } else if let nsView = store.livePreviewNSView {
                    Group {
                        if let fixed = store.previewFrame.targetSize {
                            ScrollView([.horizontal, .vertical]) {
                                DynamicHostedNSView(hostedView: nsView)
                                    .frame(width: fixed.width, height: fixed.height)
                                    .clipShape(.rect(cornerRadius: 24))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 24)
                                            .strokeBorder(.primary.opacity(0.14), lineWidth: 1)
                                    )
                                    .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                                    .padding(20)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        } else {
                            DynamicHostedNSView(hostedView: nsView)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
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

private struct DynamicHostedNSView: NSViewRepresentable {
    let hostedView: NSView

    func makeNSView(context: Context) -> PreviewMountNSView {
        let mount = PreviewMountNSView()
        mount.install(hostedView)
        return mount
    }

    func updateNSView(_ nsView: PreviewMountNSView, context: Context) {
        nsView.install(hostedView)
    }
}

@MainActor
private final class PreviewMountNSView: NSView {
    private weak var currentChild: NSView?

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
