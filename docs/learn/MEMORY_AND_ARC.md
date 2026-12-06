# Swift Memory, ARC & Copy-on-Write — Interactive Guide

Use this guide alongside **SwiftPane's Inspector tab** to *see* how Swift manages memory at runtime instead of guessing. Every snippet below can be pasted straight into a Swift Script in SwiftPane (`⇧⌘N`) and run with `⌘R`.

---

## 1. Stack vs. Heap (Value Types vs. Reference Types)

In Swift:
- **Value types** (`struct`, `enum`, `Int`, `Double`, `Bool`, tuples) are stored **inline on the Stack** (or inline inside their enclosing container). Assigning a value type creates an **independent copy** — zero heap allocation, zero ARC overhead.
- **Reference types** (`class`, `actor`, closures) are allocated on the **Heap**. The stack variable only holds an **8-byte pointer** (`0x6000…`) to that heap object. Assigning a class copies the *pointer*, not the object.

### Try It in SwiftPane
*(Or open `+ → From Template → Memory: Struct vs. Class & ARC`)*

```swift
import Foundation

struct PointValue {
    var x: Int
    var y: Int
}

final class CounterBox {
    var count: Int
    init(count: Int) { self.count = count }
}

// Stack value copy: p1 and p2 are completely independent
var p1 = PointValue(x: 10, y: 20)
var p2 = p1
p2.x = 99
inspect("p2", p2)

// Heap reference copy: boxA and boxB point to the EXACT same address
let boxA = CounterBox(count: 1)
let boxB = boxA
boxB.count = 42
inspect("boxA", boxA)
```

### What to Watch in the Inspector
- **Stack Frame (left)**: `p1` and `p2` show `value` badges (`16B` each) and never appear in the Heap column.
- **Heap Objects & ARC (right)**: `boxA` and `boxB` share **one** heap card with the exact same `0x…` address and **`ARC RC: 2`**.

---

## 2. Automatic Reference Counting (ARC) & Retain Cycles

Swift frees a `class` instance the exact moment its **strong reference count drops to `0`** (calling `deinit`).

A **retain cycle (memory leak)** happens when two objects hold **strong** references to each other. Even after local variables go out of scope, each object keeps the other's retain count at `1`, so `deinit` never runs and the memory is leaked for the lifetime of the app.

### Try the Leaking Example
*(Or open `+ → From Template → Memory: Retain Cycle & Leak Lab`)*

```swift
import Foundation

class Person {
    let name: String
    var apartment: Apartment?
    init(name: String) { self.name = name }
    deinit { print("\(name) deinitialized") }
}

class Apartment {
    let unit: String
    var tenant: Person? // Strong reference -> creates a retain cycle!
    init(unit: String) { self.unit = unit }
    deinit { print("Apartment \(unit) deinitialized") }
}

do {
    let john = Person(name: "John")
    let unit4A = Apartment(unit: "4A")
    john.apartment = unit4A
    unit4A.tenant = john
}
```

### What to Watch in the Inspector
- A red **MEMORY LEAK DETECTED (2 OBJECTS)** banner appears showing the exact strong reference cycle:
  `john:Person.apartment → unit4A:Apartment.tenant → john:Person`
- Both `Person` and `Apartment` heap cards show red **`LEAK • CYCLE`** badges.

### Fix It with `weak`
Change line 12 to:
```swift
weak var tenant: Person?
```
Run again (`⌘R`):
- Both `deinit` messages print in the Console.
- The red leak banner disappears and both heap cards turn green **`Deallocated`**.

### `weak` vs. `unowned` Cheat Sheet
| Reference Kind | Increments ARC RC? | Must Be Optional? | Use When |
| :--- | :--- | :--- | :--- |
| **Strong** (default) | Yes (`+1`) | No | Parent owns child |
| **`weak`** | No | Yes (`var T?`) | Referenced object may deallocate earlier (e.g. delegates, back-pointers) |
| **`unowned`** | No | No | Referenced object is guaranteed to outlive the holder (crashes if accessed after dealloc) |

---

## 3. Copy-on-Write (CoW) for `Array`, `Dictionary` & `Set`

Swift's standard collections are **value types (`struct`)** that store their elements in a **shared heap buffer**. Copying an `Array` does *not* immediately copy all its elements — Swift waits until one copy is mutated (**Copy-on-Write**), and only then allocates a fresh buffer if the buffer is shared (`isKnownUniquelyReferenced`).

### Try It in SwiftPane
*(Or open `+ → From Template → Memory: Copy-on-Write (Array)`)*

```swift
import Foundation

let original = [10, 20, 30, 40]
var sharedCopy = original        // Zero copy — shares the same heap buffer!

var mutatedCopy = original
mutatedCopy.append(50)           // Mutation triggers Copy-on-Write -> NEW buffer!
inspect("mutatedCopy", mutatedCopy)
```

### What to Watch in the Inspector
- `original` and `sharedCopy` are grouped under **one** teal **`CoW Shared ×2`** heap card at the exact same buffer address.
- `mutatedCopy` splits onto its **own** teal **`Unique Buffer`** card at a brand-new `0x…` address!

---

## 4. `MemoryLayout<T>`: Size vs. Stride

- **`size`**: Exact bytes needed to store a value of `T`.
- **`stride`**: Distance in bytes between consecutive elements of `T` in an array (includes alignment padding).

Every variable card in SwiftPane's **Stack Frame** displays its real `MemoryLayout<T>.size` (e.g., `Int` = `8B`, `PointValue` = `16B`, `class` pointer = `8B`).
