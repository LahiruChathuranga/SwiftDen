<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="SwiftDen App Icon" />
</p>

<h1 align="center">SwiftDen</h1>

<p align="center">
  <strong>Native macOS Swift &amp; SwiftUI Playground IDE built in macOS Liquid Glass design.</strong>
</p>

<p align="center">
  <a href="https://github.com/LahiruChathuranga/SwiftDen/releases/latest">
    <img src="https://img.shields.io/badge/release-v1.6.4-blue?style=flat-square" alt="Release v1.6.4" />
  </a>
  <img src="https://img.shields.io/badge/platform-macOS%2026%2B-black?style=flat-square&logo=apple" alt="macOS 26+" />
  <img src="https://img.shields.io/badge/Swift-6.4-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.4" />
  <img src="https://img.shields.io/badge/license-MIT-green?style=flat-square" alt="MIT License" />
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/swiftden-swiftui-preview.png" />
    <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/swiftden-light-mode.png" />
    <img src="docs/screenshots/swiftden-swiftui-preview.png" alt="SwiftDen Workspace" width="900" />
  </picture>
</p>

## Screenshots

| Dark Mode — Live SwiftUI Preview | Light Mode — Script Runner & Inline Results |
| :---: | :---: |
| ![Dark Mode Live SwiftUI Preview](docs/screenshots/swiftden-swiftui-preview.png) | ![Light Mode Script Runner](docs/screenshots/swiftden-light-mode.png) |

## Why SwiftDen? (vs. Xcode Playgrounds)

| Capability | SwiftDen | Xcode Playgrounds |
| :--- | :--- | :--- |
| **Live Visual Memory Map** (Stack vs. Heap, `0x…` addresses, `MemoryLayout`) | ✅ Built-in | ❌ Requires Instruments |
| **Automatic Retain Cycle & Leak Detector** (`Person ⇄ Apartment` + `Deallocated` badges) | ✅ Automatic on Run | ❌ Requires Instruments |
| **Copy-on-Write (`Array`) Buffer Sharing & Split Visualization** | ✅ Built-in | ❌ Not available |
| **Concurrency & Thread Swimlanes** (`Main Thread` vs. Cooperative Pool + RAM sparkline) | ✅ Built-in (`trace` / `span`) | ❌ Requires Instruments |
| **1-Line Swift Package Imports** (`// package: url @ 1.2.0`) | ✅ Single-file comment | ❌ Requires Package/Project setup |
| **Independent Preview Light/Dark Toggle & `@2x` PNG Snapshot Export** | ✅ 1-click Copy / Export | ❌ Not built-in |
| **1-Click Visual Theme Studio** (8 Xcode-grade live swatches + Liquid Glass chrome) | ✅ Live popover | ⚠️ Settings menu only |
| **App Footprint & Launch Speed** | ✅ ~3.5 MB, instant launch | ⚠️ Multi-GB IDE + indexing |

## Features

- **Native Liquid Glass macOS Chrome & 8 Xcode-Style Editor Themes**: Translucent macOS window vibrancy with **Light, Dark & System** appearance sync, three neutral studio backdrops, and **8 curated syntax color themes** (*SwiftDen Default*, *Xcode Civic*, *Xcode Dusk*, *Xcode Midnight*, *Xcode Sunset*, *Xcode Presentation*, *Solarized*, *Dracula*) switchable from the top-bar Palette menu or `⌘K`.
- **Memory & Concurrency Inspector (`Inspector` tab)**: Designed for Swift learners & debugging — visualizes **Stack vs. Heap** allocations, real hex memory addresses (`0x…`), live **ARC retain counts** with automatic **Retain Cycle & Leak Detection**, **Copy-on-Write (`Array`) buffer sharing & splitting**, **Thread Swimlane timelines** (`Main Thread` vs. Cooperative Pool & GCD workers with `trace(...)`, sync `span(...)`, and `await span(...)`), and real OS process memory/thread telemetry (`proc_pidinfo`).
- **Command Palette (`⌘K`) & Curated Templates**: Floating Liquid Glass quick-switcher for notebooks, actions, appearance modes, and **12 starter templates** (including *Struct vs. Class & ARC*, *ARC Retain Cycle & Leak*, *Copy-on-Write Array*, *GCD Serial vs. Concurrent*, *Thread Swimlanes*, and *Actor & MainActor Hops*).
- **Dual Swift Execution Engine + Live Typechecking**:
  - **Live SwiftUI Preview (`~0.48s` warm rebuild)**: Interactive `NSHostingView` hot-mounting with **independent Light/Dark preview mode**, **50%–200% zoom**, and **`@2x` Retina PNG Copy & Export**.
  - **Swift Script Runner**: Top-level Swift scripts execute via `xcrun swift` with real-time streaming stdout/stderr, execution timing (`ms`), and instant process termination (`Stop`).
  - **Live Background Diagnostics (`swiftc -typecheck`)**: Detects syntax and type errors as you type before you click Run, rendered inline with line highlights and click-to-inspect popovers.
