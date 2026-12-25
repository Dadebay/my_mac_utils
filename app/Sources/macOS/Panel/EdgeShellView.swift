import GlassDoKit
import SwiftUI

struct EdgeShellView: View {
  @Environment(EdgePanelController.self) private var controller
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Namespace private var glassNS
  // Varsayılan burada elle 22 yazılıydı; `PanelSettings` ise 12 diyor ve
  // ilk açılışta anahtara onu yazıyor. Ayarlardaki ray önizlemesi
  // `defaultCornerRadius` okuduğu için ikisi aynı ayarı iki farklı
  // köşeyle gösterebiliyordu.
  @AppStorage(PanelSettings.cornerRadiusKey)
  private var cornerRadius = PanelSettings.defaultCornerRadius
  @AppStorage(PanelSettings.railWidthKey) private var railWidth = Double(EdgeTokens.railWidth)
  /// İkon görünürlüğü ayarları değişince ray yüksekliği yeniden okunsun.
  @State private var settingsTick = 0

  /// Kabuk yatay olarak açılırken içerik yalnızca kısa bir fade ile gelir.
  /// Ek scale, pencere boyut animasyonuyla birleşince çift hareket gibi
  /// görünüyordu.
  private var appearAnimation: Animation? {
    reduceMotion ? .easeOut(duration: 0.12) : Motion.panelContentAppearance
  }

  private var disappearAnimation: Animation? {
    reduceMotion ? .easeOut(duration: 0.10) : Motion.panelContentDisappearance
  }

  private var contentTransition: AnyTransition {
    return .asymmetric(
      insertion: .opacity.animation(appearAnimation),
      removal: .opacity.animation(disappearAnimation)
    )
  }

  /// Panel zaten açıkken bir rail ikonundan diğerine geçerken kullanılır.
  /// Yukarıdaki `contentTransition`'dan ayrı: panel çerçevesi hiç
  /// oynamıyor, yalnız içerik slotu kısa bir opacity ile değişiyor.
  private var contentSwapAnimation: Animation? {
    reduceMotion ? .easeOut(duration: 0.10) : Motion.panelContentSwapIn
  }

  private var contentSwapTransition: AnyTransition {
    .asymmetric(
      insertion: .opacity.animation(
        reduceMotion ? .easeOut(duration: 0.10) : Motion.panelContentSwapIn
      ),
      removal: .opacity.animation(
        reduceMotion ? .easeOut(duration: 0.10) : Motion.panelContentSwapOut
      )
    )
  }

