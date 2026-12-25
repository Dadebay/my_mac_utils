import Foundation
import CoreGraphics

public enum PanelSettings {
    public static let iconScaleKey = "panel.iconScale"
    public static let panelWidthKey = "panel.width"
    public static let panelHeightKey = "panel.height"
    public static let railWidthKey = "panel.railWidth"
    public static let cornerRadiusKey = "panel.cornerRadius"
    public static let selectedIconCornerRadiusKey = "panel.selectedIconCornerRadius"
    /// Seçili/üzerine gelinen ikonun arkasındaki vurgu şekli, ikonun tıklama
    /// hedefinin tamamını dolduruyordu — bu, arka planı kenarlardan içeri
    /// çeken boşluk.
    public static let selectedIconPaddingKey = "panel.selectedIconPadding"

    public static let showTasksIconKey = "panel.icon.tasks"
    public static let showAddIconKey = "panel.icon.add"
    public static let showCompletedIconKey = "panel.icon.completed"
    public static let showFoldersIconKey = "panel.icon.folders"
    public static let showMemoryIconKey = "panel.icon.memory"
    public static let showClipboardIconKey = "panel.icon.clipboard"
    public static let showNetworkIconKey = "panel.icon.network"
    public static let showBatteryIconKey = "panel.icon.battery"
    public static let showDiskIconKey = "panel.icon.disk"
    public static let showProcessorIconKey = "panel.icon.processor"
    public static let showVolumeIconKey = "panel.icon.volume"
    public static let showKeyboardCleanIconKey = "panel.icon.keyboardClean"
    public static let showWalletIconKey = "panel.icon.wallet"
    public static let showTorrentIconKey = "panel.icon.torrent"
    public static let showPinIconKey = "panel.icon.pin"
    public static let showSettingsIconKey = "panel.icon.settings"
    public static let showWindowSwitcherIconKey = "panel.icon.windowSwitcher"

    /// Ekran görüntülerini çekildikleri klasörden otomatik olarak Rafa
    /// taşıyıp taşımayacağı. Varsayılan kapalı: Masaüstü'nden dosya
    /// taşımak kullanıcının haberi olmadan gerçekleşmemeli.
    public static let autoAddScreenshotsToShelfKey = "panel.shelf.autoAddScreenshots"

    /// Bağlama duyarlı Edge Rail önerileri. Varsayılan kapalı: aktif
    /// uygulamayı izlemek kullanıcının açık onayı olmadan başlamamalı.
    public static let contextAwareRailEnabledKey = "panel.contextAwareRail.enabled"

    /// Ayarlardaki "görünür ikon" sayacının paydası — yeni bir ikon
    /// eklendiğinde tek yerden güncellensin.
    public static let totalIconCount = 16

    public static let iconScaleRange: ClosedRange<Double> = 0.8...1.3
    public static let panelWidthRange: ClosedRange<Double> = 260...420
    public static let panelHeightRange: ClosedRange<Double> = 280...600
    public static let railWidthRange: ClosedRange<Double> = 40...72
    public static let cornerRadiusRange: ClosedRange<Double> = 0...32
    public static let selectedIconCornerRadiusRange: ClosedRange<Double> = 0...16
    /// Üst sınır, hit hedefinin (en az 34 pt) tamamen boşalmasını önlüyor.
    public static let selectedIconPaddingRange: ClosedRange<Double> = 0...10

    // MARK: - Varsayılanlar (sıfırlama için)

    public static let defaultIconScale: Double = 0.87
    public static let defaultRailWidth = Double(EdgeTokens.railWidth)
    public static let defaultPanelWidth = Double(EdgeTokens.panelWidth)
    public static let defaultPanelHeight = Double(EdgeTokens.panelHeight)
    public static let defaultCornerRadius: Double = 12
    public static let defaultSelectedIconCornerRadius: Double = 10
    public static let defaultSelectedIconPadding: Double = 4

    @MainActor
    public static func resetSizeDefaults() {
        let d = UserDefaults.standard
        d.set(defaultIconScale, forKey: iconScaleKey)
        d.set(defaultRailWidth, forKey: railWidthKey)
        d.set(defaultPanelWidth, forKey: panelWidthKey)
        d.set(defaultPanelHeight, forKey: panelHeightKey)
        d.set(defaultCornerRadius, forKey: cornerRadiusKey)
        d.set(defaultSelectedIconPadding, forKey: selectedIconPaddingKey)
    }

    @MainActor
    public static func resetIconDefaults() {
        let d = UserDefaults.standard
        for key in [showTasksIconKey, showAddIconKey, showCompletedIconKey,
                    showFoldersIconKey, showMemoryIconKey, showClipboardIconKey, showPinIconKey,
                    showSettingsIconKey, showWindowSwitcherIconKey, showWalletIconKey, showTorrentIconKey] {
            d.set(true, forKey: key)
        }
        // Sistem ölçerleri isteğe bağlı: ray zaten sekiz ikonla dolu, dördünü
        // birden eklemek mevcut yerleşimi habersizce bozardı.
        for key in [showNetworkIconKey, showBatteryIconKey,
                    showDiskIconKey, showProcessorIconKey, showVolumeIconKey,
                    showKeyboardCleanIconKey] {
            d.set(false, forKey: key)
        }
        d.set(defaultSelectedIconCornerRadius, forKey: selectedIconCornerRadiusKey)
    }

