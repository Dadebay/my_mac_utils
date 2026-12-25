import GlassDoKit
import SwiftData
import SwiftUI

struct EdgeRailView: View {
  @Environment(EdgePanelController.self) private var controller
  @Environment(WindowSwitcherController.self) private var switcherController
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Query(filter: Task.activeTodoPredicate()) private var activeTasks: [Task]
  @Namespace private var selectionNamespace
  @State private var isDragging = false
  /// Raf ikonunun üzerinde bir dosya sürükleniyor mu.
  @State private var isShelfDropTargeted = false
  /// Üzerinde bekletme sayacı — bkz. raf ikonundaki `onChange`.
  @State private var springLoadTask: _Concurrency.Task<Void, Never>?
  @AppStorage(PanelSettings.railWidthKey) private var railWidth = Double(EdgeTokens.railWidth)

  @AppStorage(PanelSettings.showTasksIconKey) private var showTasksIcon = true
  @AppStorage(PanelSettings.showAddIconKey) private var showAddIcon = true
  @AppStorage(PanelSettings.showCompletedIconKey) private var showCompletedIcon = true
  @AppStorage(PanelSettings.showFoldersIconKey) private var showFoldersIcon = true
  @AppStorage(PanelSettings.showMemoryIconKey) private var showMemoryIcon = true
  @AppStorage(PanelSettings.showClipboardIconKey) private var showClipboardIcon = true
  @AppStorage(PanelSettings.showNetworkIconKey) private var showNetworkIcon = false
  @AppStorage(PanelSettings.showBatteryIconKey) private var showBatteryIcon = false
  @AppStorage(PanelSettings.showDiskIconKey) private var showDiskIcon = false
  @AppStorage(PanelSettings.showProcessorIconKey) private var showProcessorIcon = false
  @AppStorage(PanelSettings.showVolumeIconKey) private var showVolumeIcon = false
  @AppStorage(PanelSettings.showKeyboardCleanIconKey) private var showKeyboardCleanIcon = false
  @AppStorage(PanelSettings.showWalletIconKey) private var showWalletIcon = true
  @AppStorage(PanelSettings.showTorrentIconKey) private var showTorrentIcon = true
  @AppStorage(PanelSettings.showPinIconKey) private var showPinIcon = true
  @AppStorage(PanelSettings.showSettingsIconKey) private var showSettingsIcon = true
  @AppStorage(PanelSettings.showWindowSwitcherIconKey) private var showWindowSwitcherIcon = true

  private var iconVisibility: [Bool] {
    [
      showTasksIcon, showAddIcon, showCompletedIcon, showFoldersIcon,
      showMemoryIcon, showClipboardIcon, showNetworkIcon, showBatteryIcon, showDiskIcon,
      showProcessorIcon, showVolumeIcon, showKeyboardCleanIcon, showWalletIcon, showTorrentIcon,
      showPinIcon, showWindowSwitcherIcon, showSettingsIcon,
    ]
  }

  private var iconTransition: AnyTransition {
    reduceMotion
      ? .opacity
      : .opacity.combined(with: .scale(scale: 0.96))
  }

  private var iconAnimation: Animation {
    reduceMotion ? .easeOut(duration: 0.12) : Motion.iconVisibility
  }

