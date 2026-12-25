import SwiftUI
import SwiftData
import AppKit
import GlassDoKit
import FirebaseCore

@main
struct GlassDoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let container: ModelContainer
    @State private var panelController = EdgePanelController()
    @State private var switcherController = WindowSwitcherController()

    init() {
        // Her şeyden önce: bu ikinci bir kopyaysa buradan geri dönmüyor.
        // Veri deposu bir satır sonra açılıyor; ikinci kopyanın ona
        // dokunmaması gerekiyor (bkz. `SingleInstanceGuard`).
        SingleInstanceGuard.enforce()

        FirebaseApp.configure()
        do {
            container = try AppStore.makeContainer()
        } catch {
            fatalError("ModelContainer oluşturulamadı: \(error)")
        }
        // Yapışkan notlar artık ana listenin kopyası; ayrı not döneminde
        // notlara yazılmış satırlar bir kez ana listeye taşınıyor.
        StickyNoteMerge.runIfNeeded(in: container.mainContext)
        // Hızlı harcama girişi: her yerden ⌃⌥W.
        WalletQuickAddController.shared.install()
    }

    var body: some Scene {
        Window("GlassDo", id: "main") {
            RootWindowView(
                panelController: panelController,
                switcherController: switcherController,
                container: container
            )
            .frame(minWidth: 780, minHeight: 480)
            .font(.app(.bodyLarge))
            // Sistem denetimleri (anahtar, kaydırıcı, seçici) vurgu rengini
            // ortamdan alıyor; burada verilmezse macOS'un sistem mavisine
            // düşüyorlar (bkz. `Color.appAccent`).
            .tint(Color.appAccent)
        }
        .modelContainer(container)
        // Başlık şeridi yok ama kapat/küçült/büyüt düğmeleri duruyor; sayfanın
        // en üstündeki denetimler de tıklanabiliyor. `toolbarVisibility(.hidden)`
        // düğmeleri de gizliyordu.
        .windowStyle(.hiddenTitleBar)
        // Ayarlar artık ayrı bir pencere değil, bu pencerenin bir sayfası;
        // ⌘, da ona gidiyor (bkz. `SettingsCommands`).
        .commands { SettingsCommands() }

        MenuBarExtra("GlassDo", systemImage: "checklist") {
            MenuBarContentView(panelController: panelController, switcherController: switcherController)
                .font(.app(.body))
        }

        // Tekil pencere: aynı `id` ile ikinci kez açılmaya çalışılırsa
        // AppKit yeni bir örnek yaratmıyor, var olanı öne getiriyor —
        // ayrı bir "zaten açık mı" denetimi gerekmiyor.
        Window(L10n.s("GlassDo Hakkında", "About GlassDo", "О GlassDo"), id: "about") {
            AboutGlassDoView()
                .frame(minWidth: 600, idealWidth: 660, minHeight: 560, idealHeight: 720)
                .font(.app(.bodyLarge))
                .tint(Color.appAccent)
        }
        .windowResizability(.contentMinSize)

        // Hata bildirimi de tekil bir pencere: kullanıcı menüden iki kez
        // seçerse yarım dolu formu ikinci bir boş pencereyle değiştirmek
        // yazdıklarını kaybettirirdi.
        Window(L10n.s("Notlar", "Notepad", "Заметки"), id: "notepad") {
            NotepadView()
                .font(.app(.bodyLarge))
                .tint(Color.appAccent)
        }
        .defaultSize(width: 760, height: 520)

        Window(L10n.s("Hata Bildir", "Report a Bug", "Сообщить об ошибке"), id: "bug-report") {
            BugReportView(panelController: panelController)
                .font(.app(.bodyLarge))
                .tint(Color.appAccent)
        }
        // Dialog gibi davranıyor: boyu içeriğe kilitli, kullanıcı
        // yeniden boyutlandıramıyor. Serbest boyutlu bir pencerede
        // dört alanlık bir form ya çok geniş ya çok dar duruyordu.
        .windowResizability(.contentSize)
    }
}

private struct RootWindowView: View {
    let panelController: EdgePanelController
    let switcherController: WindowSwitcherController
    let container: ModelContainer
    @Environment(\.openWindow) private var openWindow

