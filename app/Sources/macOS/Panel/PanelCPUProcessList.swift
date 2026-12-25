import SwiftUI
import AppKit
import GlassDoKit

/// İşlemci panelindeki "en çok kullananlar" listesi.
///
/// Çekirdek grafiği yükün *ne kadar* olduğunu gösteriyordu ama *kimin*
/// olduğunu değil — kullanıcı hangi uygulamayı kapatması gerektiğini
/// bilmek için Etkinlik İzleyicisi'ni açmak zorundaydı. Bellek panelindeki
/// listeyle aynı davranış: satırın sağında kapatma, önce onay soruluyor.
struct PanelCPUProcessList: View {
    let reduceMotion: Bool
    var allowsQuitting = true

    @State private var monitor = CPUProcessMonitor.shared
    @State private var pendingQuit: CPUProcessUsage?
    @State private var message: String?
    @State private var quittingPID: pid_t?
    @State private var verificationTask: _Concurrency.Task<Void, Never>?

    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.32, dampingFraction: 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(L10n.s("En çok işlemci kullananlar", "Top CPU processes", "Больше всего нагружают ЦП"))
                    .font(.app(.bodyLarge, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                // Ölçek yazılmak zorunda: hemen yukarıdaki toplam yük
                // bütün çekirdeklere göre (%100 = bütün çekirdekler dolu),
                // buradaki yüzdeler ise Etkinlik İzleyicisi'yle aynı
                // ölçekte, tek çekirdeğe göre. İki farklı payda yan yana
                // aynı "%" işaretiyle durunca liste toplamı üstteki
                // sayıyı aşıyor ve haklı olarak "hangisi yanlış?"
                // sorusu geliyor. İkisi de doğru; yazmayınca anlaşılmıyor.
                if !monitor.processes.isEmpty {
                    Text(L10n.s("%100 = bir çekirdek", "100% = one core", "100% = одно ядро"))
                        .font(.app(.micro, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .help(L10n.s(
                "Yüzdeler Etkinlik İzleyicisi'yle aynı ölçekte: bir çekirdeğin tamamı "
                    + "%100, yani çok çekirdekli bir süreç %100'ü aşabilir. Karttaki "
                    + "toplam yük ise bütün çekirdeklere göre hesaplanıyor — bu yüzden "
                    + "liste toplamı ondan büyük çıkabilir. Kök kullanıcıya ait "
                    + "süreçlerin (WindowServer, kernel_task) sayaçları okunamadığı için "
                    + "listede yoklar ve liste en çok sekiz satır gösteriyor.",
                "Percentages use the same scale as Activity Monitor: one full core is "
                    + "100%, so a multi-core process can exceed 100%. The card's total "
                    + "load is measured against all cores, which is why the list can add "
                    + "up to more than it. Root-owned processes (WindowServer, "
                    + "kernel_task) can't be read and are not listed, and the list shows "
                    + "at most eight rows.",
                "Проценты в той же шкале, что и в «Мониторинге системы»: одно ядро "
                    + "целиком — это 100%, поэтому процесс может превысить 100%. Общая "
                    + "загрузка на карточке считается по всем ядрам, поэтому сумма "
                    + "списка может быть больше неё. Процессы root (WindowServer, "
                    + "kernel_task) недоступны для чтения и не показаны, а список "
                    + "выводит не более восьми строк."
            ))

            if let message {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(SystemPalette.warning)
                    Text(message)
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { self.message = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .fill(SystemPalette.warning.opacity(0.12))
                )
            }

            if !monitor.hasSampled {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(L10n.s("Ölçülüyor…", "Measuring…", "Измерение…"))
                        .font(.app(.caption))
                        .foregroundStyle(.tertiary)
                }
            } else if monitor.processes.isEmpty {
                Text(L10n.s("İşlemciyi yoran bir süreç yok.", "Nothing is keeping the CPU busy.", "Ничто не нагружает ЦП."))
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 4) {
                    ForEach(monitor.processes) { usage in
                        CPUProcessRow(
                            usage: usage,
                            largest: monitor.processes.first?.percent ?? 1,
                            reduceMotion: reduceMotion,
                            allowsQuitting: allowsQuitting,
                            isQuitting: quittingPID == usage.id,
                            onQuitRequested: { pendingQuit = usage }
                        )
                    }
                }
            }
        }
        .animation(motion, value: monitor.processes)
        .animation(motion, value: message)
        .onAppear { monitor.start() }
        .onDisappear {
            monitor.stop()
            verificationTask?.cancel()
            verificationTask = nil
            quittingPID = nil
        }
        .alert(
            pendingQuit.map { L10n.quitAppConfirmTitle($0.name) } ?? "",
            isPresented: Binding(
                get: { pendingQuit != nil },
                set: { if !$0 { pendingQuit = nil } }
            ),
            presenting: pendingQuit
        ) { usage in
            Button(L10n.cancel, role: .cancel) { pendingQuit = nil }
            Button(L10n.quit, role: .destructive) {
                pendingQuit = nil
                quit(usage)
            }
        }
    }

    /// Dock uygulaması nazik yoldan (kaydedilmemiş işi varsa kendisi
    /// soruyor); geri kalanlar `SIGTERM` ile — bellek listesiyle aynı kural.
    private func quit(_ usage: CPUProcessUsage) {
        message = nil
        let rawName = ProcessSafety.processName(usage.id) ?? usage.name
        guard ProcessSafety.canTerminate(pid: usage.id, name: rawName) else {
            message = L10n.processQuitDenied(usage.name)
            return
        }

        let succeeded: Bool
        if let app = NSRunningApplication(processIdentifier: usage.id), app.activationPolicy == .regular {
            succeeded = app.terminate()
        } else {
            succeeded = kill(usage.id, SIGTERM) == 0
        }
        if succeeded {
            message = L10n.processQuitRequested(usage.name)
            quittingPID = usage.id
            verificationTask?.cancel()
            verificationTask = _Concurrency.Task { @MainActor in
                // A successful SIGTERM only means the request was accepted. A
                // launchd service may keep running briefly or start again.
                for _ in 0..<30 {
                    try? await _Concurrency.Task.sleep(for: .milliseconds(500))
                    guard !_Concurrency.Task.isCancelled else { return }
                    if !ProcessSafety.isRunning(usage.id) {
                        monitor.remove(usage.id)
                        try? await _Concurrency.Task.sleep(for: .seconds(2))
                        guard !_Concurrency.Task.isCancelled else { return }
                        message = ProcessSafety.hasAnotherProcess(named: rawName, excluding: usage.id)
                            ? L10n.processQuitRestarted(usage.name) : nil
                        quittingPID = nil
                        verificationTask = nil
                        return
                    }
                }
                message = L10n.processQuitStillRunning(usage.name)
                quittingPID = nil
                verificationTask = nil
            }
        } else {
            message = L10n.processQuitDenied(usage.name)
        }
    }
}

private struct CPUProcessRow: View {
    let usage: CPUProcessUsage
    let largest: Double
    let reduceMotion: Bool
    let allowsQuitting: Bool
    let isQuitting: Bool
    let onQuitRequested: () -> Void

