import AppKit
import GlassDoKit
import SwiftData
import SwiftUI

private extension SidebarSelection {
    var usageFeature: UsageFeature? {
        switch self {
        case .systemMonitor: .memory
        case .network: .network
        case .battery: .battery
        case .disk: .disk
        case .processor: .processor
        case .folders: .folders
        default: nil
        }
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarSelection?

    @Query(filter: Task.activePredicate()) private var activeTasks: [Task]
    @Query(filter: Task.completedPredicate()) private var completedTasks: [Task]
    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""

    private var totalTasks: Int { activeTasks.count + completedTasks.count }
    private var systemEntries: [SidebarEntry] {
        SidebarEntry.systemEntries.filter { matches($0.title) }
    }
    private var settingsEntries: [SidebarEntry] {
        SettingsCategory.sidebarCases
            .filter { $0.searchTerms.contains(where: matches) }
            .map { SidebarSelection.settings($0).entry }
    }

    var body: some View {
        VStack(spacing: 0) {
            brand
            searchField

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if matches(SmartList.active.title) {
                        section(L10n.listsSection) {
                            navigationRow(.list(.active), count: totalTasks)
                        }
                    }

                    if !systemEntries.isEmpty {
                        section(L10n.systemSection) {
                            ForEach(systemEntries, id: \.selection) { entry in
                                navigationRow(entry.selection)
                            }
                        }
                    }

                    if !settingsEntries.isEmpty {
                        section(L10n.s("Ayarlar", "Settings", "Настройки")) {
                            ForEach(settingsEntries, id: \.selection) { entry in
                                navigationRow(entry.selection)
                            }
                        }
                    }

                    if !query.isEmpty && !matches(SmartList.active.title)
                        && systemEntries.isEmpty && settingsEntries.isEmpty {
                        Text(L10n.s("Sayfa bulunamadı", "No matching page", "Страница не найдена"))
                            .font(.app(.bodyLarge))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(minWidth: 210)
        .background(AppShellPalette.sidebar(colorScheme))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(AppShellPalette.hairline(colorScheme))
                .frame(width: 1)
        }
    }

    private var brand: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text("GlassDo")
                    .font(.app(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(L10n.appTagline)
                    .font(.app(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 18)
        // Başlık şeridi olmadığı için pencere buradan da sürüklenebiliyor.
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.tertiary)
            TextField(
                L10n.s("Sayfa ara", "Find a page", "Найти страницу"),
                text: $query
            )
            .textFieldStyle(.plain)
            .font(.app(size: 12))
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.s("Aramayı temizle", "Clear search", "Очистить поиск"))
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 31)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.045),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(AppShellPalette.hairline(colorScheme), lineWidth: 0.7)
        }
        .padding(.horizontal, 18)
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.app(size: 10, weight: .semibold))
                .tracking(1.1)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
            content()
        }
    }

    private func navigationRow(_ target: SidebarSelection, count: Int? = nil) -> some View {
        let entry = target.entry
        let isSelected = selection == target
            || (target == .list(.active) && selection == .list(.completed))

        return SidebarNavigationRow(
            title: entry.title,
            symbol: entry.symbolName,
            count: count,
            isSelected: isSelected
        ) {
            selection = target
            if case .list = target {
                UsageStore.track(.tasks, source: .mainWindow)
            } else if let feature = target.usageFeature {
                UsageStore.track(feature, source: .mainWindow)
            }
        }
    }

    private func matches(_ title: String) -> Bool {
        query.isEmpty || title.localizedCaseInsensitiveContains(query)
    }
}

private struct SidebarNavigationRow: View {
    let title: String
    let symbol: String
    let count: Int?
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.appAccent : Color.secondary)
                    .frame(width: 20)
                Text(title)
                    .font(.app(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count {
                    Text(count.formatted())
                        .font(.app(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .background {
                if isSelected || isHovering {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(isSelected
                            ? AppShellPalette.selected(colorScheme)
                            : Color.primary.opacity(0.045))
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.appAccent.opacity(0.20), lineWidth: 0.7)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
    }
}
