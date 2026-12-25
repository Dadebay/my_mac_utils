import GlassDoKit
import SwiftUI

/// Dock simgesinin üstündeki pencere kartları.
struct DockPreviewView: View {
    let windows: [SwitcherWindowInfo]
    let edge: ScreenEdge
    let columns: Int
    /// Okun ucu — bkz. `DockPreviewGeometry.placement`.
    let arrow: CGFloat
    let onSelect: (SwitcherWindowInfo) -> Void

    private var arrowSide: Edge.Set {
        switch edge {
        case .leading: .leading
        case .trailing: .trailing
        case .top, .bottom: .bottom
        }
    }

    var body: some View {
        let shape = DockPreviewBubble(edge: edge, arrow: arrow)
        ScrollView {
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(
                        .fixed(DockPreviewGeometry.cardSize.width), spacing: DockPreviewGeometry.spacing),
                    count: columns
                ),
                spacing: DockPreviewGeometry.spacing
            ) {
                ForEach(windows) { window in
                    Card(window: window) { onSelect(window) }
                }
            }
            .padding(DockPreviewGeometry.padding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(arrowSide, DockPreviewGeometry.arrowLength)
        .background(Color.black.opacity(0.35), in: shape)
        .glassEffect(.regular, in: shape)
        .overlay { shape.stroke(Color.white.opacity(0.16), lineWidth: 1) }
        .preferredColorScheme(.dark)
    }

    private struct Card: View {
        let window: SwitcherWindowInfo
        let action: () -> Void
        @State private var isHovering = false

        private var isWindowless: Bool { window.windowID == nil && !window.isMinimized }

        var body: some View {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 0) {
                    preview
                        .frame(width: DockPreviewGeometry.cardSize.width, height: 126)
                        .background(
                            Color.white.opacity(isHovering ? 0.16 : 0.07),
                            in: .rect(cornerRadius: Layout.Radius.large, style: .continuous)
                        )
                        .overlay(alignment: .bottomLeading) {
                            if window.thumbnail != nil { icon(size: 28).padding(5) }
                        }
                        .padding(.bottom, 8)
                    Text(window.windowTitle)
                        .font(.app(.bodyLarge, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(isWindowless ? L10n.s("Açmak için tıkla", "Click to open", "Нажмите, чтобы открыть") : window.appName)
                        .font(.app(.body))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(
                    width: DockPreviewGeometry.cardSize.width,
                    height: DockPreviewGeometry.cardSize.height, alignment: .topLeading
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help(window.windowTitle)
            .accessibilityLabel("\(window.windowTitle), \(window.appName)")
        }

        @ViewBuilder
        private var preview: some View {
            if let thumbnail = window.thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: Layout.Radius.small, style: .continuous))
                    .padding(6)
            } else {
                // Simge durumundaki pencere ya da Ekran Kaydı izni yok.
                icon(size: 60)
            }
        }

        @ViewBuilder
        private func icon(size: CGFloat) -> some View {
            if let icon = window.icon {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
            }
        }
    }
}

/// Dock'a bakan kenarında küçük ok olan yuvarlatılmış dikdörtgen.
private struct DockPreviewBubble: Shape {
    let edge: ScreenEdge
    let arrow: CGFloat

    func path(in rect: CGRect) -> Path {
        let length = DockPreviewGeometry.arrowLength
        let half: CGFloat = 10
        var body = rect
        let tip: CGPoint, base: [CGPoint]
        // Taban gövdenin 1 pt içinde başlıyor ki birleşimde dikiş kalmasın.
        switch edge {
        case .leading:
            body.origin.x += length
            body.size.width -= length
            tip = CGPoint(x: rect.minX, y: arrow)
            base = [CGPoint(x: body.minX + 1, y: arrow - half), CGPoint(x: body.minX + 1, y: arrow + half)]
        case .trailing:
            body.size.width -= length
            tip = CGPoint(x: rect.maxX, y: arrow)
            base = [CGPoint(x: body.maxX - 1, y: arrow - half), CGPoint(x: body.maxX - 1, y: arrow + half)]
        case .top, .bottom:
            body.size.height -= length
            tip = CGPoint(x: arrow, y: rect.maxY)
            base = [CGPoint(x: arrow - half, y: body.maxY - 1), CGPoint(x: arrow + half, y: body.maxY - 1)]
        }
        var triangle = Path()
        triangle.addLines([base[0], tip, base[1]])
        triangle.closeSubpath()
        return Path(roundedRect: body, cornerRadius: Layout.Radius.panel, style: .continuous).union(triangle)
    }
}