    @State private var isHovering = false
    @State private var isQuitHovering = false

    private var application: NSRunningApplication? {
        NSRunningApplication(processIdentifier: usage.id)
    }

    /// Korunan süreçler (WindowServer, Dock, Finder…) ve başka kullanıcıya
    /// ait olanlar listede görünür ama kapatılamaz.
    private var canQuit: Bool {
        ProcessSafety.canTerminate(pid: usage.id, name: processName)
    }

    /// Korunan isimler `proc_name` üzerinden tanımlı; görünen ad uygulamanın
    /// yerelleştirilmiş adı olabiliyor.
    private var processName: String {
        ProcessSafety.processName(usage.id) ?? usage.name
    }

    var body: some View {
        HStack(spacing: 9) {
            icon

            Text(usage.name)
                .font(.app(.body, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            Text(String(format: "%.1f%%", usage.percent))
                .font(.app(.body, weight: .semibold))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .lineLimit(1)

            if allowsQuitting {
                Button(action: onQuitRequested) {
                    if isQuitting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "xmark.circle")
                            .font(.app(.bodyLarge, weight: .medium))
                            .foregroundStyle(
                                canQuit
                                    ? (isQuitHovering ? SystemPalette.danger : Color.secondary)
                                    : Color.secondary.opacity(0.35)
                            )
                    }
                }
                .buttonStyle(.plain)
                .disabled(!canQuit || isQuitting)
                .help(L10n.quitAppHelp(usage.name))
                .accessibilityLabel(L10n.quitAppHelp(usage.name))
                .onHover { isQuitHovering = $0 && canQuit }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            // Dolgu listenin en yoğununa oranı: diğer listelerle aynı okuma.
            let shape = RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    shape.fill(Color.primary.opacity(isHovering ? 0.07 : 0.035))
                    shape
                        .fill(LinearGradient(
                            colors: [tint.opacity(0.26), tint.opacity(0.10)],
                            startPoint: .leading, endPoint: .trailing
                        ))
                        .frame(width: geometry.size.width * min(usage.percent / max(largest, 1), 1))
                }
            }
        }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(usage.name), \(String(format: "%.1f", usage.percent))% CPU")
    }

    /// Bir çekirdeğin yarısını geçen süreç uyarı renginde.
    private var tint: Color {
        usage.percent >= 50 ? SystemPalette.warning : SystemPalette.accent
    }

    @ViewBuilder
    private var icon: some View {
        if let image = application?.icon {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
        } else {
            RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(width: 22, height: 22)
                .overlay {
                    Image(systemName: "gearshape")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
        }
    }
}
