import SwiftUI
import AppKit

public enum EditorColorTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case swiftPaneDefault = "SwiftPane Default"
    case xcodeCivic = "Xcode Civic"
    case xcodeDusk = "Xcode Dusk"
    case xcodeMidnight = "Xcode Midnight"
    case xcodeSunset = "Xcode Sunset"
    case xcodePresentation = "Xcode Presentation"
    case solarized = "Solarized"
    case dracula = "Dracula"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .swiftPaneDefault: return "sparkles"
        case .xcodeCivic: return "hammer"
        case .xcodeDusk: return "moon.stars"
        case .xcodeMidnight: return "moon.fill"
        case .xcodeSunset: return "sun.horizon"
        case .xcodePresentation: return "play.tv"
        case .solarized: return "circle.lefthalf.filled"
        case .dracula: return "wand.and.stars"
        }
    }

    public var badgeLabel: String {
        switch self {
        case .swiftPaneDefault, .solarized: return "Adaptive"
        case .xcodeSunset, .xcodePresentation: return "Light"
        case .xcodeCivic, .xcodeDusk, .xcodeMidnight, .dracula: return "Dark"
        }
    }

    public func palette(forSystemDark isDark: Bool) -> EditorThemePalette {
        switch self {
        case .swiftPaneDefault:
            if isDark {
                return EditorThemePalette(
                    isDarkCanvas: true,
                    canvasColor: Color(red: 0.03, green: 0.04, blue: 0.08).opacity(0.56),
                    baseText: NSColor(calibratedRed: 0.92, green: 0.95, blue: 0.99, alpha: 1.0),
                    keyword: NSColor(calibratedRed: 1.00, green: 0.44, blue: 0.68, alpha: 1.0),
                    type: NSColor(calibratedRed: 0.36, green: 0.86, blue: 0.98, alpha: 1.0),
                    member: NSColor(calibratedRed: 0.68, green: 0.76, blue: 1.00, alpha: 1.0),
                    attribute: NSColor(calibratedRed: 0.98, green: 0.68, blue: 0.34, alpha: 1.0),
                    number: NSColor(calibratedRed: 0.44, green: 0.94, blue: 0.74, alpha: 1.0),
                    string: NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.46, alpha: 1.0),
                    comment: NSColor(calibratedRed: 0.50, green: 0.58, blue: 0.68, alpha: 1.0),
                    insertionPoint: .white
                )
            } else {
                return EditorThemePalette(
                    isDarkCanvas: false,
                    canvasColor: Color.white.opacity(0.62),
                    baseText: NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.18, alpha: 1.0),
                    keyword: NSColor(calibratedRed: 0.76, green: 0.12, blue: 0.44, alpha: 1.0),
                    type: NSColor(calibratedRed: 0.04, green: 0.46, blue: 0.68, alpha: 1.0),
                    member: NSColor(calibratedRed: 0.28, green: 0.32, blue: 0.76, alpha: 1.0),
                    attribute: NSColor(calibratedRed: 0.74, green: 0.38, blue: 0.04, alpha: 1.0),
                    number: NSColor(calibratedRed: 0.06, green: 0.54, blue: 0.38, alpha: 1.0),
                    string: NSColor(calibratedRed: 0.78, green: 0.24, blue: 0.12, alpha: 1.0),
                    comment: NSColor(calibratedRed: 0.42, green: 0.48, blue: 0.56, alpha: 1.0),
                    insertionPoint: .black
                )
            }

        case .xcodeCivic:
            return EditorThemePalette(
                isDarkCanvas: true,
                canvasColor: Color(red: 0.12, green: 0.13, blue: 0.16).opacity(0.86),
                baseText: NSColor(calibratedRed: 0.88, green: 0.89, blue: 0.91, alpha: 1.0),
                keyword: NSColor(calibratedRed: 0.99, green: 0.37, blue: 0.64, alpha: 1.0),
                type: NSColor(calibratedRed: 0.36, green: 0.85, blue: 1.00, alpha: 1.0),
                member: NSColor(calibratedRed: 0.63, green: 0.40, blue: 0.90, alpha: 1.0),
                attribute: NSColor(calibratedRed: 0.99, green: 0.62, blue: 0.39, alpha: 1.0),
                number: NSColor(calibratedRed: 0.82, green: 0.75, blue: 0.41, alpha: 1.0),
                string: NSColor(calibratedRed: 0.99, green: 0.42, blue: 0.36, alpha: 1.0),
                comment: NSColor(calibratedRed: 0.43, green: 0.48, blue: 0.54, alpha: 1.0),
                insertionPoint: NSColor(calibratedRed: 0.99, green: 0.99, blue: 1.0, alpha: 1.0)
            )

        case .xcodeDusk:
            return EditorThemePalette(
                isDarkCanvas: true,
                canvasColor: Color(red: 0.11, green: 0.12, blue: 0.15).opacity(0.88),
                baseText: NSColor(calibratedRed: 0.93, green: 0.93, blue: 0.95, alpha: 1.0),
                keyword: NSColor(calibratedRed: 0.70, green: 0.10, blue: 0.37, alpha: 1.0).blended(withFraction: 0.38, of: .white) ?? .systemPink,
                type: NSColor(calibratedRed: 0.51, green: 0.75, blue: 0.34, alpha: 1.0),
                member: NSColor(calibratedRed: 0.49, green: 0.69, blue: 0.93, alpha: 1.0),
                attribute: NSColor(calibratedRed: 0.78, green: 0.49, blue: 0.28, alpha: 1.0),
                number: NSColor(calibratedRed: 0.47, green: 0.43, blue: 0.84, alpha: 1.0),
                string: NSColor(calibratedRed: 0.86, green: 0.17, blue: 0.22, alpha: 1.0).blended(withFraction: 0.22, of: .white) ?? .systemRed,
                comment: NSColor(calibratedRed: 0.25, green: 0.71, blue: 0.27, alpha: 1.0),
                insertionPoint: .white
            )

        case .xcodeMidnight:
            return EditorThemePalette(
                isDarkCanvas: true,
                canvasColor: Color(red: 0.03, green: 0.04, blue: 0.07).opacity(0.92),
                baseText: NSColor(calibratedRed: 0.96, green: 0.97, blue: 1.00, alpha: 1.0),
                keyword: NSColor(calibratedRed: 0.83, green: 0.09, blue: 0.58, alpha: 1.0).blended(withFraction: 0.22, of: .white) ?? .systemPink,
                type: NSColor(calibratedRed: 0.14, green: 0.95, blue: 0.95, alpha: 1.0),
                member: NSColor(calibratedRed: 0.44, green: 0.68, blue: 1.00, alpha: 1.0),
                attribute: NSColor(calibratedRed: 1.00, green: 0.73, blue: 0.25, alpha: 1.0),
                number: NSColor(calibratedRed: 0.47, green: 0.43, blue: 1.00, alpha: 1.0),
                string: NSColor(calibratedRed: 1.00, green: 0.17, blue: 0.22, alpha: 1.0).blended(withFraction: 0.20, of: .white) ?? .systemRed,
                comment: NSColor(calibratedRed: 0.25, green: 0.80, blue: 0.27, alpha: 1.0),
                insertionPoint: NSColor(calibratedRed: 0.14, green: 0.95, blue: 0.95, alpha: 1.0)
            )

        case .xcodeSunset:
            return EditorThemePalette(
                isDarkCanvas: false,
                canvasColor: Color(red: 1.00, green: 0.99, blue: 0.95).opacity(0.92),
                baseText: NSColor(calibratedRed: 0.12, green: 0.10, blue: 0.10, alpha: 1.0),
                keyword: NSColor(calibratedRed: 0.16, green: 0.27, blue: 0.44, alpha: 1.0),
                type: NSColor(calibratedRed: 0.71, green: 0.27, blue: 0.00, alpha: 1.0),
                member: NSColor(calibratedRed: 0.28, green: 0.42, blue: 0.62, alpha: 1.0),
                attribute: NSColor(calibratedRed: 0.58, green: 0.28, blue: 0.04, alpha: 1.0),
                number: NSColor(calibratedRed: 0.47, green: 0.12, blue: 0.24, alpha: 1.0),
                string: NSColor(calibratedRed: 0.87, green: 0.03, blue: 0.02, alpha: 1.0),
                comment: NSColor(calibratedRed: 0.76, green: 0.45, blue: 0.13, alpha: 1.0),
                insertionPoint: .black
            )

        case .xcodePresentation:
            return EditorThemePalette(
                isDarkCanvas: false,
                canvasColor: Color.white.opacity(0.96),
                baseText: NSColor(calibratedRed: 0.05, green: 0.05, blue: 0.08, alpha: 1.0),
                keyword: NSColor(calibratedRed: 0.67, green: 0.05, blue: 0.57, alpha: 1.0),
                type: NSColor(calibratedRed: 0.11, green: 0.39, blue: 0.54, alpha: 1.0),
                member: NSColor(calibratedRed: 0.22, green: 0.30, blue: 0.68, alpha: 1.0),
                attribute: NSColor(calibratedRed: 0.52, green: 0.29, blue: 0.03, alpha: 1.0),
                number: NSColor(calibratedRed: 0.11, green: 0.00, blue: 0.81, alpha: 1.0),
                string: NSColor(calibratedRed: 0.77, green: 0.10, blue: 0.09, alpha: 1.0),
                comment: NSColor(calibratedRed: 0.00, green: 0.45, blue: 0.00, alpha: 1.0),
                insertionPoint: .black
            )

        case .solarized:
            if isDark {
                return EditorThemePalette(
                    isDarkCanvas: true,
                    canvasColor: Color(red: 0.00, green: 0.17, blue: 0.21).opacity(0.90),
                    baseText: NSColor(calibratedRed: 0.58, green: 0.63, blue: 0.63, alpha: 1.0),
                    keyword: NSColor(calibratedRed: 0.52, green: 0.60, blue: 0.00, alpha: 1.0),
                    type: NSColor(calibratedRed: 0.71, green: 0.54, blue: 0.00, alpha: 1.0),
                    member: NSColor(calibratedRed: 0.15, green: 0.55, blue: 0.82, alpha: 1.0),
                    attribute: NSColor(calibratedRed: 0.80, green: 0.29, blue: 0.09, alpha: 1.0),
                    number: NSColor(calibratedRed: 0.83, green: 0.21, blue: 0.51, alpha: 1.0),
                    string: NSColor(calibratedRed: 0.16, green: 0.63, blue: 0.60, alpha: 1.0),
                    comment: NSColor(calibratedRed: 0.35, green: 0.43, blue: 0.46, alpha: 1.0),
                    insertionPoint: NSColor(calibratedRed: 0.58, green: 0.63, blue: 0.63, alpha: 1.0)
                )
            } else {
                return EditorThemePalette(
                    isDarkCanvas: false,
                    canvasColor: Color(red: 0.99, green: 0.96, blue: 0.89).opacity(0.92),
                    baseText: NSColor(calibratedRed: 0.35, green: 0.43, blue: 0.46, alpha: 1.0),
                    keyword: NSColor(calibratedRed: 0.52, green: 0.60, blue: 0.00, alpha: 1.0),
                    type: NSColor(calibratedRed: 0.71, green: 0.54, blue: 0.00, alpha: 1.0),
                    member: NSColor(calibratedRed: 0.15, green: 0.55, blue: 0.82, alpha: 1.0),
                    attribute: NSColor(calibratedRed: 0.80, green: 0.29, blue: 0.09, alpha: 1.0),
                    number: NSColor(calibratedRed: 0.83, green: 0.21, blue: 0.51, alpha: 1.0),
                    string: NSColor(calibratedRed: 0.16, green: 0.63, blue: 0.60, alpha: 1.0),
                    comment: NSColor(calibratedRed: 0.58, green: 0.63, blue: 0.63, alpha: 1.0),
                    insertionPoint: NSColor(calibratedRed: 0.35, green: 0.43, blue: 0.46, alpha: 1.0)
                )
            }

        case .dracula:
            return EditorThemePalette(
                isDarkCanvas: true,
                canvasColor: Color(red: 0.16, green: 0.16, blue: 0.21).opacity(0.90),
                baseText: NSColor(calibratedRed: 0.97, green: 0.97, blue: 0.95, alpha: 1.0),
                keyword: NSColor(calibratedRed: 1.00, green: 0.47, blue: 0.78, alpha: 1.0),
                type: NSColor(calibratedRed: 0.55, green: 0.91, blue: 0.99, alpha: 1.0),
                member: NSColor(calibratedRed: 0.31, green: 0.98, blue: 0.48, alpha: 1.0),
                attribute: NSColor(calibratedRed: 1.00, green: 0.72, blue: 0.42, alpha: 1.0),
                number: NSColor(calibratedRed: 0.74, green: 0.58, blue: 0.98, alpha: 1.0),
                string: NSColor(calibratedRed: 0.95, green: 0.98, blue: 0.55, alpha: 1.0),
                comment: NSColor(calibratedRed: 0.38, green: 0.45, blue: 0.64, alpha: 1.0),
                insertionPoint: NSColor(calibratedRed: 1.00, green: 0.47, blue: 0.78, alpha: 1.0)
            )
        }
    }
}

public struct EditorThemePalette: @unchecked Sendable {
    public let isDarkCanvas: Bool
    public let canvasColor: Color
    public let baseText: NSColor
    public let keyword: NSColor
    public let type: NSColor
    public let member: NSColor
    public let attribute: NSColor
    public let number: NSColor
    public let string: NSColor
    public let comment: NSColor
    public let insertionPoint: NSColor
}
