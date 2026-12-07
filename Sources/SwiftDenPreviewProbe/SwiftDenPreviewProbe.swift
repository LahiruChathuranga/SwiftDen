import AppKit
import Darwin
import Foundation

/// Lightweight out-of-process pre-flight probe for SwiftDen SwiftUI previews.
/// Loads a compiled preview `.dylib`, instantiates its SwiftUI `NSHostingView`,
/// and forces a single offscreen layout pass. If user code triggers a runtime trap
/// (`fatalError`, force-unwrap `nil!`, array out-of-bounds, infinite recursion),
/// only this isolated helper crashes — keeping the host SwiftDen IDE alive.
@main
@MainActor
struct SwiftDenPreviewProbe {
    static func main() {
        let args = CommandLine.arguments
        guard args.count >= 3 else {
            fputs("usage: SwiftDenPreviewProbe <dylib-path> <entry-symbol>\n", stderr)
            Foundation.exit(2)
        }

        let dylibPath = args[1]
        let entrySymbol = args[2]

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        guard let handle = dlopen(dylibPath, RTLD_NOW | RTLD_LOCAL) else {
            let err = dlerror().map { String(cString: $0) } ?? "Unknown dlopen error"
            fputs("dlopen error: \(err)\n", stderr)
            Foundation.exit(3)
        }

        guard let sym = dlsym(handle, entrySymbol) else {
            fputs("Failed to locate entrypoint symbol \(entrySymbol)\n", stderr)
            Foundation.exit(4)
        }

        typealias FactoryFn = @convention(c) () -> Int
        let factory = unsafeBitCast(sym, to: FactoryFn.self)
        let rawAddress = factory()

        guard let rawPtr = UnsafeRawPointer(bitPattern: rawAddress) else {
            fputs("Preview factory returned null pointer.\n", stderr)
            Foundation.exit(5)
        }

        let nsView = Unmanaged<NSView>.fromOpaque(rawPtr).takeRetainedValue()
        let hostContainer = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
        nsView.frame = hostContainer.bounds
        hostContainer.addSubview(nsView)
        // Force SwiftUI `body` evaluation and initial layout pass inside the isolated process
        hostContainer.layoutSubtreeIfNeeded()
        _ = nsView.fittingSize

        Foundation.exit(0)
    }
}
