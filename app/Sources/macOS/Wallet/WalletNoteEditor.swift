import AppKit
import SwiftUI

/// Çok satırlı not alanı: Return yeni satır ekliyor ve alan satır sayısına göre büyüyor
/// (3, 5, 10 satır). `TextField` Return'ü "gönder" saydığı için burada gerçek bir
/// `NSTextView` kullanılıyor.
struct WalletNoteEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> WalletNoteTextView {
        let view = WalletNoteTextView()
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = Self.font
        view.textColor = .secondaryLabelColor
        view.insertionPointColor = .controlAccentColor
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.string = text
        return view
    }

    func updateNSView(_ view: WalletNoteTextView, context: Context) {
        context.coordinator.text = $text
        if view.string != text { view.string = text }
    }

    static let font = AppFont.nsFont(size: NSFont.systemFontSize)

    /// SwiftUI'ye, verilen genişlikte metnin ne kadar yükseklik istediğini söylüyor. Ölçüm,
    /// görünümün kendi metin kabına dokunmadan yapılıyor: SwiftUI yerleşim sırasında çok dar
    /// genişliklerle de soruyor, bunlar kabı kalıcı olarak daraltmamalı.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: WalletNoteTextView, context: Context) -> CGSize? {
        let width = max(proposal.width ?? 240, 40)
        var sample = text
        if sample.isEmpty || sample.hasSuffix("\n") { sample += " " }
        let rect = (sample as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: Self.font]
        )
        return CGSize(width: width, height: max(ceil(rect.height), 18))
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}

/// Metin kabının genişliği her zaman görünümün gerçek genişliğine eşit: satır kırma, SwiftUI'nin
/// ölçüm sırasında denediği geçici genişliklere değil, görünüşteki genişliğe göre yapılıyor.
final class WalletNoteTextView: NSTextView {
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        textContainer?.containerSize = NSSize(width: newSize.width, height: .greatestFiniteMagnitude)
    }
}
