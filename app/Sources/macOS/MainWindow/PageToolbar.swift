import GlassDoKit
import SwiftUI

/// Pencerenin üst şeridi: solda açık olan sayfanın kimliği, sağda o
/// sayfanın kendi eylemleri.
///
/// Sistemin pencere başlığı gizleniyor. "GlassDo" yazısı her sayfada aynı
/// kalıyordu, yani üst şerit sürekli yer kaplayıp hiçbir soruyu
/// yanıtlamıyordu; oysa üst şeridin yanıtlaması gereken soru "neredeyim".
/// Kimlik kenar çubuğundaki satırla aynı simgeyi ve vurgu rengini taşıyor.
struct PageToolbarBadge: View {
    let entry: SidebarEntry
    /// Sayfanın kendi ikinci satırı ("15 çekirdek", "Macintosh HD"). Yoksa
    /// başlık tek başına dikeyde ortalanıyor.
    var subtitle: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.appAccent)
                .frame(width: 30, height: 30)
                .background(Color.appAccent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title)
                    .font(.app(size: 15, weight: .semibold))
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.app(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .fixedSize()
        }
        .padding(.leading, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(subtitle.map { "\(entry.title), \($0)" } ?? entry.title)
    }
}

// MARK: - Sayfa başlığı şeridi

/// Sayfa başlığındaki denetimlerin ortak zemini.
struct PageHeaderControlSurface: View {
    /// Şeritteki bütün denetimler aynı yükseklikte.
    static let height: CGFloat = 32

    var isHovering = false
    var isFocused = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
        shape
            .fill(Color.primary.opacity(isHovering ? 0.09 : 0.045))
            .overlay {
                shape.strokeBorder(
                    isFocused ? Color.appAccent.opacity(0.48) : AppShellPalette.hairline(colorScheme),
                    lineWidth: 0.7
                )
            }
    }
}

/// Sayfa başlığındaki kare simge düğmesinin görünümü; menülerde de kullanılıyor.
struct PageHeaderIcon: View {
    let symbol: String
    @State private var isHovering = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isHovering ? .primary : .secondary)
            .frame(width: PageHeaderControlSurface.height, height: PageHeaderControlSurface.height)
            .background { PageHeaderControlSurface(isHovering: isHovering) }
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
    }
}

struct PageHeaderIconButton: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { PageHeaderIcon(symbol: symbol) }
            .buttonStyle(.pressScale)
            .help(title)
            .accessibilityLabel(title)
    }
}

/// Simge + yazılı düğme görünümü: asıl eylem vurgu renginde, ikincil sakin.
struct PageButtonLabel: View {
    let title: String
    let symbol: String
    var isPrimary = true

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
            Text(title)
                .font(.app(size: 12.5, weight: .semibold))
        }
        .foregroundStyle(isPrimary ? Color.white : Color.primary)
        .padding(.horizontal, 13)
        .frame(height: PageHeaderControlSurface.height)
        .background {
            if isPrimary {
                RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                    .fill(Color.appAccent)
            } else {
                PageHeaderControlSurface()
            }
        }
        .contentShape(Rectangle())
        .fixedSize()
    }
}

/// Sayfaların sekme ve biçim seçicisi; seçili parça kenar çubuğundaki seçili
/// satırla aynı görünümde.
struct PillPicker<Option: Hashable>: View {
    let label: String
    let options: [Option]
    @Binding var selection: Option
    /// Parçalar eşit genişlikte bütün satırı kaplar.
    var fillsWidth = false
    /// Kapalıyken yalnızca simge çiziliyor; ad ipucu ve VoiceOver'da kalıyor.
    var showsTitles = true
    var symbol: ((Option) -> String)?
    let title: (Option) -> String

    @State private var hovered: Option?
    @Namespace private var namespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { segment($0) }
        }
        .padding(3)
        .frame(height: PageHeaderControlSurface.height)
        .background { PageHeaderControlSurface() }
        .fixedSize(horizontal: !fillsWidth, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func segment(_ option: Option) -> some View {
        let isSelected = selection == option
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)

        return Button {
            withAnimation(reduceMotion ? nil : Motion.toggle) { selection = option }
        } label: {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol(option))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isSelected ? Color.appAccent : Color.secondary)
                }
                if showsTitles {
                    Text(title(option))
                        .font(.app(size: 12.5, weight: .medium))
                        .foregroundStyle(isSelected || hovered == option ? .primary : .secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, fillsWidth ? 4 : 11)
            .frame(maxWidth: fillsWidth ? .infinity : nil, maxHeight: .infinity)
            .background {
                if isSelected {
                    shape.fill(AppShellPalette.selected(colorScheme))
                        .overlay { shape.strokeBorder(Color.appAccent.opacity(0.20), lineWidth: 0.7) }
                        .matchedGeometryEffect(id: "selection", in: namespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = option } else if hovered == option { hovered = nil }
        }
        .help(showsTitles ? "" : title(option))
        .accessibilityLabel(title(option))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Boş sayfa ya da liste. `ContentUnavailableView` kendi sistem yazı tipini
/// dayattığı için metni Gilroy ile burada çiziyoruz.
struct PageEmptyState: View {
    let symbol: String
    let title: String
    var message: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.appAccent)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.appAccent.opacity(0.14)))
                .padding(.bottom, 6)
                .accessibilityHidden(true)
            Text(title)
                .font(.app(size: 15, weight: .semibold))
            if let message {
                Text(message)
                    .font(.app(.bodyLarge))
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PageHeaderModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(AppShellPalette.hairline(colorScheme))
                    .frame(height: 1)
            }
    }
}

extension View {
    /// Tek satırlık sayfa başlığı: kenar boşluğu ve altındaki ince çizgi.
    func pageHeader() -> some View { modifier(PageHeaderModifier()) }
}

// MARK: - Sayfa alt başlığı

/// Sayfanın üst şeritte görünecek ikinci satırı. Değer sayfanın kendisinde
/// (ölçümün yanında) biliniyor, gösterileceği yer ise pencerenin üstü —
/// ikisi arasındaki tek yönlü yol bu.
private struct PageSubtitleKey: PreferenceKey {
    static let defaultValue: String? = nil

    static func reduce(value: inout String?, nextValue: () -> String?) {
        // Son söyleyen kazanır: iç içe sayfalar olduğunda en derindeki,
        // yani kullanıcının gerçekten baktığı sayfa yazıyor.
        if let next = nextValue() { value = next }
    }
}

extension View {
    /// Üst şeritteki başlığın altına yazılacak satır.
    func pageSubtitle(_ subtitle: String?) -> some View {
        preference(key: PageSubtitleKey.self, value: subtitle)
    }

    /// Üst şerit, alt başlığı buradan okuyor.
    func onPageSubtitleChange(_ action: @escaping (String?) -> Void) -> some View {
        onPreferenceChange(PageSubtitleKey.self) { value in
            action(value)
        }
    }
}
