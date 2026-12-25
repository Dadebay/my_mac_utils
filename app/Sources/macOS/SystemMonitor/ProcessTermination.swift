import AppKit
import Darwin

/// Dock applications receive a normal quit request; XPC services and other
/// helpers need SIGTERM even when NSRunningApplication recognizes them.
@MainActor
enum ProcessTermination {
    static func request(pid: pid_t) -> Bool {
        guard let name = ProcessSafety.processName(pid),
              ProcessSafety.canTerminate(pid: pid, name: name) else { return false }
        let application = NSRunningApplication(processIdentifier: pid)
        return request(
            activationPolicy: application?.activationPolicy,
            quitApplication: { application?.terminate() ?? false },
            terminateProcess: { kill(pid, SIGTERM) == 0 }
        )
    }

    // Kept separate so the accessory/XPC regression can be tested without
    // terminating a real virtual machine or a user's application.
    static func request(
        activationPolicy: NSApplication.ActivationPolicy?,
        quitApplication: () -> Bool,
        terminateProcess: () -> Bool
    ) -> Bool {
        if activationPolicy == .regular {
            // A normal app may refuse to quit while asking to save work.
            return quitApplication()
        }
        return terminateProcess()
    }
}