  @ViewBuilder
  private var iconButtons: some View {
      if showTasksIcon {
        RailIconButton(
          systemName: "checklist", title: L10n.activeTasks, badge: activeTasks.count, isActive: controller.content == .tasks,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.tasks) }
        )
        .transition(iconTransition)
      }
      if showAddIcon {
        RailIconButton(
          systemName: "plus", title: L10n.s("Hızlı ekle", "Quick add", "Быстро добавить"), selectionNamespace: selectionNamespace,
          action: { controller.focusQuickAdd() }
        )
        .transition(iconTransition)
      }
      if showCompletedIcon {
        RailIconButton(
          systemName: "checkmark.circle", title: L10n.s("Tamamlananlar", "Completed", "Завершённые"), isActive: controller.content == .completed,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.completed) }
        )
        .transition(iconTransition)
      }
      if showFoldersIcon {
        RailIconButton(
          systemName: "tray.full", title: L10n.shelfTitle, isActive: controller.content == .folders,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.folders) }
        )
        .transition(iconTransition)
        // Panel kapalıyken raf ikonu tek başına bir bırakma hedefi:
        // önceden dar rayda hiç `onDrop` yoktu, dolayısıyla sürüklenen
        // görsel panele "varınca" ortada kabul edecek bir şey olmuyordu.
        // Üzerinde bekletmek paneli açıyor (macOS'un yaylı klasörleri
        // gibi), doğrudan bırakmak ise paneli açmadan rafa ekliyor.
        .scaleEffect(reduceMotion ? 1 : (isShelfDropTargeted ? 1.18 : 1))
        .animation(
          reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.62),
          value: isShelfDropTargeted
        )
        .onDrop(of: ShelfImporter.acceptedTypes, isTargeted: $isShelfDropTargeted) { providers in
          _Concurrency.Task {
            _ = try? await ShelfImporter.importDropped(providers)
            controller.selectContent(.folders)
          }
          return true
        }
        .onChange(of: isShelfDropTargeted) { _, targeted in
          springLoadTask?.cancel()
          guard targeted else { return }
          // Kısa gecikme: rayın üzerinden geçip giden bir sürükleme
          // paneli açıp kapatmasın.
          springLoadTask = _Concurrency.Task { @MainActor in
            try? await _Concurrency.Task.sleep(for: .milliseconds(420))
            guard !_Concurrency.Task.isCancelled, isShelfDropTargeted else { return }
            controller.selectContent(.folders)
          }
        }
      }
      if showMemoryIcon {
        RailIconButton(
          systemName: "memorychip", title: L10n.systemMonitorTitle, isActive: controller.content == .memory,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.memory) }
        )
        .transition(iconTransition)
      }
      if showClipboardIcon {
        RailIconButton(
          systemName: "doc.on.clipboard", title: L10n.s("Pano", "Clipboard", "Буфер обмена"), isActive: controller.content == .clipboard,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.clipboard) }
        )
        .transition(iconTransition)
      }
      if showNetworkIcon {
        RailIconButton(
          systemName: "globe", title: L10n.networkActivityLabel, isActive: controller.content == .network,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.network) }
        )
        .transition(iconTransition)
      }
      if showBatteryIcon {
        RailIconButton(
          systemName: "battery.100percent", title: L10n.batteryLabel, isActive: controller.content == .battery,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.battery) }
        )
        .transition(iconTransition)
      }
      if showDiskIcon {
        RailIconButton(
          systemName: "internaldrive", title: L10n.diskLabel, isActive: controller.content == .disk,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.disk) }
        )
        .transition(iconTransition)
      }
      if showProcessorIcon {
        RailIconButton(
          systemName: "cpu", title: L10n.processorLoadLabel, isActive: controller.content == .processor,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.processor) }
        )
        .transition(iconTransition)
      }
      if showVolumeIcon {
        RailIconButton(
          systemName: "speaker.wave.2", title: L10n.s("Ses", "Volume", "Звук"), isActive: controller.content == .volume,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.volume) }
        )
        .transition(iconTransition)
      }
      if showKeyboardCleanIcon {
        RailIconButton(
          systemName: "keyboard", title: L10n.keyboardCleanTitle, isActive: controller.content == .keyboardClean,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.keyboardClean) }
        )
        .transition(iconTransition)
      }
      if showWalletIcon {
        RailIconButton(
          systemName: "wallet.bifold", title: WL.pageTitle, isActive: controller.content == .wallet,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.wallet) }
        )
        .transition(iconTransition)
      }
      if showTorrentIcon {
        RailIconButton(
          systemName: "arrow.down.circle", title: "Torrent", isActive: controller.content == .torrent,
          selectionNamespace: selectionNamespace,
          action: { controller.selectContent(.torrent) }
        )
        .transition(iconTransition)
      }
      if showPinIcon {
        RailIconButton(
          systemName: controller.mode == .pinned ? "pin.fill" : "pin",
          title: controller.mode == .pinned
            ? L10n.s("Sabitlemeyi kaldır", "Unpin panel", "Открепить панель")
            : L10n.s("Paneli sabitle", "Pin panel", "Закрепить панель"),
          isActive: controller.mode == .pinned,
          selectionID: "rail-pin-selection", selectionNamespace: selectionNamespace,
          action: {
            controller.setMode(controller.mode == .pinned ? .rail : .pinned)
            UsageStore.track(.pinMode, source: .edgeRail)
          }
        )
        .transition(iconTransition)
      }
      if showWindowSwitcherIcon {
        RailIconButton(
          systemName: "rectangle.on.rectangle", title: L10n.windowSwitcherSection, selectionNamespace: selectionNamespace,
          action: { switcherController.toggleSummon() }
        )
        .transition(iconTransition)
      }
      if showSettingsIcon {
        RailIconButton(
          systemName: "gear", title: L10n.settingsTitle, selectionNamespace: selectionNamespace,
          action: { controller.openSettings?() }
        )
        .transition(iconTransition)
      }
  }

  var body: some View {
    Group {
      if controller.edge.isHorizontal {
        HStack(spacing: 0) { iconButtons }
          .frame(height: railWidth)
          .padding(.horizontal, 16)
          .overlay(alignment: .leading) { dragHandle(horizontal: true) }
      } else {
        VStack(spacing: 0) { iconButtons }
          .frame(width: railWidth)
          .padding(.vertical, 16)
          .overlay(alignment: .top) { dragHandle(horizontal: false) }
      }
    }
    .animation(iconAnimation, value: iconVisibility)
    .accessibilityElement(children: .contain)
  }

  /// Sürükleme yalnızca üstteki tutamaktan başlar. Önceki sürüm jesti bütün
  /// ray üzerine koyduğu için Button'ın press jestiyle yarışıyor, küçük fare
  /// hareketlerinde tıklamayı yutup açık widget'ı ekranda bırakabiliyordu.
  private func dragHandle(horizontal: Bool) -> some View {
    Capsule(style: .continuous)
      .fill(isDragging ? Color.white.opacity(0.42) : Color.white.opacity(0.18))
      .frame(width: horizontal ? 3 : 18, height: horizontal ? 18 : 3)
      .frame(width: horizontal ? 16 : nil, height: horizontal ? nil : 16)
      .frame(maxWidth: horizontal ? nil : .infinity, maxHeight: horizontal ? .infinity : nil)
      .contentShape(Rectangle())
      .help(L10n.s("Paneli taşı", "Move panel", "Переместить панель"))
      .gesture(
        DragGesture(minimumDistance: 4)
          .onChanged { _ in
            if !isDragging {
              isDragging = true
              controller.beginDrag()
              // Sonraki olayları pencere izleyicisi takip eder; ray kopunca
              // bu görünüm kaldırılır ve SwiftUI jesti devam edemez.
              controller.updateDrag()
            }
          }
          .onEnded { _ in
            isDragging = false
            controller.endDrag()
          }
      )
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isDragging)
  }
}
