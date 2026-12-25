import SwiftUI
import GlassDoKit

/// Bütün sistem ölçerleri tek sayfada. Boyları yakın kartlar yan yana
/// duruyor, dar pencerede alt alta iniyor; geniş grafiği olanlar tam satır.
struct SystemDashboardView: View {
    private let controller = SystemStatsController.shared
    private let widgets = DesktopWidgetController.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Kartların dişlisi. Eskiden SwiftUI'nin `openSettings` ortam eylemiydi
    /// ve ayrı bir pencere açıyordu; ayarlar bu pencerenin bir sayfası
    /// olunca pano kendi penceresinde sayfa değiştiriyor — dışarıdaki
    /// kapılarla aynı yol (bkz. `MainWindowRouter`).
    private func openSettings() {
        MainWindowRouter.shared.showSettings()
    }

    private var animation: Animation? {
        reduceMotion ? nil : Motion.dataUpdate
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.systemOverviewTitle)
                        .font(.app(size: 24, weight: .semibold))
                    Text(L10n.s(
                        "Mac'inin temel ölçümleri tek yerde.",
                        "Your Mac's key metrics in one place.",
                        "Основные показатели Mac в одном месте."
                    ))
                    .font(.app(.bodyLarge))
                    .foregroundStyle(.secondary)
                }

                pair {
                    ProcessorCard(
                        cpu: controller.cpu,
                        reduceMotion: reduceMotion,
                        onOpenSettings: openSettings,
                        onDetach: { widgets.open(.processor) }
                    )
                    .dashboardCard()

                    MemoryCard(
                        memory: controller.memory,
                        reduceMotion: reduceMotion,
                        animation: animation,
                        onOpenSettings: openSettings,
                        onDetach: { widgets.open(.memory) }
                    )
                    .dashboardCard()
                }

                pair {
                    DiskCard(
                        disk: controller.disk,
                        reduceMotion: reduceMotion,
                        animation: animation,
                        onOpenSettings: openSettings,
                        onDetach: { widgets.open(.disk) }
                    )
                    .dashboardCard()

                    NetworkCard(
                        network: controller.network,
                        reduceMotion: reduceMotion,
                        onOpenSettings: openSettings,
                        onDetach: { widgets.open(.network) }
                    )
                    .dashboardCard()
                }

                NetworkActivityCard(
                    network: controller.network,
                    reduceMotion: reduceMotion,
                    onOpenSettings: openSettings,
                    onDetach: { widgets.open(.networkActivity) }
                )
                .dashboardCard()

                pair {
                    BatteryCard(
                        battery: controller.battery,
                        reduceMotion: reduceMotion,
                        animation: animation,
                        onOpenSettings: openSettings,
                        onDetach: { widgets.open(.battery) }
                    )
                    .dashboardCard()

                    BatteryHealthCard(
                        battery: controller.battery,
                        reduceMotion: reduceMotion,
                        animation: animation,
                        onOpenSettings: openSettings,
                        onDetach: { widgets.open(.batteryHealth) }
                    )
                    .dashboardCard()
                }

                SpeedTestSection(network: controller.network)
                    .dashboardCard()
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(L10n.systemOverviewTitle)
        .task { controller.start() }
        .onDisappear { controller.stop() }
    }

    /// Yan yana iki kart eşit yükseklikte; yer yoksa alt alta.
    private func pair<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let cards = content()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) { cards }
                .fixedSize(horizontal: false, vertical: true)
                // İdeal genişlik sabit: uzun açıklama satırları eşiği büyütmesin.
                .frame(minWidth: 640, idealWidth: 640)
            VStack(spacing: 16) { cards }
        }
    }
}
