import Foundation
import GlassDoKit

/// Telefonun internetini USB kablosuyla Mac'e verir.
///
/// Android'in USB paylaşımı RNDIS kullanıyor ve macOS'ta sürücüsü yok. Onun
/// yerine telefonda küçük bir SOCKS5 sunucusu (`phone-socks.dex`, kaynağı
/// `Config/phone-internet/Socks.java`) `app_process` ile çalıştırılıyor,
/// `adb forward` ile Mac'e taşınıyor ve etkin ağ hizmetinin SOCKS ayarı ona
/// çevriliyor. Kapatınca eski ayar geri yükleniyor.
@MainActor
@Observable
final class PhoneInternet {
    static let shared = PhoneInternet()

    private(set) var activeSerial: String?
    private(set) var isBusy = false
    private(set) var errorMessage: String?

    private var watchdog: _Concurrency.Task<Void, Never>?

    /// Uygulama çökerse sistem ayarı açık kalmasın diye diske yazılıyor.
    private struct Saved: Codable {
        let serial: String
        let service: String
        let wasEnabled: Bool
        let server: String
        let port: String
    }

    private static let key = "phoneInternet.saved"
    private nonisolated static let port = "1080"
    private nonisolated static let networksetup = URL(filePath: "/usr/sbin/networksetup")

    private static var saved: Saved? {
        get {
            UserDefaults.standard.data(forKey: key)
                .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        }
        set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
        }
    }

    func turnOn(serial: String) async {
        guard !isBusy, activeSerial == nil else { return }
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        // Önceki oturumdan kalan ayar varsa önce geri alınıyor.
        Self.restore()
        do {
            guard let adb = AndroidFileService.adbURL else { throw AndroidFileError.adbMissing }
            guard let dex = Bundle.main.url(forResource: "phone-socks", withExtension: "dex") else {
                throw AndroidFileError.failed("phone-socks.dex")
            }
            try await Self.start(adb: adb, serial: serial, dex: dex)
            activeSerial = serial
            watch(adb: adb, serial: serial)
        } catch {
            errorMessage = error.localizedDescription
            Self.restore()
        }
    }

    func turnOff() {
        watchdog?.cancel()
        watchdog = nil
        activeSerial = nil
        Self.restore()
    }

    /// Kablo çekilir ya da tünel koparsa (adb yeniden başladı, telefondaki
    /// sunucu öldü) proxy açık kalıp Mac'i internetsiz bırakmasın.
    private func watch(adb: URL, serial: String) {
        watchdog = _Concurrency.Task { [weak self] in
            while !_Concurrency.Task.isCancelled {
                try? await _Concurrency.Task.sleep(for: .seconds(3))
                guard !_Concurrency.Task.isCancelled else { return }
                let alive = await _Concurrency.Task.detached {
                    let tunnel = (try? Self.run(adb, ["-s", serial, "forward", "--list"])) ?? ""
                    return tunnel.contains("\(serial) tcp:\(Self.port) ")
                        && (try? Self.run(adb, ["-s", serial, "shell", "pgrep -f '[S]ocks'"])) != nil
                }.value
                guard !_Concurrency.Task.isCancelled else { return }
                if !alive {
                    self?.turnOff()
                    self?.errorMessage = L10n.phoneInternetLost
                }
            }
        }
    }

    private static func start(adb: URL, serial: String, dex: URL) async throws {
        let service = await _Concurrency.Task.detached { activeService() }.value
        let current = try run(networksetup, ["-getsocksfirewallproxy", service])
        func value(_ name: String) -> String {
            current.split(separator: "\n")
                .first { $0.hasPrefix("\(name): ") }
                .map { String($0.dropFirst(name.count + 2)) } ?? ""
        }
        let ours = value("Server") == "127.0.0.1" && value("Port") == port
        saved = Saved(
            serial: serial, service: service,
            wasEnabled: value("Enabled") == "Yes" && !ours,
            server: value("Server"), port: value("Port")
        )

        try await _Concurrency.Task.detached {
            let device = ["-s", serial]
            _ = try run(adb, device + ["push", dex.path, "/data/local/tmp/phone-socks.dex"])
            // Ayrı çağrı: başlatma komutuyla aynı kabukta `pkill` o kabuğu da öldürüyor.
            _ = try? run(adb, device + ["shell", "pkill -f '[S]ocks'"])
            _ = try run(adb, device + [
                "shell",
                "CLASSPATH=/data/local/tmp/phone-socks.dex nohup app_process / Socks >/dev/null 2>&1 &",
            ])
            _ = try run(adb, device + ["forward", "tcp:\(port)", "tcp:\(port)"])
            _ = try run(networksetup, ["-setsocksfirewallproxy", service, "127.0.0.1", port])
            _ = try run(networksetup, ["-setsocksfirewallproxystate", service, "on"])
        }.value
    }

    /// Kaydedilmiş ayarı geri yükler. Uygulama kapanırken de çağrılıyor, bu
    /// yüzden bekletmeden (eşzamanlı) çalışıyor.
    static func restore() {
        guard let saved else { return }
        if saved.wasEnabled {
            _ = try? run(networksetup, ["-setsocksfirewallproxy", saved.service, saved.server, saved.port])
        }
        _ = try? run(networksetup, [
            "-setsocksfirewallproxystate", saved.service, saved.wasEnabled ? "on" : "off",
        ])
        if let adb = AndroidFileService.adbURL {
            _ = try? run(adb, ["-s", saved.serial, "forward", "--remove", "tcp:\(port)"])
            _ = try? run(adb, ["-s", saved.serial, "shell", "pkill -f '[S]ocks'"])
        }
        self.saved = nil
    }

    /// Adresi olan ilk ağ hizmeti; hiçbiri yoksa Wi-Fi.
    private nonisolated static func activeService() -> String {
        let order = (try? run(networksetup, ["-listnetworkserviceorder"])) ?? ""
        var name = ""
        for line in order.split(separator: "\n") {
            if line.hasPrefix("("), let close = line.firstIndex(of: ")"), !line.hasPrefix("(Hardware") {
                name = String(line[line.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            } else if let range = line.range(of: "Device: ") {
                let device = String(line[range.upperBound...].dropLast())
                if !device.isEmpty,
                   (try? run(URL(filePath: "/usr/sbin/ipconfig"), ["getifaddr", device])) != nil {
                    return name
                }
            }
        }
        return "Wi-Fi"
    }

    private nonisolated static func run(_ tool: URL, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw AndroidFileError.failed(output) }
        return output
    }
}
