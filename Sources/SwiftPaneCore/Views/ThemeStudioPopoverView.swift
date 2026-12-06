import SwiftUI

struct ThemeStudioPopoverView: View {
    @Bindable var store: WorkspaceStore
    let effectiveIsDark: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Appearance (System / Light / Dark)
            VStack(alignment: .leading, spacing: 6) {
                Text("APPEARANCE")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(0.9)
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    appearanceButton(title: "System", icon: "circle.lefthalf.filled", active: store.colorSchemeOverride == nil) {
                        store.colorSchemeOverride = nil
                    }
                    appearanceButton(title: "Light", icon: "sun.max", active: store.colorSchemeOverride == .light) {
                        store.colorSchemeOverride = .light
                    }
                    appearanceButton(title: "Dark", icon: "moon", active: store.colorSchemeOverride == .dark) {
                        store.colorSchemeOverride = .dark
                    }
                }
            }

            // 2. Window Backdrop (Glass / Graphite / Contrast)
            VStack(alignment: .leading, spacing: 6) {
                Text("WINDOW SURFACE")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(0.9)
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    backdropButton(title: "Glass", theme: .systemTranslucent)
                    backdropButton(title: "Graphite", theme: .graphite)
                    backdropButton(title: "Contrast", theme: .inkPaper)
                }
            }

            Divider().opacity(0.22)

            // 3. Visual Editor Theme Swatch Grid (1-click live preview)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("EDITOR THEME")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(0.9)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(store.editorTheme.rawValue)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(EditorColorTheme.allCases) { theme in
                        themeSwatchCard(theme)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func appearanceButton(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(active ? .bold : .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(active ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(active ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
            )
            .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private func backdropButton(title: String, theme: StudioTheme) -> some View {
        let active = store.studioTheme == theme
        return Button {
            withAnimation(.snappy(duration: 0.16)) {
                store.studioTheme = theme
            }
        } label: {
            Text(title)
                .font(.caption2.weight(active ? .bold : .semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(active ? Color.primary.opacity(0.15) : Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(active ? Color.primary.opacity(0.28) : Color.primary.opacity(0.08), lineWidth: 1)
                )
                .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private func themeSwatchCard(_ theme: EditorColorTheme) -> some View {
        let active = store.editorTheme == theme
        let pal = theme.palette(forSystemDark: effectiveIsDark)

        return Button {
            withAnimation(.snappy(duration: 0.15)) {
                store.editorTheme = theme
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // Mini live syntax swatch preview
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Capsule().fill(Color(nsColor: pal.keyword)).frame(width: 22, height: 4)
                        Capsule().fill(Color(nsColor: pal.type)).frame(width: 30, height: 4)
                        Capsule().fill(Color(nsColor: pal.baseText).opacity(0.55)).frame(width: 14, height: 4)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 4) {
                        Capsule().fill(Color(nsColor: pal.member)).frame(width: 16, height: 4)
                        Capsule().fill(Color(nsColor: pal.string)).frame(width: 36, height: 4)
                        Capsule().fill(Color(nsColor: pal.number)).frame(width: 12, height: 4)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 4) {
                        Capsule().fill(Color(nsColor: pal.comment)).frame(width: 48, height: 3.5)
                        Spacer(minLength: 0)
                    }
                }
                .padding(8)
                .background(pal.canvasColor, in: .rect(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(pal.isDarkCanvas ? Color.white.opacity(0.10) : Color.black.opacity(0.10), lineWidth: 0.75)
                )

                HStack(spacing: 4) {
                    Text(theme.rawValue.replacingOccurrences(of: "SwiftPane ", with: ""))
                        .font(.system(size: 11, weight: active ? .bold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if active {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(7)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(active ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(active ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.09), lineWidth: active ? 1.5 : 1)
            )
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
    }
}
