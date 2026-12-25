import SwiftUI
import GlassDoKit

// MARK: - Ortak ölçüler

/// Ayarlar penceresinin ölçü sistemi.
///
/// Aynı sayı üç ayrı dosyada elle tekrarlandığında zamanla ayrışıyor:
/// kenar çubuğu bir hizada, sağdaki içerik başka bir hizada başlıyor.
/// Buradaki her değer bir kere tanımlanıp her iki sütunda da okunuyor.
enum SettingsMetrics {
    /// Kenar boşlukları ölçer sayfalarıyla (`SystemMetricPage`) aynı:
    /// sayfa değişince başlık ve kartlar yerinden oynamasın.
    static let contentTopInset: CGFloat = 16
    static let contentHorizontalInset: CGFloat = 24
    static let contentBottomInset: CGFloat = 24

    /// Kartlar arası boşluk — panodaki satırlarla aynı.
    static let sectionSpacing: CGFloat = 16
}

// MARK: - Kart

/// Ayar kartı — işlemci panosundaki kartlarla aynı dil.
///
/// Eskiden başlık kartın dışında, üstünde küçük gri büyük harflerle
/// duruyordu ve kutunun kendisi düz, gölgesiz bir yüzeydi: Sistem
/// Ayarları'nın görünümü. Pano ise başlığı kartın içine, kalın ve okunur
/// bir satır olarak koyuyor, kartı da cam yüzeyle (`dashboardCard`)
/// çiziyor. İki sayfa aynı pencerede yan yana duruyor; biri gösterge
/// panosu, öteki form gibi görünüyordu.
struct SettingsCard<Content: View>: View {
    var title: String? = nil
    var subtitle: String? = nil
    /// Başlığın solundaki renkli daire — ölçer kartlarıyla aynı işaret.
    var symbol: String? = nil
    var tint: Color = .appAccent
    var trailing: AnyView? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || trailing != nil {
                HStack(alignment: symbol == nil ? .firstTextBaseline : .top, spacing: 8) {
                    if let title {
                        VStack(alignment: .leading, spacing: symbol == nil ? 2 : 8) {
                            HStack(spacing: 8) {
                                if let symbol {
                                    Image(systemName: symbol)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(tint)
                                        .frame(width: 24, height: 24)
                                        .background(Circle().fill(tint.opacity(0.14)))
                                        .accessibilityHidden(true)
                                }
                                Text(title)
                                    .font(.app(.titleLarge, weight: .semibold))
                            }
                            if let subtitle {
                                Text(subtitle)
                                    .font(.app(.body))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    trailing
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                content
            }
        }
        .dashboardCard()
    }
}

/// İki sütunlu sayfa düzeni — işlemci panosuyla aynı kural.
///
/// Genişlik 720 pt'yi geçiyorsa kartlar iki sütunda, geçmiyorsa alt alta.
/// Eşik panoyla aynı: iki sütunu korumak için kartları ezmek, tek sütunda
/// ferah durmaktan kötü.
///
/// `alignsHeights` açıkken iki sütunun dipleri hizalanıyor, kısa sütunun
/// kartları uzuyor — panodaki satırlar gibi. Sütunlardan biri
/// ötekinin birkaç katı uzunsa (ör. kısa bir önizleme ile on dört
/// satırlık bir liste) kapatılıyor; yoksa kısa kart boş bir kutuya döner.
struct SettingsColumns<Leading: View, Trailing: View>: View {
    var alignsHeights = true
    let leading: Leading
    let trailing: Trailing

    init(
        alignsHeights: Bool = true,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.alignsHeights = alignsHeights
        self.leading = leading()
        self.trailing = trailing()
    }

    /// İki sütunun açıldığı genişlik — panoyla aynı eşik.
    private static var twoColumnMinWidth: CGFloat { 720 }

    /// Sayfanın gerçekte aldığı genişlik.
    ///
    /// İlk sürüm kararı `ViewThatFits`'e bırakıyordu ve iki sütun hiç
    /// açılmadı: `ViewThatFits` bir düzenin sığıp sığmadığını ideal
    /// boyutuyla ölçüyor, bir paragrafın ideal genişliği ise tek satıra
    /// yayılmış hâli. Açıklama metni olan her kart (eşik açıklaması,
    /// sıfırlama notu) bin puntoyu aşan bir istek bildiriyordu; iki sütun
    /// hiçbir pencerede "sığmıyor", sayfa hep alt alta kalıyordu. Panoda
    /// aynı sorun yok çünkü kartlarında uzun paragraf yok. Burada karar
    /// ölçülen genişlikten veriliyor.
    @State private var availableWidth: CGFloat = 0

    var body: some View {
        Group {
            if availableWidth >= Self.twoColumnMinWidth {
                columns
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    leading
                    trailing
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            availableWidth = width
        }
    }

    @ViewBuilder
    private var columns: some View {
        let row = HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) { leading }
                .frame(maxWidth: .infinity, maxHeight: alignsHeights ? .infinity : nil, alignment: .top)
            VStack(alignment: .leading, spacing: 16) { trailing }
                .frame(maxWidth: .infinity, maxHeight: alignsHeights ? .infinity : nil, alignment: .top)
        }
        if alignsHeights {
            row.fixedSize(horizontal: false, vertical: true)
        } else {
            row
        }
    }
}

/// Uzun bir sayfayı bölümlere ayıran başlık.
struct SettingsGroupTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.app(size: 17, weight: .semibold))
            .padding(.top, 14)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SettingsRowDivider: View {
    var body: some View {
        Divider()
            .overlay(Color.primary.opacity(0.09))
            .padding(.vertical, 2)
    }
}

