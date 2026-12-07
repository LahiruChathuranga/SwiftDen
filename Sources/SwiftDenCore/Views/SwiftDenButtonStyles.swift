import SwiftUI

// MARK: - Top-Bar Liquid Glass Button Styles

/// Circular Liquid Glass icon button for the floating top command bar.
/// Applies full-circle hit testing, hover feedback, press scale, and interactive Liquid Glass.
struct LiquidGlassOrbButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var size: CGFloat = 34
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        LiquidGlassOrbBody(
            configuration: configuration,
            isActive: isActive,
            size: size,
            tint: tint
        )
    }

    private struct LiquidGlassOrbBody: View {
        let configuration: Configuration
        let isActive: Bool
        let size: CGFloat
        let tint: Color?
        @State private var isHovered = false

        private var effectiveGlass: Glass {
            if let tint {
                return .regular.tint(tint).interactive()
            }
            if isActive {
                return .regular.tint(.primary.opacity(0.14)).interactive()
            }
            return .regular.interactive()
        }

        var body: some View {
            configuration.label
                .foregroundStyle(isActive ? .primary : (isHovered ? .primary : .secondary))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(.primary.opacity(configuration.isPressed ? 0.14 : (isHovered ? 0.08 : 0.0)))
                )
                .contentShape(.circle)
                .glassEffect(effectiveGlass, in: .circle)
                .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
                .animation(.snappy(duration: 0.16), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.14), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// Capsule Liquid Glass button for primary top-bar actions (Run, Stop, Auto).
/// Guarantees the entire capsule area is clickable with crisp hover/press feedback.
struct LiquidGlassCapsuleButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var isActive: Bool = false
    var horizontalPadding: CGFloat = 14
    var height: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        LiquidGlassCapsuleBody(
            configuration: configuration,
            tint: tint,
            isActive: isActive,
            horizontalPadding: horizontalPadding,
            height: height
        )
    }

    private struct LiquidGlassCapsuleBody: View {
        let configuration: Configuration
        let tint: Color?
        let isActive: Bool
        let horizontalPadding: CGFloat
        let height: CGFloat
        @State private var isHovered = false

        private var effectiveGlass: Glass {
            if let tint {
                return .regular.tint(tint).interactive()
            }
            if isActive {
                return .regular.tint(.primary.opacity(0.14)).interactive()
            }
            return .regular.interactive()
        }

        var body: some View {
            configuration.label
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .background(
                    Capsule()
                        .fill(.primary.opacity(configuration.isPressed ? 0.12 : (isHovered ? 0.06 : 0.0)))
                )
                .contentShape(.capsule)
                .glassEffect(effectiveGlass, in: .capsule)
                .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
                .animation(.snappy(duration: 0.16), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.14), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// Segment icon button for grouped controls inside a shared Liquid Glass capsule (e.g., Console | Preview).
/// Avoids glass-on-glass stacking while preserving crisp hover, active, and press feedback.
struct LiquidGlassSegmentButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var width: CGFloat = 32
    var height: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        LiquidGlassSegmentBody(
            configuration: configuration,
            isActive: isActive,
            width: width,
            height: height
        )
    }

    private struct LiquidGlassSegmentBody: View {
        let configuration: Configuration
        let isActive: Bool
        let width: CGFloat
        let height: CGFloat
        @State private var isHovered = false

        private var fillOpacity: Double {
            if configuration.isPressed { return 0.20 }
            if isActive { return isHovered ? 0.17 : 0.13 }
            return isHovered ? 0.08 : 0.0
        }

        var body: some View {
            configuration.label
                .foregroundStyle(isActive ? .primary : (isHovered ? .primary : .secondary))
                .frame(width: width, height: height)
                .background(
                    Capsule()
                        .fill(.primary.opacity(fillOpacity))
                )
                .contentShape(.capsule)
                .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
                .animation(.snappy(duration: 0.14), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

// MARK: - In-Card Surface Button Styles (Avoids Glass-on-Glass Stacking)

/// Clean circular/rounded icon button for headers inside glass panels (Editor, Preview, Console, Sidebar).
struct SurfaceIconButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var size: CGFloat = 26

    func makeBody(configuration: Configuration) -> some View {
        SurfaceIconBody(configuration: configuration, isActive: isActive, size: size)
    }

    private struct SurfaceIconBody: View {
        let configuration: Configuration
        let isActive: Bool
        let size: CGFloat
        @State private var isHovered = false

        private var fillOpacity: Double {
            if configuration.isPressed { return 0.20 }
            if isActive { return isHovered ? 0.18 : 0.14 }
            return isHovered ? 0.11 : 0.05
        }

        var body: some View {
            configuration.label
                .foregroundStyle(isActive ? .primary : (isHovered ? .primary : .secondary))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(.primary.opacity(fillOpacity))
                )
                .overlay(
                    Circle()
                        .strokeBorder(.primary.opacity(isActive ? 0.18 : (isHovered ? 0.10 : 0.0)), lineWidth: 1)
                )
                .contentShape(.circle)
                .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
                .animation(.snappy(duration: 0.14), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// Clean capsule pill button for inline actions inside glass panels (Format, Copy, Tags, Diagnostics).
struct SurfacePillButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var tint: Color = .primary
    var horizontalPadding: CGFloat = 10
    var verticalPadding: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        SurfacePillBody(
            configuration: configuration,
            isActive: isActive,
            tint: tint,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }

    private struct SurfacePillBody: View {
        let configuration: Configuration
        let isActive: Bool
        let tint: Color
        let horizontalPadding: CGFloat
        let verticalPadding: CGFloat
        @State private var isHovered = false

        private var fillOpacity: Double {
            if configuration.isPressed { return 0.22 }
            if isActive { return isHovered ? 0.19 : 0.15 }
            return isHovered ? 0.12 : 0.06
        }

        var body: some View {
            configuration.label
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isActive ? .primary : (isHovered ? .primary : .secondary))
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background(
                    Capsule()
                        .fill(tint.opacity(fillOpacity))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(tint.opacity(isActive ? 0.20 : (isHovered ? 0.10 : 0.0)), lineWidth: 1)
                )
                .contentShape(.capsule)
                .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
                .animation(.snappy(duration: 0.14), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// Hoverable circular label for Menu controls in the top command bar (clean glass orb without stray chevron).
struct LiquidGlassOrbMenuLabel: View {
    let systemImage: String
    var size: CGFloat = 34
    @State private var isHovered = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.subheadline)
            .foregroundStyle(isHovered ? .primary : .secondary)
            .frame(width: size, height: size)
            .background(
                Circle()
                    .fill(.primary.opacity(isHovered ? 0.08 : 0.0))
            )
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Hoverable circular label for Menu controls inside glass panels (e.g., Sidebar "+" button).
struct SurfaceIconMenuLabel: View {
    let systemImage: String
    var size: CGFloat = 26
    @State private var isHovered = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.caption.weight(.bold))
            .foregroundStyle(isHovered ? .primary : .secondary)
            .frame(width: size, height: size)
            .background(
                Circle()
                    .fill(.primary.opacity(isHovered ? 0.14 : 0.07))
            )
            .overlay(
                Circle()
                    .strokeBorder(.primary.opacity(isHovered ? 0.12 : 0.0), lineWidth: 1)
            )
            .contentShape(.circle)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}
