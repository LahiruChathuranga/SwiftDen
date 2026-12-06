import Foundation

public enum MemoryStorageKind: String, Codable, Sendable, Hashable {
    case stackValue = "stack"
    case heapReference = "heap"
    case cowBuffer = "cow"

    public var displayLabel: String {
        switch self {
        case .stackValue: return "Stack (Value)"
        case .heapReference: return "Heap (Class / ARC)"
        case .cowBuffer: return "Heap (Copy-on-Write)"
        }
    }
}

public struct MemoryVariableSnapshot: Identifiable, Equatable, Sendable {
    public let id: String
    public let line: Int
    public let name: String
    public let typeName: String
    public let storage: MemoryStorageKind
    public let sizeBytes: Int
    public let strideBytes: Int
    public let heapAddress: String?
    public let retainCount: Int?
    public let valueSummary: String
    public let threadName: String
    public let timestampMs: Double

    public init(
        line: Int,
        name: String,
        typeName: String,
        storage: MemoryStorageKind,
        sizeBytes: Int,
        strideBytes: Int,
        heapAddress: String?,
        retainCount: Int?,
        valueSummary: String,
        threadName: String,
        timestampMs: Double
    ) {
        self.id = "\(line)-\(name)-\(Int(timestampMs * 100))"
        self.line = line
        self.name = name
        self.typeName = typeName
        self.storage = storage
        self.sizeBytes = sizeBytes
        self.strideBytes = strideBytes
        self.heapAddress = heapAddress
        self.retainCount = retainCount
        self.valueSummary = valueSummary
        self.threadName = threadName
        self.timestampMs = timestampMs
    }
}

public enum ThreadTraceEventKind: String, Codable, Sendable, Hashable {
    case step
    case spanStart
    case spanEnd
}

public struct ThreadTraceEvent: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let line: Int
    public let label: String
    public let kind: ThreadTraceEventKind
    public let threadID: String
    public let threadName: String
    public let isMainThread: Bool
    public let timestampMs: Double
    public let durationMs: Double?

    public init(
        id: UUID = UUID(),
        line: Int,
        label: String,
        kind: ThreadTraceEventKind,
        threadID: String,
        threadName: String,
        isMainThread: Bool,
        timestampMs: Double,
        durationMs: Double? = nil
    ) {
        self.id = id
        self.line = line
        self.label = label
        self.kind = kind
        self.threadID = threadID
        self.threadName = threadName
        self.isMainThread = isMainThread
        self.timestampMs = timestampMs
        self.durationMs = durationMs
    }
}

public struct ProcessTelemetrySample: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestampMs: Double
    public let rssMB: Double
    public let threadCount: Int

    public init(id: UUID = UUID(), timestampMs: Double, rssMB: Double, threadCount: Int) {
        self.id = id
        self.timestampMs = timestampMs
        self.rssMB = rssMB
        self.threadCount = threadCount
    }
}

public enum HeapLifecycleState: String, Codable, Sendable, Hashable {
    case aliveInRootScope = "alive"
    case deallocated = "deallocated"
    case leakedCycle = "leaked_cycle"
    case leakedAlive = "leaked_alive"
}

public struct MemoryLeakReport: Identifiable, Equatable, Sendable {
    public let id: String
    public let address: String
    public let name: String
    public let typeName: String
    public let line: Int
    public let finalRetainCount: Int
    public let cycleDescription: String?

    public init(
        address: String,
        name: String,
        typeName: String,
        line: Int,
        finalRetainCount: Int,
        cycleDescription: String?
    ) {
        self.id = "\(address)-\(line)"
        self.address = address
        self.name = name
        self.typeName = typeName
        self.line = line
        self.finalRetainCount = finalRetainCount
        self.cycleDescription = cycleDescription
    }
}

