import GlassDoKit
import SwiftUI

/// Ağ sayfasının kendi panosu: "şu an ne kadar hızlı", "ne kadar
/// harcadım", "kim harcıyor" ve "bağlantım iyi mi" — her soru bir kart.
/// Kenar panelindeki dar görünüm ayrı (bkz. `PanelNetworkView`).
struct NetworkDashboardView: View {
    let network: NetworkStats
    var reduceMotion: Bool = false
    var animation: Animation?

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                rateCard(
                    label: L10n.networkDownloadLabel,
                    rate: network.downloadRate,
                    total: network.totalReceived,
                    history: network.downloadHistory,
                    symbolName: "arrow.down",
                    color: PanelNetworkView.downloadColor
                )
                rateCard(
                    label: L10n.networkUploadLabel,
                    rate: network.uploadRate,
                    total: network.totalSent,
                    history: network.uploadHistory,
                    symbolName: "arrow.up",
                    color: PanelNetworkView.uploadColor
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            usageCard

            // Yan yana kartlar eşit yükseklikte; dar pencerede alt alta.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    processCard
                    speedTestCard
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 820)

                VStack(spacing: 16) {
                    processCard
                    speedTestCard
                }
            }
        }
        .animation(animation, value: network)
    }

    private var processCard: some View {
        PanelNetworkProcessList(reduceMotion: reduceMotion)
            .dashboardCard()
    }

    private var speedTestCard: some View {
        SpeedTestSection(network: network)
            .dashboardCard()
    }

    /// Kartın büyük sayısı anlık hız: sayfanın ilk sorusu "şu an ne
    /// oluyor". Açılıştan beri biriken toplam ikinci planda.
    private func rateCard(
        label: String,
        rate: Double,
        total: UInt64,
        history: [Double],
        symbolName: String,
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbolName)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(color.opacity(0.14)))
                Text(label)
                    .font(.app(.bodyLarge, weight: .semibold))
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 2) {
                value(SystemFormat.rate(rate), size: 26)
                Text("\(L10n.networkSinceBootLabel): \(SystemFormat.bytes(total))")
                    .font(.app(.caption))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            StatSparkline(samples: history, color: color, capacity: 40)
                .frame(height: 56)
        }
        .dashboardCard()
        .accessibilityElement(children: .combine)
    }

    /// Bugün öne çıkıyor, geçmiş dönemler aynı satırda karşılaştırma için.
    private var usageCard: some View {
        HStack(alignment: .bottom, spacing: 16) {
            period(L10n.networkTodayLabel, network.today, size: 26)
            Divider().opacity(0.45)
            period(L10n.networkYesterdayLabel, network.yesterday)
            period(L10n.networkLast7DaysLabel, network.last7Days)
            period(L10n.networkLast30DaysLabel, network.last30Days)
        }
        .fixedSize(horizontal: false, vertical: true)
        .dashboardCard()
    }

    private func period(_ label: String, _ bytes: UInt64, size: CGFloat = 16) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.app(.caption, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            value(SystemFormat.bytes(bytes), size: size)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func value(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.app(size: size, weight: .semibold))
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}
