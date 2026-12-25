import GlassDoKit
import SwiftUI

/// Kenar panelindeki klavye temizleme aracı. Bkz. `KeyboardCleanController`.
struct PanelKeyboardCleanView: View {
    private let controller = KeyboardCleanController.shared
    private let backlight = KeyboardBacklight.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelHeader(
                symbol: "keyboard",
                title: L10n.keyboardCleanTitle,
                subtitle: controller.isActive ? L10n.keyboardCleanActiveHint : nil,
                tint: controller.isActive ? SystemPalette.warning : .appAccent
            )
            .padding(.bottom, 2)

            cleanCard(controller)

            if backlight.isAvailable { backlightCard }

            Text(L10n.keyboardCleanEscapeNote)
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func cleanCard(_ controller: KeyboardCleanController) -> some View {
        @Bindable var controller = controller

        return VStack(alignment: .leading, spacing: 12) {
            Text(L10n.keyboardCleanHint)
                .font(.app(.body))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Group {
                SettingsToggleRow(label: L10n.keyboardCleanBlockTrackpad, isOn: $controller.blockTrackpad)
                PillPicker(
                    label: L10n.s("Süre", "Duration", "Длительность"),
                    options: KeyboardCleanController.durationOptions,
                    selection: $controller.duration,
                    fillsWidth: true
                ) { seconds in
                    seconds < 60
                        ? L10n.s("\(seconds) sn", "\(seconds)s", "\(seconds) с")
                        : L10n.s("\(seconds / 60) dk", "\(seconds / 60)m", "\(seconds / 60) мин")
                }
            }
            .disabled(controller.isActive)
            .opacity(controller.isActive ? 0.5 : 1)

            if controller.isActive {
                Text(L10n.s("Hemen bitirmek için Esc tuşuna 3 kez hızlıca bas.",
                            "Press Esc 3 times quickly to finish now.",
                            "Чтобы завершить сейчас, быстро нажмите Esc 3 раза."))
                    .font(.app(.body, weight: .semibold))
                    .foregroundStyle(Color.appAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                controller.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: controller.isActive ? "lock.open" : "keyboard")
                        .font(.system(size: 12, weight: .semibold))
                    Text(controller.isActive
                         ? "\(L10n.keyboardCleanStop) (\(controller.secondsRemaining)s)"
                         : L10n.keyboardCleanStart)
                        .font(.app(size: 13, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(Color.appAccent, in: RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressScale)

            if controller.needsPermission {
                Text(L10n.keyboardCleanPermission)
                    .font(.app(.caption))
                    .foregroundStyle(SystemPalette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .panelCard()
    }

    private var backlightCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelCardTitle(symbol: "light.max", title: L10n.keyboardBacklight, tint: SystemPalette.warning)
            HStack(spacing: 10) {
                Button { backlight.step(-0.0625) } label: { Image(systemName: "light.min") }
                    .accessibilityLabel(L10n.s("Azalt", "Dim", "Темнее"))
                Slider(
                    value: Binding(get: { backlight.level }, set: { backlight.set($0) }),
                    in: 0...1
                )
                .controlSize(.small)
                .accessibilityLabel(L10n.keyboardBacklight)
                Button { backlight.step(0.0625) } label: { Image(systemName: "light.max") }
                    .accessibilityLabel(L10n.s("Artır", "Brighten", "Ярче"))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .panelCard()
        .onAppear { backlight.refresh() }
    }
}