    /// Yalnızca daha önce hiç sorulmadıysa `true` olur — reddedilmiş bir
    /// seçim bir daha sorulmaz, yalnızca Ayarlar'dan değiştirilebilir.
    @State private var showingAnalyticsPrompt = !AnalyticsConsent.hasBeenAsked
    /// Analytics sayfası kapanana kadar gösterilmez — aynı anda iki sheet
    /// açılmaya çalışılmasın diye (bkz. `.task` içindeki sıralama).
    @State private var showingWorkspaceOnboarding = false

    var body: some View {
        ContentView()
            .environment(StickyNotesController.shared)
            .environment(panelController)
            // Pencere Değiştirici ayar sayfası denetleyiciyi ortamdan
            // okuyor; ayarlar ayrı pencereden buraya taşınınca bu ağaca
            // da girmesi gerekti.
            .environment(switcherController)
            .sheet(isPresented: $showingAnalyticsPrompt) {
                AnalyticsConsentPromptView { granted in
                    AnalyticsConsent.setGranted(granted)
                    if granted {
                        DeviceAnalyticsService.recordLaunch()
                        _Concurrency.Task { await DeviceAnalyticsService.syncFeatureUsage() }
                    }
                    showingAnalyticsPrompt = false
                    presentWorkspaceOnboardingIfNeeded()
                }
            }
            .sheet(isPresented: $showingWorkspaceOnboarding) {
                WorkspaceOnboardingSheet {
                    WorkspaceOnboarding.markShown()
                    showingWorkspaceOnboarding = false
                }
            }
            .task {
                // Analytics sayfası zaten yanıtlanmışsa (yeni sorulmuyor)
                // çalışma alanı seçimi doğrudan burada teklif edilir;
                // aksi hâlde analytics kapandıktan sonra yukarıdaki
                // callback'te tetiklenir — aynı anda iki sheet çakışmasın.
                if !showingAnalyticsPrompt {
                    presentWorkspaceOnboardingIfNeeded()
                }
                StickyNotesController.shared.configure(container: container)
                panelController.openMainWindow = {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                // Dişli, menü çubuğu ve pencere değiştirici: üçü de aynı
                // kapıdan giriyor — ayarlar ana pencerede bir sayfa.
                let showSettings = {
                    NSApp.activate(ignoringOtherApps: true)
                    MainWindowRouter.shared.showSettings()
                    openWindow(id: "main")
                }
                panelController.openSettings = showSettings
                MenuBarStatsController.shared.openSettings = showSettings
                MenuBarStatsController.shared.openMainWindow = {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                switcherController.openSettings = showSettings
                panelController.attach(container: container) {
                    EdgeShellView()
                        .environment(switcherController)
                        .tint(Color.appAccent)
                }
                switcherController.startIfAuthorized()
            }
    }

    /// Analytics sayfası kapanır kapanmaz aynısını açmak SwiftUI'da bazen
    /// önceki sheet'in kapanma animasyonuyla çakışıyor; kısa bir gecikme
    /// ikisinin üst üste binmesini önlüyor.
    private func presentWorkspaceOnboardingIfNeeded() {
        guard WorkspaceOnboarding.shouldShow else { return }
        _Concurrency.Task { @MainActor in
            try? await _Concurrency.Task.sleep(for: .milliseconds(350))
            guard WorkspaceOnboarding.shouldShow else { return }
            showingWorkspaceOnboarding = true
        }
    }
}

/// Uygulama menüsündeki "Ayarlar…" ve ⌘,.
///
/// SwiftUI'nin `Settings` sahnesi bu maddeyi kendi kurar ve her zaman
/// ayrı bir pencere açar; ayarlar ana pencereye taşınınca o sahne kalktı,
/// madde de buradan yeniden kuruluyor. Menü çubuğundaki ve dişlideki
/// karşılıklarıyla aynı kapı: istek yönlendiriciye bırakılıp ana pencere
/// öne getiriliyor.
private struct SettingsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button(L10n.settingsTitle) {
                NSApp.activate(ignoringOtherApps: true)
                MainWindowRouter.shared.showSettings()
                openWindow(id: "main")
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }
}

/// Ana pencere kapatılınca uygulamanın (ve dolayısıyla kenar paneli
/// widget'ının) sonlanmasını engeller — panel, pencere kapansa da ekran
/// kenarında yapışık kalmaya devam etsin diye.
private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Dock'taki "Çık" ve ⌘Q uygulamayı kapatmıyor, arka plana alıyor —
    /// menü çubuğu ölçerleri ve widget'lar yaşamaya devam etsin diye
    /// (bkz. `AppQuit`).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if AppQuit.shouldTerminate() { return .terminateNow }
        AppQuit.moveToBackground()
        return .terminateCancel
    }

    /// Arka plandayken Dock simgesi yok; ana pencere menü çubuğundan
    /// açıldığında simge geri geliyor.
    private var windowObserver: NSObjectProtocol?

    /// Ağ geçmişi görünüme değil uygulamanın ömrüne bağlı — panel kapalıyken
    /// de sayılmazsa "Bugün" yalnızca kullanıcının ekrana baktığı süreyi
    /// gösterirdi.
    func applicationDidFinishLaunching(_ notification: Notification) {
        PhoneInternet.restore()
        // Önceki beklenmedik kapanıştan kalan geçici SSH anahtarlarını temizle.
        _ = RemoteSessions.shared
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { notification in
            guard let window = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated { AppQuit.restoreDockIconIfNeeded(for: window) }
        }

        NetworkHistoryStore.shared.startSampling()

        // Menü çubuğu ölçerleri ana pencereye bağlı değil: pencere hiç
        // açılmasa da görünmeliler.
        MenuBarStatsController.shared.start()

        // Isınma ve çöp uyarıları da pencereye bağlı değil: ikisi de
        // kullanıcı ekrana bakmadığı anda olan şeyler.
        SystemAlertService.shared.start()

        // Pano geçmişi de panel kapalıyken kopyalanan şeyi kaçırmamalı.
        ClipboardHistoryStore.shared.startMonitoring()
        ScreenshotShelfWatcher.shared.syncWithSetting()

        if PanelSettings.contextAwareRailEnabled {
            ActiveApplicationMonitor.shared.start()
        }

        // Disk sayfasındaki "en büyük öğeler" taraması ana klasörü ve
        // /Applications'ı geziyor; sayfa açıldığında başlatılınca kullanıcı
        // boş bir listeye bakarak bekliyordu. Açılıştan birkaç saniye sonra
        // arka planda başlıyor: açılışın kendi disk trafiğiyle yarışmasın,
        // ama sayfaya gidildiğinde sonuç çoktan hazır olsun.
        _Concurrency.Task { @MainActor in
            try? await _Concurrency.Task.sleep(for: .seconds(3))
            DiskSpaceAnalyzer.shared.scanIfNeeded()
        }

        // Geçen oturumda masaüstünde bırakılan ölçerler geri geliyor.
        DesktopWidgetController.shared.restore()

        // İlk açılışta izin ekranı henüz gösterilmedi — o zaman kaydı
        // kullanıcı seçimini yaptığı an `RootWindowView` kendisi tetikler.
        // Sonraki her açılışta izin zaten "evet" ise burada devam eder.
        if AnalyticsConsent.isGranted {
            DeviceAnalyticsService.recordLaunch()
            _Concurrency.Task { await DeviceAnalyticsService.syncFeatureUsage() }
        }
    }

    /// Son birkaç saniyelik trafik, otuz saniyelik boşaltma aralığına
    /// takılıp kaybolmasın. Özellik kullanım senkronu da aynı sebeple
    /// burada tekrarlanıyor — bir sonraki açılışa kadar beklerse o
    /// oturumdaki son tıklamalar admin panelde eksik görünürdü. (En iyi
    /// çaba: süreç bu isteğin ağ üzerinden tamamlanmasını beklemeden
    /// sonlanabilir; asıl doğruluk kaynağı bir sonraki açılıştaki senkron.)
    func applicationWillTerminate(_ notification: Notification) {
        PhoneInternet.restore()
        RemoteSessions.shared.closeAll()
        NetworkHistoryStore.shared.recordCurrentTraffic()
        NetworkHistoryStore.shared.flush()

        if AnalyticsConsent.isGranted {
            _Concurrency.Task { await DeviceAnalyticsService.syncFeatureUsage() }
        }
    }
}

