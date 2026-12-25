import AppKit
import AudioToolbox
import CoreAudio
import Foundation
import GlassDoKit

/// Bir ses cihazı — çıkış (hoparlör/kulaklık) ya da giriş (mikrofon).
struct AudioDevice: Identifiable, Equatable, Sendable {
    let id: AudioObjectID
    let name: String
    /// Sistemin kendi varsayılan cihazı mı.
    var isDefault: Bool
}

/// Ses sistemine bağlı bir uygulama.
///
/// macOS'un **normal** ses sistemi uygulama başına seviye sunmuyor —
/// `kAudioProcessProperty*` yalnızca PID, bundle kimliği ve "çalıyor mu"
/// bilgisini veriyor. Ama macOS 14.2+'ın Core Audio **process tap** API'si
/// (genel, dokümante edilmiş) bunu gerçekten mümkün kılıyor: bkz.
/// `PerAppVolumeController`. `processObjectIDs`, o API'nin tap kurmak için
/// istediği kimlikler. Birden çok olabiliyor: tarayıcılar
/// sesi yardımcı süreçlerden çalıyor, hepsi asıl uygulamada toplanıyor.
struct AudioPlayingApp: Identifiable, Equatable, Sendable {
    /// Uygulama paketinin yolu.
    let id: String
    let name: String
    var processObjectIDs: [AudioObjectID]
    var isPlaying: Bool
}

/// Sistem ses çıkışını, girişini ve o anda ses çalan uygulamaları okur.
///
/// `SystemStatsController` ile aynı desen: tek örnek, sayaçlı `start()`/
/// `stop()`, tüketici kalmayınca dinleyiciler bırakılıyor. Fark, buranın
/// bir zamanlayıcıya değil CoreAudio'nun kendi değişiklik bildirimlerine
/// bağlı olması — ses seviyesi saniyede bir yoklanacak bir büyüklük değil,
/// kullanıcı ya da başka bir uygulama değiştirdiğinde haber geliyor.
@MainActor
@Observable
final class AudioDeviceController {
    static let shared = AudioDeviceController()

    private(set) var outputDevices: [AudioDevice] = []
    private(set) var inputDevices: [AudioDevice] = []
    private var audioApps: [AudioPlayingApp] = []

    /// Çalanlar ve — susmuş olsalar bile geri alınabilsin diye — seviyesi
    /// değiştirilmiş olanlar.
    var playingApps: [AudioPlayingApp] {
        audioApps.filter { $0.isPlaying || PerAppVolumeController.shared.isAdjusted($0.id) }
    }

    /// 0…1. Cihaz seviye ayarını desteklemiyorsa (bazı HDMI/dijital
    /// çıkışlar) `nil` — kayan çubuk yerine açıklama gösterilir.
    private(set) var outputVolume: Double?
    private(set) var isOutputMuted = false
    /// Mikrofon seviyesi, 0…1; ayarlanamıyorsa `nil`.
    private(set) var inputVolume: Double?

    private var subscribers = 0
    /// Blok da saklanıyor: `AudioObjectRemovePropertyListenerBlock` dinleyiciyi
    /// **blok kimliğiyle** eşleştiriyor. Kaldırırken yeni bir kapanış vermek
    /// hiçbir şeyi kaldırmaz — eskiler birikir ve her değişiklikte hepsi
    /// birden ateşlenir.
    private var listeners: [(object: AudioObjectID, address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = []
    /// Cihaza özel dinleyicilerin (seviye, sessiz) bağlı olduğu çıkış/giriş.
    /// Varsayılan değişmediği sürece yeniden kurulmaları gerekmiyor.
    private var listenedOutputDevice: AudioObjectID?
    private var listenedInputDevice: AudioObjectID?
    private var listenedProcesses: Set<AudioObjectID> = []
    /// Çalma değişimleri bildirimle geliyor; seyrek yoklama yalnızca
    /// kaçırılan bir bildirime karşı.
    private var pollTask: _Concurrency.Task<Void, Never>?
    private static let pollInterval: Duration = .seconds(3)

    private init() {}

    // MARK: - Yaşam döngüsü

    func start() {
        subscribers += 1
        guard subscribers == 1 else { return }

        refreshDevices()
        refreshVolume()
        installListeners()
        refreshPlayingApps()

        pollTask = _Concurrency.Task { [weak self] in
            while !_Concurrency.Task.isCancelled {
                try? await _Concurrency.Task.sleep(for: Self.pollInterval)
                guard !_Concurrency.Task.isCancelled else { return }
                self?.refreshPlayingApps()
            }
        }
    }

    func stop() {
        subscribers = max(subscribers - 1, 0)
        guard subscribers == 0 else { return }

        pollTask?.cancel()
        pollTask = nil
        removeListeners()
    }

    // MARK: - Kullanıcı eylemleri

    func setOutputVolume(_ value: Double) {
        guard let device = defaultDevice(scope: .output) else { return }
        var scalar = Float32(min(max(value, 0), 1))
        var address = Self.virtualMainVolumeAddress
        let status = AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar
        )
        // Sessizken seviye değiştirmek sesi geri açar: kullanıcı çubuğu
        // oynattıysa niyeti sesi duymak.
        if status == noErr {
            outputVolume = Double(scalar)
            if isOutputMuted, scalar > 0 { setOutputMuted(false) }
        }
    }

    func setInputVolume(_ value: Double) {
        guard let device = defaultDevice(scope: .input) else { return }
        var scalar = Float32(min(max(value, 0), 1))
        var address = Self.inputVolumeAddress
        if AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar
        ) == noErr {
            inputVolume = Double(scalar)
        }
    }