// MARK: - Değerli slider

struct ValueSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Ekranda gösterilecek biçim — "52 pt", "%110" gibi.
    let format: (Double) -> String
    var step: Double = 1

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(label)
                    .font(.app(.headline))
                Spacer(minLength: 12)
                Text(format(value))
                    .font(.app(.bodyLarge, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background {
                        Capsule().fill(Color.primary.opacity(0.08))
                    }
            }

            HStack(spacing: 10) {
                stepButton(systemName: "minus", delta: -step)
                Slider(value: $value, in: range)
                    .controlSize(.small)
                stepButton(systemName: "plus", delta: step)
            }
        }
        .padding(.vertical, 8)
    }

    private func stepButton(systemName: String, delta: Double) -> some View {
        Button {
            value = min(max(value + delta, range.lowerBound), range.upperBound)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.primary.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Düz toggle

struct SettingsToggleRow: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.app(.headline))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Toggle(label, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.vertical, 9)
    }
}

// MARK: - İkon önizlemeli toggle

struct IconToggleRow: View {
    let systemName: String
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 11) {
            RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                .fill(Color.black.opacity(0.5))
                .frame(width: 28, height: 28)
                .overlay {
                    Image(systemName: systemName)
                        .font(.system(size: 14))
                        .foregroundStyle(isOn ? .white : .white.opacity(0.3))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                        .strokeBorder(Color.white.opacity(isOn ? 0.14 : 0.06), lineWidth: 1)
                }

            Text(label)
                .font(.app(.headline))
                .foregroundStyle(isOn ? .primary : .secondary)

            Spacer(minLength: 8)

            Toggle("", isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.vertical, 7)
    }
}

// MARK: - Segmentli seçici (tema / dil için)

struct SettingsSegmentedRow<T: Hashable>: View {
    let label: String
    @Binding var selection: T
    let options: [(value: T, title: String)]

    var body: some View {
        // Etiket ile seçici yan yana sığmadığında (ör. dört seçenekli
        // değiştirici tuşu satırı) seçici alt satıra iner. Daha önce
        // `.fixedSize(horizontal: true, …)` ile seçici sıkışmayı tamamen
        // reddediyordu; bu da ayrıntı sütununu şişirip kenar çubuğunu
        // pencerenin dışına itiyordu.
        ViewThatFits(in: .horizontal) {
            HStack {
                labelText
                Spacer(minLength: 12)
                picker
            }

            VStack(alignment: .leading, spacing: 7) {
                labelText
                picker
            }
        }
        .padding(.vertical, 9)
    }

    private var labelText: some View {
        Text(label)
            .font(.app(.headline))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var picker: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.value) { option in
                Text(option.title).tag(option.value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        // Yalnızca dikeyde sabitlemek gerekiyor: `NSSegmentedControl`
        // köprüsü ilk ölçümde ara sıra çok büyük bir "ideal" dikey boyut
        // raporluyor ve satırın altında/üstünde kocaman boşluk bırakıyordu.
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Sıfırla butonu

struct ResetButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 9, weight: .semibold))
                Text(L10n.resetDefaults)
                    .font(.app(.body, weight: .medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }
}