- **Pro AppKit Code Editor + `sourcekit-lsp` IntelliSense**: Monospaced SF Mono editor with real **`sourcekit-lsp` autocomplete** (`.` / `⌃Space` / `⌥Esc`) and **Quick Help (`⌥`-click / `⌃⌘/`)**, **Multi-Cursor editing** (`⌥⌘E` next occurrence, `⌃⇧↑`/`↓`, `⌃⇧`-click), **pro line-editing shortcuts** (`⌘D` duplicate, `⌥↑`/`↓` move, `⇧⌘K` delete, `⌘]`/`[` indent/outdent, `⌘↩`/`⇧⌘↩` insert line, `⌘L` select line, `⌘/` comment), Swift 6 syntax highlighting, matching brackets, smart auto-pairing, native Find & Replace (`⌘F`), `swift format` (`⌘I`), and **Inline Results Margin** (`⌥⌘I`).
- **Draggable Split Layout**: Native macOS `HSplitView` and `VSplitView` dividers between Editor, Live Preview, and Console Drawer.
- **Swift Package Dependencies**: Import local or remote Swift packages right from a script using top-of-file directives:
  - `// package: /path/to/LocalPackage`
  - `// package: https://github.com/apple/swift-algorithms.git @ 1.2.0 product: Algorithms`
- **Live `print()` Capture in SwiftUI Previews**: `print(...)` calls triggered inside interactive SwiftUI preview buttons stream directly into the Console Drawer.
- **Clickable Error Chips**: Compiler errors and warnings appear as pills in the Console Drawer — click any pill to jump straight to that line in the editor.
- **Local Notebook Library**: Automatically saved in `~/Library/Application Support/SwiftDen/notebooks_v1.json` with search, tag filters, pinning, duplication, and `.swift` file export.

## Learn Swift with SwiftDen

All **7 interactive, runnable developer lessons** are built directly into SwiftDen (click **Learn Swift** in the sidebar or press **`⇧⌘L`**) with 1-click **"Try in SwiftDen"** — and are also available as Markdown guides:

| Guide | Topics Covered |
| :--- | :--- |
| [Memory, ARC & Copy-on-Write](docs/learn/MEMORY_AND_ARC.md) | Stack vs. Heap, real hex addresses, ARC retain counts, Retain Cycles (`weak` vs. `unowned`), Copy-on-Write (`Array`), `MemoryLayout<T>` |
| [Concurrency, Threads & Queues](docs/learn/CONCURRENCY_AND_THREADS.md) | GCD Serial vs. Concurrent Queues, Swift 6 `async`/`await` & `TaskGroup`, Cooperative Thread Pool, `Actor` isolation, `@MainActor` hops |
| [SwiftDen Power User Guide](docs/learn/SWIFTDEN_POWER_GUIDE.md) | `inspect` / `trace` / `span` helpers, `// package:` imports, `sourcekit-lsp` autocomplete, `⌘K` Command Palette, `@2x` PNG export, Theme Studio |

## Requirements

- macOS 26.0+
- Xcode Command Line Tools (`xcrun swift` / `xcrun swiftc`)

## Installation

