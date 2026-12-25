import Charts
import GlassDoKit
import SwiftUI

/// "Takvim" sekmesi: haftalık, aylık (günlük hücreler) ve yıllık (ay kartları) görünüm.
/// Gün hücrelerindeki toplamlar, satırların tarihinden hesaplanıyor.
struct WalletCalendarView: View {
    @Environment(WalletStore.self) private var store
    /// Bir ay kartına tıklanınca o ayın liste görünümü açılıyor.
    var openMonth: (WalletMonth) -> Void

    enum Scope: CaseIterable, Identifiable {
        case month, year
        var id: Self { self }
        var symbol: String {
            switch self {
            case .month: "calendar"
            case .year: "square.grid.3x3"
            }
        }
        var title: String {
            switch self {
            case .month: WL.scopeMonth
            case .year: WL.scopeYear
            }
        }
    }

    @State private var scope: Scope = .month
    @State private var selectedDay: Date? = Date()
    @State private var chartCurrency: WalletCurrency = .tmt

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                toolbar
                switch scope {
                case .month: monthBody
                case .year: yearBody
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Üst şerit

    /// Genişliğe göre: önce bütün özetler, sığmazsa biri, o da sığmazsa hiçbiri. Yazılar hiçbir
    /// zaman ikinci satıra sarmıyor.
    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            toolbarRow(stats: 2)
            toolbarRow(stats: 1)
            toolbarRow(stats: 0)
        }
    }

    private func toolbarRow(stats: Int) -> some View {
        HStack(spacing: 12) {
            WalletPeriodNav(
                title: title, resetTitle: isCurrentPeriod ? nil : WL.today,
                onReset: goToday, onStep: step
            )

            Spacer(minLength: 8)

            if stats >= 1 {
                switch scope {
                case .month:
                    statChip(WL.monthTotal, totalsText(store.entries(in: store.month)))
                    if stats >= 2 {
                        statChip(nil, WL.spendingDays(store.entriesByDay(in: store.month).count))
                    }
                case .year:
                    statChip(WL.yearTotal, yearTotalsText(store.month.year))
                }
            }

            PillPicker(
                label: L10n.s("Görünüm", "View", "Вид"), options: Scope.allCases, selection: $scope,
                symbol: { $0.symbol }
            ) { $0.title }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func statChip(_ label: String?, _ value: String) -> some View {
        HStack(spacing: 6) {
            if let label { Text(label).foregroundStyle(.secondary) }
            Text(value).fontWeight(.semibold)
        }
        .font(.app(.bodyLarge))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private var isCurrentPeriod: Bool {
        switch scope {
        case .month:
            store.month == .current && (selectedDay.map { WalletCalendar.isSameDay($0, Date()) } ?? false)
        case .year: store.month.year == WalletMonth.current.year
        }
    }

    private var title: String {
        switch scope {
        case .month: store.month.title
        case .year: String(store.month.year)
        }
    }

    private func step(_ n: Int) {
        withAnimation(.snappy) {
            switch scope {
            case .month: store.month = store.month.adding(n)
            case .year: store.month = store.month.adding(12 * n)
            }
            if scope == .month { selectedDay = defaultDay(in: store.month) }
        }
    }

    private func goToday() {
        withAnimation(.snappy) {
            store.month = .current
            selectedDay = Date()
        }
    }

    /// Ay değişince seçili gün: bu aysa bugün, değilse ayın ilk günü.
    private func defaultDay(in key: WalletMonth) -> Date? {
        key == .current ? Date() : WalletCalendar.date(key, day: 1)
    }

    private func totalsText(_ list: [WalletEntry]) -> String {
        let tmt = store.total(list, .tmt)
        let usd = store.total(list, .usd)
        return WalletFormat.money(tmt, .tmt) + (usd > 0 ? "  ·  " + WalletFormat.money(usd, .usd) : "")
    }

    private func yearTotalsText(_ year: Int) -> String {
        let tmt = store.yearTotal(year, .tmt)
        let usd = store.yearTotal(year, .usd)
        return WalletFormat.money(tmt, .tmt) + (usd > 0 ? "  ·  " + WalletFormat.money(usd, .usd) : "")
    }

    // MARK: Aylık: günlük hücreler

    private var monthBody: some View {
        let key = store.month
        let byDay = store.entriesByDay(in: key)
        let maxDay = byDay.values.map { store.total($0, .tmt) + store.total($0, .usd) }.max() ?? 0
        let blanks = WalletCalendar.leadingBlanks(key)
        let days = WalletCalendar.daysIn(key)
        let undated = store.undated(in: key)
        // Haftalar açık satırlar hâlinde: boş hücreler de aynı genişlikte yer tutuyor, böylece
        // her gün doğru sütunda duruyor.
        let cells: [Int?] = Array(repeating: nil, count: blanks) + (1...days).map { Optional($0) }
        let weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }

        return VStack(alignment: .leading, spacing: 16) {
            if !undated.isEmpty { undatedCard(undated, in: key) }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(WL.weekdays, id: \.self) { name in
                        Text(name.uppercased())
                            .font(.app(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(weeks.indices, id: \.self) { w in
                    HStack(spacing: 6) {
                        ForEach(0..<7, id: \.self) { col in
                            if col < weeks[w].count, let day = weeks[w][col] {
                                let list = byDay[day] ?? []
                                let date = WalletCalendar.date(key, day: day) ?? Date()
                                dayCell(
                                    day: day,
                                    list: list,
                                    intensity: maxDay > 0 ? (store.total(list, .tmt) + store.total(list, .usd)) / maxDay : 0,
                                    isToday: WalletCalendar.isSameDay(date, Date()),
                                    isSelected: selectedDay.map { WalletCalendar.isSameDay($0, date) } ?? false
                                )
                                .onTapGesture { withAnimation(.snappy) { selectedDay = date } }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isButton)
                            } else {
                                Color.clear.frame(maxWidth: .infinity, minHeight: 92)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .walletCard()

            dayDetail
        }
    }

    /// Tarihi olmayan satırlar: takvimde gün bulamadıkları için burada duruyorlar. Bir gün seçince
    /// satır takvime yerleşiyor.
    private func undatedCard(_ list: [WalletEntry], in key: WalletMonth) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(SystemPalette.warning)
                Text(WL.undatedTitle).font(.app(size: 13, weight: .semibold))
                Text(WL.undatedLines(list.count, totalsText(list)))
                    .font(.app(.bodyLarge)).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
            }
            .padding(14)
            Divider().opacity(0.4)
            ForEach(list) { e in
                WalletUndatedRow(id: e.id, month: key)
                if e.id != list.last?.id { Divider().opacity(0.3).padding(.leading, 14) }
            }
        }
        .walletCard()
    }

    private func dayCell(day: Int, list: [WalletEntry], intensity: Double, isToday: Bool, isSelected: Bool) -> some View {
        let tmt = store.total(list, .tmt)
        let usd = store.total(list, .usd)
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(day)")
                .font(.app(.bodyLarge, weight: isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.appAccent : .primary)
            if tmt > 0 {
                Text("\(WalletFormat.number(tmt)) TMT")
                    .font(.app(size: 11, weight: .medium))
                    .foregroundStyle(WalletCurrency.tmt.color)
            }
            if usd > 0 {
                Text("$\(WalletFormat.number(usd))")
                    .font(.app(size: 11, weight: .medium))
                    .foregroundStyle(WalletCurrency.usd.color)
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(list.isEmpty ? Color.primary.opacity(0.03) : Color.appAccent.opacity(0.08 + 0.22 * intensity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.appAccent : (isToday ? Color.appAccent.opacity(0.4) : .clear), lineWidth: isSelected ? 2 : 1)
        )
        .contentShape(Rectangle())
    }

    /// Seçili günün satırları, altında "bu güne satır ekle".
    private var dayDetail: some View {
        let day = selectedDay ?? Date()
        let list = store.entries(on: day).sorted { $0.title < $1.title }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(WalletCalendar.longDay(day)).font(.app(size: 13, weight: .semibold))
                Spacer()
                if !list.isEmpty {
                    Text(totalsText(list)).font(.app(.bodyLarge, weight: .semibold)).monospacedDigit()
                }
            }
            .padding(14)
            Divider().opacity(0.4)
            if list.isEmpty {
                Text(WL.noEntriesDay)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 64)
            } else {
                ForEach(list) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title.isEmpty ? "—" : e.title)
                            if !e.note.isEmpty {
                                Text(e.note).font(.app(size: 11)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(WalletFormat.money(e.amount, e.currency))
                            .monospacedDigit()
                            .foregroundStyle(e.currency.color)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    if e.id != list.last?.id { Divider().opacity(0.3).padding(.leading, 14) }
                }
            }
            Divider().opacity(0.4)
            Button {
                addEntry(on: day)
            } label: {
                PageButtonLabel(title: WL.addForDay, symbol: "plus", isPrimary: false)
            }
            .buttonStyle(.pressScale)
            .padding(14)
        }
        .walletCard()
    }

    /// Seçili güne tarihli bir satır ekler ve liste görünümünde açar (yazmaya başlamak için).
    private func addEntry(on day: Date) {
        let key = WalletCalendar.month(of: day)
        if !store.knownMonths.contains(key.raw) { store.knownMonths.append(key.raw) }
        store.entries.append(WalletEntry(month: key.raw, date: day))
        openMonth(key)
    }

    // MARK: Yıllık: ay kartları

    private var yearBody: some View {
        let year = store.month.year
        let months = (1...12).map { WalletMonth(year: year, month: $0) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                PillPicker(
                    label: WL.scopeYear, options: store.years(including: year),
                    selection: Binding(
                        get: { year },
                        set: { y in withAnimation(.snappy) { store.month = WalletMonth(year: y, month: store.month.month) } }
                    )
                ) { String($0) }
                Spacer(minLength: 0)
                PillPicker(
                    label: WL.currency, options: WalletCurrency.allCases, selection: $chartCurrency,
                    symbol: { $0.symbolName }
                ) { $0.rawValue }
            }

            yearChart(months)
                .frame(height: 180)
                .dashboardCard()

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(months) { key in monthCard(key) }
            }
        }
    }

    private func monthCard(_ key: WalletMonth) -> some View {
        let list = store.entries(in: key)
        let tmt = store.total(key, .tmt)
        let usd = store.total(key, .usd)
        let isSelected = key == store.month
        let isFuture = key > WalletMonth.current && list.isEmpty
        return Button {
            openMonth(key)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(key.name)
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? AnyShapeStyle(Color.appAccent) : (isFuture ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary)))
                    Spacer()
                    if !list.isEmpty {
                        Text(WL.linesCount(list.count)).font(.app(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if list.isEmpty {
                    Text("—").foregroundStyle(.tertiary)
                } else {
                    if tmt > 0 {
                        Text(WalletFormat.money(tmt, .tmt))
                            .font(.app(size: 20, weight: .semibold))
                            .foregroundStyle(WalletCurrency.tmt.color)
                    }
                    if usd > 0 {
                        Text(WalletFormat.money(usd, .usd))
                            .font(.app(.bodyLarge, weight: .semibold))
                            .foregroundStyle(WalletCurrency.usd.color)
                    }
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
            .modifier(DashboardCardSurface())
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                        .strokeBorder(Color.appAccent.opacity(0.55), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(WL.openMonthList)
    }

    /// Eksen üst sınırı "yuvarlak" bir sayıya çıkıyor (1, 2, 2.5, 5 × 10ⁿ): para birimi değişince
    /// eksen sıçramıyor, çubuklar ve etiketler yeni ölçeğe akıyor.
    private func niceMax(_ value: Double) -> Double {
        guard value > 0 else { return 100 }
        let exp = pow(10, floor(log10(value)))
        let f = value / exp
        let step: Double = f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10
        return step * exp
    }

    private func yearChart(_ months: [WalletMonth]) -> some View {
        let selected = store.month
        let top = niceMax(months.map { store.total($0, chartCurrency) }.max() ?? 0)
        return Chart(months) { key in
            let value = store.total(key, chartCurrency)
            BarMark(x: .value("Month", key.short), y: .value("Amount", value))
                .cornerRadius(5)
                .foregroundStyle(key == selected ? chartCurrency.color : chartCurrency.color.opacity(0.35))
                .annotation(position: .top, spacing: 3) {
                    Text(WalletFormat.number(value))
                        .font(.app(size: 10).monospacedDigit())
                        .foregroundStyle(key == selected ? .primary : .secondary)
                        .contentTransition(.numericText())
                        .opacity(value > 0 ? 1 : 0)
                }
        }
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                AxisValueLabel()
            }
        }
        // Tek, yumuşak bir geçiş: çubuk boyu, renk ve eksen aynı eğriyle akıyor (yaylanma yok).
        .animation(.smooth(duration: 0.5), value: chartCurrency)
    }
}

/// Tarihsiz bir satır: ad, tutar ve gün seçen düğme.
private struct WalletUndatedRow: View {
    @Environment(WalletStore.self) private var store
    let id: UUID
    let month: WalletMonth
    @State private var open = false

    var body: some View {
        let entry = store.binding(for: id)
        let e = entry.wrappedValue
        let first = WalletCalendar.date(month, day: 1) ?? Date()
        let last = WalletCalendar.date(month, day: WalletCalendar.daysIn(month)) ?? first
        HStack(spacing: 12) {
            Text(e.title.isEmpty ? "—" : e.title).lineLimit(1)
            Spacer()
            Text(WalletFormat.money(e.amount, e.currency))
                .monospacedDigit()
                .foregroundStyle(e.currency.color)
            Button {
                open = true
            } label: {
                Label(WL.setDate, systemImage: "calendar.badge.plus")
            }
            .controlSize(.small)
            .popover(isPresented: $open, arrowEdge: .bottom) {
                DatePicker(
                    "",
                    selection: Binding(
                        get: { entry.wrappedValue.date ?? first },
                        set: {
                            entry.wrappedValue.date = $0
                            open = false
                        }
                    ),
                    in: first...last,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(14)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}
