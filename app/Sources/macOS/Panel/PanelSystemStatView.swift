import SwiftUI
import AppKit
import GlassDoKit

/// Kenar panelindeki tek ölçer görünümü. Ana penceredeki panoyla aynı
/// kartları kullanır — dar panel için ayrı bir tasarım tutmak ikisinin
/// zamanla birbirinden ayrılmasına yol açardı. Panel yalnızca ray ikonunun
/// seçtiği ölçeri gösterir.
struct PanelSystemStatView: View {
    enum Metric {
        case network, battery, disk, processor
    }

    let metric: Metric

    private let controller = SystemStatsController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation? {
        reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1.0)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                switch metric {
                case .network:
                    // Ana penceredeki ağ sayfasıyla aynı kart düzeni.
                    PanelNetworkView(
                        network: controller.network,
                        reduceMotion: reduceMotion,
                        animation: animation
                    )
                    PanelNetworkProcessList(reduceMotion: reduceMotion).panelCard()
                    SpeedTestSection(isCompact: true).panelCard()

                case .battery:
                    PanelBatteryView(
                        battery: controller.battery,
                        reduceMotion: reduceMotion,
                        animation: animation
                    )

                case .disk:
                    PanelDiskView(
                        disk: controller.disk,
                        reduceMotion: reduceMotion,
                        animation: animation
                    )

                case .processor:
                    PanelProcessorView(
                        cpu: controller.cpu,
                        memory: controller.memory,
                        reduceMotion: reduceMotion,
                        animation: animation
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .edgePanelContentFrame()
        .task { controller.start() }
        .onDisappear { controller.stop() }
    }
}

// MARK: - Compact processor and memory

/// CPU ve belleği dar ray panelinde tek bakışta okunacak iki bağlı bölüm
/// olarak sunar. Anlık değerler önde, açıklayıcı kırılım ve geçmiş arkada.
struct PanelProcessorView: View {
    let cpu: CPULoadStats
    let memory: MemoryStats
    let reduceMotion: Bool
    let animation: Animation?
    /// Menü çubuğunda `false`: belleğin orada kendi ölçeri var, süreç
    /// kapatma onayı da dışarı tıklanınca kapanan pencerede kayboluyor.
    var isFull = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelHeader(
                symbol: "cpu",
                title: L10n.processorLoadLabel,
                subtitle: "\(L10n.processorCoreSummary(cpu.coreCount)) · \(thermalText)",
                tint: thermalTint
            )
            .padding(.bottom, 2)

            loadCard

            if !cpu.perCoreUsage.isEmpty {
                coreActivity.panelCard()
            }

            PanelCPUProcessList(reduceMotion: reduceMotion, allowsQuitting: isFull).panelCard()

