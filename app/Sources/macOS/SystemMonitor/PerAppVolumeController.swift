import AppKit
import AudioToolbox
import CoreAudio
import GlassDoKit

/// Uygulama başına **gerçek** ses seviyesi kontrolü.
///
/// macOS'un normal ses sistemi bunu desteklemiyor — ama macOS 14.2+'ın
/// Core Audio **process tap** API'si (genel, dokümante edilmiş) bunu mümkün
/// kılıyor:
///
/// 1. `CATapDescription` + `AudioHardwareCreateProcessTap` ile uygulamanın
///    sesi "yakalanır" ve doğrudan çıkışa gitmesi engellenir.
/// 2. Tek bir "aggregate device" hem bu tap'i (giriş tarafı) hem gerçek
///    çıkış cihazını taşıyor — aynı IOProc geri çağrısında yakalanan
///    örnekler kazançla çarpılıp doğrudan hoparlöre yazılıyor.
///
/// Kimse sessiz kalmasın diye:
/// - %100'deki uygulamaya hiçbir tap kurulmuyor.
/// - Tap ve aygıt "private": GlassDo çökse bile coreaudiod ikisini siliyor.
/// - Kısılan uygulama `.mutedWhenTapped`: biz okumayı bırakırsak sesi kendi
///   yoluna döner. Tam sessizlik (`.muted`) yalnızca kullanıcı istediyse.
/// - İzin yokken API hata vermiyor, **sıfır** örnek veriyor; o yüzden izin
///   doğrulanmadan hiçbir uygulamaya dokunulmuyor.
@MainActor
@Observable
final class PerAppVolumeController {
    static let shared = PerAppVolumeController()

    /// Kendi geçici aygıtlarımız aygıt menüsünde görünmesin diye.
    nonisolated static let deviceUIDPrefix = "com.dadebay.GlassDo.volume."

    enum Problem { case permission, failed }

    private struct Level: Equatable {
        var volume = 1.0
        var muted = false
        var gain: Double { muted ? 0 : volume }
    }

    /// Uygulama yolu → seviye. %100'de ve sesi açık olan uygulamalar burada görünmez.
    private var levels: [String: Level] = [:]
    private(set) var problem: Problem?
    @ObservationIgnored private var sessions: [String: TapSession] = [:]
    @ObservationIgnored private var isMonitoring = false
    /// İzin penceresi açıkken istenen son seviye.
    @ObservationIgnored private var pending: (id: String, level: Level)?

    private init() {}

    func volume(for id: String) -> Double { levels[id]?.volume ?? 1 }
    func isMuted(_ id: String) -> Bool { levels[id]?.muted ?? false }
    func isAdjusted(_ id: String) -> Bool { levels[id] != nil }

    /// Sürgü oynatmak sesi de açar: kullanıcının niyeti sesi duymak.
    func setVolume(_ value: Double, for id: String) {
        apply(Level(volume: AppVolume.normalized(value)), to: id)
    }

    func setMuted(_ muted: Bool, for id: String) {
        apply(Level(volume: volume(for: id), muted: muted), to: id)
    }

    func resetVolume(for id: String) { apply(Level(), to: id) }

    /// Panel açıldığında: izin bu arada Sistem Ayarları'ndan verilmiş olabilir.
    func refreshProblem() {
        if problem == .permission, AudioCapturePermission.isGranted { problem = nil }
    }

    func openPermissionSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    private func apply(_ level: Level, to id: String) {
        guard level != levels[id, default: Level()] else { return }
        if level != Level(), !AudioCapturePermission.isGranted {
            requestPermission(thenApply: level, to: id)
            return
        }
        problem = nil
        levels[id] = level == Level() ? nil : level
        AudioDeviceController.shared.refreshPlayingApps()
        updateMonitoring()
    }

    private func requestPermission(thenApply level: Level, to id: String) {
        let isAsking = pending != nil
        pending = (id, level)
        guard !isAsking else { return }
        AudioCapturePermission.request { [weak self] granted in
            guard let self, let pending = self.pending else { return }
            self.pending = nil
            if granted, AudioCapturePermission.isGranted {
                self.apply(pending.level, to: pending.id)
            } else {
                self.problem = .permission
            }
        }
    }

    /// Ayarlı bir uygulama varken panel kapalı olsa da dinlemeye devam:
    /// çıkış aygıtı değişebilir, uygulama yeniden çalmaya başlayabilir.
    private func updateMonitoring() {
        guard isMonitoring != !levels.isEmpty else { return }
        isMonitoring.toggle()
        if isMonitoring {
            AudioDeviceController.shared.start()
        } else {
            AudioDeviceController.shared.stop()
        }
    }

