import SwiftUI
import GlassDoKit

struct SystemMonitorView: View {
    private let controller = SystemMonitorController.shared
    @State private var pendingQuit: RunningAppUsage?
    /// Seçili kart: aşağıdaki liste bunu gösteriyor.
    /// Varsayılan "Uygulamalar" — sayfanın asıl sorusu genelde "hangi
    /// uygulama yiyor".
    @State private var selection: MemorySegment.Kind = .apps
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    private static func text(_ bytes: UInt64) -> String {
        formatter.string(fromByteCount: Int64(bytes))
    }

    /// Çubuk ve gösterge tek bir kaynaktan besleniyor — renk ile değerin
    /// birbirinden ayrı düşmesi mümkün olmasın.
    private var segments: [MemorySegment] {
        let memory = controller.memory
        return [
            MemorySegment(id: .apps, label: L10n.memoryAppsLabel,
                          bytes: controller.appsTotal, color: MemoryPalette.apps),
            MemorySegment(id: .system, label: L10n.memorySystemLabel,
                          bytes: controller.systemTotal, color: MemoryPalette.system),
            MemorySegment(id: .cached, label: L10n.memoryCachedLabel,
                          bytes: memory.cached, color: MemoryPalette.cached),
            MemorySegment(id: .free, label: L10n.memoryFreeLabel,
                          bytes: memory.free, color: MemoryPalette.free),
        ]
    }

