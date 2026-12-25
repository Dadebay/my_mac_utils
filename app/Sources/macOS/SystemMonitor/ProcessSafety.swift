import Darwin
import Foundation

/// Bir süreci sonlandırmanın güvenli olup olmadığına karar veren ortak
/// kurallar.
///
/// Hem bellek panelinin süreç listesi hem ağ panelinin "en çok kullananlar"
/// listesi aynı soruyu soruyor. İki yerde ayrı ayrı yazılsaydı korunan
/// isimler listesi zamanla birbirinden ayrışırdı — biri güncellenip öteki
/// unutulurdu.
enum ProcessSafety {

    /// Sonlandırılırsa oturumu kullanılamaz hâle getiren süreçler.
    ///
    /// Root'a ait olanların çoğu zaten `isOwnedByCurrentUser` kapısından
    /// geçemiyor; bunlar kullanıcının kendi oturumunda çalışıp yine de
    /// vazgeçilmez olanlar.
    static let protectedNames: Set<String> = [
        "WindowServer", "loginwindow", "Dock", "Finder", "SystemUIServer", "launchd",
    ]

    /// Süreç bu kullanıcıya mı ait?
    ///
    /// Root'a ait bir sürece sinyal göndermek `EPERM` ile başarısız oluyor.
    /// Denemeden önce bilmek gerekiyor: yoksa düğme etkin görünür, basılır
    /// ve hiçbir şey olmaz — kullanıcı da uygulamanın bozuk olduğunu
    /// düşünür.
    static func isOwnedByCurrentUser(_ pid: pid_t) -> Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]

        let result = sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0)
        guard result == 0, size > 0 else { return false }

        return info.kp_eproc.e_ucred.cr_uid == getuid()
    }

    /// Bu süreç sonlandırılabilir mi?
    ///
    /// - `launchd` (PID 1) hiçbir koşulda.
    /// - GlassDo'nun kendisi hiçbir koşulda.
    /// - Oturumun ayakta durmasını sağlayan süreçler hiçbir koşulda.
    /// - Bu kullanıcıya ait olmayanlar: teknik olarak imkânsız.
    static func canTerminate(pid: pid_t, name: String) -> Bool {
        guard pid > 1, pid != ProcessInfo.processInfo.processIdentifier else { return false }
        guard !protectedNames.contains(name) else { return false }
        return isOwnedByCurrentUser(pid)
    }

    static func isRunning(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    static func processName(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func hasAnotherProcess(named name: String, excluding pid: pid_t) -> Bool {
        ProcessMetrics.allProcessIDs().contains { candidate in
            candidate != pid && processName(candidate) == name
        }
    }
}