    /// Oturumları güncel duruma eşitler: hangi süreçler, hangi çıkış aygıtı,
    /// kim çalıyor. `AudioDeviceController` her değişiklikte çağırıyor.
    func reconcile(with apps: [AudioPlayingApp]) {
        guard !levels.isEmpty || !sessions.isEmpty else { return }

        let present = Set(apps.map(\.id))
        for id in levels.keys where !present.contains(id)
            && !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == id }) {
            levels[id] = nil
        }
        // İzin sonradan geri alındıysa tap yalnızca sessizlik üretir.
        if !levels.isEmpty, !AudioCapturePermission.isGranted {
            levels.removeAll()
            problem = .permission
        }

        let running = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in sessions.keys where levels[id] == nil || running[id] == nil {
            sessions.removeValue(forKey: id)?.teardown()
        }

        let outputUID = Self.defaultOutputDeviceUID()
        var hasFailure = false
        for (id, level) in levels {
            guard let app = running[id], let outputUID else { continue }
            let config = TapSession.Config(
                processes: app.processObjectIDs, outputUID: outputUID, isSilent: level.gain == 0
            )
            let old = sessions[id]
            var session = old?.config == config ? old : TapSession(config: config, name: app.name)
            session?.gain.value = Float(level.gain)
            // Çalmayan uygulama için ses döngüsü durur: boşuna dönmesi Mac'in
            // uyumasını engellerdi.
            if let current = session, !current.setRunning(app.isPlaying && !config.isSilent) {
                current.teardown()
                session = nil
            }
            // Yenisi devraldıktan sonra: arada uygulama tam sesle bağırmasın.
            if let old, old !== session { old.teardown() }
            sessions[id] = session
            // Seviye silinmiyor: aygıt geçişi sırasında kurulum bir an
            // başarısız olabilir, sonraki eşitleme yeniden dener.
            if session == nil { hasFailure = true }
        }
        if hasFailure {
            problem = .failed
        } else if problem == .failed {
            problem = nil
        }
        // Çağrı zinciri `start()`/`stop()` içinden gelebiliyor; abonelik
        // sayacı onun ortasında değişmesin.
        if isMonitoring, levels.isEmpty {
            _Concurrency.Task { self.updateMonitoring() }
        }
    }

    // MARK: - CoreAudio yardımcıları

    private static func defaultOutputDeviceUID() -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        ) == noErr, device != 0 else { return nil }

        address.mSelector = kAudioDevicePropertyDeviceUID
        size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr,
              let value
        else { return nil }
        return value.takeRetainedValue() as String
    }
}

// MARK: - İzin

/// "Yalnızca Sistem Sesi Kaydı" izni. Durumunu okuyan genel bir API yok;
/// TCC çağrıları `dlsym` ile çözülüyor. Bulunamazlarsa izin yok sayılıyor:
/// özellik çalışmaz ama hiçbir uygulama da yanlışlıkla susmaz.
private enum AudioCapturePermission {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias Request = @convention(c) (
        CFString, CFDictionary?, @escaping @convention(block) @Sendable (Bool) -> Void
    ) -> Void

    private static var service: CFString { "kTCCServiceAudioCapture" as CFString }

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY).flatMap { dlsym($0, name) }
    }

    static var isGranted: Bool {
        guard let pointer = symbol("TCCAccessPreflight") else { return false }
        return unsafeBitCast(pointer, to: Preflight.self)(service, nil) == 0
    }

    static func request(_ completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let finish: @Sendable (Bool) -> Void = { granted in
            _Concurrency.Task { @MainActor in completion(granted) }
        }
        guard let pointer = symbol("TCCAccessRequest") else { return finish(false) }
        unsafeBitCast(pointer, to: Request.self)(service, nil, finish)
    }
}

// MARK: - Ses parçacığı oturumu

/// Tek bir uygulamanın tap + aggregate device + IOProc oturumu.
///
/// `gain` gerçek zamanlı ses parçacığından okunuyor — `os_unfair_lock` ile
/// korunan düz bir kutu üzerinden. IOProc bir `@convention(c)` geri çağrısı
/// olduğu için `MainActor`'a hiç uğramıyor.
private final class TapSession {
    struct Config: Equatable {
        let processes: [AudioObjectID]
        let outputUID: String
        let isSilent: Bool
    }

    let config: Config
    let gain = GainBox()
    private var tapID = AudioObjectID(0)
    private var aggregateID = AudioObjectID(0)
    private var ioProcID: AudioDeviceIOProcID?
    private var isRunning = false
    /// Yalnızca ses parçacığı dokunuyor: önceki tamponun kazancı.
    private var renderedGain: Float?

