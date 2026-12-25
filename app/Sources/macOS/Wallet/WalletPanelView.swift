import GlassDoKit
import SwiftUI

/// Kenar rayındaki "Cüzdan" ikonunun açtığı panel: bu ayın toplamı, hızlı harcama formu ve son
/// eklenenler. Yazıp Return'e basmak yetiyor; kayıt Wallet Tracker ile aynı veriye gidiyor.
struct WalletPanelView: View {
    private let store = WalletStore.shared

    private enum Field { case title, amount }

    @State private var title = ""
    @State private var amount: Double?
    @State private var currency: WalletCurrency = .tmt
    @FocusState private var focus: Field?

    var body: some View {
        let month = WalletMonth.current
        let recent = Array(store.entries(in: month).reversed().prefix(8))
        VStack(alignment: .leading, spacing: 12) {
            panelHeader(symbol: "wallet.bifold", title: WL.panelTitle, subtitle: month.title, tint: .appAccent)
            WalletStorageNotice(store: store)
            totals(month)
            form.disabled(!store.canSave)
            recentList(recent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .edgePanelContentFrame()
    }

    // MARK: Parçalar

    private func totals(_ month: WalletMonth) -> some View {
        HStack(spacing: 10) {
            ForEach(WalletCurrency.allCases) { currency in
                let value = store.total(month, currency)
                VStack(alignment: .leading, spacing: 8) {
                    panelCardTitle(symbol: currency.symbolName, title: currency.rawValue, tint: currency.color)
                    Text(WalletFormat.number(value))
                        .font(.app(size: 19, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: value)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .panelCard()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var form: some View {
        VStack(spacing: 8) {
            TextField(WL.quickWhat, text: $title)
                .focused($focus, equals: .title)
                .textFieldStyle(.plain)
                .font(.app(size: 13.5, weight: .medium))
                .onSubmit { focus = .amount }
            Divider().opacity(0.5)
            HStack(spacing: 8) {
                TextField(WL.amount, value: $amount, format: .number)
                    .focused($focus, equals: .amount)
                    .textFieldStyle(.plain)
                    .font(.app(size: 13.5, weight: .medium))
                    .monospacedDigit()
                    .onSubmit(submit)
                PillPicker(label: WL.currency, options: WalletCurrency.allCases, selection: $currency) { $0.symbol }
                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(canSubmit ? Color.appAccent : Color.primary.opacity(0.18)))
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .accessibilityLabel(WL.add)
            }
        }
        .panelCard()
        .fixedSize(horizontal: false, vertical: true)
    }

    private func recentList(_ list: [WalletEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(WL.recent)
                .font(.app(.bodyLarge, weight: .semibold))
            if list.isEmpty {
                Text(WL.nothingYet)
                    .font(.app(.body))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(list) { e in
                            PanelWalletRow(entry: e) { store.delete(e.id) }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    // MARK: Eylem

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        guard store.addQuickExpense(title: title.trimmingCharacters(in: .whitespaces), amount: amount ?? 0, currency: currency, note: "") else { return }
        title = ""
        amount = nil
        focus = .title
    }
}

/// Panelde son eklenen bir satır: ad, tutar; üstüne gelince silme düğmesi.
private struct PanelWalletRow: View {
    let entry: WalletEntry
    var onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Text(entry.title.isEmpty ? "—" : entry.title)
                .font(.app(size: 12.5))
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(WalletFormat.money(entry.amount, entry.currency))
                .font(.app(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(entry.currency.color)
            Button(action: onDelete) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(hovering ? 1 : 0)
            .frame(width: 14)
            .accessibilityLabel(WL.deleteLine)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            Color.primary.opacity(hovering ? 0.07 : 0.035),
            in: RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
