import AppKit
import Carbon.HIToolbox
import GlassDoKit
import SwiftUI

/// Her yerden hızlı harcama girişi: ⌃⌥W (ya da menü çubuğundaki satır) küçük, yüzen bir
/// panel açıyor. Yaz, Return'e bas, kaydedilir ve panel kapanır; Esc de kapatır.
@MainActor
final class WalletQuickAddController {
    static let shared = WalletQuickAddController()

    private var panel: WalletQuickPanel?
    private var hotKeyRef: EventHotKeyRef?

    /// Genel kısayolu kaydediyor. İzin istemiyor: yalnızca bu tek tuşu dinliyor.
    func install() {
        guard hotKeyRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            _Concurrency.Task { @MainActor in WalletQuickAddController.shared.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x47445757), id: 1) // 'GDWW'
        RegisterEventHotKey(UInt32(kVK_ANSI_W), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func toggle() {
        if let panel, panel.isVisible {
            panel.close()
        } else {
            show()
        }
    }

    func show() {
        panel?.close()
        let panel = WalletQuickPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 220))
        let view = WalletQuickAddView(close: { [weak panel] in panel?.close() })
            .environment(WalletStore.shared)
            .font(.app(.bodyLarge))
        panel.contentView = NSHostingView(rootView: view)
        panel.center()
        if let screen = NSScreen.main {
            // Ortanın biraz üstünde, bir başlatıcı gibi.
            var frame = panel.frame
            frame.origin.y = screen.visibleFrame.midY + screen.visibleFrame.height * 0.12
            panel.setFrame(frame, display: false)
        }
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }
}

/// Uygulamanın tamamını öne getirmeden klavyeyi alabilen, çerçevesiz yüzen panel.
private final class WalletQuickPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { close() }

    // Başka bir pencereye tıklamak paneli kapatıyor.
    override func resignKey() {
        super.resignKey()
        close()
    }
}

struct WalletQuickAddView: View {
    @Environment(WalletStore.self) private var store
    var close: () -> Void

    private enum Field { case title, amount, note }

    @State private var title = ""
    @State private var amount: Double?
    @State private var currency: WalletCurrency = .tmt
    @State private var note = ""
    @FocusState private var focus: Field?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WalletStorageNotice(store: store)
            HStack {
                Label(WalletMonth.current.title, systemImage: "wallet.bifold")
                    .font(.app(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            TextField(WL.quickWhat, text: $title)
                .focused($focus, equals: .title)
                .font(.app(size: 20))
                .textFieldStyle(.plain)
                .onSubmit { focus = .amount }

            Divider()

            HStack(spacing: 10) {
                TextField(WL.amount, value: $amount, format: .number)
                    .focused($focus, equals: .amount)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                    .onSubmit { submit() }
                Picker("", selection: $currency) {
                    ForEach(WalletCurrency.allCases) { Text($0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 100)
                Spacer()
                Text(WalletCalendar.shortDay(Date()))
                    .font(.app(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            TextField(WL.quickNote, text: $note)
                .focused($focus, equals: .note)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submit() }

            HStack {
                Text(WL.quickHint).font(.app(size: 11)).foregroundStyle(.tertiary)
                Spacer()
                Button(WL.add, action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!store.canSave || title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.1)))
        .onAppear { focus = .title }
    }

    private func submit() {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        guard store.addQuickExpense(title: name, amount: amount ?? 0, currency: currency, note: note) else { return }
        close()
    }
}
