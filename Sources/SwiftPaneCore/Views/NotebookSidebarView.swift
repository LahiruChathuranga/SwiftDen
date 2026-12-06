import SwiftUI

struct NotebookSidebarView: View {
    @Bindable var store: WorkspaceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header + Quick New Buttons
            HStack {
                Text("PLAYGROUNDS")
                    .font(.caption2.weight(.heavy))
                    .tracking(1.3)
                    .foregroundStyle(.secondary)
                Spacer()

                Menu {
                    Button {
                        store.createNewNotebook(isSwiftUI: true)
                    } label: {
                        Label("New SwiftUI Playground", systemImage: "sparkles.rectangle.stack")
                    }
                    Button {
                        store.createNewNotebook(isSwiftUI: false)
                    } label: {
                        Label("New Swift Script", systemImage: "terminal")
                    }
                    Divider()
                    Menu("From Template") {
                        ForEach(PlaygroundTemplate.all) { template in
                            Button {
                                store.createNotebook(from: template)
                            } label: {
                                Label(template.title, systemImage: template.icon)
                            }
                        }
                    }
                } label: {
                    SurfaceIconMenuLabel(systemImage: "plus", size: 26)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Create New Playground (⌘N)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            // Search Field Pill
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Filter notebooks…", text: $store.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.caption)
                if !store.searchQuery.isEmpty {
                    Button {
                        store.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.primary.opacity(0.07), in: .capsule)
            .padding(.horizontal, 12)

            // Tag Filter Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.availableTags, id: \.self) { tag in
                        let active = store.selectedTagFilter == tag
                        Button {
                            withAnimation(.snappy) {
                                store.selectedTagFilter = tag
                            }
                        } label: {
                            Text(tag)
                                .font(.caption2.weight(active ? .bold : .medium))
                        }
                        .buttonStyle(SurfacePillButtonStyle(isActive: active, horizontalPadding: 10, verticalPadding: 4))
                    }
                }
                .padding(.horizontal, 12)
            }

            // Notebook List
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(store.filteredNotebooks) { item in
                        notebookRow(item)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
        .frame(width: 248)
        .background {
            Color.clear
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
        }
        .clipShape(.rect(cornerRadius: 22))
    }

    private func notebookRow(_ item: PlaygroundNotebook) -> some View {
        let isSelected = store.currentNotebook?.id == item.id
        let isViewMode = item.resolvesToSwiftUIPreview

        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                store.selectNotebook(item)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isViewMode ? "macwindow.on.rectangle" : "terminal")
                    .font(.subheadline)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: 26, height: 26)
                    .background(.primary.opacity(isSelected ? 0.12 : 0.06), in: .rect(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(item.title)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                            .lineLimit(1)
                        if item.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(.orange)
                        }
                    }
                    Text("\(item.tag) • \(item.updatedAt.formatted(.relative(presentation: .named)))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.primary.opacity(0.10) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.primary.opacity(0.18) : Color.clear, lineWidth: 1)
            )
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                store.togglePin(item)
            } label: {
                Label(item.isPinned ? "Unpin" : "Pin to Top", systemImage: "pin")
            }
            Button {
                store.duplicateNotebook(item)
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            if store.notebooks.count > 1 {
                Divider()
                Button(role: .destructive) {
                    store.deleteNotebook(item)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }
}