/// Menü çubuğu menüsü. Her satır bir simgeyle etiketleniyor ve maddeler
/// anlam gruplarına ayrılıyor — düz metin listesi yerine sistem
/// uygulamalarının menülerine benzeyen bir düzen.
private struct MenuBarContentView: View {
    let panelController: EdgePanelController
    let switcherController: WindowSwitcherController
    @Environment(\.openWindow) private var openWindow

    private let stats = SystemStatsController.shared

    /// Ölçüler menü AÇILDIĞI anda bir kez okunuyor ve açık kaldığı sürece
    /// değişmiyor. Canlı okunduklarında her ölçümde satırın metni
    /// değişiyor, menü yeniden çiziliyordu: genişlik zıplıyor ve fare
    /// altındaki vurgu yukarıdan aşağı kayıyordu (kullanıcı bildirdi).
    /// Menü saniyeler için açılıyor; donmuş değer yeterince taze.
    @State private var cpuLine = ""
    @State private var memoryLine = ""

    private func refreshLines() {
        cpuLine = L10n.menuBarCPULine(stats.cpu.usage)
        let memory = SystemSampler.memoryStats()
        memoryLine = L10n.menuBarMemoryLine(memory.used, memory.total)
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { "GlassDo \($0)" } ?? "GlassDo"
    }