  var body: some View {
    Group {
      if controller.isDocked {
        if controller.edge.isHorizontal {
          ZStack(alignment: controller.edge == .top ? .top : .bottom) {
            if controller.visualState == .expanded {
              horizontalPanelSurface.transition(.opacity)
            } else {
              horizontalRailSurface
            }

            horizontalRail
          }
          .animation(panelFadeAnimation, value: controller.visualState)
          .frame(
            maxWidth: .infinity, maxHeight: .infinity,
            alignment: controller.edge == .top ? .top : .bottom
          )
        } else {
        // Ray cam kabın DIŞINDA: cam yüzey pencereyle birlikte büyürken
        // kabın içindeki her şey o büyümeye katılıyor ve ikon şeridi
        // sıfırdan açılıyormuş gibi görünüyordu. Cam yalnızca panel
        // gövdesini (ve rayın altındaki zemini) çiziyor; ikonlar üstte,
        // sabit genişlikte, ayrı bir katman.
        // Üç katman: rayın hep duran cam zemini, üzerine belirip kaybolan
        // panel gövdesi, en üstte ikonlar. Pencere hiç boyut
        // değiştirmediği ve gövde de genişlemediği için kımıldayan hiçbir
        // şey yok — hareketin tamamı sönümlenme.
        ZStack(alignment: shellAlignment) {
          railSurface

          if controller.visualState == .expanded {
            panelSurface
              .transition(.opacity)
          }

          rail
        }
        .animation(panelFadeAnimation, value: controller.visualState)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: shellAlignment)
        }
      } else {
        LiquidBubbleView()
      }
    }
    // Yalnızca sliver → rail geri dönüşü için hover kullanılıyor.
    // İçerik açma/kapama tamamen tıklamayla — hover asla panel açmaz.
    .onHover { inside in
      if inside { controller.reveal() }
    }
    // Panel her zaman koyu — arka plan sabit siyah olduğu için tema
    // ayarından bağımsız, metin/ikon kontrastı hep doğru olsun.
    .preferredColorScheme(.dark)
    .font(.app(.body))
  }

  /// Gövdenin belirip kaybolma süresi. Açılış biraz daha uzun: boş bir
  /// yüzeyin dolması, dolu bir yüzeyin boşalmasından daha yavaş okunur.
  private var panelFadeAnimation: Animation? {
    if reduceMotion { return .easeOut(duration: 0.10) }
    return controller.visualState == .expanded
      ? .easeOut(duration: EdgeTokens.panelExpandDuration * 0.7)
      : .easeOut(duration: EdgeTokens.panelCollapseDuration * 0.7)
  }

  /// Rayın altındaki cam. Her zaman orada: panel kapanınca ikonlar
  /// zeminsiz kalmamalı.
  ///
  /// Köşe yalnızca panel kapalıyken yuvarlak. Ayarlardaki "köşe yarıçapı"
  /// kapalı hâlde gördüğünüz tek yüzey bu olduğu için buraya da uygulanmak
  /// zorunda. Panel açıkken yuvarlaklık gövdenin kendi yüzeyine geçiyor;
  /// ray da orada kare kalıyor, aksi halde iki yüzeyin birleştiği yerde
  /// içeri doğru bir çentik açılıyordu.
  private var railSurface: some View {
    Color.clear
      .frame(width: CGFloat(railWidth))
      // Pencere ray kapalıyken de açık panel boyunda duruyor; cam yüzey
      // pencereyi değil rayı izlemeli, yoksa ikonların altında boş siyah
      // bir alan kalıyordu. Açıkken ray gövdeyle birlikte boyu dolduruyor.
      .frame(
        height: controller.visualState == .expanded ? nil : PanelSettings.railHeight + CGFloat(settingsTick * 0)
      )
      .frame(maxHeight: controller.visualState == .expanded ? .infinity : nil)
      .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
        settingsTick += 1
      }
      .adaptiveGlassShell(
        edge: controller.edge,
        cornerRadius: controller.visualState == .expanded ? 0 : CGFloat(cornerRadius)
      )
  }

  /// Panel gövdesi ve kendi cam yüzeyi. Rayın yanında duruyor, onun
  /// altına girmiyor; köşeleri yalnızca ekranın içine bakan tarafta.
  private var panelSurface: some View {
    panelContentHost
      .frame(maxHeight: .infinity, alignment: .top)
      .adaptiveGlassShell(edge: controller.edge, cornerRadius: CGFloat(cornerRadius))
      .padding(controller.edge == .trailing ? .trailing : .leading, CGFloat(railWidth))
  }

  private var horizontalRailSurface: some View {
    Color.clear
      .frame(width: PanelSettings.railHeight, height: CGFloat(railWidth))
      .background(horizontalMaterial)
      .offset(x: controller.visualState == .sliver ? 0 : controller.horizontalRailOffset)
  }

  /// Ray ve içerik aynı kabuğu paylaşır; iki cam yüzeyin birleştiği yerde
  /// oluşan dar gövde/geniş başlık silueti ve saydamlık farkı kaybolur.
  private var horizontalPanelSurface: some View {
    VStack(spacing: 0) {
      if controller.edge == .top { horizontalToolbarSpace }
      panelContentHost
      if controller.edge == .bottom { horizontalToolbarSpace }
    }
    .frame(width: controller.horizontalContentSize.width)
    .background(horizontalMaterial)
    .clipShape(horizontalShape)
    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
      controller.horizontalSurfaceHeight = height
    }
  }

  private var horizontalToolbarSpace: some View {
    Color.white.opacity(0.025)
      .frame(height: CGFloat(railWidth))
      .overlay(alignment: controller.edge == .top ? .bottom : .top) {
        Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.5)
          .padding(.horizontal, 12)
      }
  }

  private var horizontalShape: UnevenRoundedRectangle {
    let radius = max(CGFloat(cornerRadius), 16)
    return UnevenRoundedRectangle(
      topLeadingRadius: controller.edge == .top ? 6 : radius,
      bottomLeadingRadius: controller.edge == .top ? radius : 6,
      bottomTrailingRadius: controller.edge == .top ? radius : 6,
      topTrailingRadius: controller.edge == .top ? 6 : radius
    )
  }

  private var horizontalMaterial: some View {
    horizontalShape
      .fill(Color(red: 0.075, green: 0.08, blue: 0.10).opacity(reduceTransparency ? 1 : 0.9))
      .background(.regularMaterial, in: horizontalShape)
      .overlay {
        horizontalShape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
      }
  }

  private var horizontalRail: some View {
    EdgeRailView()
      .id("edge-rail-horizontal")
      .frame(width: PanelSettings.railHeight, height: CGFloat(railWidth))
      .offset(x: controller.visualState == .sliver ? 0 : controller.horizontalRailOffset)
      .zIndex(2)
      .animation(nil, value: controller.visualState)
      .compositingGroup()
  }

  private var shellAlignment: Alignment {
    controller.edge == .leading ? .topLeading : .topTrailing
  }

  private var panelLayout: some View {
    HStack(alignment: .top, spacing: 0) {
      if controller.edge == .leading {
        railPlaceholder
        if controller.visualState == .expanded {
          panelContentHost.transition(contentTransition)
        }
      } else {
        if controller.visualState == .expanded {
          panelContentHost.transition(contentTransition)
        }
        railPlaceholder
      }
    }
  }

  private var railPlaceholder: some View {
    Color.clear
      .frame(width: CGFloat(railWidth))
      .allowsHitTesting(false)
  }

  private var rail: some View {
    EdgeRailView()
      .id("edge-rail")
      .frame(width: CGFloat(railWidth), alignment: .center)
      // İçerik değişirken/scroll olurken panel katmanı rayın hit-test
      // alanının önüne geçmesin. Ray her zaman üstte ve etkileşimli.
      .zIndex(2)
      // Panel açılıp kapanırken ray sabit kalır; ikon görünürlük
      // ayarlarının kendi yerel animasyonu ise çalışmaya devam eder.
      .animation(nil, value: controller.visualState)
      // Ray tek bir katman olarak birleştiriliyor: pencere boyutu her
      // karede değişirken alt görünümlerin tek tek yeniden kompozisyonu
      // ikonlarda titremeye yol açıyordu.
      .compositingGroup()
  }

  @ViewBuilder
  private var panelContent: some View {
    switch controller.content {
    case .tasks:
      PanelTaskListView(showCompleted: false)
    case .completed:
      PanelTaskListView(showCompleted: true)
    case .folders:
      PanelShelfView()
    case .memory:
      PanelMemoryView()
    case .clipboard:
      PanelClipboardView()
        .edgePanelContentFrame()
    case .network:
      PanelSystemStatView(metric: .network)
    case .battery:
      PanelSystemStatView(metric: .battery)
    case .disk:
      PanelSystemStatView(metric: .disk)
    case .processor:
      PanelSystemStatView(metric: .processor)
    case .keyboardClean:
      ScrollView {
        PanelKeyboardCleanView()
          .padding(.horizontal, 16)
          .padding(.vertical, 14)
      }
      .edgePanelContentFrame()
    case .wallet:
      WalletPanelView()
    case .torrent:
      PanelTorrentView()
    case .volume:
      ScrollView {
        PanelVolumeMixerView()
          .padding(.horizontal, 16)
          .padding(.vertical, 14)
      }
      .edgePanelContentFrame()
    }
  }

  /// Panel açıkken ikonlar arası geçişi barındıran kalıcı slot. `.tasks`
  /// ve `.completed` aynı `PanelTaskListView` tipini paylaştığı için
  /// `.id(controller.content)` olmadan SwiftUI bunu yeni bir sayfa değil,
  /// var olan görünümün özellik güncellemesi sayar — geçiş hiç tetiklenmez.
  private var panelContentHost: some View {
    ZStack(alignment: .topLeading) {
      panelContent
        .id(controller.content)
        .transition(contentSwapTransition)
    }
    // Genişlik sabit: pencere hep açık boyutunda durduğu için `infinity`
    // kapalı hâlde bile bütün alanı kaplardı. Sabit genişlik ayrıca
    // açılırken metinlerin yeniden satırlanmasını da önlüyor.
    .frame(width: controller.edge.isHorizontal ? controller.horizontalContentSize.width : PanelSettings.panelWidth, alignment: .topLeading)
    .frame(maxHeight: controller.edge.isHorizontal ? nil : .infinity, alignment: .topLeading)
    .environment(\.horizontalPanelSize, controller.edge.isHorizontal ? controller.horizontalContentSize : nil)
    .clipped()
    .animation(contentSwapAnimation, value: controller.content)
  }
}

extension EnvironmentValues {
  @Entry var horizontalPanelSize: CGSize? = nil
}

/// İçerikler kenar panelinin yönüne göre aynı ölçü kaynağını kullanır.
private struct EdgePanelContentFrame: ViewModifier {
  @Environment(\.horizontalPanelSize) private var horizontalSize
  var compactHeight: CGFloat?

  func body(content: Content) -> some View {
    content.frame(
      width: horizontalSize?.width ?? PanelSettings.panelWidth,
      height: horizontalSize.map { min(compactHeight ?? $0.height, $0.height) }
        ?? PanelSettings.effectivePanelHeight,
      alignment: .top
    )
  }
}

extension View {
  func edgePanelContentFrame(compactHeight: CGFloat? = nil) -> some View {
    modifier(EdgePanelContentFrame(compactHeight: compactHeight))
  }
}
