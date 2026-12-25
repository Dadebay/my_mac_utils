import AppKit
import QuartzCore
import SwiftUI
import SwiftData
import GlassDoKit

/// Rayın seçebildiği içerik ile kullanım istatistiğinin özellik kimliği
/// arasındaki eşleme. `.tasks`/`.completed`/`.folders`/`.memory` doğrudan
/// karşılık buluyor; kalanı zaten aynı isimde.
private extension PanelContent {
    var usageFeature: UsageFeature? {
        switch self {
        case .tasks: .tasks
        case .completed: .completed
        case .folders: .folders
        case .memory: .memory
        case .clipboard: .clipboard
        case .network: .network
        case .battery: .battery
        case .disk: .disk
        case .processor: .processor
        case .volume: .volume
        case .keyboardClean: .keyboardClean
        // Wallet'ın henüz bir kullanım sayacı yok.
        case .wallet: nil
        case .torrent: nil
        }
    }
}

@MainActor
@Observable
final class EdgePanelController: NSObject, NSWindowDelegate {

    static let bubbleSize: CGFloat = 56
    /// Sabit, görünmez "çapa" dairesinin yarıçapı — ekran kenarında duran,
    /// baloncuğun her zaman bir ucunun bağlı kaldığı öteki uç. Baloncuktan
    /// belirgin küçük: ikinci bir baloncuk değil, kenardan taşan bir
    /// sıvı çıkıntısı gibi okunsun diye.
    static let anchorRadius: CGFloat = bubbleSize * 0.24
    /// Sıvı tuvalinin baloncuğun/çapanın etrafında bıraktığı pay — gölge,
    /// hafif taşma (overshoot) ve kopma anındaki geri çekilme burada
    /// kırpılmadan oynayabilsin diye.
    static let canvasMargin: CGFloat = 30

    private static let topKey = "edgepanel.top"
    private static let edgeKey = "edgepanel.edge"
    private static let screenKey = "edgepanel.screen"
    private static let modeKey = "edgepanel.mode"
    private static let dockedKey = "edgepanel.isDocked"
    private static let floatingXKey = "edgepanel.floatingX"
    private static let floatingYKey = "edgepanel.floatingY"

    private var panel: EdgePanel?
    private var railTop: CGFloat = 0
    private var floatingOrigin: NSPoint = .zero
    private var sliverTimer: _Concurrency.Task<Void, Never>?
    /// Panel açıkken başka bir uygulamaya tıklamayı dinler — bkz.
    /// `syncOutsideClickMonitor`.
    private var outsideClickMonitor: Any?
    /// Rafa (ya da benzer bir panel içeriğine) Finder'dan dosya
    /// sürüklenirken `true`. Bırakmayı bitiren `mouseUp`, sürüklemenin
    /// kaynağı Finder olduğu için genel izleyiciye "başka bir uygulamaya
    /// tıklandı" gibi görünüyor — görsel olarak tam panelin üstüne
    /// bırakılsa bile. `setExternalDragActive(true)` bu süre boyunca
    /// izleyiciyi tamamen kaldırıyor ki bırakma tamamlanmadan panel
    /// kapanmasın — bkz. `EdgePanel`in sürükleme hedefi.
    private var isExternalDragActive = false
    private var dragStartFrame: NSRect?
    /// Ray baloncuğa dönüşünce SwiftUI tutamağı görünüm ağacından çıkar;
    /// fare bırakılana kadar hareketi pencere olaylarından takip et.
    private var railDragMonitor: Any?
    /// Sürükleme başlangıcındaki imleç konumu — EKRAN koordinatlarında.
    /// SwiftUI'ın `DragGesture.translation` değeri pencerenin kendi koordinat
    /// uzayına göre ölçülüyor; her olayda pencereyi hareket ettirdiğimiz için
    /// referans nokta imlecin altında kayıyor ve titreyen, takılan bir geri
    /// besleme döngüsü oluşuyordu. Mutlak imleç konumu bundan etkilenmiyor.
    private var dragStartMouse: NSPoint?
    /// Serbest baloncuk sürüklenirken (`dragStartFrame` artık geçerli
    /// değilken — bkz. `beginDrag`) referans konum bu. Panel çerçevesi
    /// sürüklerken sürekli değiştiği için (dar baloncuktan geniş sıvı
    /// tuvaline) `dragStartFrame`'e güvenmek burada yanlış taban verirdi.
    private var dragStartBubbleCenter: NSPoint?
    /// Bir önceki karenin kenara uzaklığı + zamanı — anlık hız (pt/sn) bunun
    /// farkından hesaplanıyor. Ne kayıtlı bir eğri ne de zamanlayıcı: her
    /// `updateDrag()` çağrısında bir örnek.
    private var lastDistanceSample: (distance: CGFloat, at: Date)?
    /// `endDrag()`'in bırakma kararını (`shouldReattachOnRelease`) verirken
    /// kullandığı son ölçülen hız.
    private var lastOutwardVelocity: CGFloat = 0
    private(set) var isDragActive = false
    /// Programatik kenar geçişleri pencere taşıma delegesini tetikler. Bu
    /// olayları kullanıcı sürüklemesi sanıp eski kenara geri yapıştırma.
    private var ignoreWindowMovesUntil: Date = .distantPast

    private(set) var visualState: PanelVisualState = .rail
    private(set) var isPanelVisible = false
    private(set) var edge: ScreenEdge = .trailing
    private(set) var isDocked = true
    var content: PanelContent = .tasks
    var horizontalSurfaceHeight: CGFloat = 0

    // MARK: - Sıvı bağlantı durumu (yalnızca `!isDocked` iken anlamlı)

    private(set) var attachment: BubbleAttachment = .attached(edge: .trailing)
    /// Sıvı tuvalinin YEREL (SwiftUI, sol-üst orijinli, y aşağı) koordinat
    /// uzayında çapa ve baloncuk merkezleri — görünüm bunları doğrudan
    /// `MetaballBlobShape`'e veriyor, kendi dönüşümünü yapmıyor.
    private(set) var liquidAnchorCenter: CGPoint = .zero
    private(set) var liquidBubbleCenter: CGPoint = .zero
    /// `nil` = bağlantı yok (tamamen serbest); aksi hâlde 0…1.
    private(set) var liquidPinch: Double?

    /// Ana pencereyi açmak için GlassDoApp tarafından set edilir (gear butonu).
    var openMainWindow: (() -> Void)?
    /// Ayarlar sayfasını açmak için GlassDoApp tarafından set edilir (gear butonu).
    var openSettings: (() -> Void)?