            if isFull { memoryCard }
        }
        .animation(animation, value: cpu)
        .animation(animation, value: memory)
    }

    /// Toplam yük ve neye gittiği: bellek kartıyla aynı düzen.
    private var loadCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            panelValue(SystemFormat.percent(cpu.usage), size: 24, reduceMotion: reduceMotion)

            panelBar([
                (cpu.userUsage, SystemPalette.accent),
                (cpu.systemUsage, SystemPalette.secondary),
            ])

            HStack(alignment: .top, spacing: 8) {
                figure(L10n.processorUserLabel, SystemFormat.percent(cpu.userUsage), SystemPalette.accent)
                figure(L10n.processorSystemLabel, SystemFormat.percent(cpu.systemUsage), SystemPalette.secondary)
            }
        }
        .panelCard()
    }

    /// Çekirdek başına yük: kompakt başlık, sağda en yoğun çekirdek, altında
    /// sütunlar. Panel dar olduğu için grafik 60 pt — sütunlar sıkışsa da
    /// hepsi görünür kalıyor, çünkü genişlik çekirdek sayısına bölünüyor.
    private var coreActivity: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(L10n.processorCoreActivityLabel)
                    .font(.app(.bodyLarge, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let busiest = PerCoreLoadChart.busiest(in: cpu.perCoreUsage) {
                    Text(L10n.processorBusiestCore(busiest.number, busiest.usage))
                        .font(.app(.caption, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            PerCoreLoadChart(
                usages: cpu.perCoreUsage,
                color: SystemPalette.accent,
                height: 60,
                animation: animation
            )
        }
    }

    private var memoryCard: some View {
        let total = Double(max(memory.total, 1))

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                panelCardTitle(symbol: "memorychip", title: L10n.memoryLabel, tint: memoryTint)
                Spacer(minLength: 4)
                Text(memoryPressureText)
                    .font(.app(.caption, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                panelValue(SystemFormat.memoryBytes(memory.used), size: 20, reduceMotion: reduceMotion)
                Text("/ \(SystemFormat.memoryBytes(memory.total))")
                    .font(.app(.body, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                compactPill("", SystemFormat.percent(memory.usedFraction, decimals: 0))
            }

            panelBar([
                (Double(memory.appMemory) / total, SystemPalette.accent),
                (Double(memory.wired) / total, SystemPalette.secondary),
                (Double(memory.compressed) / total, SystemPalette.tertiary),
            ])

            HStack(alignment: .top, spacing: 8) {
                figure(L10n.memoryAppsLabel, SystemFormat.memoryBytes(memory.appMemory), SystemPalette.accent)
                figure(L10n.memoryWiredLabel, SystemFormat.memoryBytes(memory.wired), SystemPalette.secondary)
                figure(L10n.memoryCompressedLabel, SystemFormat.memoryBytes(memory.compressed), SystemPalette.tertiary)
            }

            StatStackedBarChart(
                samples: memory.history,
                colors: [SystemPalette.accent, SystemPalette.secondary, SystemPalette.tertiary],
                height: 52,
                capacity: 34
            )
        }
        .panelCard()
    }

    private func figure(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(.app(.micro, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            panelValue(value, size: 13, reduceMotion: reduceMotion)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var thermalText: String {
        switch cpu.thermalPressure {
        case .nominal: L10n.thermalNominal
        case .fair: L10n.thermalFair
        case .serious: L10n.thermalSerious
        case .critical: L10n.thermalCritical
        }
    }

    private var thermalTint: Color {
        switch cpu.thermalPressure {
        case .nominal: SystemPalette.positive
        case .fair: SystemPalette.warning
        case .serious, .critical: SystemPalette.danger
        }
    }

    private var memoryTint: Color {
        if memory.unreclaimableFraction >= 0.8 { return SystemPalette.danger }
        if memory.unreclaimableFraction >= 0.6 { return SystemPalette.warning }
        return SystemPalette.positive
    }

    private var memoryPressureText: String {
        "\(L10n.memoryUnreclaimableLabel) \(SystemFormat.percent(memory.unreclaimableFraction, decimals: 0))"
    }
}

// MARK: - Compact battery

extension BatteryStats {
    /// Takılıyken boşalmanın kullanıcıya gösterilen sebebi.
    var drainText: String? {
        switch pluggedInDrain {
        case .chargerAtLimit: L10n.drainChargerAtLimit(Int(charger?.ratedWatts ?? 0))
        case .inputBelowRating: L10n.drainInputBelowRating
        case .unknown: L10n.drainUnknown
        case nil: nil
        }
    }
}

/// Bataryanın anlık durumu ile uzun vadeli sağlığını tek, sakin bir bilgi
/// akışında gösterir. Büyük pano kartları yerine dar panelin gerçek genişliği
/// için tasarlandığı için metinler kesilmez ve göstergeler rayın altına kaçmaz.
struct PanelBatteryView: View {
    let battery: BatteryStats
    let reduceMotion: Bool
    let animation: Animation?
    /// Ana pencerede `true`: kimlik zaten üst şeritteki sayfa rozetinde
    /// gösteriliyor, burada tekrarlanırsa "Battery" iki kez yazılmış olurdu.
    /// Kenar panelinde o rozet yok, kimlik yalnızca burada.
    var isWide = false

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 16 : 10) {
            if !isWide {
                panelHeader(
                    symbol: "battery.100percent",
                    title: L10n.batteryLabel,
                    subtitle: battery.isCharging ? L10n.batteryChargingLabel : adapterStatus,
                    tint: battery.isCharging ? SystemPalette.positive : SystemPalette.accent
                )
                .padding(.bottom, 2)
            }

            if battery.isPresent {
                if battery.isAdapterConnected { card { powerSupply } }
                card { charge }
                card { electrical }
                card { health }
            } else {
                card { unavailablePanel(L10n.batteryUnavailable, symbol: "battery.slash") }
            }
        }
        .animation(animation, value: battery)
    }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if isWide {
            content().dashboardCard()
        } else {
            content().panelCard()
        }
    }

    private var charge: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    panelValue("\(battery.chargePercent)%", size: isWide ? 28 : 24, reduceMotion: reduceMotion)
                    capacityText("\(battery.charge) / \(battery.currentCapacity) mAh")
                }

                Spacer(minLength: 4)

                CompactBatteryGauge(
                    fraction: Double(battery.chargePercent) / 100,
                    isCharging: battery.isCharging,
                    animation: animation
                )
                .frame(width: 72, height: 32)
            }

            HStack(spacing: 8) {
                compactPill(
                    L10n.batteryTemperatureLabel,
                    battery.temperature.map { SystemFormat.decimals($0, 0, unit: "°C") } ?? "—",
                    tint: temperatureTint
                )

                if let minutes = battery.minutesRemaining, !battery.isCharging {
                    compactPill("", L10n.batteryTimeRemaining(minutes))
                }
            }
        }
    }

    private func capacityText(_ text: String) -> some View {
        Text(text)
            .font(.app(.body, weight: .medium))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText())
            .lineLimit(1)
    }

    /// Takılı adaptörün Mac'e yetip yetmediği; sorunun cevabı en üstte.
    private var powerSupply: some View {
        let isShort = battery.pluggedInDrain != nil
        return VStack(alignment: .leading, spacing: 6) {
            panelCardTitle(
                symbol: isShort ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                title: isShort ? L10n.powerNotEnoughLabel : L10n.powerEnoughLabel,
                tint: isShort ? SystemPalette.warning : SystemPalette.positive
            )
            if let input = battery.charger?.inputWatts, let load = battery.charger?.systemLoadWatts {
                Text(L10n.powerInputVersusLoad(
                    SystemFormat.decimals(input, 1, unit: "W"), SystemFormat.decimals(load, 1, unit: "W")
                ))
                .font(.app(.body, weight: .medium))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            }
            if let drainText = battery.drainText {
                Text(drainText)
                    .font(.app(.body))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Güç adaptörü ve o anki elektriksel değerler.
    private var electrical: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                panelCardTitle(
                    symbol: battery.isAdapterConnected ? "powerplug.fill" : "powerplug",
                    title: L10n.batteryAdapterLabel,
                    tint: battery.isAdapterConnected ? SystemPalette.positive : .secondary
                )
                Spacer(minLength: 6)
                Text(adapterStatus)
                    .font(.app(.body, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            HStack(alignment: .top, spacing: 8) {
                metric(L10n.batteryPowerLabel, SystemFormat.decimals(battery.power, 2, unit: "W"))
                metric(L10n.batteryAmperageLabel, SystemFormat.decimals(battery.amperage, 2, unit: "A"))
                metric(L10n.batteryVoltageLabel, SystemFormat.decimals(battery.voltage, 2, unit: "V"))
            }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.app(isWide ? .caption : .micro, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            panelValue(value, size: isWide ? 15 : 13, reduceMotion: reduceMotion)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var health: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                panelCardTitle(symbol: "heart.fill", title: L10n.batteryHealthLabel, tint: conditionColor)
                Spacer(minLength: 6)
                Text(conditionText)
                    .font(.app(.body, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                panelValue(
                    SystemFormat.percent(battery.healthFraction, decimals: 0),
                    size: isWide ? 28 : 20, reduceMotion: reduceMotion
                )
                Spacer(minLength: 4)
                compactPill(L10n.batteryCyclesLabel, "\(battery.cycleCount)")
            }

            panelBar([(battery.healthFraction, conditionColor)])

            capacityText("\(battery.currentCapacity) / \(battery.designCapacity) mAh")
        }
    }

    private var adapterStatus: String {
        if battery.isCharging { return L10n.batteryChargingLabel }
        return battery.isAdapterConnected ? "—" : L10n.batteryAdapterDisconnected
    }

    private var temperatureTint: Color? {
        guard let temperature = battery.temperature else { return nil }
        if temperature >= 45 { return SystemPalette.danger }
        if temperature >= 35 { return SystemPalette.warning }
        return nil
    }

    private var conditionText: String {
        switch battery.condition {
        case .perfect: L10n.batteryConditionPerfect
        case .good: L10n.batteryConditionGood
        case .fair: L10n.batteryConditionFair
        case .service: L10n.batteryConditionService
        }
    }

    private var conditionColor: Color {
        switch battery.condition {
        case .perfect, .good: SystemPalette.positive
        case .fair: SystemPalette.warning
        case .service: SystemPalette.danger
        }
    }

}

// MARK: - Compact disk

struct PanelDiskView: View {
    let disk: DiskStats
    let reduceMotion: Bool
    let animation: Animation?
    /// Kalıcı yüzeylerde (kenar paneli, ana pencere) dosya Çöp Kutusu'na
    /// taşınabiliyor. Menü çubuğu popover'ı `.transient`: dışarıya çıkan her
    /// etkileşimde kapanıyor, dolayısıyla onay penceresi açılırken altındaki
    /// bağlam kayboluyor — kullanıcı neyi sildiğini göremeden karar verirdi.
    /// Orada liste yalnızca okunuyor; Finder'da göstermek duruyor.
    var allowsDeletion = true
    /// Ana pencerede kart ölçüleri ve yazılar büyüyor, kimlik de sayfanın
    /// kendi başlığında olduğu için burada tekrarlanmıyor.
    var isWide = false

    @State private var analyzer = DiskSpaceAnalyzer.shared
    @State private var pendingDeletion: StorageCandidate?
    @State private var hoveredID: StorageCandidate.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 16 : 10) {
            if !isWide {
                panelHeader(
                    symbol: "internaldrive",
                    title: L10n.diskLabel,
                    subtitle: disk.volumeName.isEmpty ? nil : disk.volumeName,
                    tint: usageTint
                )
                .padding(.bottom, 2)
            }
            card { usage }
            card { storageInspector }
        }
        .animation(animation, value: disk)
        .task { analyzer.scanIfNeeded() }
        .alert(
            pendingDeletion.map { L10n.storageDeleteTitle($0.name) } ?? "",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            presenting: pendingDeletion
        ) { item in
            Button(L10n.storageCancel, role: .cancel) {
                pendingDeletion = nil
            }
            Button(L10n.storageMoveToTrash, role: .destructive) {
                pendingDeletion = nil
                analyzer.moveToTrash(item)
            }
        } message: { _ in
            Text(L10n.storageDeleteMessage)
        }
    }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if isWide {
            content().dashboardCard()
        } else {
            content().panelCard()
        }
    }

    /// Ne kadar dolu, ne kadar yer var; çubuk ikisinin oranını gösteriyor.
    private var usage: some View {
        VStack(alignment: .leading, spacing: isWide ? 16 : 12) {
            HStack(alignment: .top, spacing: 16) {
                capacity(L10n.diskUsedLabel, disk.used, color: usageTint)
                capacity(L10n.diskFreeLabel, disk.free, color: usageTint.opacity(0.3))
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(usageTint.opacity(0.16))
                    Capsule()
                        .fill(usageTint)
                        .frame(width: geometry.size.width * CGFloat(disk.usedFraction))
                }
            }
            .frame(height: isWide ? 12 : 8)
            .accessibilityHidden(true)

            HStack {
                Text(SystemFormat.percent(disk.usedFraction, decimals: 0))
                Spacer(minLength: 8)
                Text("\(L10n.s("Toplam", "Total", "Всего")): \(SystemFormat.bytes(disk.total))")
            }
            .font(.app(.caption, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func capacity(_ label: String, _ bytes: UInt64, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label)
                    .font(.app(.caption, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(SystemFormat.bytes(bytes))
                .font(.app(size: isWide ? 28 : 20, weight: .semibold))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var storageInspector: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L10n.storageLargestItems)
                    .font(.app(.bodyLarge, weight: .semibold))

                Spacer(minLength: 0)

                Button {
                    analyzer.scan()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(.pressScale)
                .disabled(analyzer.isScanning)
                .help(L10n.storageScanAgain)
                .accessibilityLabel(L10n.storageScanAgain)
            }

            if analyzer.isScanning && analyzer.items.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L10n.storageScanning)
                        .font(.app(.caption, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
            } else if analyzer.items.isEmpty {
                Text(analyzer.errorMessage ?? L10n.storageNoItems)
                    .font(.app(.caption, weight: .medium))
                    .foregroundStyle(analyzer.errorMessage == nil ? Color.secondary : SystemPalette.danger)
                    .frame(maxWidth: .infinity, minHeight: 54)
            } else {
                VStack(spacing: 4) {
                    ForEach(analyzer.items.prefix(10)) { item in
                        storageRow(item)
                    }
                }
            }

            if let error = analyzer.errorMessage, !analyzer.items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(error)
                        .font(.app(.micro, weight: .medium))
                        .foregroundStyle(SystemPalette.danger)
                        .fixedSize(horizontal: false, vertical: true)

                    // "Yönetici izni gerekiyor" deyip kullanıcıyı ortada
                    // bırakmak yerine iznin verildiği yere götürüyoruz:
                    // Gizlilik ve Güvenlik → Uygulama Yönetimi.
                    HStack(spacing: 10) {
                        Button(L10n.openPrivacySettings) {
                            if let url = URL(
                                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles"
                            ) {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.app(.micro, weight: .semibold))
                        .foregroundStyle(Color.appAccent)

                        if let blocked = analyzer.blockedItem {
                            Button(L10n.revealInFinder) {
                                analyzer.reveal(blocked)
                            }
                            .buttonStyle(.plain)
                            .font(.app(.micro, weight: .medium))
                            .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    /// Satır dolgusu uygulamanın listenin en büyüğüne oranı: bellek
    /// sayfasındaki listeyle aynı okuma.
    private func storageRow(_ item: StorageCandidate) -> some View {
        let isHovered = hoveredID == item.id
        let largest = max(analyzer.items.first?.allocatedSize ?? 0, 1)
        let fraction = min(Double(item.allocatedSize) / Double(largest), 1)
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)

        return HStack(spacing: isWide ? 12 : 9) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 25, height: 25)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.app(isWide ? .headline : .body, weight: .medium))
                    .lineLimit(1)

                Text(item.parentName)
                    .font(.app(.micro, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(SystemFormat.bytes(item.allocatedSize))
                .font(.app(isWide ? .bodyLarge : .caption, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Button {
                analyzer.reveal(item)
            } label: {
                Image(systemName: "magnifyingglass")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(L10n.storageRevealInFinder)
            .accessibilityLabel(L10n.storageRevealInFinder)

            // Sistem uygulamalarında düğme hiç çizilmiyor: SIP silmeye
            // izin vermiyor, basıp hata almak kullanıcıyı yanıltırdı.
            if allowsDeletion, item.canDelete {
                Button {
                    pendingDeletion = item
                } label: {
                    Group {
                        if analyzer.removingIDs.contains(item.id) {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "trash")
                        }
                    }
                    .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                // Her satırda kırmızı bir düğme listeyi uyarı gibi
                // gösteriyordu: renk yalnızca satırın üstüne gelince.
                .foregroundStyle(isHovered ? SystemPalette.danger : Color.secondary)
                .disabled(analyzer.removingIDs.contains(item.id))
                .help(L10n.storageMoveToTrash)
                .accessibilityLabel(L10n.storageMoveToTrash)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    shape.fill(Color.primary.opacity(isHovered ? 0.07 : 0.035))
                    shape
                        .fill(LinearGradient(
                            colors: [SystemPalette.accent.opacity(0.26), SystemPalette.accent.opacity(0.10)],
                            startPoint: .leading, endPoint: .trailing
                        ))
                        .frame(width: geometry.size.width * fraction)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            // Komşu satırın girişi bu satırın çıkışından önce gelebiliyor.
            if inside { hoveredID = item.id } else if isHovered { hoveredID = nil }
        }
        .onTapGesture(count: 2) { analyzer.reveal(item) }
        .transition(
            reduceMotion
                ? .opacity
                : .opacity.combined(with: .scale(scale: 0.98, anchor: .trailing))
        )
    }

    private var usageTint: Color {
        if disk.usedFraction >= 0.9 { return SystemPalette.danger }
        if disk.usedFraction >= 0.75 { return SystemPalette.warning }
        return SystemPalette.accent
    }
}

// MARK: - Panel primitives

func panelHeader(
    symbol: String,
    title: String,
    subtitle: String? = nil,
    tint: Color
) -> some View {
    HStack(spacing: 10) {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 28, height: 28)
            .background {
                RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                    .fill(tint.opacity(0.14))
            }

        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.app(.titleLarge, weight: .semibold))
            if let subtitle {
                Text(subtitle)
                    .font(.app(.caption, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }

        Spacer(minLength: 0)
    }
}

/// Kart başlığı: küçük renkli daire ve ad.
func panelCardTitle(symbol: String, title: String, tint: Color) -> some View {
    HStack(spacing: 7) {
        Image(systemName: symbol)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 20, height: 20)
            .background(Circle().fill(tint.opacity(0.14)))
            .accessibilityHidden(true)
        Text(title)
            .font(.app(.bodyLarge, weight: .semibold))
            .lineLimit(1)
    }
}

private func panelValue(_ text: String, size: CGFloat, reduceMotion: Bool) -> some View {
    Text(text)
        .font(.app(size: size, weight: .semibold))
        .monospacedDigit()
        .contentTransition(reduceMotion ? .identity : .numericText())
        .lineLimit(1)
        .minimumScaleFactor(0.6)
}

/// Bütünün dilimleri; kalan boşluk rayın kendisi.
private func panelBar(_ parts: [(fraction: Double, color: Color)]) -> some View {
    GeometryReader { geo in
        let spacing: CGFloat = 2
        let available = max(geo.size.width - spacing * CGFloat(max(parts.count - 1, 0)), 0)

        ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.08))
            HStack(spacing: spacing) {
                ForEach(parts.indices, id: \.self) { index in
                    let fraction = min(max(parts[index].fraction, 0), 1)
                    Capsule()
                        .fill(parts[index].color)
                        .frame(width: fraction > 0.002 ? max(available * fraction, 4) : 0)
                }
            }
        }
    }
    .frame(height: 8)
    .clipShape(Capsule())
    .accessibilityHidden(true)
}

private func compactPill(_ label: String, _ value: String, tint: Color? = nil) -> some View {
    HStack(spacing: 5) {
        if !label.isEmpty {
            Text(label)
                .foregroundStyle(.secondary)
        }
        Text(value)
            .foregroundStyle(tint ?? Color.primary)
            .monospacedDigit()
    }
    .font(.app(.caption, weight: .semibold))
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
    .background {
        Capsule().fill(Color.primary.opacity(0.065))
    }
}

private var panelSurface: some View {
    RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)
        .fill(Color.primary.opacity(0.055))
        .overlay {
            RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)
                .strokeBorder(Color.white.opacity(0.055), lineWidth: 0.5)
        }
}

extension View {
    /// Dar paneldeki kart: `dashboardCard()`'ın küçük ölçülü karşılığı.
    func panelCard() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { panelSurface }
    }
}

private func unavailablePanel(_ text: String, symbol: String) -> some View {
    VStack(spacing: 8) {
        Image(systemName: symbol)
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(.secondary)
        Text(text)
            .font(.app(.bodyLarge, weight: .medium))
            .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, minHeight: 120)
}

private struct CompactBatteryGauge: View {
    let fraction: Double
    let isCharging: Bool
    let animation: Animation?

    var body: some View {
        HStack(spacing: 3) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .stroke(Color.secondary.opacity(0.55), lineWidth: 2)

                    RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                        .fill(isCharging ? SystemPalette.positive : SystemPalette.accent)
                        .frame(
                            width: max((geometry.size.width - 8) * CGFloat(min(max(fraction, 0), 1)), 4),
                            height: geometry.size.height - 8
                        )
                        .padding(4)
                        .animation(animation, value: fraction)

                    if isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }

            Capsule()
                .fill(Color.secondary.opacity(0.55))
                .frame(width: 3, height: 12)
        }
        .accessibilityHidden(true)
    }
}

/// Tam ekran sistem kartlarının büyük tipografisini dar panele sıkıştırmak
/// yerine, ağın iki temel sorusunu sırayla cevaplayan kompakt görünüm:
/// “Şu an ne oluyor?” ve “Ne kadar veri kullandım?”.
struct PanelNetworkView: View {
    let network: NetworkStats
    let reduceMotion: Bool
    let animation: Animation?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
                .padding(.bottom, 2)
            liveRates
            usageCard
        }
        .animation(animation, value: network)
    }

    /// Günlük toplamlar ve son yedi gün.
    private var usageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            usageSummary
            historyColumns
            Divider().opacity(0.3)
            dailyUsageList

            // Panel ile Ayarlar aynı gerçeği söylemeli: ajan kayıtlıysa
            // geçmiş kapalıyken de birikiyor, değilse birikmiyor. Kayıtlı
            // olup da susuyorsa ikisi de doğru değil — ölçümü uygulama
            // sürdürüyor ve bu, kullanıcının düzeltmesi gereken bir durum.
            Text(historyHint)
                .font(.app(.micro))
                .foregroundStyle(NetworkHistoryStore.shared.isAgentSilent ? .secondary : .tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .panelCard()
    }

    private var historyHint: String {
        guard NetworkAgentSettings.isEnabled else { return L10n.networkHistoryHint }
        return NetworkHistoryStore.shared.isAgentSilent
            ? L10n.networkHistoryHintAgentSilent
            : L10n.networkHistoryHintAgentEnabled
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "network")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(SystemPalette.secondary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .fill(SystemPalette.secondary.opacity(0.14))
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.networkActivityLabel)
                    .font(.app(.titleLarge, weight: .semibold))

                HStack(spacing: 5) {
                    Text(network.interfaceName.isEmpty ? "—" : network.interfaceName)

                    if !network.localAddress.isEmpty {
                        Text("•")
                        Text(network.localAddress)
                    }
                }
                .font(.app(.caption, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 0)

            Circle()
                .fill(network.interfaceName.isEmpty ? Color.secondary : SystemPalette.positive)
                .frame(width: 7, height: 7)
                .shadow(
                    color: (network.interfaceName.isEmpty ? Color.clear : SystemPalette.positive)
                        .opacity(0.45),
                    radius: 4
                )
                .accessibilityHidden(true)
        }
    }

    /// Yön renkleri tek yerde: kutucuklar, kıvrımlar ve canlı grafik aynı
    /// kaynağı okuyor. İki mavi ton ayırt edilemiyordu; yeşil–kırmızı ise
    /// en yaygın renk körlüğünde aynı renge düşüyor ve kırmızı grafikte
    /// "hata" diye okunuyor — yükleme bir hata değil, sadece öbür yön.
    static let downloadColor = SystemPalette.secondary
    static let uploadColor = SystemPalette.warning

    /// İki yön iki kart: büyük sayı anlık hız, altında açılıştan beri
    /// biriken toplam ve o yönün kendi kıvrımı.
    private var liveRates: some View {
        HStack(spacing: 10) {
            rateTile(
                label: L10n.networkDownloadLabel,
                total: network.totalReceived,
                rate: network.downloadRate,
                history: network.downloadHistory,
                symbolName: "arrow.down",
                color: Self.downloadColor
            )
            rateTile(
                label: L10n.networkUploadLabel,
                total: network.totalSent,
                rate: network.uploadRate,
                history: network.uploadHistory,
                symbolName: "arrow.up",
                color: Self.uploadColor
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func rateTile(
        label: String,
        total: UInt64,
        rate: Double,
        history: [Double],
        symbolName: String,
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: symbolName)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(color.opacity(0.14)))
                Text(label)
                    .font(.app(.body, weight: .semibold))
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(SystemFormat.rate(rate))
                    .font(.app(size: 19, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("\(L10n.networkSinceBootLabel): \(SystemFormat.bytes(total))")
                    .font(.app(.micro))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            StatSparkline(samples: history, color: color, capacity: 40)
                .frame(height: 30)
        }
        .panelCard()
        .accessibilityElement(children: .combine)
    }

    private var usageSummary: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.networkTodayLabel)
                    .font(.app(.caption, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(SystemFormat.bytes(network.today))
                    .font(.app(size: 27, weight: .semibold))
                    .monospacedDigit()
                    .tracking(-0.6)
                    .contentTransition(reduceMotion ? .identity : .numericText())
            }
        }
    }

    /// Kenar panelinde sütunlar okunmuyor: son yedi günün her biri kendi
    /// adı ve miktarıyla, en yenisi üstte.
    private var dailyUsageList: some View {
        let totals = Array(network.dailyTotals.suffix(7).reversed())
        let peak = max(totals.max() ?? 0, 1)
        let calendar = Calendar.current
        return VStack(spacing: 6) {
            ForEach(Array(totals.enumerated()), id: \.offset) { offset, bytes in
                let day = calendar.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
                HStack(spacing: 8) {
                    Text(offset == 0 ? L10n.s("Bugün", "Today", "Сегодня")
                         : day.formatted(.dateTime.weekday(.abbreviated).day()))
                        .font(.app(.micro, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 62, alignment: .leading)
                        .lineLimit(1)

                    GeometryReader { geo in
                        Capsule()
                            .fill(SystemPalette.secondary.opacity(0.85))
                            .frame(width: max(2, geo.size.width * CGFloat(bytes) / CGFloat(peak)))
                    }
                    .frame(height: 5)

                    Text(SystemFormat.bytes(bytes))
                        .font(.app(.micro, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: 60, alignment: .trailing)
                        .lineLimit(1)
                }
            }
        }
    }

    private var historyColumns: some View {
        HStack(alignment: .top, spacing: 8) {
            historyItem(L10n.networkYesterdayLabel, network.yesterday)
            historyItem(L10n.networkLast7DaysLabel, network.last7Days)
            historyItem(L10n.networkLast30DaysLabel, network.last30Days)
        }
    }

    private func historyItem(_ label: String, _ bytes: UInt64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.app(.micro, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(SystemFormat.bytes(bytes))
                .font(.app(.body, weight: .semibold))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Süreç bazlı ağ kullanımı

/// Activity Monitor'ün Ağ sekmesindeki listenin panele sığan hâli: en çok
/// harcayan beş süreç, indirme/gönderme kırılımıyla.
///
/// Tablo değil liste: dar panelde sütun başlıklarına ayıracak yer yok, üstelik
/// beş satır için başlık satırı taşımak da gereksiz. Bölüm katlanabilir ve
/// tercih kalıcı — kapalıyken ölçüm de durur, kimsenin bakmadığı bir liste
/// için dört saniyede bir süreç başlatmanın karşılığı yok.
struct PanelNetworkProcessList: View {
    let reduceMotion: Bool

    @State private var monitor = NetworkProcessMonitor.shared
    @AppStorage("panel.network.processesExpanded") private var isExpanded = true
    @State private var pendingQuit: NetworkProcessUsage?

    /// Reduce Motion açıkken yalnızca kısa bir sönümlenme kalıyor. Normalde
    /// kritik sönümlü yay: liste kendiliğinden güncelleniyor, kullanıcının
    /// taşıdığı bir momentum yok — taşma burada yalan olurdu.
    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header

            if isExpanded {
                content
                    .transition(.opacity)
            }
        }
        .animation(motion, value: isExpanded)
        .animation(motion, value: monitor.processes)
        .onAppear { if isExpanded { monitor.start() } }
        .onDisappear { if isExpanded { monitor.stop() } }
        .onChange(of: isExpanded) { _, expanded in
            if expanded { monitor.start() } else { monitor.stop() }
        }
        .alert(
            pendingQuit.map { L10n.networkProcessQuitPrompt(NetworkProcessPresentation(usage: $0).displayName) } ?? "",
            isPresented: Binding(
                get: { pendingQuit != nil },
                set: { if !$0 { pendingQuit = nil } }
            ),
            presenting: pendingQuit
        ) { usage in
            Button(L10n.cancel, role: .cancel) {
                pendingQuit = nil
            }
            Button(L10n.networkProcessQuit, role: .destructive) {
                pendingQuit = nil
                NetworkProcessPresentation(usage: usage).requestTermination()
            }
        } message: { _ in
            Text(L10n.networkProcessQuitMessage)
        }
    }

    private var header: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))

                Text(L10n.networkTopProcessesLabel)
                    .font(.app(.bodyLarge, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 0)

                if isExpanded, !monitor.processes.isEmpty {
                    Text("\(monitor.processes.count)")
                        .font(.app(.caption, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var content: some View {
        if monitor.isUnavailable {
            note(L10n.networkProcessesUnavailable, symbolName: "exclamationmark.triangle")
        } else if !monitor.hasSampled {
            HStack(spacing: 7) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.networkProcessesHint)
                    .font(.app(.micro))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        } else if monitor.processes.isEmpty {
            note(L10n.networkProcessesEmpty, symbolName: "wifi.slash")
        } else {
            VStack(spacing: 3) {
                ForEach(monitor.processes) { usage in
                    PanelNetworkProcessRow(
                        usage: usage,
                        reduceMotion: reduceMotion,
                        onQuitRequested: { pendingQuit = usage }
                    )
                }
            }

            Text(L10n.networkProcessesHint)
                .font(.app(.micro))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Ölçüm alınamadığında ya da hiç trafik yokken gösterilen sakin satır.
    private func note(_ text: String, symbolName: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbolName)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)

            Text(text)
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// Tek süreç satırı: ikon, ad, indirme/gönderme ve toplam. Sağdaki iki
/// düğme yalnızca kullanıcının kendi uygulamalarında etkin — arka plan
/// süreçleri ve GlassDo'nun kendisi görünür ama dokunulamaz.
private struct PanelNetworkProcessRow: View {
    let usage: NetworkProcessUsage
    let reduceMotion: Bool
    let onQuitRequested: () -> Void

    @State private var isHovering = false
    @State private var isQuitHovering = false

    var body: some View {
        let presentation = NetworkProcessPresentation(usage: usage)

        return HStack(spacing: 9) {
            icon(for: presentation)

            VStack(alignment: .leading, spacing: 2) {
                Text(presentation.displayName)
                    .font(.app(.bodyLarge, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 8) {
                    traffic(symbolName: "arrow.down", bytes: usage.bytesIn, color: SystemPalette.secondary)
                    traffic(symbolName: "arrow.up", bytes: usage.bytesOut, color: SystemPalette.accent)
                }
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 3) {
                Text(SystemFormat.bytes(usage.total))
                    .font(.app(.body, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .lineLimit(1)

                controls(presentation)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.075 : 0.03))
        }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.14), value: isHovering)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(presentation.displayName), "
            + "\(L10n.networkDownloadLabel) \(SystemFormat.bytes(usage.bytesIn)), "
            + "\(L10n.networkUploadLabel) \(SystemFormat.bytes(usage.bytesOut))"
        )
    }

    @ViewBuilder
    private func icon(for presentation: NetworkProcessPresentation) -> some View {
        if let image = presentation.icon {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 26, height: 26)
        } else {
            // Arka plan süreçlerinin ikonu yok. Boş bırakmak yerine nötr bir
            // rozet: satırların hizası bozulmasın.
            RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(width: 26, height: 26)
                .overlay {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
        }
    }

    private func traffic(symbolName: String, bytes: UInt64, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbolName)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(color)

            Text(SystemFormat.bytes(bytes))
                .font(.app(.caption))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func controls(_ presentation: NetworkProcessPresentation) -> some View {
        let isControllable = presentation.isControllable

        return HStack(spacing: 7) {
            Button {
                presentation.activate()
            } label: {
                Image(systemName: "arrow.up.forward.app")
                    .foregroundStyle(isControllable ? Color.secondary : Color.secondary.opacity(0.4))
            }
            .buttonStyle(.plain)
            .disabled(!isControllable)
            .help(L10n.networkProcessActivate)
            .accessibilityLabel(L10n.networkProcessActivate)

            Button {
                onQuitRequested()
            } label: {
                // Kapatma sessiz duruyor; yalnızca üzerine gelindiğinde
                // kırmızıya dönüyor. Rengi kaybolduğunda bile simge ve
                // erişilebilirlik etiketi yerinde kalıyor.
                Image(systemName: "xmark.circle")
                    .foregroundStyle(
                        isControllable
                            ? (isQuitHovering ? Color.red : Color.secondary)
                            : Color.secondary.opacity(0.4)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!isControllable)
            .help(L10n.networkProcessQuit)
            .accessibilityLabel(L10n.networkProcessQuit)
            .onHover { isQuitHovering = $0 && isControllable }
        }
        .font(.app(.bodyLarge, weight: .medium))
    }
}