public struct HeapObjectGroup: Identifiable, Equatable, Sendable {
    public let address: String
    public let typeName: String
    public let storage: MemoryStorageKind
    public let retainCount: Int?
    public let referencingVariables: [MemoryVariableSnapshot]
    public let lifecycle: HeapLifecycleState
    public let cycleDescription: String?

    public var id: String { address }
}

public struct RuntimeInspectionSnapshot: Equatable, Sendable {
    public let variables: [MemoryVariableSnapshot]
    public let events: [ThreadTraceEvent]
    public let telemetry: [ProcessTelemetrySample]
    public let leaks: [MemoryLeakReport]
    public let deallocatedAddresses: Set<String>
    public let totalDurationMs: Double

    public static let empty = RuntimeInspectionSnapshot(
        variables: [],
        events: [],
        telemetry: [],
        leaks: [],
        deallocatedAddresses: [],
        totalDurationMs: 0
    )

    public init(
        variables: [MemoryVariableSnapshot],
        events: [ThreadTraceEvent],
        telemetry: [ProcessTelemetrySample],
        leaks: [MemoryLeakReport] = [],
        deallocatedAddresses: Set<String> = [],
        totalDurationMs: Double
    ) {
        self.variables = variables
        self.events = events
        self.telemetry = telemetry
        self.leaks = leaks
        self.deallocatedAddresses = deallocatedAddresses
        self.totalDurationMs = totalDurationMs
    }

    public var isEmpty: Bool {
        variables.isEmpty && events.isEmpty && telemetry.isEmpty
    }

    public var peakMemoryMB: Double {
        telemetry.map(\.rssMB).max() ?? 0
    }

    public var peakThreadCount: Int {
        max(telemetry.map(\.threadCount).max() ?? 0, uniqueThreadNames.count)
    }

    public var uniqueThreadNames: [String] {
        var seen: [String] = []
        for ev in events {
            if !seen.contains(ev.threadName) {
                seen.append(ev.threadName)
            }
        }
        return seen.sorted { lhs, rhs in
            if lhs == "Main Thread" { return true }
            if rhs == "Main Thread" { return false }
            return lhs < rhs
        }
    }

    /// Latest snapshot per variable name (ordered by first appearance line).
    public var latestVariables: [MemoryVariableSnapshot] {
        var byName: [String: MemoryVariableSnapshot] = [:]
        var order: [String] = []
        for v in variables {
            if byName[v.name] == nil {
                order.append(v.name)
            }
            byName[v.name] = v
        }
        return order.compactMap { byName[$0] }.sorted { $0.line < $1.line }
    }

    /// Groups heap-backed variables (classes & CoW buffers) by their real memory address.
    public var heapGroups: [HeapObjectGroup] {
        var grouped: [String: [MemoryVariableSnapshot]] = [:]
        var order: [String] = []
        for v in latestVariables {
            guard let addr = v.heapAddress, !addr.isEmpty else { continue }
            if grouped[addr] == nil {
                order.append(addr)
            }
            grouped[addr, default: []].append(v)
        }
        let leakByAddr = Dictionary(leaks.map { ($0.address, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { addr in
            guard let list = grouped[addr], let last = list.last else { return nil }
            let lifecycle: HeapLifecycleState
            let cycleDesc: String?
            if let leak = leakByAddr[addr] {
                lifecycle = leak.cycleDescription != nil ? .leakedCycle : .leakedAlive
                cycleDesc = leak.cycleDescription
            } else if deallocatedAddresses.contains(addr) {
                lifecycle = .deallocated
                cycleDesc = nil
            } else {
                lifecycle = .aliveInRootScope
                cycleDesc = nil
            }
            return HeapObjectGroup(
                address: addr,
                typeName: last.typeName,
                storage: last.storage,
                retainCount: leakByAddr[addr]?.finalRetainCount ?? list.compactMap(\.retainCount).max(),
                referencingVariables: list,
                lifecycle: lifecycle,
                cycleDescription: cycleDesc
            )
        }
    }
}
