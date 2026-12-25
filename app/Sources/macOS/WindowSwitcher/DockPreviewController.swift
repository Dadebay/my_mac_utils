import AppKit
@preconcurrency import ApplicationServices
import GlassDoKit
import SwiftUI

/// Fare Dock'taki çalışan bir uygulamanın simgesine gelince o uygulamanın
/// pencerelerini simgenin yanında gösterir.
///
/// Fareyi sürekli izlemek yerine Dock'un kendi seçimi dinleniyor: Dock
/// üzerine gelinen simgeyi Erişilebilirlik'te "seçili öğe" olarak bildiriyor.
/// Pencere listesi, küçük resim ve öne getirme `WindowSwitcherController`'dan.
@MainActor
final class DockPreviewController {
    private unowned let switcher: WindowSwitcherController

    private var observer: AXObserver?
    private var dockList: AXUIElement?
    private var dockExitSource: (any DispatchSourceProcess)?
    private var clickMonitor: Any?

    private var panel: SwitcherOverlayPanel?
    /// Farenin şu an üzerinde olduğu simge ve panelin gösterdiği simge.
    private var hoveredItem: AXUIElement?
    private var shownItem: AXUIElement?
    /// Tıklanınca kapanan panel, fare simgeden ayrılmadan yeniden açılmasın.
    private var dismissedItem: AXUIElement?

    private var hoverTask: _Concurrency.Task<Void, Never>?
    private var trackingTask: _Concurrency.Task<Void, Never>?
    private var thumbnailTask: _Concurrency.Task<Void, Never>?

    init(switcher: WindowSwitcherController) {
        self.switcher = switcher
    }

    /// Ayara ve izne göre dinlemeyi başlatır ya da durdurur.
    func refresh() {
        guard WindowSwitcherSettings.dockPreviewEnabled, switcher.hasAccessibilityPermission else {
            stop()
            return
        }
        if observer == nil { start() }
    }

    // MARK: - Dock'u dinleme

    private func start() {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return }
        let pid = dock.processIdentifier
        let children: [AXUIElement] = attribute(kAXChildrenAttribute, of: AXUIElementCreateApplication(pid)) ?? []
        guard let list = children.first(where: { attribute(kAXRoleAttribute, of: $0) == kAXListRole }) else { return }

        var created: AXObserver?
        guard AXObserverCreate(pid, dockSelectionCallback, &created) == .success, let created,
              AXObserverAddNotification(
                  created, list, kAXSelectedChildrenChangedNotification as CFString,
                  Unmanaged.passUnretained(self).toOpaque()
              ) == .success
        else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        dockList = list

