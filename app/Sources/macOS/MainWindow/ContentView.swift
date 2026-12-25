import GlassDoKit
import SwiftUI

struct ContentView: View {
    @State private var selection: SidebarSelection? = .list(.active)
    // Kendi kenar rayımız (EdgePanel/EdgeRailView) daraltılınca ikon
    // şeridine dönüşüyor — o davranış masaüstüne yapışan widget'a özel.
    // Ana penceredeki kenar çubuğu için Apple'ın kendi uygulamalarındaki
    // (Finder, Mail, Notlar) gibi standart davranış kullanılıyor: daraltınca
    // sütun tamamen gizlenir, ikon rayına küçülmez.
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @AppStorage(AppTheme.storageKey) private var themeRaw = AppTheme.system.rawValue
    @Environment(\.colorScheme) private var colorScheme
    /// Açık sayfanın üst şeritte gösterilen ikinci satırı; sayfanın
    /// kendisinden geliyor (bkz. `pageSubtitle(_:)`).
    @State private var pageSubtitle: String?
    /// Pencere değiştirici ayar sayfası denetleyicisini istiyor.
    @Environment(WindowSwitcherController.self) private var switcherController
    /// Pencere dışından gelen sayfa istekleri (dişli, menü çubuğu, ⌘,).
    private let router = MainWindowRouter.shared

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
                // Kenar çubuğu gizlenmiyor: pencerede zaten iki sütun var
                // ve gizleme düğmesi başlığın yanında sürekli duran,
                // neredeyse hiç kullanılmayan bir kontroldü.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch selection {
                case .list(let smartList):
                    TasksPageView(initialSelection: smartList)
                case .systemDashboard:
                    SystemDashboardView()
                case .systemMonitor:
                    SystemMonitorView()
                case .network:
                    SystemMetricPage(metric: .network)
                case .battery:
                    SystemMetricPage(metric: .battery)
                case .disk:
                    SystemMetricPage(metric: .disk)
                case .processor:
                    SystemMetricPage(metric: .processor)
                case .folders:
                    // Klasör hiyerarşisi kalktı: Raf tek düzlemli bir yığın
                    // (bkz. `PanelShelfView`). Kenar paneliyle aynı görünüm,
                    // yalnızca geniş ölçülerle.
                    //
                    // Güvenli alan yok sayılmıyor: Raf'ın kendi şeridi
                    // başlık çubuğunun altına girince yazı ve düğmeler
                    // çubuğun malzemesinin arkasında okunmaz hâle
                    // geliyordu (kullanıcı bildirdi). Sayfa adı artık
                    // diğer sayfalardaki gibi üst şeritteki rozette.
                    PanelShelfView(isCompact: false)
                case .androidDevice:
                    AndroidTransferView()
                case .torrent:
                    TorrentView()
                case .remoteConnections:
                    RemoteConnectionsView()
                case .gmail:
                    GmailView()
                case .imageConverter:
                    ImageConverterView()
                case .wallet:
                    WalletView()
                case .focusHistory:
                    ScrollView {
                        FocusHistoryView()
                            .padding(20)
                    }
                    .navigationTitle(L10n.focusHistoryTitle)
                case .settings(let category):
                    SettingsDetailView(category: category, switcherController: switcherController)
                case nil:
                    PageEmptyState(symbol: "sidebar.left", title: L10n.selectAList)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Yazı tipi belirtilmemiş metinler sisteme değil Gilroy'a düşsün.
            .font(.app(.headline))
            .background(AppShellPalette.content(colorScheme))
            // Sayfa değişimi yalnızca sönümlenmeyle: kaydırma ya da ölçek
            // kenar çubuğunun yanında dikkat çalardı, üstelik canlı veriyle
            // güncellenen grafiklerin kendi hareketiyle çakışırdı. Süre
            // Reduce Motion'da da aynı — burada zaten hareket yok.
            .id(selection)
            // Kaydırılan içerik üst şeritteki rozetin altından geçerken
            // yazının üstüne biniyordu; kenar efekti onu kapatıyor.
            .scrollEdgeEffectStyle(.hard, for: .top)
            .transition(.opacity)
            .animation(.easeOut(duration: 0.18), value: selection)
            .onPageSubtitleChange { pageSubtitle = $0 }
            // Pencere başlığı gizli: her sayfada aynı "GlassDo" yazısı üst
            // şeridi doldurup hiçbir şey söylemiyordu. Yerine sayfanın
            // kendi kimliği geçiyor.
            .toolbar(removing: .title)
            .toolbar {
                // Sayfa başlığı içerikte zaten görünüyor. Kenar çubuğu
                // gizlendiğinde yön bulmak için üst şeritte de göster.
                // Koşul öğenin dışında: boş bir öğe bile şeridi geri getirir.
                if columnVisibility == .detailOnly, let entry = selection?.entry {
                    ToolbarItem(placement: .navigation) {
                        PageToolbarBadge(entry: entry, subtitle: pageSubtitle)
                    }
                    // Rozet bir düğme değil, "neredeyim" yazısı: araç çubuğunun
                    // ortak cam zemini onu tıklanabilir bir denetim gibi
                    // gösteriyordu.
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            // Şeritte hiçbir şey kalmadığı için her sayfanın üstünde boş bir
            // bant duruyordu: sayfalar pencerenin tepesinden başlıyor. Kenar
            // çubuğu gizliyken şerit kalıyor, yoksa pencere düğmeleri
            // sayfanın üstüne binerdi.
            .ignoresSafeArea(.container, edges: columnVisibility == .detailOnly ? [] : .top)
        }
        .navigationSplitViewStyle(.balanced)
        .preferredColorScheme((AppTheme(rawValue: themeRaw) ?? .system).colorScheme)
        // Pencere zaten açıkken gelen istek buradan giriyor.
        .onChange(of: router.requestedSelection) { _, requested in
            applyRequestedSelection(requested)
        }
        // Pencere kapalıyken bırakılan istek `onChange`'e hiç uğramıyor:
        // istek, pencere kurulmadan önce konuyor. İlk kuruluşta burada
        // okunuyor.
        .onAppear { applyRequestedSelection(router.requestedSelection) }
        // Ayarlardan çıkılan bölüm hatırlanıyor: ayarlar bir dahaki sefere
        // buradan açılıyor (bkz. `MainWindowRouter.showSettings`).
        .onChange(of: selection) { _, new in
            if case .settings(let category) = new {
                SettingsCategory.lastViewed = category
            }
        }
    }

    private func applyRequestedSelection(_ requested: SidebarSelection?) {
        guard let requested else { return }
        selection = requested
        router.consume()
    }
}
