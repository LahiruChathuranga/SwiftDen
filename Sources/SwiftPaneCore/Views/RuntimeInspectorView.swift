import SwiftUI

struct RuntimeInspectorView: View {
    @Bindable var store: WorkspaceStore

    private var snapshot: RuntimeInspectionSnapshot {
        store.runtimeInspection
    }

    var body: some View {
        if snapshot.isEmpty {
            emptyState
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    telemetryHeader
                    if !snapshot.leaks.isEmpty {
                        leakAlertBanner
                    }
                    memoryMapSection
                    threadSwimlanesSection
                }
                .padding(16)
            }
        }
    }

    // MARK: - Empty State with 1-Click Learning Demos

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "memorychip")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)

            Text("Memory & Concurrency Inspector")
                .font(.headline.weight(.semibold))

            Text("Run any Swift script to inspect Stack vs. Heap allocations, real memory addresses, ARC retain counts, Copy-on-Write buffers, and Thread swimlanes.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    demoButtons
                }
                VStack(spacing: 8) {
                    demoButtons
                }
            }
            .padding(.top, 4)
        }
        .padding(28)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var demoButtons: some View {
        if let memTpl = PlaygroundTemplate.all.first(where: { $0.id == "memory-arc-lab" }) {
            Button {
                store.createNotebook(from: memTpl)
            } label: {
                Label("ARC & Heap Demo", systemImage: "memorychip")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(SurfacePillButtonStyle(isActive: true, horizontalPadding: 12, verticalPadding: 6))
        }

        if let concTpl = PlaygroundTemplate.all.first(where: { $0.id == "concurrency-swimlanes" }) {
            Button {
                store.createNotebook(from: concTpl)
            } label: {
                Label("Thread Swimlanes", systemImage: "cpu")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(SurfacePillButtonStyle(isActive: false, horizontalPadding: 12, verticalPadding: 6))
        }
    }

    // MARK: - 1. Process Telemetry Strip + Sparkline

    private var telemetryHeader: some View {
        VStack(spacing: 8) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 108), spacing: 8)],
                spacing: 8
            ) {
                metricTile(
                    title: "MEMORY",
                    value: snapshot.peakMemoryMB > 0 ? String(format: "%.1f MB", snapshot.peakMemoryMB) : "—",
                    icon: "memorychip",
                    tint: .cyan
                )
                metricTile(
                    title: "THREADS",
                    value: "\(max(1, snapshot.peakThreadCount))",
                    icon: "cpu",
                    tint: .purple
                )
                metricTile(
                    title: "RUNTIME",
                    value: String(format: "%.0f ms", snapshot.totalDurationMs),
                    icon: "stopwatch",
                    tint: .orange
                )
            }

            if snapshot.telemetry.count >= 2 {
                HStack(spacing: 8) {
                    Text("RAM")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    memorySparkline(samples: snapshot.telemetry)
                        .frame(height: 22)
                    Text(String(format: "%.1f MB peak", snapshot.peakMemoryMB))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
            }
        }
    }

    // MARK: - 1b. Memory Leak & Retain Cycle Alert Banner

    private var leakAlertBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.red)
                Text("MEMORY LEAK DETECTED (\(snapshot.leaks.count) OBJECT\(snapshot.leaks.count == 1 ? "" : "S"))")
                    .font(.caption.weight(.heavy))
                    .tracking(0.6)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                Spacer()
                Text("deinit never ran")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.red.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize()
            }

            ForEach(snapshot.leaks) { leak in
                Button {
                    store.jumpToLineRequest = leak.line
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("L\(leak.line)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.red.opacity(0.85), in: .rect(cornerRadius: 4))

                            Text("\(leak.name): \(leak.typeName)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Spacer()

                            Text("RC: \(leak.finalRetainCount)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.red)
                                .lineLimit(1)
                                .fixedSize()
                        }

                        if let cycle = leak.cycleDescription {
                            Text("Strong cycle: \(cycle)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.red.opacity(0.92))
                                .multilineTextAlignment(.leading)
                        } else {
                            Text("Scoped object stayed alive after its scope exited — check for a strong reference cycle (`weak` / `unowned`).")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08), in: .rect(cornerRadius: 9))
                    .contentShape(.rect(cornerRadius: 9))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(Color.red.opacity(0.10), in: .rect(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.red.opacity(0.38), lineWidth: 1)
        )
    }

    private func metricTile(title: String, value: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(tint.opacity(0.14), in: .rect(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(value)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 11))
    }

    private func memorySparkline(samples: [ProcessTelemetrySample]) -> some View {
        Canvas { ctx, size in
            let values = samples.map(\.rssMB)
            guard let minV = values.min(), let maxV = values.max() else { return }
            let span = max(0.5, maxV - minV)

            var linePath = Path()
            var fillPath = Path()
            for (i, val) in values.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(max(1, values.count - 1))
                let normalized = CGFloat((val - minV) / span)
                let y = size.height - 4 - normalized * (size.height - 8)
                let pt = CGPoint(x: x, y: y)
                if i == 0 {
                    linePath.move(to: pt)
                    fillPath.move(to: CGPoint(x: x, y: size.height))
                    fillPath.addLine(to: pt)
                } else {
                    linePath.addLine(to: pt)
                    fillPath.addLine(to: pt)
                }
            }
            fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
            fillPath.closeSubpath()

            ctx.fill(fillPath, with: .color(.cyan.opacity(0.18)))
            ctx.stroke(linePath, with: .color(.cyan.opacity(0.85)), lineWidth: 1.6)
        }
    }

    // MARK: - 2. Memory Map (Stack Frame <-> Heap Objects & ARC)

    private var memoryMapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("MEMORY MAP — STACK vs. HEAP & ARC", systemImage: "square.split.2x1")
                    .font(.caption2.weight(.heavy))
                    .tracking(1.0)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(snapshot.latestVariables.count) vars • \(snapshot.heapGroups.count) heap allocs")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if snapshot.latestVariables.isEmpty {
                Text("No variable bindings captured yet. Declare `let` / `var` bindings or call `inspect(\"name\", value)` in your script.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.04), in: .rect(cornerRadius: 12))
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        stackFrameColumn
                            .frame(minWidth: 210, maxWidth: .infinity, alignment: .topLeading)
                        heapObjectsColumn
                            .frame(minWidth: 210, maxWidth: .infinity, alignment: .topLeading)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        stackFrameColumn
                        heapObjectsColumn
                    }
                }
            }
        }
        .padding(12)
        .background(.primary.opacity(0.04), in: .rect(cornerRadius: 16))
    }

    private var stackFrameColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("STACK FRAME")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(snapshot.latestVariables) { variable in
                stackVariableCard(variable)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var heapObjectsColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HEAP OBJECTS & ARC")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            if snapshot.heapGroups.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("All Value Types")
                        .font(.caption.weight(.semibold))
                    Text("Every captured variable lives directly on the stack with zero ARC overhead.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.04), in: .rect(cornerRadius: 12))
            } else {
                ForEach(snapshot.heapGroups) { group in
                    heapGroupCard(group)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func stackVariableCard(_ v: MemoryVariableSnapshot) -> some View {
        let accent: Color = {
            switch v.storage {
            case .stackValue: return .blue
            case .heapReference: return .orange
            case .cowBuffer: return .teal
            }
        }()

        return Button {
            store.jumpToLineRequest = v.line
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("L\(v.line)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 4))

                    Text(v.name)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(.primary)

                    Text(v.typeName)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(accent)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text("\(v.sizeBytes)B")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    Text(v.valueSummary)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let addr = v.heapAddress {
                        Text("→ \(shortAddress(addr))")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.14), in: .capsule)
                    } else {
                        Text("value")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12), in: .capsule)
                    }
                }
            }
            .padding(9)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(accent.opacity(0.22), lineWidth: 1)
            )
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
    }

    private func heapGroupCard(_ group: HeapObjectGroup) -> some View {
        let isCow = group.storage == .cowBuffer
        let isLeaked = (group.lifecycle == .leakedCycle || group.lifecycle == .leakedAlive)
        let isDeallocated = (group.lifecycle == .deallocated)
        let accent: Color = isLeaked ? .red : (isDeallocated ? .green : (isCow ? .teal : .orange))
        let refCount = group.referencingVariables.count

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: isLeaked ? "exclamationmark.octagon.fill" : (isDeallocated ? "checkmark.circle.fill" : (isCow ? "doc.on.doc" : "cube.transparent")))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                Text(group.typeName)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                Spacer(minLength: 4)

                if isLeaked {
                    Text(group.lifecycle == .leakedCycle ? "LEAK • CYCLE" : "LEAKED")
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red.opacity(0.90), in: .capsule)
                } else if isDeallocated {
                    Text("Deallocated")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.16), in: .capsule)
                } else if let rc = group.retainCount {
                    Text("ARC RC: \(rc)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(rc > 1 ? .orange : .green)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((rc > 1 ? Color.orange : Color.green).opacity(0.16), in: .capsule)
                } else if isCow {
                    Text(refCount > 1 ? "CoW Shared ×\(refCount)" : "Unique Buffer")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.16), in: .capsule)
                }
            }

            Text(group.address)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)

            // Referencing Stack Variables
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(group.referencingVariables) { ref in
                        Button {
                            store.jumpToLineRequest = ref.line
                        } label: {
                            Text(ref.name)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        }
                        .buttonStyle(SurfacePillButtonStyle(isActive: false, horizontalPadding: 7, verticalPadding: 2))
                    }
                }
            }

            if let cycle = group.cycleDescription {
                Text("Cycle: \(cycle)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.red)
            } else if isDeallocated {
                Text("Released cleanly (deinit ran when scope exited).")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else if refCount > 1 {
                Text(isCow
                     ? "Copy-on-Write: variables share this buffer until one mutates."
                     : "Shared reference: mutating via any variable updates this same heap instance.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(isLeaked ? 0.11 : 0.07), in: .rect(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(accent.opacity(isLeaked ? 0.45 : 0.28), lineWidth: 1)
        )
    }

    // MARK: - 3. Concurrency & Thread Swimlane Timeline

    private var threadSwimlanesSection: some View {
        let threads = snapshot.uniqueThreadNames
        let totalMs = max(1.0, snapshot.totalDurationMs)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("CONCURRENCY & THREAD SWIMLANES", systemImage: "waveform.path.ecg")
                    .font(.caption2.weight(.heavy))
                    .tracking(1.0)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("0 ms → \(String(format: "%.1f ms", totalMs))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if threads.isEmpty {
                Text("Use `Task`, `TaskGroup`, `trace(\"step\")`, or `await span(\"work\") { ... }` to visualize thread execution & hops.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.04), in: .rect(cornerRadius: 12))
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(threads.enumerated()), id: \.element) { idx, threadName in
                        let laneEvents = snapshot.events.filter { $0.threadName == threadName }
                        let color = threadColor(name: threadName, index: idx)
                        threadLaneRow(
                            threadName: threadName,
                            color: color,
                            events: laneEvents,
                            totalMs: totalMs
                        )
                    }
                }
            }
        }
        .padding(12)
        .background(.primary.opacity(0.04), in: .rect(cornerRadius: 16))
    }

    private func threadLaneRow(
        threadName: String,
        color: Color,
        events: [ThreadTraceEvent],
        totalMs: Double
    ) -> some View {
        let spans = events.filter { $0.kind == .spanEnd }
        let steps = events.filter { $0.kind == .step }

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text(threadName)
                    .font(.caption2.weight(.bold))
                Spacer()
                Text("\(events.count) event\(events.count == 1 ? "" : "s")")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                let width = max(40, geo.size.width)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.primary.opacity(0.05))

                    // Span Bars (from spanEnd with durationMs)
                    ForEach(spans) { ev in
                        let dur = ev.durationMs ?? 1.0
                        let startMs = max(0, ev.timestampMs - dur)
                        let x = CGFloat(startMs / totalMs) * width
                        let barW = max(28, CGFloat(dur / totalMs) * width)
                        let clampedX = min(x, max(0, width - barW))

                        Button {
                            store.jumpToLineRequest = ev.line
                        } label: {
                            Text("\(ev.label) (\(String(format: "%.0fms", dur)))")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .frame(width: min(barW, width - clampedX), height: 22, alignment: .leading)
                                .background(color.opacity(0.85), in: .rect(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .offset(x: clampedX)
                        .help("\(ev.label) on \(threadName) • Line \(ev.line) • \(String(format: "%.1f ms", dur))")
                    }

                    // Point-in-time Step Markers
                    ForEach(steps) { ev in
                        let x = min(width - 10, max(4, CGFloat(ev.timestampMs / totalMs) * width))
                        Button {
                            store.jumpToLineRequest = ev.line
                        } label: {
                            Circle()
                                .fill(color)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .offset(x: x)
                        .help("\(ev.label) • Line \(ev.line) • \(String(format: "%.1f ms", ev.timestampMs))")
                    }
                }
            }
            .frame(height: 28)
        }
        .padding(8)
        .background(.primary.opacity(0.03), in: .rect(cornerRadius: 10))
    }

    private func threadColor(name: String, index: Int) -> Color {
        if name == "Main Thread" { return .blue }
        let palette: [Color] = [.purple, .teal, .orange, .pink, .mint, .indigo]
        return palette[index % palette.count]
    }

    private func shortAddress(_ full: String) -> String {
        if full.count > 10 {
            return String(full.prefix(4)) + "…" + String(full.suffix(4))
        }
        return full
    }
}
