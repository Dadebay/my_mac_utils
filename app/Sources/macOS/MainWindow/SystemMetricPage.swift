import GlassDoKit
import SwiftUI

/// Kenar panelindeki ölçer sayfalarının ana penceredeki karşılığı.
///
/// İçerik bileşenleri panelinkiyle **aynı** (`PanelBatteryView`,
/// `PanelDiskView`); ağ ve işlemcinin kendi panoları var. Ölçüm
/// hepsinde aynı paylaşılan denetleyiciden geliyor: iki yüzey için iki ayrı görünüm ve iki
/// ayrı döngü tutulsaydı zamanla birbirinden kayarlardı.
///
/// Tek fark ölçü. Panel 329 pt'ye sabitken bu sayfa pencereyle birlikte
/// büyüyor, ama okunur bir genişlikte duruyor — geniş pencerede satırların
/// sayfanın karşı ucuna uzaması okumayı zorlaştırır.
struct SystemMetricPage: View {
    let metric: PanelSystemStatView.Metric

    private let controller = SystemStatsController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Grafiklerin ve sayıların yerine oturma hareketi: kritik sönümlü,
    /// taşmasız. İki saniyede bir gelen veri dikkat çekmeden değişmeli.
    private var animation: Animation? {
        reduceMotion ? nil : Motion.dataUpdate
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.app(size: 24, weight: .semibold))
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.app(.bodyLarge))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 10)

                switch metric {
                case .network:
                    // Kartlı kendi panosu var (bkz. `NetworkDashboardView`).
                    NetworkDashboardView(
                        network: controller.network,
                        reduceMotion: reduceMotion,
                        animation: animation
                    )
                    .padding(.top, 8)

                case .battery:
                    PanelBatteryView(
                        battery: controller.battery,
                        reduceMotion: reduceMotion,
                        animation: animation,
                        isWide: true
                    )
                    .padding(.top, 8)

                case .disk:
                    PanelDiskView(
                        disk: controller.disk,
                        reduceMotion: reduceMotion,
                        animation: animation,
                        isWide: true
                    )
                    .padding(.top, 8)

                case .processor:
                    // İşlemci sayfasının kendi panosu var: panelin tek
                    // sütunlu bileşeni yerine pencerenin genişliğini kullanan
                    // eşit genişlikte iki sütun (bkz. `ProcessorDashboardView`).
                    ProcessorDashboardView(
                        cpu: controller.cpu,
                        battery: controller.battery,
                        uptime: controller.device.uptime,
                        reduceMotion: reduceMotion,
                        animation: animation
                    )
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: contentWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(title)
        // Alt başlık pencere başlığında değil, üst şeritteki sayfa
        // rozetinin altında görünüyor.
        .pageSubtitle(subtitle)
        // Ölçüm aboneliği sayfayla birlikte açılıp kapanıyor; denetleyici
        // sayaçlı olduğu için panel de açıksa ikinci bir döngü kurulmuyor.
        .task { controller.start() }
        .onDisappear { controller.stop() }
    }

    /// Sayfanın okunur genişliği.
    ///
    /// İşlemci panosu ızgara biçiminde: satır uzunluğu okunabilirliği
    /// bozmadığı için sayfanın tamamına yayılıyor. Disk sayfası kart ve
    /// sütunlardan oluşuyor, dar bir sütunda iki yanında kocaman boşluk
    /// kalıyordu — o da daha geniş. Ağ ve batarya ise metin ağırlıklı tek
    /// sütun akışı; onlar okunur bir ölçüde kalıyor.
    private var contentWidth: CGFloat {
        switch metric {
        case .processor: .infinity
        // Disk sayfası da ızgaraya geçti: kartlar ve liste sütunları
        // pencereyle birlikte çoğalıyor, sabit bir sütunda sıkışmıyor.
        case .disk: .infinity
        // Ağ sayfası da iki sütuna açıldı; dar bir sütunda sıkışmasın.
        case .network: .infinity
        case .battery: 640
        }
    }

    private var title: String {
        switch metric {
        case .network: L10n.networkActivityLabel
        case .battery: L10n.batteryLabel
        case .disk: L10n.diskLabel
        case .processor: L10n.processorBatteryTitle
        }
    }

    /// Alt başlık sayfanın "hangi donanım" sorusunu yanıtlıyor: hangi arayüz,
    /// hangi birim, kaç çekirdek. Değerler ölçümden geliyor, metin değil.
    private var subtitle: String {
        switch metric {
        case .network:
            controller.network.interfaceName
        case .battery:
            controller.battery.isPresent ? "\(controller.battery.chargePercent)%" : ""
        case .disk:
            controller.disk.volumeName
        case .processor:
            L10n.processorCoreSummary(controller.cpu.coreCount)
        }
    }
}