    func setOutputMuted(_ muted: Bool) {
        guard let device = defaultDevice(scope: .output) else { return }
        var value: UInt32 = muted ? 1 : 0
        var address = Self.address(
            kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput
        )
        guard AudioObjectHasProperty(device, &address) else { return }
        if AudioObjectSetPropertyData(
            device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value
        ) == noErr {
            isOutputMuted = muted
        }
    }

    func selectOutputDevice(_ device: AudioDevice) {
        setDefaultDevice(device.id, selector: kAudioHardwarePropertyDefaultOutputDevice)
        // Sistem sesleri (uyarılar) ayrı bir varsayılan taşıyor; kullanıcı
        // çıkışı değiştirdiğinde ikisinin ayrışması beklenmiyor.
        setDefaultDevice(device.id, selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
        refreshDevices()
        refreshVolume()
    }

    func selectInputDevice(_ device: AudioDevice) {
        setDefaultDevice(device.id, selector: kAudioHardwarePropertyDefaultInputDevice)
        refreshDevices()
        refreshVolume()
    }

    private func setDefaultDevice(_ id: AudioObjectID, selector: AudioObjectPropertySelector) {
        var value = id
        var address = Self.address(selector)
        AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioObjectID>.size), &value
        )
    }

    // MARK: - Okuma

    private func refreshDevices() {
        let all = Self.deviceIDs().filter {
            Self.stringValue($0, kAudioDevicePropertyDeviceUID)?
                .hasPrefix(PerAppVolumeController.deviceUIDPrefix) != true
        }
        let defaultOutput = defaultDevice(scope: .output)
        let defaultInput = defaultDevice(scope: .input)

        outputDevices = all.compactMap { id in
            guard Self.channelCount(id, scope: kAudioObjectPropertyScopeOutput) > 0,
                  let name = Self.name(of: id) else { return nil }
            return AudioDevice(id: id, name: name, isDefault: id == defaultOutput)
        }

        inputDevices = all.compactMap { id in
            guard Self.channelCount(id, scope: kAudioObjectPropertyScopeInput) > 0,
                  let name = Self.name(of: id) else { return nil }
            return AudioDevice(id: id, name: name, isDefault: id == defaultInput)
        }
    }

    private static func readVolume(_ device: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Double? {
        var address = address
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var scalar = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &scalar) == noErr
            ? Double(scalar)
            : nil
    }

    private func refreshVolume() {
        inputVolume = defaultDevice(scope: .input).flatMap { Self.readVolume($0, Self.inputVolumeAddress) }

        guard let device = defaultDevice(scope: .output) else {
            outputVolume = nil
            isOutputMuted = false
            return
        }

        // Dijital çıkışların çoğunda seviye kaynakta değil, cihazda
        // ayarlanıyor (`nil`); uydurma bir çubuk göstermek yanlış olurdu.
        outputVolume = Self.readVolume(device, Self.virtualMainVolumeAddress)

        var muteAddress = Self.address(
            kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput
        )
        if AudioObjectHasProperty(device, &muteAddress) {
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &value) == noErr {
                isOutputMuted = value != 0
            }
        } else {
            isOutputMuted = false
        }
    }

    /// Ses sistemine bağlı süreçler, asıl uygulamalarında toplanmış olarak.
    /// GlassDo'nun kendisi listede yok — kullanıcı için bilgi taşımıyor.
    func refreshPlayingApps() {
        var address = Self.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size
        ) == noErr, size > 0 else {
            updateApps([])
            return
        }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects
        ) == noErr else {
            updateApps([])
            return
        }
        listenToProcesses(Set(objects))

        let ownPID = ProcessInfo.processInfo.processIdentifier
        var apps: [String: AudioPlayingApp] = [:]

        for object in objects {
            guard let pid = Self.pid(of: object), pid != ownPID,
                  let path = Self.hostAppPath(of: pid) else { continue }

            let isPlaying = Self.boolValue(object, kAudioProcessPropertyIsRunningOutput)
            var app = apps[path] ?? AudioPlayingApp(
                id: path,
                name: FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""),
                processObjectIDs: [], isPlaying: false
            )
            app.processObjectIDs.append(object)
            app.isPlaying = app.isPlaying || isPlaying
            apps[path] = app
        }

        updateApps(apps.values.map { app in
            var app = app
            app.processObjectIDs.sort()
            return app
        }.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        })
    }

    private func updateApps(_ apps: [AudioPlayingApp]) {
        if apps != audioApps { audioApps = apps }
        PerAppVolumeController.shared.reconcile(with: apps)
    }

    private static let responsibleFunction = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid"
    ).map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }

    /// Sesi çalan sürecin ait olduğu uygulama paketi. Önce sürecin kendi
    /// yolu: Chrome'u bir komut satırı aracı başlattıysa "sorumlu süreç" o
    /// araç oluyor. Safari'nin ses süreci ise sistemin WebKit'inde yaşıyor;
    /// onu yalnızca sorumlu süreç asıl uygulamaya bağlıyor (genel API'si yok).
    private static func hostAppPath(of pid: pid_t) -> String? {
        for candidate in [pid, responsibleFunction?(pid) ?? -1] where candidate > 0 {
            // Dock'taki bir uygulama başka bir paketin içinde de olsa
            // (Xcode'daki Simulator) kendisi olarak görünsün.
            if let running = NSRunningApplication(processIdentifier: candidate),
               running.activationPolicy == .regular, let url = running.bundleURL {
                return url.path
            }
            var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            let length = proc_pidpath(candidate, &buffer, UInt32(buffer.count))
            guard length > 0 else { continue }
            let path = String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if let host = AppVolume.hostAppPath(forPath: path) { return host }
        }
        return nil
    }

    private enum DeviceScope { case output, input }

    private func defaultDevice(scope: DeviceScope) -> AudioObjectID? {
        var address = Self.address(
            scope == .output
                ? kAudioHardwarePropertyDefaultOutputDevice
                : kAudioHardwarePropertyDefaultInputDevice
        )
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        ) == noErr, device != 0 else { return nil }
        return device
    }

    // MARK: - Değişiklik bildirimleri

    /// Seviye/çıkış değişimini yoklamak yerine CoreAudio'nun kendi
    /// bildirimlerine bağlanıyoruz: kullanıcı klavyeden sesi değiştirdiğinde
    /// ya da kulaklık takıldığında panel anında güncelleniyor.
    private func installListeners() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let systemSelectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice,
        ]
        for selector in systemSelectors {
            addListener(system, Self.address(selector)) { controller in
                controller.refreshAll()
                // Kısılmış uygulamalar yeni çıkışa taşınsın.
                controller.refreshPlayingApps()
            }
        }
        // Burada uygulamalar eşitlenmiyor: kendi geçici aygıtlarımız da bu
        // bildirimi üretiyor, başarısız bir kurulum kendini tetiklerdi.
        addListener(system, Self.address(kAudioHardwarePropertyDevices)) { $0.refreshAll() }
        addListener(system, Self.address(kAudioHardwarePropertyProcessObjectList)) { $0.refreshPlayingApps() }

        installDeviceListeners()
    }

    /// `IsRunningOutput` başlangıçta bildirim göndermiyor, `IsRunning`
    /// gönderiyor.
    private func listenToProcesses(_ processes: Set<AudioObjectID>) {
        guard subscribers > 0 else { return }
        for gone in listenedProcesses.subtracting(processes) { removeListeners(matching: gone) }
        for new in processes.subtracting(listenedProcesses) {
            for selector in [kAudioProcessPropertyIsRunning, kAudioProcessPropertyIsRunningOutput] {
                addListener(new, Self.address(selector)) { $0.refreshPlayingApps() }
            }
        }
        listenedProcesses = processes
    }

    private func refreshAll() {
        refreshDevices()
        refreshVolume()
        // Varsayılan çıkış değiştiyse cihaza bağlı dinleyiciler
        // yanlış nesneye bakıyor; yalnızca onlar taşınıyor.
        installDeviceListeners()
    }

    /// Seviye ve sessiz dinleyicileri o anki varsayılan cihazlara bağlı.
    /// Yalnızca cihaz gerçekten değiştiğinde yeniden kuruluyorlar — her
    /// bildirimde hepsini söküp takmak, dinleyicilerin katlanarak
    /// çoğalmasına yol açıyordu.
    private func installDeviceListeners() {
        let output = defaultDevice(scope: .output)
        let input = defaultDevice(scope: .input)
        guard output != listenedOutputDevice || input != listenedInputDevice else { return }

        // Çıkış ve giriş aynı cihaz olabilir; ikisi birlikte yenileniyor.
        for previous in [listenedOutputDevice, listenedInputDevice].compactMap({ $0 }) {
            removeListeners(matching: previous)
        }
        listenedOutputDevice = output
        listenedInputDevice = input

        if let output {
            addListener(output, Self.virtualMainVolumeAddress) { $0.refreshAll() }
            addListener(output, Self.address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)) {
                $0.refreshAll()
            }
        }
        if let input {
            addListener(input, Self.inputVolumeAddress) { $0.refreshAll() }
        }
    }

    private func addListener(
        _ object: AudioObjectID, _ address: AudioObjectPropertyAddress,
        onChange: @escaping @MainActor (AudioDeviceController) -> Void
    ) {
        var address = address
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                onChange(self)
            }
        }
        if AudioObjectAddPropertyListenerBlock(object, &address, DispatchQueue.main, block) == noErr {
            listeners.append((object, address, block))
        }
    }

    private func removeListeners(matching object: AudioObjectID? = nil) {
        let doomed = listeners.filter { object == nil || $0.object == object }
        for entry in doomed {
            var address = entry.address
            AudioObjectRemovePropertyListenerBlock(
                entry.object, &address, DispatchQueue.main, entry.block
            )
        }
        listeners.removeAll { object == nil || $0.object == object }
        if object == nil {
            listenedOutputDevice = nil
            listenedInputDevice = nil
            listenedProcesses = []
        }
    }

    // MARK: - CoreAudio yardımcıları

    private static let virtualMainVolumeAddress = address(
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        scope: kAudioObjectPropertyScopeOutput
    )
    private static let inputVolumeAddress = address(
        kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        scope: kAudioObjectPropertyScopeInput
    )

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func deviceIDs() -> [AudioObjectID] {
        var address = Self.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size
        ) == noErr, size > 0 else { return [] }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids
        ) == noErr else { return [] }
        return ids
    }

    /// Bir cihazın o yöndeki kanal sayısı — sıfırsa cihaz o yönde
    /// kullanılamaz (mikrofonu çıkış listesinde göstermemek için).
    private static func channelCount(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else {
            return 0
        }

        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, buffer) == noErr else { return 0 }

        let list = UnsafeMutableAudioBufferListPointer(
            buffer.assumingMemoryBound(to: AudioBufferList.self)
        )
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func name(of id: AudioObjectID) -> String? {
        stringValue(id, kAudioObjectPropertyName)
    }

    private static func stringValue(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector
    ) -> String? {
        var address = address(selector)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var value: CFString? = nil
        var size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        return value as String
    }

    private static func pid(of object: AudioObjectID) -> pid_t? {
        var address = address(kAudioProcessPropertyPID)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }

    private static func boolValue(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector
    ) -> Bool {
        var address = address(selector)
        guard AudioObjectHasProperty(object, &address) else { return false }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else {
            return false
        }
        return value != 0
    }
}
