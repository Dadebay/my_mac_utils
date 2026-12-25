import SwiftUI
import GlassDoKit

/// Kenar panelindeki RAM görünümü. Ana penceredeki sistem monitörüyle aynı
/// veriyi kullanır fakat 329 pt panel için daha sıkı bir bilgi hiyerarşisi
/// uygular.
struct PanelMemoryView: View {
    /// Menü çubuğu penceresinde `true`: kaydırma, kenar boşluğu ve boyut orada.
    var isEmbedded = false

    private let controller = SystemMonitorController.shared
    @State private var confirmingQuit: pid_t?
    /// Göstergede seçili dilim: alttaki liste bunu gösteriyor. Varsayılan
    /// "Uygulamalar" — panelin asıl sorusu genelde "hangi uygulama yiyor".
    @State private var selection: PanelMemorySegment.Kind = .apps
    @State private var confirmResetTask: _Concurrency.Task<Void, Never>?
    /// Liste satırlarının alttan akarak belirmesi. Panel açıldığında (ve
    /// dilim değiştiğinde) sıfırlanıp yeniden oynatılıyor.
    @State private var isListRevealed = false
    @State private var revealTask: _Concurrency.Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let confirmWindow: Duration = .seconds(3)

    private static let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    private static func text(_ bytes: UInt64) -> String {
        formatter.string(fromByteCount: Int64(bytes))
    }

    private var segments: [PanelMemorySegment] {
        let memory = controller.memory
        return [
            PanelMemorySegment(id: .apps, label: L10n.memoryAppsLabel,
                               bytes: controller.appsTotal, color: MemoryPalette.apps),
            PanelMemorySegment(id: .system, label: L10n.memorySystemLabel,
                               bytes: controller.systemTotal, color: MemoryPalette.system),
            PanelMemorySegment(id: .cached, label: L10n.memoryCachedLabel,
                               bytes: memory.cached, color: MemoryPalette.cached),
            PanelMemorySegment(id: .free, label: L10n.memoryFreeLabel,
                               bytes: memory.free, color: MemoryPalette.free),
        ]
    }