### Option 1: Direct DMG Download (Recommended)
1. Download **`SwiftDen-1.6.4.dmg`** from the [Releases](https://github.com/LahiruChathuranga/SwiftDen/releases/latest) page.
2. Open the styled `.dmg` and drag **SwiftDen.app** into **Applications**.
3. Because releases are currently ad-hoc signed, if macOS Gatekeeper warns on first launch, run:
   ```zsh
   xattr -cr /Applications/SwiftDen.app
   ```
   or right-click **SwiftDen.app** → **Open**.

### Option 2: Homebrew Cask
```zsh
brew tap lahiruchathuranga/swiftden https://github.com/LahiruChathuranga/SwiftDen
brew trust lahiruchathuranga/swiftden
brew install --cask lahiruchathuranga/swiftden/swiftden
```

*(Built-in update checker: choose **SwiftDen → Check for Updates…** or press `⌘K` → `Check for Updates`.)*

## Build from Source

```zsh
git clone https://github.com/LahiruChathuranga/SwiftDen.git
cd SwiftDen

# Run tests
swift test

# Build SwiftDen.app in dist/ (set INSTALL_LOCAL=1 to also copy to ~/Applications)
INSTALL_LOCAL=1 zsh Scripts/package_app.sh

# Build installable DMG (dist/SwiftDen-<version>.dmg)
zsh Scripts/create_dmg.sh
```

Or open `Package.swift` directly in Xcode:

```zsh
open Package.swift
```

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘K` | Open Command Palette |
| `⇧⌘L` | Open In-App Learn Swift Guide |
| `⌃Space` / `⌥Esc` | Trigger `sourcekit-lsp` Autocomplete |
| `⌥`-Click / `⌃⌘/` | Show `sourcekit-lsp` Quick Help (Type & Docs) |
| `⌥⌘E` | Select Word / Add Next Occurrence (Multi-Cursor) |
| `⌃⇧↑` / `⌃⇧↓` / `⌃⇧`-Click | Add Multi-Cursor Above / Below / at Click (`Esc` to exit) |
| `⌘R` | Build & Run Current Playground |
| `⌘.` | Stop Running Execution |
| `⇧⌘R` | Toggle Auto-Run on Edit (0.85s debounce) |
| `⌘/` | Toggle Line / Selection Comment |
| `⌘D` / `⇧⌥↓` | Duplicate Line or Selection |
| `⌥↑` / `⌥↓` | Move Line(s) Up / Down |
| `⇧⌘K` | Delete Line(s) |
| `⌘]` / `⌘[` | Indent / Outdent Line(s) (also `⇧Tab`) |
| `⌘↩` / `⇧⌘↩` | Insert Indented Line Below / Above |
| `⌘L` | Select Line (press again to extend) |
| `⌘I` | Format Swift Code (`swift format`) |
| `⌥⌘I` | Toggle Inline Results Margin |
| `⌘F` | Find & Replace in Editor |
| `⌘N` | New SwiftUI Playground |
| `⇧⌘N` | New Swift Script |
| `⌘0` | Toggle Playgrounds Sidebar |
| `⌥⌘P` | Toggle Live SwiftUI Preview Pane |
| `⇧⌘Y` | Toggle Console Drawer |
| `⌘=` / `⌘-` | Increase / Decrease Editor Font Size |
| `⇧⌘E` | Export Current Playground as `.swift` |

## Reporting Issues

Found a bug or have a feature idea? Open an issue on GitHub:

- **Report a Bug**: [Open a Bug Report](https://github.com/LahiruChathuranga/SwiftDen/issues/new?template=bug_report.md) — include your macOS version, `swift --version`, steps to reproduce, and screenshots/console output if possible.
- **Request a Feature**: [Open a Feature Request](https://github.com/LahiruChathuranga/SwiftDen/issues/new?template=feature_request.md) — describe the workflow or capability you'd like to see.
- Please check [existing issues](https://github.com/LahiruChathuranga/SwiftDen/issues) first to avoid duplicates.

## Contributing & Pull Requests

SwiftDen is open source and contributions are very welcome!

1. **Fork** the repo and clone your fork:
   ```zsh
   git clone https://github.com/<your-username>/SwiftDen.git
   cd SwiftDen
   ```
2. **Create a branch** for your change:
   ```zsh
   git checkout -b feat/my-improvement
   ```
3. **Make your edits** and run the test suite to verify everything passes:
   ```zsh
   swift test
   ```
4. **Commit & push** your branch:
   ```zsh
   git add .
   git commit -m "Add my improvement"
   git push origin feat/my-improvement
   ```
5. **Open a Pull Request** against `main` on [LahiruChathuranga/SwiftDen](https://github.com/LahiruChathuranga/SwiftDen/pulls) — link any related issue (e.g. `Closes #12`) and attach screenshots for UI changes.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the full contributor guide and project structure.

## License

MIT — see [LICENSE](LICENSE).
