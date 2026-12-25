import Cocoa

/// Finder menüsünün simgeleri.
///
/// Finder menüyü kendi sürecine kopyalarken "şablon" işareti kayboluyor ve
/// tek renkli simgeler koyu menüde siyah kalıyordu; bu yüzden simgeler
/// rengiyle birlikte hazır bitmap olarak veriliyor.
enum MenuIcon {
    private static let size = NSSize(width: 16, height: 16)

    /// Menü metniyle aynı renkte "yeni belge" simgesi.
    static func newDocument(isDark: Bool) -> NSImage {
        bitmap { rect in
            draw(symbol: "doc.badge.plus", pointSize: 13, color: isDark ? .white : .black, in: rect)
        }
    }

    /// Renkli karo üstünde beyaz işaret: mavi seçim vurgusunda da okunuyor.
    static func tile(for document: NewDocument) -> NSImage {
        bitmap { rect in
            let color = switch document {
            case .text: NSColor(srgbRed: 0.46, green: 0.49, blue: 0.55, alpha: 1)
            case .word: NSColor(srgbRed: 0.13, green: 0.42, blue: 0.84, alpha: 1)
            case .excel: NSColor(srgbRed: 0.10, green: 0.55, blue: 0.31, alpha: 1)
            }
            let tile = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 4, yRadius: 4)
            NSGradient(starting: color.blended(withFraction: 0.18, of: .white) ?? color, ending: color)?
                .draw(in: tile, angle: -90)
            // Word'ün mavisi seçim mavisine karışmasın.
            NSColor.white.withAlphaComponent(0.28).setStroke()
            tile.lineWidth = 0.5
            tile.stroke()

            switch document {
            case .text: draw(symbol: "text.alignleft", pointSize: 8.5, color: .white, in: rect)
            case .word: draw(letter: "W", in: rect)
            case .excel: draw(letter: "X", in: rect)
            }
        }
    }

    private static func draw(symbol name: String, pointSize: CGFloat, color: NSColor, in rect: NSRect) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let scale = min(rect.width / symbol.size.width, rect.height / symbol.size.height, 1)
        let fitted = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        symbol.draw(in: NSRect(
            x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2,
            width: fitted.width, height: fitted.height
        ))
    }

    private static func draw(letter: String, in rect: NSRect) {
        let font = NSFont.systemFont(ofSize: 10, weight: .heavy)
        let text = NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: NSColor.white])
        text.draw(at: NSPoint(
            x: rect.midX - text.size().width / 2,
            y: rect.midY - font.capHeight / 2 + font.descender - 0.75
        ))
    }

    /// Retina'da keskin kalsın diye 3 kat çözünürlükte çiziliyor.
    private static func bitmap(_ draw: (NSRect) -> Void) -> NSImage {
        let image = NSImage(size: size)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 3, pixelsHigh: Int(size.height) * 3,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return image }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(rep)
        return image
    }
}
