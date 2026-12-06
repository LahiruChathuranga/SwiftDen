# SwiftPane Power User Guide

Get the most out of **SwiftPane** for daily SwiftUI prototyping, algorithm benchmarking, and Swift learning.

---

## 1. Built-In Script Helpers (Zero Imports Required)

When running any Swift Script in SwiftPane, these helpers are automatically available:

| Helper | Purpose | Example |
| :--- | :--- | :--- |
| `inspect("name", value)` | Re-snapshots a variable's Stack/Heap address & ARC count after mutation | `arr.append(5); inspect("arr", arr)` |
| `trace("label")` | Marks a timestamped event on the active thread's swimlane | `trace("Joined tasks")` |
| `span("label") { ... }` | Measures a synchronous block (e.g. GCD `DispatchQueue`) as a swimlane bar | `span("Serial #1") { ... }` |
| `await span("label") { ... }` | Measures an `async` block (`Task` / `TaskGroup` / `Actor`) as a swimlane bar | `await span("Fetch") { ... }` |

---

## 2. Importing Swift Packages in 1 Line (`// package:`)

Add a directive at the top of any Swift script — SwiftPane automatically generates a cached SwiftPM runner behind the scenes:

```swift
// Remote GitHub package (HTTPS or SSH)
// package: https://github.com/apple/swift-algorithms.git @ 1.2.0 product: Algorithms
import Algorithms

let chunks = [1, 2, 3, 4, 5, 6].chunks(ofCount: 2)
print(chunks.map(Array.init))
```

```swift
// Local Swift Package on your Mac
// package: ~/Developer/MyLocalKit product: MyLocalKit
import MyLocalKit
```

---

## 3. Editor & Autocomplete Power Tips

- **`sourcekit-lsp` Autocomplete**: Triggers automatically after typing `.` (member access), or press **`⌃Space`** / **`⌥Esc`** anywhere. Use `↑`/`↓`, `Tab`/`Return` to accept, and `Esc` to dismiss.
- **Live Background Typechecking**: Syntax and type errors appear inline as you type (~125 ms warm) before you ever click Run. Click any inline error pill to open a full-message popover with a **Copy** button.
- **Command Palette (`⌘K`)**: Fuzzy-search notebooks, templates, actions, and themes without touching the mouse.
- **Smart Editing**:
  - `⌘/` toggles `// ` comments on the current line or multi-line selection.
  - `⌘I` formats code with Xcode's `swift format`.
  - Auto-pairs `()`, `{}`, `[]`, `""` (including wrapping selected text and deleting empty pairs on Backspace).
  - Matching brackets highlight automatically next to the caret.

---

## 4. Live SwiftUI Preview Tips

- **Auto-Detection**: Any notebook containing a `struct ...: View` automatically mounts interactively in the **Preview** pane (`PlaygroundView` is prioritized, then `ContentView`, then the first non-private `View`).
- **Independent Appearance**: Click the sun/moon icon in the Preview header to test your SwiftUI view in Light or Dark Mode independently of the IDE.
- **Zoom & Snapshots**: Zoom `50%`–`200%` (click the percentage pill to reset to `100%`), and click the camera icon to **Copy** or **Export** a `@2x` Retina PNG snapshot.

---

## 5. Theme Studio (1-Click Live Preview)

Click the top-bar **Palette** button to open the **Theme Studio** popover:
- Switch **System / Light / Dark** appearance
- Switch **Glass / Graphite / Contrast** window surface
- Click through all **8 Xcode-style Editor Color Themes** (*Default*, *Xcode Civic*, *Xcode Dusk*, *Xcode Midnight*, *Xcode Sunset*, *Xcode Presentation*, *Solarized*, *Dracula*) with live syntax swatches while the popover stays open.
