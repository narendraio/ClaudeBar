import AppKit
import Darwin

/// Brings the terminal hosting a Claude session to the front.
///
/// The `claude` process itself isn't a GUI app, so we walk up the parent-PID
/// chain until we hit a process that *is* a running application (Terminal,
/// iTerm, Ghostty, VS Code, Windsurf, …) and activate it.
enum TerminalFocus {
    /// The GUI application hosting the given process (walking up the PID chain).
    static func owningApp(pid: Int) -> NSRunningApplication? {
        var current = pid_t(pid)
        for _ in 0..<16 {
            if let app = NSRunningApplication(processIdentifier: current) { return app }
            guard let parent = parentPID(of: current), parent > 1 else { return nil }
            current = parent
        }
        return nil
    }

    static func focus(pid: Int) {
        guard let app = owningApp(pid: pid) else { return }
        app.unhide()
        app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    }

    private static func parentPID(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        let result = sysctl(&mib, 4, &info, &size, nil, 0)
        guard result == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }
}