    private var barAnimation: Animation? {
        // HIG varsayılanı: kritik sönümlü, taşmasız — 2 saniyede bir gelen
        // veri güncellemesi dikkat çekmeden yerine otursun.
        reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1.0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.systemMonitorTitle)
                        .font(.app(size: 24, weight: .semibold))
                    Text(L10n.systemMonitorSubtitle(controller.apps.count))
                        .font(.app(.bodyLarge))
                        .foregroundStyle(.secondary)
                }

                usageCard

                HStack(spacing: 16) {
                    ForEach(segments.filter { $0.id == .apps || $0.id == .system }) { segment in
                        segmentCard(segment)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                listCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(L10n.systemMonitorTitle)
        .navigationSubtitle(L10n.systemMonitorSubtitle(controller.apps.count))
        .task { controller.start() }
        .onDisappear { controller.stop() }
        .confirmationDialog(
            pendingQuit.map { L10n.quitAppConfirmTitle($0.name) } ?? "",
            isPresented: Binding(
                get: { pendingQuit != nil },
                set: { isPresented in if !isPresented { pendingQuit = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pendingQuit {
                Button(L10n.quit, role: .destructive) {
                    controller.quit(pendingQuit)
                    self.pendingQuit = nil
                }
                Button(L10n.cancel, role: .cancel) {
                    self.pendingQuit = nil
                }
            }
        }
    }

    // MARK: - Özet

    /// Sayfanın tek baskın bilgisi: ne kadar bellek kullanılıyor. Altındaki
    /// çubuk neye gittiğini, en alttaki satır geriye ne kaldığını söylüyor.
    private var usageCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            headline
            breakdownBar
            HStack(alignment: .top, spacing: 16) {
                ForEach(segments.filter { $0.id == .cached || $0.id == .free }) { segment in
                    figure(segment.label, segment.bytes, color: segment.color)
                }
                if controller.memory.swapTotal > 0 {
                    figure(L10n.memorySwapLabel, controller.memory.swapUsed)
                }
            }
        }
        .animation(barAnimation, value: controller.memory)
        .dashboardCard()
    }

    /// Renk yalnızca çubukta karşılığı olan değerlerde: takas diskte
    /// duruyor, RAM çubuğunun bir dilimi değil.
    private func figure(_ label: String, _ bytes: UInt64, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let color {
                    Circle().fill(color).frame(width: 7, height: 7)
                }
                Text(label)
                    .font(.app(.caption, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            valueText(bytes, size: 16)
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

    private var headline: some View {
        let memory = controller.memory
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.memoryUsedLabel)
                    .font(.app(.caption, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(Self.text(memory.used))
                        // Büyük metin: negatif tracking ile harfler
                        // dağılmadan tek bir sayı gibi okunur.
                        .font(.app(size: 30, weight: .semibold))
                        .monospacedDigit()
                        .tracking(-0.6)
                        .contentTransition(reduceMotion ? .identity : .numericText())

                    Text("/ \(Self.text(memory.total))")
                        .font(.app(.headline, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 12)

            Text(percentText)
                .font(.app(.headline, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            L10n.memoryBreakdownDescription(Self.text(memory.used), Self.text(memory.total))
        )
    }

    private var percentText: String {
        SystemFormat.percent(controller.memory.usedFraction, decimals: 0)
    }

    /// Segmentler soldan sağa yığılıyor; kalan boşluk doğrudan "boş"
    /// rayının kendisi — yuvarlama farkı diye çubuğun ucunda hiç boşluk
    /// kalmasın diye.
    private var breakdownBar: some View {
        let total = max(Double(controller.memory.total), 1)
        let used = segments.filter { $0.id != .free }

        return GeometryReader { geo in
            let spacing: CGFloat = 2
            let available = max(geo.size.width - spacing * CGFloat(used.count), 0)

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
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    /// Süreç listesi olan iki dilim kart olarak duruyor ve listeyi
    /// seçiyor. Önbellek ile boş bellek çekirdeğin muhasebesi: onlara
    /// basınca gösterilecek bir liste yok, o yüzden üstteki kartta sayılar.
    private func segmentCard(_ segment: MemorySegment) -> some View {
        let isSelected = segment.id == selection
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)

        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                selection = segment.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: segment.id == .apps ? "square.grid.2x2.fill" : "gearshape.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(segment.color)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(segment.color.opacity(0.14)))
                    Text(segment.label)
                        .font(.app(.bodyLarge, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(SystemFormat.percent(
                        Double(segment.bytes) / Double(max(controller.memory.total, 1)),
                        decimals: 0
                    ))
                    .font(.app(.caption, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                valueText(segment.bytes, size: 26)
            }
            .animation(barAnimation, value: controller.memory)
            .dashboardCard()
            .overlay {
                shape.strokeBorder(isSelected ? segment.color.opacity(0.55) : .clear, lineWidth: 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Süreç listesi

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(selection == .system ? L10n.systemProcessesLabel : L10n.runningAppsLabel)
                .font(.app(.bodyLarge, weight: .semibold))

            if let message = controller.actionMessage {
                Text(message)
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if visibleProcesses.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .dashboardCard()
    }

    /// Seçili dilimin süreçleri, en çok yiyen on tanesi. Daha uzun bir
    /// liste bu sayfada karar vermeye yardım etmiyor: kullanıcı en ağır
    /// birkaçına bakıp kapatıyor.
    private var visibleProcesses: [RunningAppUsage] {
        let source = selection == .system ? controller.systemProcesses : controller.apps
        return Array(source.prefix(10))
    }

    private var list: some View {
        VStack(spacing: 4) {
            ForEach(visibleProcesses) { app in
                AppUsageRow(
                    app: app,
                    fraction: fraction(of: app),
                    valueText: Self.text(app.memoryBytes),
                    tint: selection == .system ? MemoryPalette.system : MemoryPalette.apps,
                    onQuit: { pendingQuit = app }
                )
                .disabled(!app.isTerminable || controller.quittingPID == app.id)
            }
        }
    }

    /// Satırdaki oran çubuğu, **gösterilen** listenin en büyük değerine
    /// göre ölçekleniyor — toplam RAM'e göre olsaydı bütün satırlar görünmez
    /// incelikte kalırdı, uygulama listesinin tepesine göre olsaydı sistem
    /// süreçleri hep silik görünürdü.
    private func fraction(of app: RunningAppUsage) -> Double {
        let largest = visibleProcesses.first?.memoryBytes ?? 0
        guard largest > 0 else { return 0 }
        return Double(app.memoryBytes) / Double(largest)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "memorychip")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.tertiary)
            Text(L10n.systemMonitorEmpty)
                .font(.app(.headline))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 140)
    }
}

/// Bellek dağılım çubuğunun ve göstergesinin tek bir satırı.
private struct MemorySegment: Identifiable {
    enum Kind { case apps, system, cached, free }

    let id: Kind
    let label: String
    let bytes: UInt64
    let color: Color
}

/// Listedeki tek uygulama. Arkasındaki dolgu, uygulamanın listedeki en
/// büyük tüketiciye oranını gösteriyor — göz, sayıları okumadan da kimin
/// ağır olduğunu görebilsin diye.
private struct AppUsageRow: View {
    let app: RunningAppUsage
    let fraction: Double
    let valueText: String
    /// Seçili kartın rengi: liste hangi dilime ait, renkten de okunuyor.
    let tint: Color
    let onQuit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            icon

            Text(app.name)
                .font(.app(.headline))
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(valueText)
                .font(.app(.bodyLarge, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .contentTransition(reduceMotion ? .identity : .numericText())

            quitButton
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        if let image = app.icon {
            Image(nsImage: image)
                .resizable()
                .frame(width: 26, height: 26)
        } else {
            RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                .fill(Color.secondary.opacity(0.15))
                .frame(width: 26, height: 26)
        }
    }

    /// Yıkıcı eylem: her zaman görünür (yalnızca hover'da beliren bir düğme
    /// klavye ve dokunmatik için keşfedilemez olurdu) ama sessiz — dikkat
    /// çekmesi ancak üzerine gelindiğinde, kırmızıya dönerek.
    private var quitButton: some View {
        Button(action: onQuit) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(isHovering ? Color.red : Color.secondary.opacity(0.55))
        }
        .buttonStyle(.plain)
        .help(L10n.quitAppHelp(app.name))
        .accessibilityLabel(L10n.quitAppHelp(app.name))
    }

    private var rowBackground: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                    .fill(Color.primary.opacity(isHovering ? 0.07 : 0.035))

                RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                tint.opacity(0.28),
                                tint.opacity(0.10),
                            ],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .frame(width: max(geo.size.width * fraction, 0))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1.0), value: fraction)
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}
