import Foundation
import GlassDoKit

/// Kenar çubuğunun seçebileceği her şey: bir görev listesi ya da "Sistem"
/// bölümündeki girdiler. `SmartList` yalnızca görev filtrelerini temsil
/// ettiği için sistem ekranlarını da içine katmak yerine ayrı bir üst tür
/// kullanılıyor.
enum SidebarSelection: Hashable {
    case list(SmartList)
    /// Ağ, batarya, disk ve işlemciyi toplayan kart panosu.
    case systemDashboard
    /// Bellek dökümü ve çalışan uygulama listesi.
    case systemMonitor
    /// Kenar rayındaki ölçer sayfalarının ana penceredeki karşılıkları.
    /// Panelde içerik açan her widget'ın burada da bir sayfası var; ray
    /// üzerindeki eylem ikonları (sabitle, pencere değiştirici, ekle,
    /// ayarlar) ise sayfa değil, bu yüzden burada yer almıyorlar.
    case network
    case battery
    case disk
    case processor
    /// Uygulamanın kendi dosya alanı.
    case folders
    /// USB'ye bağlı Android telefon.
    case androidDevice
    /// Magnet / .torrent indirici.
    case torrent
    /// Kayıtlı sunucular ve uzak terminal oturumları.
    case remoteConnections
    /// Bağlı bütün Gmail hesaplarının birleşik gelen kutusu.
    case gmail
    /// Resim biçimi dönüştürücü (PNG, JPEG, HEIC…).
    case imageConverter
    /// Aylık gider takibi: liste, grafik, alacak ve alınacak listeleri.
    case wallet
    /// Odak oturumları geçmişi.
    case focusHistory
    /// Ayar sayfaları. Eskiden ayrı bir pencereydiler ve kendi kenar
    /// çubukları vardı; iki ayrı gezinme listesi bir ayarı ararken
    /// nereye bakılacağını belirsizleştiriyordu.
    case settings(SettingsCategory)
}

// MARK: - Sayfa kimliği

/// Bir sayfanın kenar çubuğundaki ve araç çubuğundaki görünen kimliği.
struct SidebarEntry {
    let selection: SidebarSelection
    let title: String
    let symbolName: String
}

extension SidebarSelection {
    /// Başlık ve simge kenar çubuğu ile pencere başlığında aynı kaynaktan gelir.
    var entry: SidebarEntry {
        switch self {
        case .list(let list):
            SidebarEntry(selection: self, title: list.title, symbolName: list.symbolName)
        case .settings(let category):
            SidebarEntry(selection: self, title: category.title, symbolName: category.symbolName)
        default:
            SidebarEntry.allSystemEntries.first { $0.selection == self }
                ?? SidebarEntry(selection: self, title: "", symbolName: "square")
        }
    }
}

extension SidebarEntry {
    static var systemEntries: [SidebarEntry] {
        allSystemEntries.filter { !hiddenSelections.contains($0.selection) }
    }

    /// Batarya CPU sayfasında; odak geçmişinin sayfası var ama listede gizli.
    private static let hiddenSelections: Set<SidebarSelection> = [.focusHistory, .battery]

    static var allSystemEntries: [SidebarEntry] {
        [
            SidebarEntry(selection: .systemDashboard, title: L10n.systemOverviewTitle, symbolName: "gauge.with.dots.needle.67percent"),
            SidebarEntry(selection: .systemMonitor, title: L10n.systemMonitorTitle, symbolName: "memorychip"),
            SidebarEntry(selection: .network, title: L10n.networkActivityLabel, symbolName: "globe"),
            SidebarEntry(selection: .battery, title: L10n.batteryLabel, symbolName: "battery.100percent"),
            SidebarEntry(selection: .disk, title: L10n.diskLabel, symbolName: "internaldrive"),
            SidebarEntry(selection: .processor, title: L10n.processorBatteryTitle, symbolName: "cpu"),
            SidebarEntry(selection: .folders, title: L10n.shelfTitle, symbolName: "tray.full"),
            SidebarEntry(selection: .androidDevice, title: L10n.androidTransferTitle, symbolName: "iphone.gen3"),
            SidebarEntry(selection: .torrent, title: "Torrent", symbolName: "arrow.down.circle"),
            SidebarEntry(selection: .remoteConnections, title: L10n.s("Sunucular", "Servers", "Серверы"), symbolName: "terminal"),
            SidebarEntry(selection: .gmail, title: "Gmail", symbolName: "envelope"),
            SidebarEntry(selection: .imageConverter, title: L10n.s("Resim Dönüştürücü", "Image Converter", "Конвертер"), symbolName: "photo.on.rectangle.angled"),
            SidebarEntry(selection: .wallet, title: WL.pageTitle, symbolName: "wallet.bifold"),
            SidebarEntry(selection: .focusHistory, title: L10n.focusHistoryTitle, symbolName: "timer"),
        ]
    }
}
