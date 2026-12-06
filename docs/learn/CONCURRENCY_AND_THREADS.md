# Swift Concurrency, Threads & Queues — Interactive Guide

This guide explains how **threads**, **GCD queues**, **Swift 6 structured concurrency (`async`/`await`, `TaskGroup`)**, and **Actors** execute under the hood — with runnable examples you can visualize live on **SwiftPane's Concurrency & Thread Swimlanes**.

---

## 1. Visual Tracing Helpers Built Into SwiftPane

Every Swift script in SwiftPane automatically has these zero-import helpers available:

- `trace("label")` — Drops a timestamped dot on the current thread's swimlane.
- `span("label") { ... }` — Measures a **synchronous** block (for GCD `DispatchQueue` closures) as a horizontal bar on the thread that ran it.
- `await span("label") { ... }` — Measures an **`async`** block (for `Task` / `TaskGroup` / `Actor` work) as a horizontal bar.

---

## 2. Serial vs. Concurrent Queues (GCD / `DispatchQueue`)

- **Serial Queue** (`DispatchQueue(label: "...")`): Executes tasks **one at a time** in FIFO order. Task #2 cannot start until Task #1 finishes. Great for protecting shared mutable state in legacy GCD code.
- **Concurrent Queue** (`DispatchQueue(label: "...", attributes: .concurrent)`): Starts multiple tasks **simultaneously** across available worker threads. Tasks finish in any order.

### Try It in SwiftPane
*(Or open `+ → From Template → Concurrency: Serial vs. Concurrent Queues`)*

```swift
import Foundation

let serialQueue = DispatchQueue(label: "com.swiftpane.serial")
let concurrentQueue = DispatchQueue(label: "com.swiftpane.concurrent", attributes: .concurrent)
let group = DispatchGroup()

// 1. Serial Queue -> sequential, non-overlapping bars
trace("Start Serial Queue")
for i in 1...3 {
    group.enter()
    serialQueue.async {
        span("Serial #\(i)") {
            Thread.sleep(forTimeInterval: 0.05)
        }
        group.leave()
    }
}
group.wait()

// 2. Concurrent Queue -> parallel, overlapping bars across Worker #1, #2, #3
trace("Start Concurrent Queue")
for i in 1...3 {
    group.enter()
    concurrentQueue.async {
        span("Concurrent #\(i)") {
            Thread.sleep(forTimeInterval: 0.06)
        }
        group.leave()
    }
}
group.wait()
trace("All Queues Done")
```

### What to Watch in the Inspector
- Look at the **Concurrency & Thread Swimlanes**:
  - `Serial #1`, `Serial #2`, `Serial #3` line up **end-to-end** (zero overlap).
  - `Concurrent #1`, `Concurrent #2`, `Concurrent #3` stack **vertically in parallel** across separate `Worker` lanes at the exact same timestamp!

---

## 3. Swift 6 Structured Concurrency (`async`/`await` & `TaskGroup`)

Unlike GCD (which can over-subscribe and spawn dozens of OS threads when threads block), Swift's **Cooperative Thread Pool** maintains a fixed pool sized to your CPU cores. When a task hits `await`:
1. The task **suspends** (does *not* block its OS thread).
2. That worker thread immediately runs another ready task.
3. When the awaited work finishes, the task **resumes** — potentially on a different worker thread!

### Try It in SwiftPane
*(Or open `+ → From Template → Concurrency: Thread Swimlanes`)*

```swift
import Foundation

trace("Start on Main")

let results = await withTaskGroup(of: String.self) { group in
    for id in 1...4 {
        group.addTask {
            await span("Worker Task \(id)") {
                try? await Task.sleep(for: .milliseconds(45 * id))
                let total = (1...(id * 500)).reduce(0, +)
                return "Task \(id) = \(total)"
            }
        }
    }

    var lines: [String] = []
    for await item in group {
        lines.append(item)
    }
    return lines.sorted()
}

trace("All Tasks Joined")
for line in results { print(line) }
```

### Key Takeaway
- Notice how `Task.sleep` yields the thread instead of blocking it, and all 4 tasks complete in roughly the duration of the *slowest* task (~180 ms) rather than the sum (~450 ms).

---

## 4. `Actor` Isolation & `@MainActor` Hops

A **data race** occurs when two threads access the same memory concurrently and at least one is a write. Swift 6 prevents data races at compile time using **Actors**:
- An `actor` protects its mutable state by allowing only **one task at a time** to execute its isolated methods.
- **`@MainActor`** is a global actor bound to the **Main Thread** — required for all UI updates (SwiftUI / AppKit).

### Try It in SwiftPane
*(Or open `+ → From Template → Concurrency: Actor & MainActor Hops`)*

```swift
import Foundation

actor Ledger {
    private var balance = 100
    func deposit(_ amount: Int) -> Int {
        balance += amount
        return balance
    }
}

let ledger = Ledger()
trace("Before async work")

let updated = await span("Actor Deposit") {
    try? await Task.sleep(for: .milliseconds(40))
    return await ledger.deposit(250)
}

await MainActor.run {
    trace("Back on MainActor")
    print("Final balance: \(updated)")
}
```

### What to Watch in the Inspector
- Watch execution hop from **`Main Thread`** → **`Worker #1`** (inside `Actor Deposit`) → back to **`Main Thread`** (`MainActor.run`)!

---

## 5. Quick Decision Guide: GCD vs. Swift Concurrency

| Scenario | Best Choice | Why |
| :--- | :--- | :--- |
| New Swift 6 async code | `async`/`await` + `TaskGroup` | Compile-time data-race safety, zero thread explosion |
| Protecting shared mutable state | `actor` | Compiler-enforced isolation without manual locks |
| UI updates on macOS / iOS | `@MainActor` | Guaranteed execution on the Main Thread |
| Legacy C/Darwin blocking APIs | `DispatchQueue` | Avoids blocking Swift's cooperative thread pool |
