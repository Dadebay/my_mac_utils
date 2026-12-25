import GlassDoKit
import SwiftUI

extension WalletCurrency {
    var color: Color { self == .tmt ? SystemPalette.secondary : SystemPalette.positive }
    var symbolName: String { self == .tmt ? "banknote" : "dollarsign" }
}

/// Kenar çubuğundaki "Wallet Tracker" sayfası: ay başlığı, toplamlar, sonra
/// liste ya da grafik; iki sekme de aya bağlı olmayan listeler (alacak, alınacak).
struct WalletView: View {
    @State private var store = WalletStore.shared

    enum Mode: CaseIterable, Identifiable {
        case list, chart, receivable, wish
        var id: Self { self }
        var title: String {
            switch self {
            case .list: WL.tabMonth
            case .chart: WL.tabChart
            case .receivable: WL.tabReceivable
            case .wish: WL.tabWish
            }
        }
        var symbol: String {
            switch self {
            case .list: "list.bullet"
            case .chart: "chart.bar.xaxis"
            case .receivable: "arrow.down.left.circle"
            case .wish: "cart"
            }
        }
        var isMonthly: Bool { self == .list || self == .chart }
        var hasMonthNav: Bool { self == .list }
    }

    @State private var mode: Mode = .list

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch mode {
                case .list: WalletListView(kind: .month)
                case .chart: WalletCalendarView(openMonth: { store.month = $0; mode = .list })
                case .receivable: WalletListView(kind: .receivable)
                case .wish: WalletListView(kind: .wish)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(store)
        .disabled(!store.canSave)
        .safeAreaInset(edge: .top) { WalletStorageNotice(store: store) }
        .pageSubtitle(mode.isMonthly ? store.month.title : nil)
    }

    /// Geniş pencerede tek satır; sığmayınca sekmeler alta iniyor.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                pageTitle
                Spacer(minLength: 6)
                // Sekmeler en sağda: ay seçici gelip gidince yerleri oynamasın.
                monthNav
                tabs(showsSymbols: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    pageTitle
                    Spacer(minLength: 0)
                    monthNav
                }
                ViewThatFits(in: .horizontal) {
                    tabs(showsSymbols: true)
                    tabs(showsSymbols: false)
                }
            }
        }
        .pageHeader()
    }

    private var pageTitle: some View {
        Text(WL.pageTitle)
            .font(.app(size: 24, weight: .semibold))
            .fixedSize()
    }

    private func tabs(showsSymbols: Bool) -> some View {
        PillPicker(
            label: WL.pageTitle, options: Mode.allCases, selection: $mode,
            symbol: showsSymbols ? { $0.symbol } : nil
        ) { $0.title }
    }

    @ViewBuilder
    private var monthNav: some View {
        if mode.hasMonthNav {
            WalletPeriodNav(
                title: store.month.title,
                resetTitle: store.month == .current ? nil : WL.thisMonth,
                onReset: { store.month = .current },
                onStep: { store.month = store.month.adding($0) }
            )
        }
    }
}