    /// `NSScreen.main` odaklı pencereye göre değişir ve panel hiç key olmadığı
    /// için (nonactivating) başlangıçta güvenilmez — çoklu monitörde panel
    /// yanlış ekrana konumlanabilir. Bunun yerine global (0,0) orijinli,
    /// menü çubuğunu taşıyan gerçek birincil ekranı kullan.
    private static var primaryScreen: NSScreen? {
        NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Panelin en son bırakıldığı ekran; çıkarılmışsa birincil ekran.
    private static var savedScreen: NSScreen? {
        let name = UserDefaults.standard.string(forKey: screenKey)
        return NSScreen.screens.first { $0.localizedName == name } ?? primaryScreen
    }

    var mode: PanelMode = .rail {
        didSet {
            guard oldValue != mode else { return }
            UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey)
            modeChanged()
        }
    }

    func attach(container: ModelContainer, @ViewBuilder content: () -> some View) {
        guard panel == nil else { return }

        mode = PanelMode(rawValue: UserDefaults.standard.string(forKey: Self.modeKey) ?? "") ?? .rail
        edge = ScreenEdge(rawValue: UserDefaults.standard.string(forKey: Self.edgeKey) ?? "") ?? .trailing
        isDocked = UserDefaults.standard.object(forKey: Self.dockedKey) as? Bool ?? true
        railTop = restoredTop()
        floatingOrigin = restoredFloatingOrigin()

        if !isDocked {
            resetDetachedLiquidGeometry()
        }

        let visible = Self.savedScreen?.visibleFrame ?? .zero
        // Pencere ilk andan itibaren açık panelin ölçüsünde kuruluyor.
        // Aç/kapat artık pencereyi yeniden boyutlandırmıyor (hareket
        // SwiftUI tarafında), bu yüzden dar ray ölçüsüyle kurulan pencerede
        // ilk açılışta gövdeye yer kalmıyor ve panel yanlış açılıyordu.
        // Sonraki açılışların doğru görünmesinin sebebi de buydu: pencere
        // o arada bir kez tam boyuta geçmiş oluyordu.
        let railFrame = EdgeGeometry.railFrame(
            edge: edge, top: railTop, height: PanelSettings.railHeight,
            width: PanelSettings.railWidth, visible: visible
        )
        let frame = isDocked
            ? EdgeGeometry.expandedFrame(
                railFrame: railFrame, edge: edge,
                panelSize: CGSize(
                    width: PanelSettings.panelWidth,
                    height: PanelSettings.effectivePanelHeight
                ),
                visible: visible
            )
            : NSRect(origin: floatingOrigin, size: CGSize(width: Self.bubbleSize, height: Self.bubbleSize))

        let panel = EdgePanel(contentRect: frame)
        panel.delegate = self
        wireShelfDrop(into: panel)
        let rootView = content()
            .environment(self)
            .modelContainer(container)
        // Düz `NSHostingView` değil: panel key değilken ilk tıklamanın
        // yutulmaması için `acceptsFirstMouse` gerekiyor — bkz. EdgePanel.swift.
        let hostingView = FirstMouseHostingView(rootView: rootView)
        // NSHostingView autoresizingMask varsayılan olarak .notSizable —
        // pencere rail'den genişlemiş panele animasyonla büyüyünce, içerik
        // eski (küçük) boyutunda köşede kalıp yuvarlatılmış alanın yalnızca
        // bir kısmını dolduruyordu. .width/.height ile pencereyle birlikte
        // büyümesi sağlanıyor.
        hostingView.autoresizingMask = [.width, .height]
        hostingView.interactiveRect = { [weak self] in
            guard let self, let panel = self.panel else {
                return NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            }
            let width = panel.frame.width
            let height = panel.frame.height
            if self.visualState == .expanded, self.edge.isHorizontal {
                return self.visiblePanelFrame.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY)
            }
            guard self.visualState == .rail, self.isDocked,
                  let screen = panel.screen ?? Self.primaryScreen else {
                return NSRect(x: 0, y: 0, width: width, height: height)
            }
            let rail = EdgeGeometry.railFrame(
                edge: self.edge, top: self.railTop, height: PanelSettings.railHeight,
                width: PanelSettings.railWidth, visible: screen.visibleFrame
            )
            return rail.offsetBy(dx: -panel.frame.minX, dy: -panel.frame.minY)
        }
        panel.contentView = hostingView
        self.panel = panel

        panel.orderFrontRegardless()
        isPanelVisible = true

