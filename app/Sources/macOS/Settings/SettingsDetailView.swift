import GlassDoKit
import SwiftUI

/// Tek bir ayar sayfası: başlık şeridi ve bölümün kendisi.
///
/// Ayarlar eskiden ayrı bir pencereydi ve kendi kenar çubuğu vardı. İki
/// ayrı gezinme listesi (biri ana pencerede, biri ayarlarda) bir şeyi
/// ararken nereye bakılacağını belirsizleştiriyordu — kullanıcı ölçer
/// sayfalarıyla ayar sayfaları arasında pencere değiştirmek zorundaydı.
///
/// Sayfa artık ana pencerenin sağ sütununda çiziliyor; bu görünüm de
/// pencereden bağımsız, yalnızca "hangi kategori" bilgisini alan ortak
/// gövde.
struct SettingsDetailView: View {
    let category: SettingsCategory
    let switcherController: WindowSwitcherController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsMetrics.sectionSpacing) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(category.title)
                        .font(.app(size: 24, weight: .semibold))
                    Text(category.subtitle)
                        .font(.app(.bodyLarge))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)

                switch category {
                case .general:
                    GeneralSettingsSection()
                    SettingsGroupTitle(title: SettingsCategory.alertsTitle)
                    AlertsSettingsSection()
                    SettingsGroupTitle(title: L10n.windowSwitcherSection)
                    WindowSwitcherSettingsSection(controller: switcherController)
                case .panelSize:
                    PanelSizeSettingsSection()
                    RailIconsSettingsSection()
                case .railIcons: RailIconsSettingsSection()
                case .menuBar:
                    MenuBarSettingsSection()
                    NetworkSettingsSection()
                case .widgets: WidgetsSettingsSection()
                case .network: NetworkSettingsSection()
                case .about: AboutSettingsSection()
                }

                // Kısa sayfalarda ScrollView'ın önerdiği fazla yüksekliği
                // içeriğin ALTINDA yutan eleman; dış çerçeveye `maxHeight`
                // vermek başlığı ortaya doğru itiyordu.
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SettingsMetrics.contentHorizontalInset)
            .padding(.top, SettingsMetrics.contentTopInset)
            .padding(.bottom, SettingsMetrics.contentBottomInset)
            // Genişlik sınırı yok, panoyla aynı: kartlar pencereyle birlikte
            // büyüyor, geniş pencerede iki sütuna açılıyor (bkz.
            // `SettingsColumns`). Satırların okunur genişliğini kartın
            // kendisi tutuyor.
            .frame(maxWidth: .infinity, alignment: .leading)
            // Bölüm değişince içerik baştan kuruluyor: eski satırların
            // (özellikle segmentli seçicilerin) yanlış ölçülmüş boyutlarını
            // miras almasınlar.
            .id(category)
        }
        // Sayfa kimliği üst şeritteki rozette: başlık, simge ve alt
        // başlık orada duruyor. Sayfanın kendi içinde ikinci bir başlık
        // bloğu varken ekranda aynı ad iki kez, biri diğerinin hemen
        // altında yazıyordu.
        .pageSubtitle(category.subtitle)
    }
}