    init?(config: Config, name: String) {
        self.config = config

        // shortcut: stereo karışım varsayılan çıkışa gider; başka aygıta çalan ya da çok kanallı uygulama gerekirse aygıta özel tap, her kanalı ayrı akış olan kartlar için çoklu akış yazımı eklenmeli
        let description = CATapDescription(stereoMixdownOfProcesses: config.processes)
        description.muteBehavior = config.isSilent ? .muted : .mutedWhenTapped
        description.isPrivate = true
        description.name = "GlassDo — \(name)"
        guard AudioHardwareCreateProcessTap(description, &tapID) == noErr, tapID != 0 else { return nil }
        // Tam sessizlikte okunacak bir şey yok; tap tek başına yeter.
        guard !config.isSilent else { return }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "GlassDo — \(name)",
            kAudioAggregateDeviceUIDKey: PerAppVolumeController.deviceUIDPrefix + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: config.outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: config.outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID) == noErr,
              aggregateID != 0,
              AudioDeviceCreateIOProcID(
                  aggregateID, perAppVolumeIOProc, Unmanaged.passUnretained(self).toOpaque(), &ioProcID
              ) == noErr,
              let ioProcID, Self.disableDeviceInputs(aggregateID, ioProcID)
        else {
            teardown()
            return nil
        }
    }

    /// Mikrofonlu kulaklıkta aygıtın kendi girişi de aggregate'e geliyor.
    /// Kapatılmazsa mikrofon açılır (ve izin ister). Tap hep son akış.
    private static func disableDeviceInputs(_ device: AudioObjectID, _ proc: AudioDeviceIOProcID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyIOProcStreamUsage,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
              Int(size) >= MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        else { return false }

        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment
        )
        defer { buffer.deallocate() }
        buffer.storeBytes(of: unsafeBitCast(proc, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, buffer) == noErr else { return false }

        let count = Int(buffer.load(
            fromByteOffset: MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mNumberStreams)!, as: UInt32.self
        ))
        guard count > 0 else { return false }
        guard count > 1 else { return true }
        let flags = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        for index in 0..<(count - 1) {
            buffer.storeBytes(of: 0, toByteOffset: flags + index * MemoryLayout<UInt32>.size, as: UInt32.self)
        }
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, buffer) == noErr
    }

    /// Yalnızca başlatma başarısızsa `false`.
    func setRunning(_ running: Bool) -> Bool {
        guard running != isRunning, let ioProcID else { return true }
        if running {
            guard AudioDeviceStart(aggregateID, ioProcID) == noErr else { return false }
        } else {
            AudioDeviceStop(aggregateID, ioProcID)
        }
        isRunning = running
        return true
    }

    /// Yakalanan örnekleri kazançla çarpıp ilk çıkış akışına yazar.
    func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let target = gain.value
        let start = renderedGain ?? target
        renderedGain = target

        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let source = inputs.last, let sourceData = source.mData, source.mNumberChannels > 0,
              let destination = outputs.first, let destinationData = destination.mData,
              destination.mNumberChannels > 0
        else { return }

        let inputChannels = Int(source.mNumberChannels)
        let outputChannels = Int(destination.mNumberChannels)
        AppVolume.render(
            input: sourceData.assumingMemoryBound(to: Float.self),
            inputChannels: inputChannels,
            inputFrames: Int(source.mDataByteSize) / MemoryLayout<Float>.size / inputChannels,
            output: destinationData.assumingMemoryBound(to: Float.self),
            outputChannels: outputChannels,
            outputFrames: Int(destination.mDataByteSize) / MemoryLayout<Float>.size / outputChannels,
            from: start, to: target
        )
    }

    func teardown() {
        if let ioProcID {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
        }
        ioProcID = nil
        if aggregateID != 0 { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = 0
        if tapID != 0 { AudioHardwareDestroyProcessTap(tapID) }
        tapID = 0
    }
}

/// Ses parçacığından (audio thread) okunan tek bir kazanç değeri.
/// `@unchecked Sendable`: `os_unfair_lock` korumalı, sözcük hizalı tekil
/// bir `Float` — gerçek zamanlı ses geri çağrılarında knob değeri
/// paylaşmanın standart, kilitlenmesi öngörülebilir yolu.
private final class GainBox: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private var stored: Float = 1

    var value: Float {
        get {
            os_unfair_lock_lock(&lock)
            defer { os_unfair_lock_unlock(&lock) }
            return stored
        }
        set {
            os_unfair_lock_lock(&lock)
            defer { os_unfair_lock_unlock(&lock) }
            stored = newValue
        }
    }
}

/// `AudioDeviceIOProc` bir `@convention(c)` fonksiyon işaretçisi bekler —
/// Swift closure'ları context yakalayamaz, bu yüzden serbest bir fonksiyon
/// olarak tanımlanıp `inClientData` üzerinden oturuma erişiyor.
private func perAppVolumeIOProc(
    _ inDevice: AudioObjectID,
    _ inNow: UnsafePointer<AudioTimeStamp>,
    _ inInputData: UnsafePointer<AudioBufferList>,
    _ inInputTime: UnsafePointer<AudioTimeStamp>,
    _ outOutputData: UnsafeMutablePointer<AudioBufferList>,
    _ inOutputTime: UnsafePointer<AudioTimeStamp>,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let inClientData else { return noErr }
    let session = Unmanaged<TapSession>.fromOpaque(inClientData).takeUnretainedValue()
    session.render(input: inInputData, output: outOutputData)
    return noErr
}