/// Ay ya da yıl adı, iki yanında önceki/sonraki; başka dönemdeyken geri dönüş.
struct WalletPeriodNav: View {
    let title: String
    let resetTitle: String?
    let onReset: () -> Void
    let onStep: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let resetTitle {
                Button(action: onReset) {
                    Text(resetTitle)
                        .font(.app(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.appAccent)
                        .frame(height: PageHeaderControlSurface.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 0) {
                stepButton("chevron.left", -1, L10n.s("Önceki", "Previous", "Назад"))
                Text(title)
                    .font(.app(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .frame(minWidth: 96)
                stepButton("chevron.right", 1, L10n.s("Sonraki", "Next", "Вперёд"))
            }
            .background { PageHeaderControlSurface() }
        }
        .fixedSize()
    }

    private func stepButton(_ symbol: String, _ step: Int, _ label: String) -> some View {
        Button { onStep(step) } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: PageHeaderControlSurface.height, height: PageHeaderControlSurface.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

extension View {
    /// Kenara kadar uzanan satırları olan kart: yüzey pano kartlarıyla aynı.
    func walletCard() -> some View {
        clipShape(RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous))
            .modifier(DashboardCardSurface())
    }
}

/// Kayıt hatası ana sayfada ve iki hızlı giriş yolunda aynı şekilde görünür.
struct WalletStorageNotice: View {
    let store: WalletStore

    var body: some View {
        if let error = store.storageError {
            VStack(alignment: .leading, spacing: 6) {
                Label(store.canSave
                      ? L10n.s("Değişiklikler kaydedilemedi", "Changes could not be saved", "Не удалось сохранить изменения")
                      : L10n.s("Kayıtlar okunamadı. Mevcut dosya korunuyor.", "Records could not be loaded. Your existing file is preserved.", "Не удалось загрузить записи. Существующий файл сохранён."),
                      systemImage: "exclamationmark.triangle")
                Text(error).font(.app(.caption)).textSelection(.enabled)
                if store.canSave {
                    Button(L10n.s("Yeniden dene", "Retry", "Повторить")) { store.save() }
                }
            }
            .foregroundStyle(SystemPalette.warning)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Liste görünümü

struct WalletListView: View {
    enum Kind { case month, receivable, wish }

    @Environment(WalletStore.self) private var store
    @FocusState private var focused: UUID?
    /// Sürüklenen satır ve bırakılacak yer: hangi satırın üstünde/altında çizgi gösterilecek.
    @State private var draggingID: UUID?
    @State private var dropTarget: WalletDropTarget?
    /// Dar pencerede not sütunu satırın altına iniyor; yoksa ad ile not birkaç harfe sıkışıyor.
    @State private var isNarrow = false
    var kind: Kind

    private var section: String {
        switch kind {
        case .month: store.month.raw
        case .receivable: WalletSection.receivable
        case .wish: WalletSection.wish
        }
    }

    private var labels: (title: String, note: String) {
        switch kind {
        case .month: (WL.item, WL.note)
        case .receivable: (WL.who, WL.noteDate)
        case .wish: (WL.product, WL.note)
        }
    }

    var body: some View {
        let rows = store.entries(section: section)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary

                    VStack(spacing: 0) {
                        columnHeader
                        Divider().opacity(0.4)
                        if rows.isEmpty {
                            PageEmptyState(
                                symbol: "tray",
                                title: kind == .month ? WL.emptyMonth : WL.emptyList,
                                message: WL.emptyHint
                            )
                        } else {
                            ForEach(rows) { row in
                                WalletEntryRow(
                                    id: row.id, focused: $focused, draggingID: $draggingID, dropTarget: $dropTarget,
                                    titleHint: labels.title, noteHint: labels.note, showsDate: kind == .month, stacksNote: isNarrow
                                )
                                if row.id != rows.last?.id { Divider().opacity(0.3).padding(.leading, 14) }
                            }
                        }
                    }
                    .walletCard()
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                // Son satır yüzen düğmenin altında kalmasın.
                .padding(.bottom, 92)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay(alignment: .bottomTrailing) {
                addButton {
                    let id = store.addEntry(section: section)
                    focused = id
                    // Yeni satır listenin sonunda; düğme ise hep görünür.
                    DispatchQueue.main.async { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) } }
                }
                .padding(24)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 700 } action: { isNarrow = $0 }
    }

    private func addButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.appAccent))
                .shadow(color: .black.opacity(0.30), radius: 10, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(.pressScale)
        .keyboardShortcut("n", modifiers: .command)
        .help("\(WL.addLine) (⌘N)")
        .accessibilityLabel(WL.addLine)
    }

    /// Ayın toplamları, para birimi başına bir kart; aylıkta önceki aya göre fark da var.
    private var summary: some View {
        HStack(spacing: 16) {
            ForEach(WalletCurrency.allCases) { currency in
                WalletTotalCard(
                    currency: currency,
                    total: store.total(section: section, currency),
                    previous: kind == .month ? store.total(store.month.adding(-1), currency) : nil
                )
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var columnHeader: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 16)
            Text(labels.title).frame(maxWidth: .infinity, alignment: .leading)
            if kind == .month { Text(WL.date).frame(width: 84, alignment: .leading) }
            Text(WL.amount).frame(width: 110, alignment: .trailing)
            Text(WL.currency).frame(width: 100, alignment: .leading).padding(.leading, 6)
            if !isNarrow { Text(labels.note).frame(maxWidth: .infinity, alignment: .leading) }
            Color.clear.frame(width: 26)
        }
        .font(.app(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .textCase(.uppercase)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct WalletTotalCard: View {
    let currency: WalletCurrency
    let total: Double
    let previous: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: currency.symbolName)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(currency.color)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(currency.color.opacity(0.14)))
                    .accessibilityHidden(true)
                Text(WL.total(currency.rawValue))
                    .font(.app(.bodyLarge, weight: .semibold))
                    .lineLimit(1)
            }
            Text(WalletFormat.money(total, currency))
                .font(.app(size: 26, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: total)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            change
        }
        .dashboardCard()
    }

    @ViewBuilder
    private var change: some View {
        if let previous, previous > 0 {
            let delta = (total - previous) / previous * 100
            Label(WL.versusPrevious(delta), systemImage: delta >= 0 ? "arrow.up.right" : "arrow.down.right")
                .font(.app(size: 11))
                .foregroundStyle(delta > 0 ? SystemPalette.warning : Color.secondary)
        } else if previous != nil {
            Text(WL.noPreviousMonth).font(.app(size: 11)).foregroundStyle(.secondary)
        }
    }
}

/// Düzenlenebilir tek satır: alanlar doğrudan veriye yazıyor, toplamlar yazarken güncelleniyor.
/// Not alanı sınırsız satıra büyüyor: 3, 5, 10 satırlık notlar rahatça yazılıyor.
private struct WalletEntryRow: View {
    @Environment(WalletStore.self) private var store
    let id: UUID
    var focused: FocusState<UUID?>.Binding
    @Binding var draggingID: UUID?
    @Binding var dropTarget: WalletDropTarget?
    var titleHint: String
    var noteHint: String
    var showsDate: Bool
    var stacksNote: Bool
    @State private var hovering = false
    @State private var datePopover = false
    @State private var rowHeight: CGFloat = 44

    private let controlHeight: CGFloat = 28

    var body: some View {
        let entry = store.binding(for: id)
        HStack(alignment: .top, spacing: 10) {
            grip
            // İlk satır, 28 pt'lik kontrollerin (tutacak, tutar, para birimi) ortasıyla aynı hizada.
            VStack(alignment: .leading, spacing: 0) {
                TextField(titleHint, text: entry.title, axis: .vertical)
                    .lineLimit(1...)
                    .focused(focused, equals: id)
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity, minHeight: controlHeight, alignment: .topLeading)
                if stacksNote { noteField(entry) }
            }
            if showsDate { dateButton(entry) }
            TextField("0", value: entry.amount, format: .number)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 110, height: controlHeight)
            currencyControl(entry)
                .frame(width: 100, height: controlHeight, alignment: .leading)
                .padding(.leading, 6)
            if !stacksNote { noteField(entry) }
            Button {
                withAnimation(.snappy) { store.delete(id) }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(hovering ? 1 : 0.25)
            .frame(width: 26, height: controlHeight)
            .help(WL.deleteLine)
            .accessibilityLabel(WL.deleteLine)
        }
        .textFieldStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(hovering || draggingID == id ? Color.primary.opacity(0.04) : .clear)
        .opacity(draggingID == id ? 0.45 : 1)
        .background(GeometryReader { geo in Color.clear.onAppear { rowHeight = geo.size.height }.onChange(of: geo.size.height) { _, h in rowHeight = h } })
        .overlay(alignment: dropTarget?.after == true ? .bottom : .top) {
            // Bırakılacak yeri gösteren çizgi.
            if dropTarget?.id == id {
                Capsule().fill(Color.appAccent).frame(height: 3).padding(.horizontal, 8)
                    .transition(.opacity)
            }
        }
        .onHover { hovering = $0 }
        .onDrop(of: [.plainText], delegate: WalletRowDropDelegate(
            id: id, rowHeight: rowHeight, store: store, draggingID: $draggingID, dropTarget: $dropTarget
        ))
    }

    /// Return yeni satır ekliyor; alan satır sayısına göre büyüyor.
    private func noteField(_ entry: Binding<WalletEntry>) -> some View {
        ZStack(alignment: .topLeading) {
            if entry.wrappedValue.note.isEmpty {
                Text(noteHint).foregroundStyle(.tertiary)
            }
            WalletNoteEditor(text: entry.note)
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity, minHeight: controlHeight, alignment: .topLeading)
    }

    /// Tutacak: satırı yukarı aşağı sürüklemek için. Yalnızca bu simge sürükleniyor; böylece
    /// yazı alanlarında metin seçmek bozulmuyor.
    private var grip: some View {
        Image(systemName: "circle.grid.2x3.fill")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .opacity(hovering || draggingID == id ? 0.9 : 0.3)
            .frame(width: 16, height: controlHeight)
            .contentShape(Rectangle())
            .onDrag {
                draggingID = id
                return NSItemProvider(object: id.uuidString as NSString)
            }
            .help(WL.dragToReorder)
    }

    /// Para birimi yalnızca satır boşken seçiliyor; bir şey yazıldıktan sonra salt okunur bir
    /// etiket: yanlışlıkla tıklayıp TMT'yi $ yapmak mümkün değil.
    @ViewBuilder
    private func currencyControl(_ entry: Binding<WalletEntry>) -> some View {
        let e = entry.wrappedValue
        if e.amount == 0 && e.title.trimmingCharacters(in: .whitespaces).isEmpty {
            Picker("", selection: entry.currency) {
                ForEach(WalletCurrency.allCases) { Text($0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } else {
            HStack(spacing: 6) {
                Circle().fill(e.currency.color).frame(width: 7, height: 7)
                Text(e.currency.symbol).fontWeight(.semibold)
            }
            .font(.app(.bodyLarge))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(e.currency.color.opacity(0.14), in: Capsule())
        }
    }

    /// Günü seçen küçük düğme; takvim görünümü bu güne göre çiziliyor.
    private func dateButton(_ entry: Binding<WalletEntry>) -> some View {
        let key = WalletMonth(raw: entry.wrappedValue.month) ?? store.month
        let first = WalletCalendar.date(key, day: 1) ?? Date()
        let last = WalletCalendar.date(key, day: WalletCalendar.daysIn(key)) ?? first
        return Button {
            datePopover = true
        } label: {
            Text(entry.wrappedValue.date.map(WalletCalendar.shortDay) ?? "—")
                .font(.app(.bodyLarge))
                .foregroundStyle(entry.wrappedValue.date == nil ? .tertiary : .primary)
                .frame(width: 84, height: controlHeight, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(WL.date)
        .popover(isPresented: $datePopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                DatePicker(
                    "",
                    selection: Binding(
                        get: { entry.wrappedValue.date ?? first },
                        set: { entry.wrappedValue.date = $0 }
                    ),
                    in: first...last,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                if entry.wrappedValue.date != nil {
                    Button(WL.removeDate) {
                        entry.wrappedValue.date = nil
                        datePopover = false
                    }
                }
            }
            .padding(14)
        }
    }
}

/// Satırın üstüne ya da altına bırakma yeri.
struct WalletDropTarget: Equatable {
    var id: UUID
    var after: Bool
}

/// Satırlar arası sürükle-bırak: imlecin satırın üst ya da alt yarısında olmasına göre önüne
/// ya da arkasına yerleştiriyor. Sürüklenen satırın kimliği `draggingID` ile biliniyor, bu yüzden
/// taşıma verisini çözmeye gerek yok.
private struct WalletRowDropDelegate: DropDelegate {
    let id: UUID
    let rowHeight: CGFloat
    let store: WalletStore
    @Binding var draggingID: UUID?
    @Binding var dropTarget: WalletDropTarget?

    func dropEntered(info: DropInfo) {
        dropTarget = WalletDropTarget(id: id, after: info.location.y > rowHeight / 2)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let after = info.location.y > rowHeight / 2
        if dropTarget != WalletDropTarget(id: id, after: after) {
            dropTarget = WalletDropTarget(id: id, after: after)
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTarget?.id == id { dropTarget = nil }
    }

    func validateDrop(info: DropInfo) -> Bool { draggingID != nil && draggingID != id }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            draggingID = nil
            dropTarget = nil
        }
        guard let dragged = draggingID, dragged != id else { return false }
        let after = info.location.y > rowHeight / 2
        withAnimation(.snappy(duration: 0.22)) {
            store.move(dragged, relativeTo: id, after: after)
        }
        return true
    }
}
