import SwiftUI
import AppKit

struct AmbientStudioBackdrop: View {
    let theme: StudioTheme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark

        ZStack {
            WindowVibrancyBackground()

            switch theme {
            case .systemTranslucent:
                Color.clear
            case .graphite:
                (isDark
                    ? Color(red: 0.10, green: 0.10, blue: 0.11).opacity(0.88)
                    : Color(red: 0.94, green: 0.94, blue: 0.95).opacity(0.90))
            case .inkPaper:
                (isDark
                    ? Color(red: 0.05, green: 0.05, blue: 0.06).opacity(0.95)
                    : Color(red: 0.98, green: 0.98, blue: 0.98).opacity(0.95))
            }
        }
        .ignoresSafeArea()
    }
}

private struct WindowVibrancyBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        // Freeze backdrop compositing when window is inactive to save GPU & battery.
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
