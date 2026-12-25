import AppKit
import Foundation
import Testing

struct ProcessTerminationTests {
    @Test("Registered XPC and background helpers use SIGTERM, not application quit",
          arguments: [NSApplication.ActivationPolicy.accessory, .prohibited])
    @MainActor func registeredHelper(policy: NSApplication.ActivationPolicy) {
        var applicationRequests = 0
        var processRequests = 0
        let succeeded = ProcessTermination.request(
            activationPolicy: policy,
            quitApplication: { applicationRequests += 1; return false },
            terminateProcess: { processRequests += 1; return true }
        )
        #expect(succeeded)
        #expect(applicationRequests == 0)
        #expect(processRequests == 1)
    }

    @Test("Unregistered command-line processes use the signal path")
    @MainActor func commandLineHelper() {
        #expect(ProcessTermination.request(
            activationPolicy: nil,
            quitApplication: { Issue.record("No application should be asked to quit"); return false },
            terminateProcess: { true }
        ))
    }

    @Test("A regular app refusing to quit is never forcefully signalled")
    @MainActor func regularApplicationVeto() {
        #expect(!ProcessTermination.request(
            activationPolicy: .regular,
            quitApplication: { false },
            terminateProcess: { Issue.record("Must respect a normal application's quit veto"); return true }
        ))
    }

    @Test("Regular applications receive a normal quit request")
    @MainActor func regularApplicationQuit() {
        #expect(ProcessTermination.request(
            activationPolicy: .regular,
            quitApplication: { true },
            terminateProcess: { Issue.record("Must not signal a normal application"); return false }
        ))
    }

    @Test("Self, launchd, and missing processes cannot be terminated")
    @MainActor func protectedProcesses() {
        #expect(!ProcessTermination.request(pid: ProcessInfo.processInfo.processIdentifier))
        #expect(!ProcessTermination.request(pid: 1))
        #expect(!ProcessTermination.request(pid: -1))
    }

    @Test("A disposable owned process actually exits after a termination request")
    @MainActor func ownedChildExits() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        #expect(ProcessTermination.request(pid: child.processIdentifier))
        for _ in 0..<40 {
            if !child.isRunning { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!child.isRunning)
    }
}
