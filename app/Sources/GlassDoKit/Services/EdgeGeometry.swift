import AppKit

public enum ScreenEdge: String, Sendable, CaseIterable, Hashable {
    case leading, trailing, top, bottom

    public var isHorizontal: Bool { self == .top || self == .bottom }
}

public enum EdgeGeometry {

    /// Kaydedilmiş bir widget kısmen ekrana değse bile tamamı erişilebilir kalmalı.
    public static func clampedWidgetFrame(_ frame: NSRect, visible: NSRect) -> NSRect {
        let width = min(frame.width, visible.width)
        let height = min(frame.height, visible.height)
        return NSRect(
            x: min(max(frame.minX, visible.minX), visible.maxX - width),
            y: min(max(frame.minY, visible.minY), visible.maxY - height),
            width: width, height: height
        )
    }

    public static func clampedTop(_ top: CGFloat, height: CGFloat, visible: NSRect) -> CGFloat {
        min(max(top, visible.minY), visible.maxY - height)
    }

    public static func railFrame(
        edge: ScreenEdge, top: CGFloat, height: CGFloat,
        width: CGFloat = EdgeTokens.railWidth, visible: NSRect
    ) -> NSRect {
        switch edge {
        case .leading, .trailing:
            let x = edge == .trailing ? visible.maxX - width : visible.minX
            return NSRect(x: x, y: clampedTop(top, height: height, visible: visible), width: width, height: height)
        case .top, .bottom:
            // `top` yatay kenarda rayın X konumu; `height` uzun ekseni.
            let length = min(height, visible.width)
            let x = min(max(top, visible.minX), visible.maxX - length)
            let y = edge == .top ? visible.maxY - width : visible.minY
            return NSRect(x: x, y: y, width: length, height: width)
        }
    }

    /// Rayın bağlı olduğu kenardan içeri ne kadar çekildiği. Sağ kenarda
    /// pencerenin sol koordinatını kullanmak ray genişliğini de mesafe
    /// sanır ve sürükleme başlar başlamaz rayı koparır.
    public static func dockedGap(of rail: NSRect, edge: ScreenEdge, visible: NSRect) -> CGFloat {
        switch edge {
        case .leading: max(rail.minX - visible.minX, 0)
        case .trailing: max(visible.maxX - rail.maxX, 0)
        case .top: max(visible.maxY - rail.maxY, 0)
        case .bottom: max(rail.minY - visible.minY, 0)
        }
    }

    public static func distanceToEdge(point: NSPoint, edge: ScreenEdge, visible: NSRect) -> CGFloat {
        switch edge {
        case .leading: point.x - visible.minX
        case .trailing: visible.maxX - point.x
        case .top: visible.maxY - point.y
        case .bottom: point.y - visible.minY
        }
    }

    /// Açık panelin penceresi.
    ///
    /// Pencerenin **üst kenarı rayın üst kenarına çivili**: panel yalnızca
    /// aşağı doğru açılıyor. Önceden yükseklik sabit alınıp pencere ekrana
    /// sığsın diye yukarı kaydırılıyordu; ray da pencerenin tepesinde durduğu
    /// için ikonlar açılış sırasında yukarı zıplıyordu. Şimdi kaydırılan şey
    /// pencere değil, panelin boyu: aşağıda ne kadar yer varsa panel o kadar
    /// uzuyor, ray ekranda hiç kımıldamıyor.
    public static func expandedFrame(railFrame: NSRect, edge: ScreenEdge, panelSize: CGSize, visible: NSRect) -> NSRect {
        if edge.isHorizontal {
            let contentHeight = min(panelSize.height, max(visible.height - railFrame.height - 8, 0))
            let totalHeight = railFrame.height + contentHeight
            let totalWidth = min(max(panelSize.width, railFrame.width), visible.width)
            let x = min(max(railFrame.midX - totalWidth / 2, visible.minX), visible.maxX - totalWidth)
            let y = edge == .top ? railFrame.maxY - totalHeight : railFrame.minY
            return NSRect(x: x, y: y, width: totalWidth, height: totalHeight)
        }
        let totalWidth = panelSize.width + railFrame.width
        let x = edge == .trailing ? railFrame.maxX - totalWidth : railFrame.minX

        let top = railFrame.maxY
        // Alt kenarda 8 pt pay: pencere ekranın dibine yapışmasın.
        let available = max(top - (visible.minY + 8), 0)
        let height = min(min(panelSize.height, visible.height - 16), available)

        var f = NSRect(x: x, y: top - height, width: totalWidth, height: height)
        f.origin.x = min(max(f.minX, visible.minX), visible.maxX - totalWidth)
        return f
    }

    public static func sliverFrame(railFrame: NSRect, edge: ScreenEdge, sliverWidth: CGFloat) -> NSRect {
        var f = railFrame
        switch edge {
        case .leading: f.origin.x = railFrame.minX - (railFrame.width - sliverWidth)
        case .trailing: f.origin.x = railFrame.minX + (railFrame.width - sliverWidth)
        case .top: f.origin.y = railFrame.minY + (railFrame.height - sliverWidth)
        case .bottom: f.origin.y = railFrame.minY - (railFrame.height - sliverWidth)
        }
        return f
    }

    public static func nearestEdge(point: NSPoint, visible: NSRect, preferred: ScreenEdge? = nil) -> ScreenEdge {
        let nearest = ScreenEdge.allCases.min {
            distanceToEdge(point: point, edge: $0, visible: visible)
                < distanceToEdge(point: point, edge: $1, visible: visible)
        } ?? .trailing
        if let preferred,
           distanceToEdge(point: point, edge: preferred, visible: visible)
                - distanceToEdge(point: point, edge: nearest, visible: visible) < 14 {
            return preferred
        }
        return nearest
    }
}
