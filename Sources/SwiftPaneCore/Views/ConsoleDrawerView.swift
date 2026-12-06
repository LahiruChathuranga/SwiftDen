import SwiftUI
import AppKit

struct ConsoleDrawerView: View {
    @Bindable var store: WorkspaceStore
    @State private var copied = false

    private var errorCount: Int {
        store.diagnostics.filter { $0.severity == .error }.count
    }

    private var warningCount: Int {
        store.diagnostics.filter { $0.severity == .warning }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Bar
            HStack(spacing: 10) {
                Label("CONSOLE", systemImage: "terminal")
                    .font(.caption2.weight(.heavy))
                    .tracking(1.1)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()

                if errorCount > 0 {
                    Label("\(errorCount) Error\(errorCount == 1 ? "" : "s")", systemImage: "xmark.octagon.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.red.opacity(0.85), in: .capsule)
                }

                if warningCount > 0 {
                    Label("\(warningCount) Warning\(warningCount == 1 ? "" : "s")", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.black)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.orange.opacity(0.9), in: .capsule)
                }

                if let status = store.lastExitStatus, status == 0, errorCount == 0 {
                    Label("Build Succeeded", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                        .fixedSize()
                }

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.consoleOutput, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.4))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(SurfacePillButtonStyle(isActive: copied, horizontalPadding: 9, verticalPadding: 4))

                Button {
                    store.consoleOutput = ""
                    store.diagnostics = []
                } label: {
                    Image(systemName: "trash")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 24))
                .help("Clear Console")

                Button {
                    withAnimation(.snappy) {
                        store.showConsoleDrawer = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 24))
                .help("Hide Console")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.primary.opacity(0.03))

            // Clickable Compiler Diagnostic Chips (Jump to Line)
            if !store.diagnostics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.diagnostics) { diag in
                            Button {
                                store.jumpToLineRequest = diag.line
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: diag.severity == .error ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .foregroundStyle(diag.severity == .error ? .red : .orange)
                                    Text("L\(diag.line)")
                                        .font(.caption2.monospacedDigit().weight(.bold))
                                    Text(diag.message)
                                        .font(.caption2)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(
                                SurfacePillButtonStyle(
                                    isActive: true,
                                    tint: diag.severity == .error ? .red : .orange,
                                    horizontalPadding: 10,
                                    verticalPadding: 5
                                )
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                Divider().opacity(0.2)
            }

            Divider().opacity(0.22)

            // Streaming Monospaced Output
            ScrollViewReader { proxy in
                ScrollView {
                    Text(store.consoleOutput.isEmpty ? "No console output." : store.consoleOutput)
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .id("consoleBottom")
                }
                .onChange(of: store.consoleOutput) { _, _ in
                    proxy.scrollTo("consoleBottom", anchor: .bottom)
                }
            }
        }
        .frame(minHeight: 110, idealHeight: 175)
        .background {
            Color.clear
                .glassEffect(.regular, in: .rect(cornerRadius: 20))
        }
        .clipShape(.rect(cornerRadius: 20))
    }
}