    private var dataAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1.0)
    }

    var body: some View {
        Group {
            if isEmbedded {
                cards
            } else {
                ScrollView {
                    cards
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                }
                .edgePanelContentFrame()
            }
        }
        .task { controller.start() }
        .onDisappear {
            controller.stop()
            confirmResetTask?.cancel()
            revealTask?.cancel()
        }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelHeader(
                symbol: "memorychip",
                title: L10n.systemMonitorTitle,
                subtitle: L10n.systemMonitorSubtitle(controller.apps.count),
                tint: MemoryPalette.apps
            )
            .padding(.bottom, 2)

            usageCard

            HStack(spacing: 10) {
                ForEach(segments.filter { $0.id == .apps || $0.id == .system }) { segment in
                    segmentCard(segment)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            listCard
        }
    }

    /// Ana penceredeki bellek sayfasıyla aynı düzen: kullanılan miktar,
    /// neye gittiği ve geriye ne kaldığı.
    private var usageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                valueText(controller.memory.used, size: 24)
                Text("/ \(Self.text(controller.memory.total))")
                    .font(.app(.body, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(SystemFormat.percent(controller.memory.usedFraction, decimals: 0))
                    .font(.app(.body, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }

            breakdownBar

            HStack(alignment: .top, spacing: 8) {
                ForEach(segments.filter { $0.id == .cached || $0.id == .free }) { segment in
                    figure(segment.label, segment.bytes, color: segment.color)
                }
                if controller.memory.swapTotal > 0 {
                    figure(L10n.memorySwapLabel, controller.memory.swapUsed)
                }
            }
        }
        .animation(dataAnimation, value: controller.memory)
        .panelCard()
    }

    /// Takasın rengi yok: diskte duruyor, çubuğun bir dilimi değil.
    private func figure(_ label: String, _ bytes: UInt64, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if let color {
                    Circle().fill(color).frame(width: 6, height: 6)
                }
                Text(label)
                    .font(.app(.micro, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            valueText(bytes, size: 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func valueText(_ bytes: UInt64, size: CGFloat) -> some View {
        Text(Self.text(bytes))
            .font(.app(size: size, weight: .semibold))
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var breakdownBar: some View {
        let total = max(Double(controller.memory.total), 1)
        let used = segments.filter { $0.id != .free }

        return GeometryReader { geo in
            let spacing: CGFloat = 2
            let gaps = spacing * CGFloat(max(used.count - 1, 0))
            let available = max(geo.size.width - gaps, 0)

            ZStack(alignment: .leading) {
                Capsule().fill(MemoryPalette.free)

                HStack(spacing: spacing) {
                    ForEach(used) { segment in
                        let fraction = Double(segment.bytes) / total
                        Capsule()
                            .fill(segment.color)
                            .frame(width: fraction > 0.002 ? max(available * fraction, 4) : 0)
                    }
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    /// Süreç listesi olan iki dilim kart ve listeyi seçiyor; önbellek ile
    /// boş belleğin gösterilecek listesi yok, onlar üstteki kartta sayı.
    private func segmentCard(_ segment: PanelMemorySegment) -> some View {
        let isSelected = segment.id == selection
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)

        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                selection = segment.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: segment.id == .apps ? "square.grid.2x2.fill" : "gearshape.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(segment.color)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(segment.color.opacity(0.14)))
                    Text(segment.label)
                        .font(.app(.body, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                valueText(segment.bytes, size: 19)
            }
            .animation(dataAnimation, value: controller.memory)
            .panelCard()
            .overlay {
                shape.strokeBorder(isSelected ? segment.color.opacity(0.55) : .clear, lineWidth: 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Seçili dilimin süreçleri. Panelde liste kısa: en çok yiyen on tanesi
    /// zaten kararı verdiriyor.
    private var visibleProcesses: [RunningAppUsage] {
        let source = selection == .system ? controller.systemProcesses : controller.apps
        return Array(source.prefix(10))
    }

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selection == .system ? L10n.systemProcessesLabel : L10n.runningAppsLabel)
                .font(.app(.bodyLarge, weight: .semibold))

            // Sonlandırma denemesinin sonucu: izin yoksa ya da süreç
            // yeniden doğduysa burada yazıyor.
            if let message = controller.actionMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(SystemPalette.warning)

                    Text(message)
                        .font(.app(.micro))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    Button {
                        controller.dismissActionMessage()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)
                .background {
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .fill(SystemPalette.warning.opacity(0.12))
                }
            }

            if visibleProcesses.isEmpty {
                emptyState
            } else {
                appList
            }
        }
        .panelCard()
    }

    /// Liste en çok on satır: `LazyVStack` yerine düz `VStack`, çünkü
    /// tembel yığın ekrana girmemiş satırı hiç kurmuyor — sırayla beliren
    /// bir listede kurulmamış satırın animasyonu da olmuyordu.
    private var appList: some View {
        VStack(spacing: 4) {
            ForEach(Array(visibleProcesses.enumerated()), id: \.element.id) { index, app in
                PanelAppUsageRow(
                    app: app,
                    fraction: fraction(of: app),
                    valueText: Self.text(app.memoryBytes),
                    tint: selection == .system ? MemoryPalette.system : MemoryPalette.apps,
                    isConfirmingQuit: confirmingQuit == app.id,
                    onBeginQuit: { beginConfirming(app) },
                    onConfirmQuit: { confirmQuit(app) }
                )
                .disabled(!app.isTerminable || controller.quittingPID == app.id)
                .modifier(RowReveal(
                    index: index,
                    isRevealed: isListRevealed,
                    reduceMotion: reduceMotion
                ))
                // Ölçüm yenilenince listeye giren/çıkan satır da
                // aynı yönden geliyor: sıralama değişimi yerinde
                // kayarak, yeni satır alttan.
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 12)),
                    removal: .opacity
                ))
            }
        }
        .animation(
            reduceMotion ? nil : Motion.dataUpdate,
            value: visibleProcesses.map(\.id)
        )
        .onAppear(perform: replayReveal)
        .onChange(of: selection) { _, _ in replayReveal() }
    }

    /// Satırları baştan, sırayla belirtir.
    ///
    /// `false → true` aynı karede yapılırsa SwiftUI ikisini tek
    /// güncellemede birleştiriyor ve satırlar hiç hareket etmeden
    /// görünüyor; bir kare beklenince hareket gerçekten oynuyor.
    private func replayReveal() {
        revealTask?.cancel()
        isListRevealed = false
        revealTask = _Concurrency.Task { @MainActor in
            try? await _Concurrency.Task.sleep(for: .milliseconds(16))
            guard !_Concurrency.Task.isCancelled else { return }
            isListRevealed = true
        }
    }

    /// Satırdaki oran çubuğu **gösterilen** listenin tepesine göre
    /// ölçekleniyor; uygulama listesinin tepesine göre olsaydı sistem
    /// süreçleri hep silik görünürdü.
    private func fraction(of app: RunningAppUsage) -> Double {
        let largest = visibleProcesses.first?.memoryBytes ?? 0
        guard largest > 0 else { return 0 }
        return Double(app.memoryBytes) / Double(largest)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "memorychip")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text(L10n.systemMonitorEmpty)
                .font(.app(.bodyLarge))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
    }

    private func beginConfirming(_ app: RunningAppUsage) {
        confirmResetTask?.cancel()
        withAnimation(Motion.toggle) { confirmingQuit = app.id }
        confirmResetTask = _Concurrency.Task { @MainActor in
            try? await _Concurrency.Task.sleep(for: Self.confirmWindow)
            guard !_Concurrency.Task.isCancelled else { return }
            withAnimation(Motion.toggle) { confirmingQuit = nil }
        }
    }

    private func confirmQuit(_ app: RunningAppUsage) {
        confirmResetTask?.cancel()
        confirmingQuit = nil
        controller.quit(app)
    }
}

/// Satırı alttan yukarı, sırasına göre gecikmeli olarak getirir.
///
/// Liste tek blok hâlinde beliriyordu: veri geldiği anda on satır aynı
/// karede ekrana basılıyor, panelin kendi açılma hareketiyle çakışıp
/// "yapışmış" görünüyordu. Sıra numarasına bağlı küçük bir gecikme,
/// aynı veriyi akan bir hareket hâline getiriyor.
private struct RowReveal: ViewModifier {
    let index: Int
    let isRevealed: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isRevealed ? 1 : 0)
            .offset(y: isRevealed ? 0 : 16)
            .animation(animation, value: isRevealed)
    }

    /// Yalnızca geliş animasyonlu. Sıfırlama (dilim değişince, panel
    /// yeniden açılınca) anında olmalı: geri dönüşü de canlandırmak,
    /// iki listenin ortasında satırların aşağı sarkıp geri gelmesi gibi
    /// görünüyordu.
    private var animation: Animation? {
        guard isRevealed, !reduceMotion else { return nil }
        return Motion.listReveal.delay(Double(index) * Motion.listRevealStagger)
    }
}

private struct PanelMemorySegment: Identifiable {
    enum Kind { case apps, system, cached, free }

    let id: Kind
    let label: String
    let bytes: UInt64
    let color: Color
}

private struct PanelAppUsageRow: View {
    let app: RunningAppUsage
    let fraction: Double
    let valueText: String
    let tint: Color
    let isConfirmingQuit: Bool
    let onBeginQuit: () -> Void
    let onConfirmQuit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 9) {
            appIcon

            Text(app.name)
                .font(.app(.bodyLarge, weight: .medium))
                .lineLimit(1)

            Spacer(minLength: 6)

            if isConfirmingQuit {
                confirmButton
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                Text(valueText)
                    .font(.app(.body, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(reduceMotion ? .identity : .numericText())

                quitButton
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 35)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }

    @ViewBuilder
    private var appIcon: some View {
        if let image = app.icon {
            Image(nsImage: image)
                .resizable()
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                .fill(Color.secondary.opacity(0.15))
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
        }
    }

    private var quitButton: some View {
        Button(action: onBeginQuit) {
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(isHovering ? Color.red : Color.secondary)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.white.opacity(isHovering ? 0.10 : 0.06)))
        }
        .buttonStyle(.plain)
        .opacity(isHovering ? 1 : 0.55)
        .help(app.isTerminable ? L10n.quitAppHelp(app.name) : L10n.processQuitDenied(app.name))
        .accessibilityLabel(L10n.quitAppHelp(app.name))
    }

    private var confirmButton: some View {
        Button(action: onConfirmQuit) {
            Text(L10n.quit)
                .font(.app(.caption, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.red))
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(L10n.quitAppHelp(app.name))
    }

    private var rowBackground: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                    .fill(Color.white.opacity(isHovering ? 0.075 : 0.025))

                Capsule()
                    .fill(tint.opacity(isHovering ? 0.75 : 0.45))
                    .frame(width: max((geo.size.width - 14) * fraction, 2), height: 2)
                    .padding(.horizontal, 7)
                    .padding(.bottom, 1)
            }
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1.0),
            value: fraction
        )
    }
}