        if isDocked {
            if mode == .pinned {
                setExpanded(true)
            } else if mode == .sliver {
                scheduleSliverHide()
            }
        }
    }

    func togglePanelVisibility() {
        guard let panel else { return }
        if panel.isVisible {
            panel.orderOut(nil)
            isPanelVisible = false
        } else {
            panel.orderFrontRegardless()
            isPanelVisible = true
        }
    }

    func setMode(_ newMode: PanelMode) {
        mode = newMode
    }

    private func modeChanged() {
        sliverTimer?.cancel()
        // Pinleme açılıp kapandığında "dışarı tıklayınca daral" davranışı da
        // değişiyor: pinliyken panel açık kalmalı.
        syncOutsideClickMonitor()
        guard isDocked else { return }
        switch mode {
        case .pinned:
            setExpanded(true)
        case .rail:
            if visualState != .expanded { setVisualState(.rail) }
        case .sliver:
            if visualState != .expanded { scheduleSliverHide() }
        }
    }

    // MARK: - İçerik seçimi (rail ikonları — sadece tıklamayla, hover asla açmaz/kapatmaz)

    /// Bir istek tüketilene kadar saklanır; kapalı panelde metin alanı henüz yoktur.
    var quickAddRequested = false

    func focusQuickAdd() {
        content = .tasks
        setExpanded(true)
        panel?.makeKey()
        quickAddRequested = true
    }

    /// Aynı ikona tekrar tıklarsan kapanır (toggle); farklı bir ikona tıklarsan
    /// içerik değişir ve panel açık kalır. Hover bu akışa hiç dahil değil.
    func selectContent(_ newContent: PanelContent) {
        if content == newContent && visualState == .expanded {
            setExpanded(false)
        } else {
            content = newContent
            setExpanded(true)
            // Yalnız gerçekten açma/geçiş anı sayılıyor — aynı ikona tekrar
            // basıp paneli kapatmak (yukarıdaki dal) yeni bir kullanım değil.
            if let feature = newContent.usageFeature {
                UsageStore.track(feature, source: .edgeRail)
            }
        }
    }

    // MARK: - Expand/collapse

    func setExpanded(_ expand: Bool) {
        guard isDocked else { return }
        if !expand && !PanelPresentation.shouldCollapseOnHoverExit(mode: mode) { return }
        setVisualState(expand ? .expanded : .rail)
        if !expand {
            scheduleSliverHide()
        }
    }

    func reveal() {
        sliverTimer?.cancel()
        guard visualState == .sliver else { return }
        setVisualState(.rail)
    }

    // MARK: - Dışarı tıklayınca daralma

    /// Panel açıkken başka bir uygulamaya tıklanınca ray genişliğine döner:
    /// bataryaya bakmak için açılan panel, kullanıcı yazmaya başka bir
    /// uygulamaya geçtiğinde ekranı kaplamaya devam etmemeli.
    ///
    /// Genel izleyici, nonactivating paneldeki tıklamanın mouseUp olayını da
    /// görebiliyor. Bu yüzden imleç panelin içindeyken daraltmıyoruz.
    /// `NSWorkspace.didActivateApplication` bildirimi bu iş için yeterli
    /// değildi: zaten önplanda olan uygulamanın penceresine tıklamak
    /// uygulama değişimi saymadığı için bildirim hiç gelmiyor.
    ///
    /// **Neden `mouseDown` değil `mouseUp`:** Raf panelinin üstüne Finder'dan
    /// bir dosya sürüklemek de Finder'da bir `mouseDown` ile başlıyor — bu da
    /// "dışarıya tıklandı" sayılıp paneli sürükleme daha panele ulaşmadan
    /// raya kapatıyordu, bu yüzden bırakma bölgesi hiç görünmüyordu. Bırakma
    /// yerine kalkışa bakmak bu iki durumu ayırıyor: bırakma normal bir
    /// tıklamada da anlık farkedilmeyecek kadar yakın zamanda geliyor, ama
    /// sürüklenen dosya panelin üstüne bırakılırsa konum denetimi paneli
    /// açık tutuyor.
    ///
    /// Pinlenmiş modda izleyici hiç kurulmuyor — "her zaman açık kal"
    /// zaten bu davranışın kapatılması demek.
    private func syncOutsideClickMonitor() {
        let shouldWatch = isDocked
            && visualState == .expanded
            && PanelPresentation.shouldCollapseOnHoverExit(mode: mode)
            && !isExternalDragActive

        guard shouldWatch else {
            if let outsideClickMonitor {
                NSEvent.removeMonitor(outsideClickMonitor)
            }
            outsideClickMonitor = nil
            return
        }

        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseUp, .rightMouseUp, .otherMouseUp]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard !self.visiblePanelFrame.contains(NSEvent.mouseLocation) else { return }
                self.setExpanded(false)
            }
        }
    }

    /// Pencere düzeyindeki sürükleme hedefini rafa bağlar.
    ///
    /// Kabul yalnızca raf sayfası açıkken: panel kapalıyken ya da başka bir
    /// sayfadayken bırakma raydaki raf ikonunun kendi `onDrop`'una kalıyor.
    private func wireShelfDrop(into panel: EdgePanel) {
        panel.shouldAcceptDrop = { [weak self] in
            self?.content == .folders
        }
        panel.dropTargetingChanged = { [weak self] targeted in
            // Bırakmayı bitiren mouseUp "dışarı tıklandı" sanılıp paneli
            // kapatmasın diye sürükleme boyunca izleyici askıya alınıyor.
            self?.setExternalDragActive(targeted)
            ShelfDropTargeting.shared.isTargeted = targeted
        }
        panel.performDrop = { providers in
            _Concurrency.Task { @MainActor in
                do {
                    let accepted = try await ShelfImporter.importDropped(providers)
                    guard accepted else { return }
                    NotificationCenter.default.post(name: .glassDoShelfContentsChanged, object: nil)
                } catch {
                    // Hata rafın kendi bandına düşsün: pencere katmanında
                    // sessizce yutulursa kullanıcı neden bir şey eklenmediğini
                    // hiç öğrenemezdi.
                    ShelfDropTargeting.shared.lastErrorMessage = error.localizedDescription
                }
            }
            return true
        }
    }

    /// Rafa dosya sürüklenirken/sürükleme bitince çağrılır — bkz.
    /// `isExternalDragActive`.
    func setExternalDragActive(_ active: Bool) {
        guard isExternalDragActive != active else { return }
        isExternalDragActive = active
        syncOutsideClickMonitor()
    }

    /// Verilen durumun, o anki ayar değerleriyle hesaplanmış pencere
    /// çerçevesi. Hem durum geçişleri hem de ayarlardan gelen "uygula"
    /// aynı hesabı kullansın diye ayrı bir yerde.
    private func targetFrame(for state: PanelVisualState, on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        let railFrame = EdgeGeometry.railFrame(
            edge: edge, top: railTop, height: PanelSettings.railHeight,
            width: PanelSettings.railWidth, visible: visible
        )

        switch state {
        case .rail:
            // Ray durumunda da pencere açık boyutunda duruyor: pencere
            // büyüyüp küçüldüğü sürece içindeki ray da o harekete katılıyor
            // ve "ray sıfırdan açılıyor" görüntüsü çıkıyordu. Artık açılıp
            // kapanan şey pencere değil, SwiftUI tarafındaki panel gövdesi;
            // kapalıyken gövdenin durduğu alan saydam ve tıklamaya kapalı
            // (bkz. `FirstMouseHostingView.interactiveRange`).
            return EdgeGeometry.expandedFrame(
                railFrame: railFrame, edge: edge,
                panelSize: CGSize(
                    width: PanelSettings.panelWidth,
                    height: PanelSettings.effectivePanelHeight
                ),
                visible: visible
            )
        case .expanded:
            return EdgeGeometry.expandedFrame(
                railFrame: railFrame, edge: edge,
                panelSize: CGSize(
                    width: PanelSettings.panelWidth,
                    height: PanelSettings.effectivePanelHeight
                ),
                visible: visible
            )
        case .sliver:
            return EdgeGeometry.sliverFrame(
                railFrame: railFrame, edge: edge, sliverWidth: EdgeTokens.sliverWidth
            )
        }
    }

    /// Ayarlardaki boyutlar (ray genişliği, panel ölçüsü) değiştikten sonra
    /// pencereyi yeni ölçülere göre yeniden yerleştirir.
    ///
    /// SwiftUI içeriği `@AppStorage` üzerinden anında güncelleniyor ama
    /// pencerenin kendi çerçevesi AppKit tarafında ve yalnızca durum
    /// değişiminde hesaplanıyordu; bu yüzden ayar değişince içerik ile
    /// pencere boyutu bir sonraki aç/kapat'a kadar uyuşmuyordu. Kaydırıcı
    /// sürüklenirken her karede pencereyi yeniden boyutlandırmak yerine
    /// kullanıcı "Uygula"ya bastığında bir kez uygulanıyor.
    func applyLayoutSettings() {
        guard isDocked, let panel, let screen = panel.screen ?? Self.primaryScreen else { return }
        panel.setFrame(targetFrame(for: visualState, on: screen), display: true)
    }

    /// Üst/alt panelin gövdesi ikon şeridi kadar genişler. Pencere kapasitesi
    /// sabit kalır; boş listeler daha kısa bir yüzey çizebilir.
    var horizontalContentSize: CGSize {
        guard let screen = panel?.screen ?? Self.primaryScreen else {
            return CGSize(width: PanelSettings.panelWidth, height: PanelSettings.effectivePanelHeight)
        }
        let frame = targetFrame(for: .rail, on: screen)
        return CGSize(width: frame.width, height: max(frame.height - PanelSettings.railWidth, 0))
    }

    private var visiblePanelFrame: NSRect {
        guard let panel else { return .zero }
        guard isDocked, edge.isHorizontal, visualState == .expanded,
              horizontalSurfaceHeight > 0 else { return panel.frame }
        let height = min(horizontalSurfaceHeight, panel.frame.height)
        return NSRect(
            x: panel.frame.minX,
            y: edge == .top ? panel.frame.maxY - height : panel.frame.minY,
            width: panel.frame.width, height: height
        )
    }

    /// Yatay şerit ekran köşesine yaklaşınca açık panel ekrana sığmak için
    /// kayar; ikonlar yine rayın gerçek ekran konumunda kalmalı.
    var horizontalRailOffset: CGFloat {
        guard edge.isHorizontal, let panel, let screen = panel.screen ?? Self.primaryScreen else { return 0 }
        let rail = EdgeGeometry.railFrame(
            edge: edge, top: railTop, height: PanelSettings.railHeight,
            width: PanelSettings.railWidth, visible: screen.visibleFrame
        )
        let expanded = EdgeGeometry.expandedFrame(
            railFrame: rail, edge: edge,
            panelSize: CGSize(width: PanelSettings.panelWidth, height: PanelSettings.effectivePanelHeight),
            visible: screen.visibleFrame
        )
        return rail.midX - expanded.midX
    }

    /// Ayarlardaki dört kenar seçimi, sürüklemeden de erişilebilir olmalı.
    func moveToEdge(_ newEdge: ScreenEdge) {
        guard let panel, let screen = panel.screen ?? Self.primaryScreen else { return }
        guard edge != newEdge || !isDocked else { return }
        let visible = screen.visibleFrame
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        edge = newEdge
        isDocked = true
        attachment = .attached(edge: newEdge)
        liquidPinch = nil
        visualState = mode == .pinned ? .expanded : .rail
        let position = (newEdge.isHorizontal ? center.x : center.y) - PanelSettings.railHeight / 2
        let rail = EdgeGeometry.railFrame(
            edge: newEdge, top: position, height: PanelSettings.railHeight,
            width: PanelSettings.railWidth, visible: visible
        )
        railTop = newEdge.isHorizontal ? rail.minX : rail.minY
        ignoreWindowMovesUntil = Date().addingTimeInterval(0.4)
        panel.setFrame(targetFrame(for: visualState, on: screen), display: true)
        syncOutsideClickMonitor()
        persist()
    }

    private func setVisualState(_ newState: PanelVisualState) {
        guard let panel, let screen = panel.screen ?? Self.primaryScreen else { return }
        guard newState != visualState else { return }
        let previous = visualState
        visualState = newState
        syncOutsideClickMonitor()

        let target = targetFrame(for: newState, on: screen)

        // Açılış her zaman rayın kendi konumundan başlıyor.
        //
        // Ölçüt mantıksal durum değil pencerenin **gerçek** çerçevesi:
        // kullanıcı rayı ortaya çıkarmak için fareyi kenara getirdiğinde
        // "sliver → ray" animasyonu başlıyor ve tıklama çoğu zaman o
        // bitmeden geliyor. O anda durum zaten `.rail` göründüğü için
        // duruma bakan bir denetim hiçbir şey yapmıyor, açılış da yarıda
        // kalmış — bir kısmı ekranın dışında olan — konumdan devam ediyordu:
        // ikonlar panelle birlikte sağdan içeri süzülüyordu. Buradaki
        // sıfır süreli atlama hem süren animasyonu kesiyor hem de pencereyi
        // rayın yerine oturtuyor; ardından yalnızca genişlik animasyonu
        // çalışıyor, yani açılış kapanışın aynadaki hâli oluyor.
        if newState == .expanded {
            let railTarget = targetFrame(for: .rail, on: screen)
            // Tolerans 4 pt: pencere ile hesaplanan ray çerçevesi arasında
            // yuvarlamadan gelen 1 pt'lik fark sürekli oluşuyor ve daha dar
            // bir eşik her açılışta gereksiz yere tetikleniyordu. Sıfır
            // süreli animasyon da kaldırıldı — ölçüm, onun hemen ardından
            // gelen gerçek animasyonu bozduğunu, pencerenin tek karede
            // hedefin %85'ine zıpladığını gösterdi. Düz `setFrame` süren
            // animasyonu zaten iptal ediyor.
            let offBy = max(
                abs(panel.frame.minX - railTarget.minX),
                abs(panel.frame.maxX - railTarget.maxX),
                abs(panel.frame.minY - railTarget.minY),
                abs(panel.frame.maxY - railTarget.maxY)
            )
            if offBy > 4 {
                panel.setFrame(railTarget, display: false)
            }
        }

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(target, display: true)
            return
        }

        // Ray ile açık panel arasında pencere çerçevesi aynı: hareket
        // tamamen SwiftUI tarafında, panel gövdesinin genişliğinde oluyor.
        // Pencereye dokunmamak, rayın kımıldamayacağının garantisi.
        if previous != .sliver, newState != .sliver {
            PanelFrameLog.begin(
                from: previous, to: newState,
                start: panel.frame, target: target, duration: 0, panel: panel
            )
            return
        }

        // Ray genişliğini değiştiren geçişler (sliver ↔ ray) animasyonsuz.
        // İkon şeridi hiçbir zaman "açılıyor" gibi görünmemeli: kenara
        // gizlenmiş raydan geri gelirken genişleyerek büyümesi, panelin
        // açılışıyla karışıyor ve ikonlar sıfırdan açılıyormuş gibi
        // okunuyordu. Panelin kendi açılıp kapanması animasyonlu kalıyor.
        if previous == .sliver || newState == .sliver {
            panel.setFrame(target, display: true)
            PanelFrameLog.begin(
                from: previous, to: newState,
                start: panel.frame, target: target, duration: 0, panel: panel
            )
            return
        }

        let isGrowing = target.width > panel.frame.width
        let duration = isGrowing
            ? EdgeTokens.panelExpandDuration
            : EdgeTokens.panelCollapseDuration

        PanelFrameLog.begin(
            from: previous, to: newState,
            start: panel.frame, target: target, duration: duration, panel: panel
        )

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            // Örtük animasyon KAPALI: açıkken pencere çerçevesiyle birlikte
            // içerik katmanı da kendi başına animasyon kuruyor ve büyüme
            // yönünde kayıyordu — kenara yaslı ray, katman kaydığı için
            // ekranda oynuyordu. Kapalıyken pencere yine `animator()` ile
            // yumuşak boyutlanıyor; içerik ise her karede yeni boyuta göre
            // yeniden yerleşiyor, yani ray çapasından hiç ayrılmıyor.
            ctx.allowsImplicitAnimation = false
            // Drawer eğrisi: hızlı tepki verir, sona yaklaşırken yumuşar ve
            // spring gibi ekran kenarından taşıp geri sekmez.
            //
            // Önceki eğri `(0.32, 0.72, 0, 1)` ölçümde mesafenin %80'ini
            // ilk %27'lik zamanda alıyordu; 0.26 sn'de bu, açılışı "bir
            // anda oldu" diye gösteriyor ve sabit duran ray bile o ani
            // genişlemeyle zıplamış gibi okunuyordu. Bu eğri aynı yönde
            // ama ölçülü: ilk %27'de yol yaklaşık yarıya geliyor.
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0, 0.2, 1)
            panel.animator().setFrame(target, display: true)
        }
    }

    // MARK: - Hareket günlüğü

    /// Panel çerçevesinin aç/kapat sırasında gerçekte nereye gittiğini
    /// kaydeder. Tahmin yerine ölçüm: hangi kenarın sabit kaldığı, hangi
    /// yönde büyüdüğü ve animasyonun nereden başladığı ancak kare kare
    /// bakınca görülüyor.
    ///
    /// Kayıt, uygulamanın kum havuzu (sandbox) geçici klasöründeki
    /// `panel-motion.log` dosyasına yazılıyor: birleşik günlükte
    /// (`log show`) satırlar görünmedi, dosya ise kesin ve okunması kolay.
    @MainActor
    enum PanelFrameLog {
        private static var sampler: Timer?

        static func begin(
            from previous: PanelVisualState, to newState: PanelVisualState,
            start: NSRect, target: NSRect, duration: Double, panel: NSWindow
        ) {
            sampler?.invalidate()

            write(
                "GEÇİŞ \(previous) → \(newState) | başlangıç \(describe(start))"
                    + " | hedef \(describe(target)) | süre \(String(format: "%.3f", duration))"
            )

            // Zamanlayıcı ana döngüde çalışıyor; `MainActor.assumeIsolated`
            // ile o gerçek derleyiciye söyleniyor — geri çağırmayı ayrı bir
            // göreve atmak hem gereksiz hem de kareleri geciktirirdi.
            let deadline = Date().addingTimeInterval(duration + 0.12)
            // Geri çağırmaya gelen `Timer` değeri Sendable değil; ona hiç
            // dokunmayıp saklanan referans üzerinden durduruluyor.
            sampler = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { _ in
                MainActor.assumeIsolated {
                    write("  kare \(describe(panel.frame))")
                    if Date() >= deadline {
                        sampler?.invalidate()
                        sampler = nil
                        write("BİTTİ \(describe(panel.frame))")
                    }
                }
            }
        }

        /// Dosya yolu uygulamanın geçici klasöründe; kum havuzu içinden
        /// yazılabilen ve dışarıdan okunabilen tek yer burası.
        static var logURL: URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("panel-motion.log")
        }

        private static func write(_ line: String) {
            let stamp = String(format: "%.3f", Date().timeIntervalSince1970
                .truncatingRemainder(dividingBy: 1000))
            guard let data = "\(stamp) \(line)\n".data(using: .utf8) else { return }

            if let handle = try? FileHandle(forWritingTo: logURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: logURL)
            }
        }

        private static func describe(_ f: NSRect) -> String {
            String(
                format: "x=%.0f maxX=%.0f w=%.0f y=%.0f maxY=%.0f h=%.0f",
                f.minX, f.maxX, f.width, f.minY, f.maxY, f.height
            )
        }
    }

    // MARK: - Edge peek (sliver mod)

    private func scheduleSliverHide() {
        sliverTimer?.cancel()
        guard PanelPresentation.shouldAutoHideToSliver(mode: mode, isExpanded: visualState == .expanded) else { return }
        sliverTimer = _Concurrency.Task { [weak self] in
            try? await _Concurrency.Task.sleep(for: EdgeTokens.sliverHideDelay)
            guard !_Concurrency.Task.isCancelled else { return }
            self?.setVisualState(.sliver)
        }
    }

    // MARK: - Sürükleme (SwiftUI DragGesture üzerinden — isMovableByWindowBackground
    // cam katmanla güvenilir çalışmadığı için manuel yönetiliyor)
    //
    // Ray kenardan `MetaballZones.bondedDistance` kadar uzağa sürüklenince
    // yuvarlak, sıvı bağlantılı bir baloncuğa "soyulur". Bundan sonraki her
    // kare bu baloncuğun kenara olan canlı mesafesini ve hızını okuyup
    // `attachment`/`liquidPinch`'i günceller — kayıtlı bir animasyon değil,
    // doğrudan sürükleme verisinden hesaplanan geometri. Kenara yeterince
    // yaklaşınca (bırakma anında, momentum projeksiyonuyla) rail'e geri
    // döner.

    func beginDrag() {
        guard visualState != .expanded else { return }
        guard let panel, let screen = panel.screen ?? Self.primaryScreen else { return }
        dragStartMouse = NSEvent.mouseLocation
        isDragActive = true
        lastDistanceSample = nil
        lastOutwardVelocity = 0
        if isDocked {
            dragStartFrame = EdgeGeometry.railFrame(
                edge: edge, top: railTop, height: PanelSettings.railHeight,
                width: PanelSettings.railWidth, visible: screen.visibleFrame
            )
            dragStartBubbleCenter = nil
            if railDragMonitor == nil {
                railDragMonitor = NSEvent.addLocalMonitorForEvents(
                    matching: [.leftMouseDragged, .leftMouseUp]
                ) { [weak self] event in
                    MainActor.assumeIsolated {
                        switch event.type {
                        case .leftMouseDragged: self?.updateDrag()
                        case .leftMouseUp: self?.endDrag()
                        default: break
                        }
                    }
                    return event
                }
            }
        } else {
            // Baloncuk kopmuşsa (veya kopma/birleşme animasyonu hâlâ
            // sürüyorken tekrar tutulduysa) referans artık panel çerçevesi
            // değil — panel bu sırada dar baloncuktan geniş sıvı tuvaline
            // kadar herhangi bir boyutta olabilir. Baloncuğun kendi bilinen
            // merkezi (`floatingOrigin`) sabit taban.
            dragStartFrame = nil
            dragStartBubbleCenter = NSPoint(
                x: floatingOrigin.x + Self.bubbleSize / 2,
                y: floatingOrigin.y + Self.bubbleSize / 2
            )
        }
    }

    func updateDrag() {
        guard let panel, let startMouse = dragStartMouse else { return }
        let mouse = NSEvent.mouseLocation
        // Sürükleme imlecin olduğu ekranı izler; `panel.screen` kullanılırsa
        // baloncuk ilk ekranın sınırına kelepçelenip ikinciye geçemez.
        let mouseScreen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
        let visible = (mouseScreen ?? panel.screen ?? Self.primaryScreen)?.visibleFrame ?? .zero
        let changedScreen = mouseScreen != nil && mouseScreen != panel.screen
        let now = Date()

        if isDocked, let start = dragStartFrame {
            let origin = NSPoint(
                x: start.origin.x + (mouse.x - startMouse.x),
                y: start.origin.y + (mouse.y - startMouse.y)
            )
            let distanceFromEdge = EdgeGeometry.dockedGap(of: NSRect(origin: origin, size: start.size), edge: edge, visible: visible)

            guard changedScreen || distanceFromEdge > MetaballZones.bondedDistance else {
                updateDockedReposition(origin: origin, visible: visible, panel: panel)
                return
            }

            // Soyulma anı: rail'in tam ikon şeridinden yuvarlak baloncuğa
            // dönüşmesi tek, kanıtlanmış bir "pop" — gerçek bir dörtgenden
            // daireye biçim geçişi bu görevin kapsamındaki metaball
            // probleminden ayrı, çok daha büyük bir problem. Bu kareden
            // sonra sürükleme aşağıdaki serbest baloncuk yoluna devrediyor.
            // Tutamak rayın EN ÜSTÜNDE; rayın alt köşesinden baloncuk
            // merkezi üretmek onu imleçten neredeyse ray yüksekliği kadar
            // aşağıda gösteriyordu. Kopma anında merkez doğrudan imleçtir.
            let bubbleCenter = mouse
            isDocked = false
            dragStartFrame = nil
            dragStartBubbleCenter = bubbleCenter
            dragStartMouse = mouse
            updateFloatingBubble(rawCenter: bubbleCenter, visible: visible, panel: panel, now: now)
            return
        }

        guard let startCenter = dragStartBubbleCenter else { return }
        let bubbleCenter = NSPoint(
            x: startCenter.x + (mouse.x - startMouse.x),
            y: startCenter.y + (mouse.y - startMouse.y)
        )
        updateFloatingBubble(rawCenter: bubbleCenter, visible: visible, panel: panel, now: now)
    }

    /// Yapışık ray kendi kenarı boyunca hareket eder; içeri çekilince
    /// serbest baloncuk akışına geçer.
    private func updateDockedReposition(origin: NSPoint, visible: NSRect, panel: EdgePanel) {
        let position = edge.isHorizontal ? origin.x : origin.y
        let railFrame = EdgeGeometry.railFrame(
            edge: edge, top: position, height: PanelSettings.railHeight,
            width: PanelSettings.railWidth, visible: visible
        )
        railTop = edge.isHorizontal ? railFrame.minX : railFrame.minY
        // Kapalı rayın penceresi de açık panel boyunda. Sürükleme sırasında
        // pencereyi ray genişliğine indirmek fare yakalamayı kesiyor.
        let windowFrame = EdgeGeometry.expandedFrame(
            railFrame: railFrame, edge: edge,
            panelSize: CGSize(width: PanelSettings.panelWidth, height: PanelSettings.effectivePanelHeight),
            visible: visible
        )

        if panel.frame.size != windowFrame.size {
            panel.setFrame(windowFrame, display: false)
        } else {
            panel.setFrameOrigin(windowFrame.origin)
        }
    }

    /// Serbest baloncuğun tek karesi: konumu ekran sınırına kelepçele, en
    /// yakın kenara olan mesafe ve hızı ölç, kenara yeterince yakınsa sıvı
    /// tuvalini büyüt ve bağlantı geometrisini yeniden hesapla — uzaktaysa
    /// tuvali bırak, yalnızca düz baloncuk kalsın.
    private func updateFloatingBubble(rawCenter: NSPoint, visible: NSRect, panel: EdgePanel, now: Date) {
        let half = Self.bubbleSize / 2
        let bubbleCenter = NSPoint(
            x: min(max(rawCenter.x, visible.minX + half), visible.maxX - half),
            y: min(max(rawCenter.y, visible.minY + half), visible.maxY - half)
        )
        floatingOrigin = NSPoint(x: bubbleCenter.x - half, y: bubbleCenter.y - half)

        let nearestEdge = EdgeGeometry.nearestEdge(point: bubbleCenter, visible: visible, preferred: edge)
        edge = nearestEdge
        let centerDistanceFromEdge = EdgeGeometry.distanceToEdge(point: bubbleCenter, edge: nearestEdge, visible: visible)
        // Metaball eşikleri merkez mesafesi için değil, dairenin kenarıyla
        // ekran arasındaki gerçek boşluk için tanımlı. Merkez mesafesini
        // kullanmak, flush duran 56 pt baloncuğu daha ilk karede 28 pt
        // gerilmiş sayıyordu.
        let gapFromEdge = max(centerDistanceFromEdge - half, 0)

        var velocity = lastOutwardVelocity
        if let last = lastDistanceSample {
            let dt = now.timeIntervalSince(last.at)
            if dt > 0.008 {
                let measured = (gapFromEdge - last.distance) / CGFloat(dt)
                velocity = lastOutwardVelocity * 0.65 + measured * 0.35
                lastDistanceSample = (gapFromEdge, now)
            }
        } else {
            lastDistanceSample = (gapFromEdge, now)
        }
        lastOutwardVelocity = velocity

        // Hız eşiği her fare örneğinde açılıp kapanırsa boyun bir kare
        // görünüp sonraki kare kayboluyor. Canlı çizim yalnızca mesafeye
        // bağlı; hız yalnız bırakma kararında kullanılıyor.
        let threshold = MetaballZones.detachDistance
        guard gapFromEdge < threshold + Self.canvasMargin else {
            // Tamamen serbest: sıvı tuvaline gerek yok — gereksiz katman
            // taşımanın karşılığı yok, panel yalnızca baloncuk büyüklüğünde.
            attachment = .detached
            resetDetachedLiquidGeometry()
            setPanelFrame(NSRect(origin: floatingOrigin, size: CGSize(width: Self.bubbleSize, height: Self.bubbleSize)), on: panel)
            return
        }

        let canvas = liquidCanvasFrame(bubbleCenter: bubbleCenter, edge: nearestEdge, visible: visible)
        setPanelFrame(canvas, on: panel)
        let local = liquidLocalPoints(bubbleCenter: bubbleCenter, edge: nearestEdge, canvas: canvas)
        liquidAnchorCenter = local.anchor
        liquidBubbleCenter = local.bubble
        attachment = MetaballZones.classifyDetaching(distance: gapFromEdge, edge: nearestEdge, outwardVelocity: 0)
        liquidPinch = MetaballZones.progress(distance: gapFromEdge, outwardVelocity: 0)
    }

    /// Geniş sıvı tuvalinden 56×56 serbest panele dönerken SwiftUI yerel
    /// koordinatını da yeni panelin merkezine taşı. Aksi hâlde içerik eski
    /// geniş tuval koordinatında kalır; cam daire kırpılır ve yalnızca ikonun
    /// küçük bir parçası görünür.
    private func resetDetachedLiquidGeometry() {
        let half = Self.bubbleSize / 2
        liquidAnchorCenter = CGPoint(x: half, y: half)
        liquidBubbleCenter = CGPoint(x: half, y: half)
        liquidPinch = nil
    }

    private func setPanelFrame(_ frame: NSRect, on panel: EdgePanel) {
        if panel.frame.size != frame.size {
            panel.setFrame(frame, display: false)
        } else {
            panel.setFrameOrigin(frame.origin)
        }
    }

    /// Kenara flush, baloncuğun Y'sini izleyen genişletilmiş, şeffaf tuval.
    /// Yalnızca bu dikdörtgenin içi çizilir/tıklanabilir; geri kalan masaüstü
    /// tıklamalarını (`Color.clear.allowsHitTesting(false)` — bkz.
    /// `LiquidBubbleView`) engellemeden geçirir.
    private func liquidCanvasFrame(bubbleCenter: NSPoint, edge: ScreenEdge, visible: NSRect) -> NSRect {
        let half = Self.bubbleSize / 2
        let minY = max(bubbleCenter.y - half - Self.canvasMargin, visible.minY)
        let maxY = min(bubbleCenter.y + half + Self.canvasMargin, visible.maxY)
        switch edge {
        case .trailing:
            let minX = min(bubbleCenter.x - half - Self.canvasMargin, visible.maxX)
            return NSRect(x: minX, y: minY, width: visible.maxX - minX, height: maxY - minY)
        case .leading:
            let maxX = max(bubbleCenter.x + half + Self.canvasMargin, visible.minX)
            return NSRect(x: visible.minX, y: minY, width: maxX - visible.minX, height: maxY - minY)
        case .top, .bottom:
            let minX = max(bubbleCenter.x - half - Self.canvasMargin, visible.minX)
            let maxX = min(bubbleCenter.x + half + Self.canvasMargin, visible.maxX)
            if edge == .top {
                return NSRect(x: minX, y: minY, width: maxX - minX, height: visible.maxY - minY)
            }
            return NSRect(x: minX, y: visible.minY, width: maxX - minX, height: maxY - visible.minY)
        }
    }

    /// AppKit (sol-alt orijinli, y yukarı) → SwiftUI yerel (sol-üst orijinli,
    /// y aşağı) dönüşümü. Çapa her zaman tuvalin kenar tarafındaki duvarında,
    /// baloncukla aynı Y'de — dikey sürüklemede de bağlantı hep dik açıda kalır.
    private func liquidLocalPoints(
        bubbleCenter: NSPoint, edge: ScreenEdge, canvas: NSRect
    ) -> (anchor: CGPoint, bubble: CGPoint) {
        let bubbleLocal = CGPoint(x: bubbleCenter.x - canvas.minX, y: canvas.maxY - bubbleCenter.y)
        let anchor: CGPoint
        switch edge {
        case .leading: anchor = CGPoint(x: 0, y: bubbleLocal.y)
        case .trailing: anchor = CGPoint(x: canvas.width, y: bubbleLocal.y)
        case .top: anchor = CGPoint(x: bubbleLocal.x, y: 0)
        case .bottom: anchor = CGPoint(x: bubbleLocal.x, y: canvas.height)
        }
        return (anchor, bubbleLocal)
    }

    func endDrag() {
        guard dragStartMouse != nil else { return }
        if let railDragMonitor { NSEvent.removeMonitor(railDragMonitor) }
        railDragMonitor = nil
        isDragActive = false
        if let lastDistanceSample, Date().timeIntervalSince(lastDistanceSample.at) > 0.12 {
            lastOutwardVelocity = 0
        }
        dragStartMouse = nil
        dragStartFrame = nil
        dragStartBubbleCenter = nil
        lastDistanceSample = nil

        if let panel, !isDocked {
            settleFloatingBubble(on: panel)
        }

        persist()
        if isDocked, mode == .sliver { scheduleSliverHide() }
    }

    /// Bırakma anındaki karar: konumun kendisi değil, momentumun taşıyacağı
    /// izdüşüm konum belirliyor (bkz. `MetaballZones.shouldReattachOnRelease`
    /// — Apple'ın *Designing Fluid Interfaces* projeksiyonu). Yavaşça kenara
    /// yakın bırakılan bir baloncuk yapışır; hızla kenardan uzağa savrulan
    /// bir baloncuk — kenara yakın bile olsa — serbest kalır.
    private func settleFloatingBubble(on panel: EdgePanel) {
        guard let screen = panel.screen ?? Self.primaryScreen else { return }
        let visible = screen.visibleFrame
        let half = Self.bubbleSize / 2
        let bubbleCenter = NSPoint(x: floatingOrigin.x + half, y: floatingOrigin.y + half)
        let nearestEdge = EdgeGeometry.nearestEdge(point: bubbleCenter, visible: visible, preferred: edge)
        let centerDistance = EdgeGeometry.distanceToEdge(point: bubbleCenter, edge: nearestEdge, visible: visible)
        let distance = max(centerDistance - half, 0)

        guard MetaballZones.shouldReattachOnRelease(distance: distance, outwardVelocity: lastOutwardVelocity) else {
            attachment = .detached
            resetDetachedLiquidGeometry()
            popAnimate(panel, to: NSRect(origin: floatingOrigin, size: CGSize(width: Self.bubbleSize, height: Self.bubbleSize)))
            return
        }

        edge = nearestEdge
        attachment = .reattaching(edge: nearestEdge)
        isDocked = true
        let position = nearestEdge.isHorizontal
            ? bubbleCenter.x - PanelSettings.railHeight / 2
            : bubbleCenter.y - PanelSettings.railHeight / 2
        let railFrame = EdgeGeometry.railFrame(
            edge: nearestEdge, top: position, height: PanelSettings.railHeight,
            width: PanelSettings.railWidth, visible: visible
        )
        railTop = nearestEdge.isHorizontal ? railFrame.minX : railFrame.minY
        popAnimate(panel, to: railFrame)
        attachment = .attached(edge: nearestEdge)
        liquidPinch = nil
    }

    /// Kopma/yeniden yapışma anındaki "fırlama" hissi veren hafif taşmalı
    /// animasyon. Reduce Motion açıkken taşmasız, anlık — `setVisualState`
    /// ile aynı kural.
    private func popAnimate(_ panel: EdgePanel, to frame: NSRect) {
        ignoreWindowMovesUntil = Date().addingTimeInterval(0.35)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.25, 1)
            panel.animator().setFrame(frame, display: true)
        }
    }

    /// Baloncuk hâlindeyken tıklanınca son bilinen kenara geri döner.
    func redock() {
        guard !isDocked, let panel, let screen = panel.screen ?? Self.primaryScreen else { return }
        isDocked = true
        attachment = .attached(edge: edge)
        liquidPinch = nil
        persist()
        let visible = screen.visibleFrame
        let frame = EdgeGeometry.railFrame(edge: edge, top: railTop, height: PanelSettings.railHeight, width: PanelSettings.railWidth, visible: visible)
        popAnimate(panel, to: frame)
    }

    // MARK: - Kenar / pozisyon kalıcılığı (sistem kaynaklı taşımalar için yedek)

    func windowDidMove(_ notification: Notification) {
        guard let panel, isDocked, visualState != .expanded,
              dragStartFrame == nil, Date() >= ignoreWindowMovesUntil else { return }
        let visible = (panel.screen ?? Self.primaryScreen)?.visibleFrame ?? .zero

        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        edge = EdgeGeometry.nearestEdge(point: center, visible: visible, preferred: edge)
        // Ray kapalıyken pencere de açık panel genişliğinde kalabilir.
        // Bu durumda ray pencerenin üstünde; dar pencere ise rayın kendisi.
        let isCompactFrame = edge.isHorizontal
            ? panel.frame.height <= PanelSettings.railWidth + 4
            : panel.frame.width <= PanelSettings.railWidth + 4
        let rawPosition = edge.isHorizontal
            ? panel.frame.midX - PanelSettings.railHeight / 2
            : (isCompactFrame ? panel.frame.minY : panel.frame.maxY - PanelSettings.railHeight)

        let railFrame = EdgeGeometry.railFrame(
            edge: edge, top: rawPosition, height: PanelSettings.railHeight,
            width: PanelSettings.railWidth, visible: visible
        )
        railTop = edge.isHorizontal ? railFrame.minX : railFrame.minY
        persist()
        let snapped = isCompactFrame ? railFrame : EdgeGeometry.expandedFrame(
            railFrame: railFrame, edge: edge,
            panelSize: CGSize(width: PanelSettings.panelWidth, height: PanelSettings.effectivePanelHeight),
            visible: visible
        )
        panel.setFrame(snapped, display: true)

        if mode == .sliver { scheduleSliverHide() }
    }

    // MARK: - Persistence

    private func restoredTop() -> CGFloat {
        let raw = UserDefaults.standard.double(forKey: Self.topKey)
        let visible = Self.savedScreen?.visibleFrame ?? .zero
        let fallback = edge.isHorizontal
            ? visible.midX - PanelSettings.railHeight / 2
            : visible.maxY - PanelSettings.railHeight - 24
        let rail = EdgeGeometry.railFrame(
            edge: edge, top: raw != 0 ? raw : fallback,
            height: PanelSettings.railHeight, width: PanelSettings.railWidth, visible: visible
        )
        return edge.isHorizontal ? rail.minX : rail.minY
    }

    private func restoredFloatingOrigin() -> NSPoint {
        let x = UserDefaults.standard.double(forKey: Self.floatingXKey)
        let y = UserDefaults.standard.double(forKey: Self.floatingYKey)
        guard x != 0 || y != 0, let visible = Self.savedScreen?.visibleFrame else {
            let visible = Self.savedScreen?.visibleFrame ?? .zero
            return NSPoint(x: visible.midX - Self.bubbleSize / 2, y: visible.midY - Self.bubbleSize / 2)
        }
        return NSPoint(
            x: min(max(x, visible.minX), visible.maxX - Self.bubbleSize),
            y: min(max(y, visible.minY), visible.maxY - Self.bubbleSize)
        )
    }

    private func persist() {
        if let name = panel?.screen?.localizedName {
            UserDefaults.standard.set(name, forKey: Self.screenKey)
        }
        UserDefaults.standard.set(isDocked, forKey: Self.dockedKey)
        if isDocked {
            UserDefaults.standard.set(railTop, forKey: Self.topKey)
            UserDefaults.standard.set(edge.rawValue, forKey: Self.edgeKey)
        } else {
            UserDefaults.standard.set(Double(floatingOrigin.x), forKey: Self.floatingXKey)
            UserDefaults.standard.set(Double(floatingOrigin.y), forKey: Self.floatingYKey)
        }
    }
}