        // Dock yeniden başlayınca (ayar değişikliği, çökme) eski gözlemci ölüyor.
        let exitSource = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        exitSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.restartAfterDockExit() }
        }
        exitSource.resume()
        dockExitSource = exitSource

        // Simgeye tıklamak ya da sağ tık menüsünü açmak önizlemeyi kapatır.
        // Genel izleyici kendi panelimize yapılan tıklamaları görmüyor.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dismissedItem = self?.hoveredItem
                self?.close()
            }
        }
    }

    private func stop() {
        close()
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        dockList = nil
        hoveredItem = nil
        dismissedItem = nil
        dockExitSource?.cancel()
        dockExitSource = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    private func restartAfterDockExit() {
        stop()
        _Concurrency.Task { [weak self] in
            for _ in 0..<10 {
                try? await _Concurrency.Task.sleep(for: .seconds(1))
                guard let self, self.observer == nil else { return }
                self.refresh()
            }
        }
    }

    fileprivate func selectionChanged() {
        guard let dockList else { return }
        let selected: [AXUIElement]? = attribute(kAXSelectedChildrenAttribute, of: dockList)
        hoveredItem = selected?.first
        hoverTask?.cancel()

        guard let item = hoveredItem else {
            dismissedItem = nil
            return
        }
        if let dismissedItem {
            if CFEqual(dismissedItem, item) { return }
            self.dismissedItem = nil
        }
        if let shownItem, CFEqual(shownItem, item) { return }

        // Kısa bekleme: Dock'un üzerinden geçerken ya da panele çapraz
        // giderken komşu simgeler paneli değiştirmesin.
        hoverTask = _Concurrency.Task { [weak self] in
            try? await _Concurrency.Task.sleep(for: .milliseconds(150))
            guard !_Concurrency.Task.isCancelled, NSEvent.pressedMouseButtons == 0 else { return }
            self?.show(item)
        }
    }

    // MARK: - Panel

    private func show(_ item: AXUIElement) {
        let mouse = NSEvent.mouseLocation
        let apps = runningApps(for: item)
        var windows = switcher.windowCards(for: apps)
        // Pencereleri kapalı ya da başka masaüstünde olan uygulama da kart alıyor.
        if windows.isEmpty { windows = apps.map(switcher.windowlessCard) }
        guard !windows.isEmpty,
              let dockList, let dock = cocoaFrame(of: dockList), let icon = cocoaFrame(of: item),
              let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
        else {
            close()
            return
        }

        let edge = DockPreviewGeometry.edge(dock: dock, screen: screen.frame)
        // Büyütme açıkken simge Dock şeridinden taşıyor.
        let thickness = edge.isHorizontal ? max(dock.height, icon.height) : max(dock.width, icon.width)
        let grid = DockPreviewGeometry.grid(
            count: windows.count,
            available: DockPreviewGeometry.availableSize(
                edge: edge, thickness: thickness, screen: screen.frame, visible: screen.visibleFrame)
        )
        let placement = DockPreviewGeometry.placement(
            edge: edge, icon: icon, thickness: thickness, gridSize: grid.size,
            screen: screen.frame, visible: screen.visibleFrame
        )

        let makeView = { [weak self] (windows: [SwitcherWindowInfo]) in
            DockPreviewView(windows: windows, edge: edge, columns: grid.columns, arrow: placement.arrow) { window in
                self?.close()
                self?.switcher.selectAndActivate(window)
            }
        }
        let panel = panel ?? SwitcherOverlayPanel(contentRect: .zero)
        self.panel = panel
        let hostingView = FirstMouseHostingView(rootView: makeView(windows))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.setFrame(placement.frame, display: true)
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        shownItem = item

        track(item, panelFrame: placement.frame, edge: edge, thickness: thickness, screen: screen.frame)

        thumbnailTask?.cancel()
        // İzin yokken yakalamayı denemek her gezinmede sistem penceresi açardı.
        guard switcher.hasScreenRecordingPermission else { return }
        let cards = windows
        thumbnailTask = _Concurrency.Task { [switcher] in
            var current = cards
            await switcher.loadThumbnails(for: cards, while: { !_Concurrency.Task.isCancelled }) { card, image in
                guard !_Concurrency.Task.isCancelled,
                      let index = current.firstIndex(where: { $0.id == card.id }) else { return }
                current[index].thumbnail = image
                hostingView.rootView = makeView(current)
            }
        }
    }

    /// Fare simgeden ve panelden çıkınca kapatır. Yalnızca panel açıkken çalışır.
    private func track(
        _ item: AXUIElement, panelFrame: NSRect, edge: ScreenEdge, thickness: CGFloat, screen: NSRect
    ) {
        trackingTask?.cancel()
        let panelZone = panelFrame.insetBy(dx: -DockPreviewGeometry.gap, dy: -DockPreviewGeometry.gap)
        trackingTask = _Concurrency.Task { [weak self] in
            var ticksOutside = 0
            while ticksOutside < 3 {
                try? await _Concurrency.Task.sleep(for: .milliseconds(100))
                guard !_Concurrency.Task.isCancelled, let self else { return }
                let mouse = NSEvent.mouseLocation
                // Simge her adımda yeniden okunuyor: büyütme açıkken fareyle kayıyor.
                let isInside = panelZone.contains(mouse) || self.cocoaFrame(of: item).map {
                    DockPreviewGeometry.iconZone(edge: edge, icon: $0, thickness: thickness, screen: screen)
                        .contains(mouse)
                } ?? false
                ticksOutside = isInside ? 0 : ticksOutside + 1
            }
            self?.close()
        }
    }

    private func close() {
        hoverTask?.cancel()
        trackingTask?.cancel()
        thumbnailTask?.cancel()
        shownItem = nil
        panel?.orderOut(nil)
    }

    // MARK: - Dock öğesi

    private func runningApps(for item: AXUIElement) -> [NSRunningApplication] {
        guard attribute(kAXSubroleAttribute, of: item) == kAXApplicationDockItemSubrole,
              let url: URL = attribute(kAXURLAttribute, of: item) else { return [] }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        return DockPreviewGeometry.matches(
            dockURL: url, dockBundleID: Bundle(url: url)?.bundleIdentifier,
            running: apps.map { ($0.bundleURL, $0.bundleIdentifier) }
        ).map { apps[$0] }
    }

    private func cocoaFrame(of element: AXUIElement) -> NSRect? {
        guard let frame = switcher.axFrame(element), let primary = NSScreen.screens.first else { return nil }
        return DockPreviewGeometry.cocoaRect(fromAX: frame, primaryScreenHeight: primary.frame.height)
    }

    private func attribute<Value>(_ name: String, of element: AXUIElement) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? Value
    }
}

/// `AXObserverCallback` bağlam yakalayamıyor; denetleyici `refcon`'dan geliyor.
/// Kaynak ana çalışma döngüsüne eklendiği için hep ana iş parçacığında.
private func dockSelectionCallback(
    observer: AXObserver, element: AXUIElement, notification: CFString, refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let controller = Unmanaged<DockPreviewController>.fromOpaque(refcon).takeUnretainedValue()
    MainActor.assumeIsolated { controller.selectionChanged() }
}