    public static var iconScale: Double {
        let stored = UserDefaults.standard.double(forKey: iconScaleKey)
        return stored == 0 ? 1.0 : stored
    }

    public static var railWidth: CGFloat {
        let stored = UserDefaults.standard.double(forKey: railWidthKey)
        return CGFloat(stored == 0 ? Double(EdgeTokens.railWidth) : stored)
    }

    public static var panelWidth: CGFloat {
        let stored = UserDefaults.standard.double(forKey: panelWidthKey)
        return CGFloat(stored == 0 ? Double(EdgeTokens.panelWidth) : stored)
    }

    public static var panelHeight: CGFloat {
        let stored = UserDefaults.standard.double(forKey: panelHeightKey)
        return CGFloat(stored == 0 ? Double(EdgeTokens.panelHeight) : stored)
    }

    public static var cornerRadius: CGFloat {
        let raw = UserDefaults.standard.object(forKey: cornerRadiusKey) as? Double
        return CGFloat(raw ?? defaultCornerRadius)
    }

    /// Raftan dışarı sürüklenen dosya raftan çıkarılsın mı — yani sürükleme
    /// "kes" mi yoksa "kopyala" mı olsun. Rafın kendi metaforu geçici bir
    /// yığın olduğu için varsayılan "kes"; öğe çöpe gittiği için karar
    /// geri alınabilir.
    public static let shelfRemovesOnDragKey = "panel.shelf.removesOnDrag"

    public static var shelfRemovesOnDrag: Bool { flag(shelfRemovesOnDragKey) }

    /// Rafın sıralaması ve yerleşimi kullanıcıdan kullanıcıya değil,
    /// oturumdan oturuma sabit kalmalı: raf her açılışta "en yeni" +
    /// ızgaraya dönseydi, listeyi tercih eden kullanıcı aynı iki tıklamayı
    /// her seferinde tekrarlardı.
    public static let shelfSortKey = "panel.shelf.sort"
    public static let shelfUsesListLayoutKey = "panel.shelf.usesListLayout"

    private static func flag(_ key: String, default fallback: Bool = true) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }

    public static var showTasksIcon: Bool { flag(showTasksIconKey) }
    public static var showAddIcon: Bool { flag(showAddIconKey) }
    public static var showCompletedIcon: Bool { flag(showCompletedIconKey) }
    public static var showFoldersIcon: Bool { flag(showFoldersIconKey) }
    public static var showMemoryIcon: Bool { flag(showMemoryIconKey) }
    public static var showClipboardIcon: Bool { flag(showClipboardIconKey) }
    public static var showPinIcon: Bool { flag(showPinIconKey) }
    public static var showSettingsIcon: Bool { flag(showSettingsIconKey) }
    public static var showWindowSwitcherIcon: Bool { flag(showWindowSwitcherIconKey) }
    /// Hızlı harcama girişi: kullanıcının istediği bir araç, varsayılan açık.
    public static var showWalletIcon: Bool { flag(showWalletIconKey) }
    public static var showTorrentIcon: Bool { flag(showTorrentIconKey) }

    // Sistem ölçerleri varsayılan olarak kapalı — kullanıcı Ayarlar'dan açar.
    public static var showNetworkIcon: Bool { flag(showNetworkIconKey, default: false) }
    public static var showBatteryIcon: Bool { flag(showBatteryIconKey, default: false) }
    public static var showDiskIcon: Bool { flag(showDiskIconKey, default: false) }
    public static var showProcessorIcon: Bool { flag(showProcessorIconKey, default: false) }
    public static var showVolumeIcon: Bool { flag(showVolumeIconKey, default: false) }
    public static var showKeyboardCleanIcon: Bool { flag(showKeyboardCleanIconKey, default: false) }

    /// Masaüstünden dosya taşımak sessizce başlamamalı — kullanıcı
    /// Ayarlar'dan açana kadar kapalı.
    public static var autoAddScreenshotsToShelf: Bool {
        flag(autoAddScreenshotsToShelfKey, default: false)
    }

    public static var contextAwareRailEnabled: Bool {
        flag(contextAwareRailEnabledKey, default: false)
    }

    public static var visibleIconCount: Int {
        [showTasksIcon, showAddIcon, showCompletedIcon, showFoldersIcon,
         showMemoryIcon, showClipboardIcon, showNetworkIcon, showBatteryIcon, showDiskIcon,
         showProcessorIcon, showVolumeIcon, showKeyboardCleanIcon, showWalletIcon, showTorrentIcon,
         showPinIcon, showSettingsIcon, showWindowSwitcherIcon]
            .filter { $0 }.count
    }

    /// Gerçek zamanlı ray yüksekliği — gizlenen ikonlar varsa küçülür.
    public static var railHeight: CGFloat {
        16 + (CGFloat(max(visibleIconCount, 1)) * EdgeTokens.railRowHeight) + 16
    }

    /// Açık panel raydan kısa olamaz. Aksi hâlde çok sayıda ikon görünürken
    /// SwiftUI rayı daha kısa pencereye sığdırmaya çalışır ve ikonlar
    /// küçülmüş/kırpılmış gibi görünür.
    public static var effectivePanelHeight: CGFloat {
        max(panelHeight, railHeight)
    }
}
