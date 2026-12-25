import AppKit
import GlassDoKit
import SwiftUI

/// Kenar panelindeki ses karıştırıcı: ana ses, mikrofon ve o anda ses çalan
/// uygulamaların kendi seviyeleri (bkz. `PerAppVolumeController`). Dar panele
/// göre her biri bir satır; liste sayfayla birlikte dikey kayıyor.
struct PanelVolumeMixerView: View {
    private let controller = AudioDeviceController.shared
    private let perApp = PerAppVolumeController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            panelHeader(symbol: "speaker.wave.2.fill", title: L10n.volumeMixerLabel, tint: .appAccent)
                .padding(.bottom, 2)

            VStack(spacing: 14) {
                outputRow
                if !controller.inputDevices.isEmpty { microphoneRow }
            }
            .panelCard()

            if let problem = perApp.problem {
                problemNote(problem).panelCard()
            }

            playingApps.panelCard()
        }
        // Kartlar boş yer kaplamasın, içeriği kadar dursun.
        .fixedSize(horizontal: false, vertical: true)
        .task {
            controller.start()
            perApp.refreshProblem()
        }
        .onDisappear { controller.stop() }
    }

    // MARK: - Ana ses ve mikrofon

    private var outputRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            LevelRow(
                value: controller.outputVolume, maximum: 1, label: L10n.volumeOutputLabel,
                isMuted: controller.isOutputMuted,
                onChange: { controller.setOutputVolume($0) },
                onMute: { controller.setOutputMuted(!controller.isOutputMuted) }
            ) {
                deviceIcon("hifispeaker.fill")
            } title: {
                deviceMenu(controller.outputDevices, label: L10n.volumeOutputLabel) {
                    controller.selectOutputDevice($0)
                }
            }
            if controller.outputVolume == nil { note(L10n.volumeNotAdjustable) }
        }
    }

    private var microphoneRow: some View {
        LevelRow(
            value: controller.inputVolume, maximum: 1, label: L10n.volumeMicrophoneLabel,
            onChange: { controller.setInputVolume($0) }
        ) {
            deviceIcon("mic.fill")
        } title: {
            deviceMenu(controller.inputDevices, label: L10n.volumeMicrophoneLabel) {
                controller.selectInputDevice($0)
            }
        }
    }

    private func deviceIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 28, height: 28)
            .background(Color.primary.opacity(0.08), in: Circle())
    }

    private func deviceMenu(
        _ devices: [AudioDevice], label: String, select: @escaping (AudioDevice) -> Void
    ) -> some View {
        let current = devices.first(where: \.isDefault)?.name ?? "—"
        return Menu {
            ForEach(devices) { device in
                Button {
                    select(device)
                } label: {
                    if device.isDefault {
                        Label(device.name, systemImage: "checkmark")
                    } else {
                        Text(device.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(current).lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(current)
    }

    // MARK: - Uygulamalar

    @ViewBuilder
    private var playingApps: some View {
        if controller.playingApps.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.app(.bodyLarge))
                    .accessibilityHidden(true)
                Text(L10n.volumeNothingPlaying).font(.app(.body))
            }
            .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 14) {
                ForEach(controller.playingApps) { appRow($0) }
            }
        }
    }

    private func appRow(_ app: AudioPlayingApp) -> some View {
        LevelRow(
            value: perApp.volume(for: app.id), maximum: AppVolume.maximum, label: app.name,
            isMuted: perApp.isMuted(app.id),
            onChange: { perApp.setVolume($0, for: app.id) },
            onMute: { perApp.setMuted(!perApp.isMuted(app.id), for: app.id) },
            onReset: perApp.isAdjusted(app.id) ? { perApp.resetVolume(for: app.id) } : nil
        ) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.id))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
        } title: {
            Text(app.name).lineLimit(1).help(app.name)
        }
    }

    // MARK: - Uyarılar

    @ViewBuilder
    private func problemNote(_ problem: PerAppVolumeController.Problem) -> some View {
        switch problem {
        case .permission:
            VStack(alignment: .leading, spacing: 8) {
                note(L10n.volumePermissionNeeded)
                Button(L10n.openPrivacySettings) { perApp.openPermissionSettings() }
                    .buttonStyle(.plain)
                    .font(.app(.body, weight: .semibold))
                    .foregroundStyle(Color.appAccent)
            }
        case .failed:
            note(L10n.volumePerAppFailed)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.app(.body))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Simge, ad, yüzde ve düğmeler; altında sürgü. Çıkış, mikrofon ve
/// uygulamalar aynı satırı kullanıyor.
private struct LevelRow<Icon: View, Title: View>: View {
    /// `nil`: seviye bu cihazda ayarlanamıyor.
    let value: Double?
    let maximum: Double
    let label: String
    var isMuted = false
    let onChange: (Double) -> Void
    var onMute: (() -> Void)?
    var onReset: (() -> Void)?
    @ViewBuilder let icon: Icon
    @ViewBuilder let title: Title

    private var isBoosted: Bool { (value ?? 0) > 1 }

    var body: some View {
        HStack(spacing: 10) {
            icon.accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    title.font(.app(.bodyLarge, weight: .medium))

                    Spacer(minLength: 4)

                    if let onReset {
                        iconButton("arrow.counterclockwise", L10n.volumeResetToSystem, action: onReset)
                    }
                    if let value {
                        Text("\(AppVolume.percent(value))%")
                            .font(.app(.body, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(isBoosted ? Color.orange : .secondary)
                            .fixedSize()
                            .accessibilityHidden(true)
                    }
                    if let onMute {
                        iconButton(
                            isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            isMuted ? L10n.volumeUnmute : L10n.volumeMute, action: onMute
                        )
                    }
                }
                .frame(height: 18)

                if let value {
                    LevelSlider(value: value, maximum: maximum, label: label, onChange: onChange)
                        .opacity(isMuted ? 0.4 : 1)
                }
            }
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isBoosted ? Color.orange : .secondary)
        .help(help)
        .accessibilityLabel("\(label): \(help)")
    }
}

/// Yatay seviye sürgüsü: tıklanan yere gider, sürüklenince izler. %100'ü
/// aşabilen sürgüde orta çizgi %100'ü gösterir, üstü turuncudur.
private struct LevelSlider: View {
    let value: Double
    let maximum: Double
    let label: String
    let onChange: (Double) -> Void

    private static let knob: CGFloat = 14

    var body: some View {
        GeometryReader { geometry in
            let travel = max(geometry.size.width - Self.knob, 1)
            let position = travel * min(max(value / maximum, 0), 1)

            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(height: 6)
                Capsule()
                    .fill(value > 1 ? Color.orange : Color.appAccent)
                    .frame(width: position + Self.knob / 2, height: 6)
                if maximum > 1 {
                    Capsule()
                        .fill(Color.primary.opacity(0.45))
                        .frame(width: 2, height: 12)
                        .offset(x: travel / maximum + Self.knob / 2 - 1)
                }
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .frame(width: Self.knob, height: Self.knob)
                    .offset(x: position)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    let fraction = min(max((drag.location.x - Self.knob / 2) / travel, 0), 1)
                    onChange(fraction * maximum)
                }
            )
        }
        .frame(height: 20)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { onChange($0) }), in: 0...maximum) { Text(label) }
        }
    }
}
