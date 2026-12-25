import AppKit
import Testing
@testable import GlassDoKit

struct DockPreviewGeometryTests {
    private typealias Geometry = DockPreviewGeometry
    private let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    private let visible = NSRect(x: 0, y: 0, width: 1440, height: 870)

    @Test("Alttaki Dock'ta panel Dock'un üstünde, ok simgenin ortasında")
    func bottomDock() {
        let icon = NSRect(x: 700, y: 0, width: 50, height: 68)
        let grid = Geometry.grid(count: 2, available: CGSize(width: 1400, height: 780))
        let result = Geometry.placement(
            edge: .bottom, icon: icon, thickness: 68, gridSize: grid.size, screen: screen, visible: visible
        )
        #expect(grid.columns == 2)
        #expect(result.frame.minY == 68 + Geometry.gap)
        #expect(result.frame.minX + result.arrow == icon.midX)
        // Fare simgeden panele geçerken arada boşluk kalmıyor.
        let zone = Geometry.iconZone(edge: .bottom, icon: icon, thickness: 68, screen: screen)
        #expect(zone.maxY == result.frame.minY)
    }

    @Test("Gizlenen Dock'un ekran dışındaki simgesi negatif koordinatlı ekranda paneli kaydırmaz")
    func hiddenDockOnSecondScreen() {
        let second = NSRect(x: -1920, y: 0, width: 1920, height: 1080)
        let icon = Geometry.cocoaRect(
            fromAX: CGRect(x: -1815, y: 1085, width: 52, height: 68), primaryScreenHeight: 1080
        )
        #expect(icon.maxY < second.minY)
        let result = Geometry.placement(
            edge: .bottom, icon: icon, thickness: 68, gridSize: CGSize(width: 448, height: 204),
            screen: second, visible: second
        )
        #expect(second.contains(result.frame))
        #expect(result.frame.minX + result.arrow == icon.midX)
    }

    @Test("Yandaki Dock'ta panel içeri doğru açılır ve ekranda kalır", arguments: [ScreenEdge.leading, .trailing])
    func sideDock(edge: ScreenEdge) {
        let x: CGFloat = edge == .leading ? 0 : 1372
        let dock = NSRect(x: x, y: 100, width: 68, height: 700)
        #expect(Geometry.edge(dock: dock, screen: screen) == edge)

        let icon = NSRect(x: x, y: 780, width: 68, height: 50)
        let result = Geometry.placement(
            edge: edge, icon: icon, thickness: 68, gridSize: CGSize(width: 232, height: 204),
            screen: screen, visible: visible
        )
        #expect(visible.contains(result.frame))
        #expect(!result.frame.intersects(dock))
        #expect(result.frame.maxY - result.arrow == icon.midY)
    }

    @Test("Çok sayıda pencere alt satıra iner, panel ekrandan taşmaz")
    func manyWindows() {
        let available = Geometry.availableSize(edge: .bottom, thickness: 68, screen: screen, visible: visible)
        let grid = Geometry.grid(count: 60, available: available)
        #expect(grid.columns == 6)
        #expect(grid.size.width <= available.width)
        #expect(grid.size.height == available.height)
        let result = Geometry.placement(
            edge: .bottom, icon: NSRect(x: 1380, y: 0, width: 50, height: 68), thickness: 68,
            gridSize: grid.size, screen: screen, visible: visible
        )
        #expect(visible.contains(result.frame))
    }

    @Test("Simge önce yolla, bulunamazsa paket kimliğiyle eşleşir")
    func appMatching() {
        let installed = URL(filePath: "/Applications/GlassDo.app")
        let debug = URL(filePath: "/tmp/GlassDo-macOS.app")
        let safari = URL(filePath: "/System/Cryptexes/App/System/Applications/Safari.app")
        let running: [(url: URL?, bundleID: String?)] = [
            (installed, "glassdo"), (debug, "glassdo"), (safari, "com.apple.Safari"),
        ]
        #expect(Geometry.matches(dockURL: debug, dockBundleID: "glassdo", running: running) == [1])
        #expect(Geometry.matches(
            dockURL: URL(filePath: "/Applications/Safari.app"), dockBundleID: "com.apple.Safari", running: running
        ) == [2])
        #expect(Geometry.matches(
            dockURL: URL(filePath: "/Applications/Notes.app"), dockBundleID: nil, running: running
        ).isEmpty)
    }
}
