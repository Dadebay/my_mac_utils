import AppKit

/// Dock pencere önizlemesinin saf hesapları: panel nerede durur, kartlar
/// nasıl dizilir, Dock simgesi hangi çalışan uygulamaya ait.
///
/// Panel simgenin çerçevesine değil ekran kenarına göre konumlanıyor: gizlenen
/// Dock açılırken simge çerçevesi hâlâ ekranın dışında olabiliyor.
public enum DockPreviewGeometry {
    public static let cardSize = CGSize(width: 200, height: 172)
    public static let spacing: CGFloat = 16
    public static let padding: CGFloat = 16
    public static let arrowLength: CGFloat = 9
    /// Panelin Dock'a ve ekran kenarlarına uzaklığı.
    public static let gap: CGFloat = 4
    private static let margin: CGFloat = 8
    /// Ok, panelin yuvarlatılmış köşesine binmesin.
    private static let arrowInset: CGFloat = 36

    /// Erişilebilirlik koordinatları sol üstten, AppKit'inkiler ana ekranın
    /// sol altından başlıyor.
    public static func cocoaRect(fromAX rect: CGRect, primaryScreenHeight: CGFloat) -> NSRect {
        NSRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func edge(dock: NSRect, screen: NSRect) -> ScreenEdge {
        if dock.width >= dock.height { return .bottom }
        return dock.midX < screen.midX ? .leading : .trailing
    }

    /// Kart ızgarası; `size` oku içermez. Sığmayan satırlar panelde kaydırılır.
    public static func grid(count: Int, available: CGSize) -> (columns: Int, size: CGSize) {
        let fitting = Int((available.width - 2 * padding + spacing) / (cardSize.width + spacing))
        let columns = min(max(count, 1), max(fitting, 1))
        let rows = (max(count, 1) + columns - 1) / columns
        func length(_ items: Int, _ item: CGFloat) -> CGFloat {
            CGFloat(items) * item + CGFloat(items - 1) * spacing + 2 * padding
        }
        return (columns, CGSize(
            width: length(columns, cardSize.width),
            height: min(length(rows, cardSize.height), available.height)
        ))
    }

    /// Dock ile menü çubuğu dışında kart ızgarasına kalan alan.
    public static func availableSize(edge: ScreenEdge, thickness: CGFloat, screen: NSRect, visible: NSRect) -> CGSize {
        let used = thickness + gap + arrowLength + margin
        return edge.isHorizontal
            ? CGSize(width: visible.width - 2 * margin, height: visible.maxY - screen.minY - used)
            : CGSize(width: screen.width - used, height: visible.height - 2 * margin)
    }

    /// `arrow`: okun ucu; altta panelin solundan, yanlarda üstünden uzaklık.
    public static func placement(
        edge: ScreenEdge, icon: NSRect, thickness: CGFloat, gridSize: CGSize,
        screen: NSRect, visible: NSRect
    ) -> (frame: NSRect, arrow: CGFloat) {
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            max(min(value, high), low)
        }
        let offset = thickness + gap

        if edge.isHorizontal {
            let size = CGSize(width: gridSize.width, height: gridSize.height + arrowLength)
            let x = clamp(icon.midX - size.width / 2, visible.minX + margin, visible.maxX - margin - size.width)
            return (
                NSRect(origin: NSPoint(x: x, y: screen.minY + offset), size: size),
                clamp(icon.midX - x, arrowInset, size.width - arrowInset)
            )
        }

        let size = CGSize(width: gridSize.width + arrowLength, height: gridSize.height)
        let x = edge == .leading ? screen.minX + offset : screen.maxX - offset - size.width
        let y = clamp(icon.midY - size.height / 2, visible.minY + margin, visible.maxY - margin - size.height)
        return (
            NSRect(origin: NSPoint(x: x, y: y), size: size),
            clamp(y + size.height - icon.midY, arrowInset, size.height - arrowInset)
        )
    }

    /// Farenin "simgenin üstünde" sayıldığı alan: ekran kenarından panele kadar.
    public static func iconZone(edge: ScreenEdge, icon: NSRect, thickness: CGFloat, screen: NSRect) -> NSRect {
        let depth = thickness + gap
        return switch edge {
        case .leading: NSRect(x: screen.minX, y: icon.minY, width: depth, height: icon.height)
        case .trailing: NSRect(x: screen.maxX - depth, y: icon.minY, width: depth, height: icon.height)
        case .top, .bottom: NSRect(x: icon.minX, y: screen.minY, width: icon.width, height: depth)
        }
    }

    /// Dock simgesinin gösterdiği çalışan uygulamaların sıraları.
    ///
    /// Yol önce geliyor: aynı kimlikte iki kopya (kurulu ve geliştirme
    /// derlemesi) birbirine karışmasın. Safari gibi sistem uygulamalarında
    /// Dock ile çalışan süreç farklı yol bildirebiliyor; orada kimlik belirler.
    public static func matches(
        dockURL: URL, dockBundleID: String?, running: [(url: URL?, bundleID: String?)]
    ) -> [Int] {
        let path = dockURL.standardizedFileURL.path
        let byPath = running.indices.filter { running[$0].url?.standardizedFileURL.path == path }
        guard byPath.isEmpty, let dockBundleID else { return byPath }
        return running.indices.filter { running[$0].bundleID == dockBundleID }
    }
}
