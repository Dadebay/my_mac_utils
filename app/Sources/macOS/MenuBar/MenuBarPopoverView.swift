import SwiftUI
import GlassDoKit

/// Menü çubuğundaki bir ölçere tıklanınca açılan kart.
///
/// Menü çubuğu ögesi bir sayı gösterebiliyor; "peki neden bu kadar?"
/// sorusunun cevabı burada. Kenar panelindeki görünümün kopyası değil,
/// kendisi açılıyor.
struct MenuBarPopoverView: View {
    let category: MenuBarCategory
    /// Ölçeri menü çubuğundan kaldırır. Kart, ölçerin kendisine tıklanınca
    /// açıldığı için kaldırma eylemi de burada: kullanıcı ayarları açmadan,
    /// bulduğu yerden kapatabiliyor.
    var onRemove: (() -> Void)?
    /// Ana pencereyi öne getirir — kartın gösterdiği sayfanın tamamı orada.
    var onOpenApp: (() -> Void)?

    private let controller = SystemStatsController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation? {
        reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch category {
                    case .processor:
                        PanelProcessorView(
                            cpu: controller.cpu,
                            memory: controller.memory,
                            reduceMotion: reduceMotion,
                            animation: animation,
                            isFull: false
                        )

                    case .memory:
                        PanelMemoryView(isEmbedded: true)

                    case .disk:
                        PanelDiskView(
                            disk: controller.disk,
                            reduceMotion: reduceMotion,
                            animation: animation,
                            allowsDeletion: false
                        )

                    case .network:
                        PanelNetworkView(
                            network: controller.network,
                            reduceMotion: reduceMotion,
                            animation: animation
                        )
                        SpeedTestSection(isCompact: true).panelCard()

                    case .battery:
                        PanelBatteryView(
                            battery: controller.battery,
                            reduceMotion: reduceMotion,
                            animation: animation
                        )

                    case .device:
                        DeviceCard(device: controller.device, cpu: controller.cpu)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 460)

            // Kaydırmanın dışında: uzun listede de düğmeler görünür kalıyor.
            if onRemove != nil || onOpenApp != nil {
                footer
            }
        }
        .frame(width: 360)
        // Açıkken ölçüm dursa kart donardı; kapanınca abonelik bırakılıyor.
        .task { controller.start() }
        .onDisappear { controller.stop() }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let onOpenApp {
                Button(action: onOpenApp) {
                    PageButtonLabel(
                        title: L10n.s("Uygulamada Aç", "Open in App", "Открыть в приложении"),
                        symbol: "macwindow"
                    )
                }
                .buttonStyle(.pressScale)
            }

            Spacer(minLength: 0)

            if let onRemove {
                Button(
                    L10n.s("Menü Çubuğundan Kaldır", "Remove from Menu Bar", "Убрать из строки меню"),
                    action: onRemove
                )
                .buttonStyle(.plain)
                .font(.app(.body, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Divider().opacity(0.45) }
    }
}

/// Makineyle ilgili, başka bir ölçere ait olmayan değerler.
struct DeviceCard: View {
    let device: DeviceStats
    let cpu: CPULoadStats

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelHeader(
                symbol: "laptopcomputer",
                title: L10n.s("Makine", "Device", "Устройство"),
                subtitle: L10n.processorCoreSummary(cpu.coreCount),
                tint: .appAccent
            )
            .padding(.bottom, 2)

            VStack(alignment: .leading, spacing: 10) {
                panelCardTitle(
                    symbol: "clock.fill",
                    title: L10n.s("Son açılıştan beri", "Since last boot", "С момента загрузки"),
                    tint: SystemPalette.secondary
                )
                VStack(alignment: .leading, spacing: 2) {
                    value(uptimeText, size: 24)
                    Text("\(L10n.s("Açılış", "Booted", "Загружен")): \(bootText)")
                        .font(.app(.body, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .panelCard()

            VStack(alignment: .leading, spacing: 10) {
                panelCardTitle(
                    symbol: "thermometer.medium",
                    title: L10n.s("Sıcaklık", "Temperature", "Температура"),
                    tint: SystemPalette.warning
                )
                value(cpu.temperature.map { "\(Int($0.rounded()))°C" } ?? "—", size: 20)
            }
            .panelCard()
        }
    }

    private func value(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.app(size: size, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
    }

    private var uptimeText: String {
        let total = Int(device.uptime)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        let dayUnit = L10n.s("g", "d", "д")
        let hourUnit = L10n.s("sa", "h", "ч")
        let minuteUnit = L10n.s("dk", "m", "м")

        if days > 0 { return "\(days)\(dayUnit) \(hours)\(hourUnit)" }
        if hours > 0 { return "\(hours)\(hourUnit) \(minutes)\(minuteUnit)" }
        return "\(minutes)\(minuteUnit)"
    }

    private var bootText: String {
        let boot = Date().addingTimeInterval(-device.uptime)
        return boot.formatted(date: .abbreviated, time: .shortened)
    }
}