    var body: some View {
        // Kimlik satırı: menünün neye ait olduğunu söylüyor ve altındaki
        // grupları bir başlığın altına topluyor. Tıklanamaz.
        Text(versionText)

        Divider()

        // Ölçüler: menü zaten sistem durumu için açılıyor, en sık sorulan
        // iki sayıyı görmek için sayfaya gitmeye gerek kalmasın. Bunlar
        // birer bilgi satırı, düğme değil.
        if !cpuLine.isEmpty {
            Text(cpuLine)
            Text(memoryLine)

            Divider()
        }

        // Hızlı harcama: Wallet Tracker'a yazan yüzen panel.
        Button {
            WalletQuickAddController.shared.show()
        } label: {
            Label(WL.quickMenu, systemImage: "wallet.bifold")
        }

        // Panel
        Button {
            // Yalnızca gösterme anı bir "kullanım" — gizlemek yeni bir
            // etkileşim başlatmıyor, var olanı sonlandırıyor.
            let willShow = !panelController.isPanelVisible
            panelController.togglePanelVisibility()
            if willShow { UsageStore.track(.panelVisibility, source: .menuBar) }
        } label: {
            Label(
                panelController.isPanelVisible ? L10n.hideWidget : L10n.showWidget,
                systemImage: panelController.isPanelVisible ? "eye.slash" : "eye"
            )
        }

        Button {
            panelController.setMode(panelController.mode == .pinned ? .rail : .pinned)
            UsageStore.track(.pinMode, source: .menuBar)
        } label: {
            Label(
                panelController.mode == .pinned ? L10n.unpinPanel : L10n.pinPanel,
                systemImage: panelController.mode == .pinned ? "pin.slash" : "pin"
            )
        }

        Divider()

        // Pencereler
        Button {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        } label: {
            Label(L10n.mainWindow, systemImage: "macwindow")
        }

        Button {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "notepad")
        } label: {
            Label(L10n.s("Notlar", "Notepad", "Заметки"), systemImage: "note.text")
        }

        Button {
            switcherController.toggleSummon()
        } label: {
            Label(L10n.s("Pencere Değiştirici", "Window Switcher", "Переключатель окон"), systemImage: "rectangle.on.rectangle")
        }

        Divider()

        // Uygulama
        Button {
            NSApp.activate(ignoringOtherApps: true)
            MainWindowRouter.shared.showSettings()
            openWindow(id: "main")
        } label: {
            Label(L10n.settingsTitle, systemImage: "gearshape")
        }
        .keyboardShortcut(",", modifiers: .command)

        Button {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "about")
        } label: {
            Label(L10n.s("GlassDo Hakkında", "About GlassDo", "О GlassDo"), systemImage: "info.circle")
        }

        Button {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "bug-report")
        } label: {
            Label(L10n.s("Hata Bildir…", "Report a Bug…", "Сообщить об ошибке…"), systemImage: "ladybug")
        }

        Divider()

        Button {
            AppQuit.terminate()
        } label: {
            Label(L10n.quit, systemImage: "power")
        }
        .keyboardShortcut("q", modifiers: .command)
        // Ölçüm menü açıkken dönüyor, kapanınca duruyor; satırların metni
        // ise yalnızca burada, bir kez kuruluyor.
        .task {
            stats.start()
            refreshLines()
        }
        // `.task` yalnızca içerik ilk kurulduğunda çalışıyor, menü her
        // açıldığında değil: satırlar ilk açılıştaki değerde donup kalıyor,
        // menü çubuğundaki canlı değerle (20,2 GB'a karşı 14,53 GB) ayrışıyordu.
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            refreshLines()
        }
        .onDisappear {
            stats.stop()
        }
    }
}
