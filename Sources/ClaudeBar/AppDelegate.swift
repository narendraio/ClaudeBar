import AppKit

extension NSTouchBarItem.Identifier {
    static let controlStrip = NSTouchBarItem.Identifier("com.claudebar.controlstrip")
    static let title       = NSTouchBarItem.Identifier("com.claudebar.title")
    static let back        = NSTouchBarItem.Identifier("com.claudebar.back")
    static let usageBtn    = NSTouchBarItem.Identifier("com.claudebar.usageBtn")
    static let sessionsBtn = NSTouchBarItem.Identifier("com.claudebar.sessionsBtn")
    static let currentBtn  = NSTouchBarItem.Identifier("com.claudebar.currentBtn")
    static let dayUsage    = NSTouchBarItem.Identifier("com.claudebar.dayUsage")
    static let weekUsage   = NSTouchBarItem.Identifier("com.claudebar.weekUsage")
    static let total       = NSTouchBarItem.Identifier("com.claudebar.total")
    static let cost        = NSTouchBarItem.Identifier("com.claudebar.cost")
    static let spark       = NSTouchBarItem.Identifier("com.claudebar.spark")
    static let today       = NSTouchBarItem.Identifier("com.claudebar.today")
    static let refresh     = NSTouchBarItem.Identifier("com.claudebar.refresh")
    static let noSessions  = NSTouchBarItem.Identifier("com.claudebar.noSessions")
    static let quit        = NSTouchBarItem.Identifier("com.claudebar.quit")
    // Permission prompt
    static let permCmd     = NSTouchBarItem.Identifier("com.claudebar.permCmd")
    static let permDeny    = NSTouchBarItem.Identifier("com.claudebar.permDeny")
    static let permAllow   = NSTouchBarItem.Identifier("com.claudebar.permAllow")
    static let permAlways  = NSTouchBarItem.Identifier("com.claudebar.permAlways")
    static let doneAnim    = NSTouchBarItem.Identifier("com.claudebar.doneAnim")
    static let compactProg = NSTouchBarItem.Identifier("com.claudebar.compactProg")
}

/// Per-session items get identifiers like "com.claudebar.session.<index>".
private let sessionItemPrefix = "com.claudebar.session."

private func compact(_ n: Int) -> String {
    let d = Double(n)
    if n >= 1_000_000 { return String(format: "%.2fM", d / 1_000_000) }
    if n >= 1_000     { return String(format: "%.1fK", d / 1_000) }
    return "\(n)"
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate {
    private let store = UsageStore()

    private var controlStripItem: NSCustomTouchBarItem!
    private var currentBar: NSTouchBar?

    // Recreated for each Usage screen so a view never lives in two bars at once.
    private var totalField = AppDelegate.label("—", 15, .bold)
    private var costField  = AppDelegate.label("—", 13, .regular)
    private var todayField = AppDelegate.label("—", 13, .regular)
    private var spark = SparklineView()

    private var sessions: [Session] = []
    private enum Screen { case none, menu, usage, sessions, current }
    private var screen: Screen = .none

    // Live in-place refs for the Sessions screen auto-refresh.
    private var sessionRefs: [Int: (bar: ContextBarView, name: NSTextField, pct: NSTextField)] = [:]

    // Permission prompt state
    private var permissionBar: NSTouchBar?
    private var currentRequest: PermissionRequest?
    private var answered = Set<String>()
    private var permTimer: Timer?

    // Live status icon state
    private enum IconState { case idle, busy, attention, pending }
    private var iconState: IconState = .idle
    private var anyBusy = false
    private var attention = false   // a session finished and is waiting on you
    private var statusTimer: Timer?

    // Busy "mascot hop" animation on the Control Strip icon
    private var busyTimer: Timer?
    private var busyPhase: CGFloat = 0

    // "Done" full-bar animation
    private var animationBar: NSTouchBar?
    private var doneAnimView: DoneAnimationView?

    // "Compacting conversation…" progress bar
    private var compactionBar: NSTouchBar?
    private var compactionView: CompactionProgressView?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.onUpdate = { [weak self] in
            guard let self else { return }
            self.updateUsageViews()
            if self.screen == .current { self.present(self.makeCurrentBar()) }
        }

        let item = NSCustomTouchBarItem(identifier: .controlStrip)
        let button = NSButton(image: Self.icon(size: 22) ?? NSImage(),
                              target: self, action: #selector(showMenu))
        button.imagePosition = .imageOnly
        button.bezelStyle = .texturedRounded
        item.view = button
        controlStripItem = item

        ControlStrip.addSystemTrayItem(item)
        ControlStrip.setPresence(.controlStrip, visible: true)
        ControlStrip.showsCloseBox(true)

        store.refresh()

        // Watch for permission requests from the PreToolUse hook.
        Permissions.ensureDir()
        permTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            self?.pollPermissions()
        }

        // Reflect live session state in the Control Strip icon; process events;
        // refresh the Sessions screen in place when it's open.
        statusTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.anyBusy = Sessions.anyBusy()
            if self.anyBusy { self.attention = false }   // new work started
            self.processEvents()
            if self.screen == .sessions { self.refreshSessionsInPlace() }
            self.updateStatusIcon()
        }
    }

    private func updateStatusIcon() {
        let state: IconState
        if currentRequest != nil { state = .pending }
        else if attention { state = .attention }
        else if anyBusy { state = .busy }
        else { state = .idle }

        if state == .busy {            // mascot hops while Claude works
            startBusyAnimation()
            iconState = .busy
            return
        }
        stopBusyAnimation()
        guard state != iconState else { return }
        iconState = state
        setIcon(Self.statusIcon(state))
    }

    private func setIcon(_ image: NSImage) {
        (controlStripItem.view as? NSButton)?.image = image
    }

    private func startBusyAnimation() {
        guard busyTimer == nil else { return }
        busyPhase = 0
        busyTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.busyPhase += 0.18
            self.setIcon(Self.mascotIcon(phase: self.busyPhase))
        }
    }

    private func stopBusyAnimation() {
        busyTimer?.invalidate()
        busyTimer = nil
    }

    func applicationWillTerminate(_ notification: Notification) {
        ControlStrip.setPresence(.controlStrip, visible: false)
    }

    // MARK: Navigation

    private func present(_ bar: NSTouchBar) {
        dismissCurrent()   // replace, don't stack — so the ✕ closes in one tap
        currentBar = bar
        ControlStrip.showsCloseBox(true)
        ControlStrip.presentModal(bar, for: .controlStrip)
    }

    private func dismissCurrent() {
        if let bar = currentBar { ControlStrip.dismissModal(bar) }
        currentBar = nil
    }

    @objc private func showMenu() {
        attention = false           // acknowledged
        screen = .menu
        present(makeMenuBar())
    }

    @objc private func showUsage() {
        screen = .usage
        present(makeUsageBar())
        updateUsageViews()
        store.refresh()
    }

    @objc private func showSessions() {
        screen = .sessions
        present(makeSessionsBar())
    }

    @objc private func showCurrent() {
        screen = .current
        present(makeCurrentBar())
        store.refresh()             // refresh daily/weekly; onUpdate rebuilds the columns
    }

    // MARK: Permission prompt

    private func pollPermissions() {
        let next = Permissions.pending().first { !answered.contains($0.id) }
        if let req = next {
            if currentRequest?.id != req.id { presentPermission(req) }
        } else if currentRequest != nil {
            // Hook withdrew the request (timed out / cancelled) — clear the prompt.
            dismissPermission()
        }
        // Forget answered ids once the hook has removed their request files.
        answered = answered.filter { Permissions.requestExists($0) }
        updateStatusIcon()
    }

    private func presentPermission(_ req: PermissionRequest) {
        dismissCompaction()
        dismissCurrent()   // a permission interrupts whatever screen is open
        currentRequest = req
        let bar = NSTouchBar(); bar.delegate = self
        bar.defaultItemIdentifiers = [.permCmd, .flexibleSpace, .permDeny, .permAllow, .permAlways]
        permissionBar = bar
        ControlStrip.showsCloseBox(false)   // force an explicit Allow/Deny choice
        ControlStrip.presentModal(bar, for: .controlStrip)
        NSSound(named: "Funk")?.play()
    }

    private func dismissPermission() {
        if let bar = permissionBar { ControlStrip.dismissModal(bar) }
        permissionBar = nil
        currentRequest = nil
        ControlStrip.showsCloseBox(true)
        restorePresence()
    }

    /// Re-assert the persistent Control Strip icon after a programmatic
    /// dismissal (dismissing a modal can otherwise drop the tray item).
    private func restorePresence() {
        ControlStrip.setPresence(.controlStrip, visible: true)
    }

    @objc private func allowTapped() { resolvePermission(allow: true) }
    @objc private func denyTapped()  { resolvePermission(allow: false) }
    @objc private func alwaysTapped() {
        if let cmd = currentRequest?.command { Permissions.allowAlways(cmd) }
        resolvePermission(allow: true)
    }

    private func resolvePermission(allow: Bool) {
        guard let req = currentRequest else { return }
        Permissions.decide(req.id, allow: allow)
        answered.insert(req.id)
        dismissPermission()
    }

    /// Commands that warrant a second look.
    static func isRisky(_ command: String) -> Bool {
        let c = " " + command.lowercased() + " "
        let needles = ["rm -rf", "rm -fr", "rm -r ", " sudo ", "git push --force",
                       "git push -f", "reset --hard", "mkfs", "dd if=", "> /dev/",
                       ":(){", "| sh", "| bash", "curl ", "wget ", "chmod 777",
                       "chmod -r", "killall", "shutdown", "diskutil erase"]
        return needles.contains { c.contains($0) }
    }

    // MARK: Current usage (mirrors `/usage`)

    /// One subscription-limit metric on a single line so it fits the ~30px
    /// Touch Bar: "Session  ▓▓▓░ 95%  · resets 1:10 PM".
    private func limitColumn(title: String, window: RateWindow?) -> NSView {
        let name = Self.label(title, 12, .semibold)

        guard let w = window else {
            let note = Self.label("—  send a prompt", 12, .regular)
            note.textColor = .secondaryLabelColor
            let row = NSStackView(views: [name, note])
            row.orientation = .horizontal; row.spacing = 6; row.alignment = .centerY
            return row
        }

        let frac = max(0, min(1, w.usedPercent / 100))
        let bar = ContextBarView()
        bar.fraction = CGFloat(frac)
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: 70).isActive = true
        bar.heightAnchor.constraint(equalToConstant: 8).isActive = true

        let pct = Self.label("\(Int(w.usedPercent.rounded()))%", 13, .bold)
        if frac >= 1.0 { pct.textColor = .systemRed }
        else if frac >= 0.8 { pct.textColor = .systemYellow }

        let resets = Self.caption("· resets " + Self.resetFormatted(w.resetsAt))

        let row = NSStackView(views: [name, bar, pct, resets])
        row.orientation = .horizontal
        row.spacing = 6
        row.alignment = .centerY
        return row
    }

    /// "1:09 PM" if it resets today, otherwise "Jun 1, 7:30 AM".
    private static func resetFormatted(_ date: Date) -> String {
        let f = DateFormatter()
        if Calendar.current.isDateInToday(date) {
            f.dateFormat = "h:mm a"
        } else {
            f.dateFormat = "MMM d, h:mm a"
        }
        return f.string(from: date)
    }

    // MARK: "Your turn" events

    private func processEvents() {
        let dir = Permissions.base.appendingPathComponent("events", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in files where url.pathExtension == "json" {
            defer { try? FileManager.default.removeItem(at: url) }
            guard let data = try? Data(contentsOf: url),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            let type = (o["type"] as? String) ?? "stop"
            let folder = (o["folder"] as? String) ?? ""
            let sessionId = (o["session_id"] as? String) ?? ""

            if type == "compact" {
                presentCompaction(folder: folder)
                continue
            }

            // Skip if you're already looking at that session's terminal.
            if let pid = Sessions.pid(forSession: sessionId),
               let app = TerminalFocus.owningApp(pid: pid),
               app.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier {
                continue
            }
            attention = true
            presentDoneAnimation(folder: folder)
        }
    }

    private func presentCompaction(folder: String) {
        guard currentRequest == nil else { return }   // don't interrupt a prompt
        dismissCompaction()                            // restart if one's already up
        dismissCurrent()
        screen = .none

        let view = CompactionProgressView(frame: .zero)
        compactionView = view

        let bar = NSTouchBar(); bar.delegate = self
        bar.defaultItemIdentifiers = [.compactProg]
        compactionBar = bar
        ControlStrip.showsCloseBox(true)   // let the user dismiss it early
        ControlStrip.presentModal(bar, for: .controlStrip)
        view.begin()

        // No completion event exists for compaction; auto-dismiss after a
        // generous window so the bar never lingers.
        Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            self?.dismissCompaction()
        }
    }

    private func dismissCompaction() {
        guard compactionBar != nil else { return }
        compactionView?.end()
        if let bar = compactionBar { ControlStrip.dismissModal(bar) }
        compactionBar = nil
        compactionView = nil
        ControlStrip.showsCloseBox(true)
        restorePresence()
    }

    private func presentDoneAnimation(folder: String) {
        guard animationBar == nil, currentRequest == nil else { return }  // don't interrupt a prompt
        dismissCompaction()   // a finished turn means compaction (if any) is over
        dismissCurrent()
        screen = .none

        let view = DoneAnimationView(frame: .zero)
        view.folder = folder
        doneAnimView = view

        let bar = NSTouchBar(); bar.delegate = self
        bar.defaultItemIdentifiers = [.doneAnim]
        animationBar = bar
        ControlStrip.showsCloseBox(false)
        ControlStrip.presentModal(bar, for: .controlStrip)
        view.begin()
        NSSound(named: "Glass")?.play()

        Timer.scheduledTimer(withTimeInterval: view.duration + 0.15, repeats: false) { [weak self] _ in
            guard let self else { return }
            if let bar = self.animationBar { ControlStrip.dismissModal(bar) }
            self.animationBar = nil
            self.doneAnimView = nil
            ControlStrip.showsCloseBox(true)
            self.restorePresence()
        }
    }

    // MARK: Touch Bars

    private func makeMenuBar() -> NSTouchBar {
        let bar = NSTouchBar(); bar.delegate = self
        bar.defaultItemIdentifiers = [.title, .flexibleSpace, .usageBtn, .sessionsBtn,
                                      .currentBtn, .flexibleSpace, .quit]
        return bar
    }

    private func makeCurrentBar() -> NSTouchBar {
        let bar = NSTouchBar(); bar.delegate = self
        bar.defaultItemIdentifiers = [.back, .flexibleSpace, .dayUsage,
                                      .flexibleSpace, .weekUsage, .flexibleSpace, .refresh]
        return bar
    }

    private func makeUsageBar() -> NSTouchBar {
        totalField = Self.label("—", 15, .bold)
        costField  = Self.label("—", 13, .regular)
        todayField = Self.label("—", 13, .regular)
        spark = SparklineView()
        let bar = NSTouchBar(); bar.delegate = self
        bar.defaultItemIdentifiers = [.back, .total, .cost, .spark, .today,
                                      .flexibleSpace, .refresh]
        return bar
    }

    private func makeSessionsBar() -> NSTouchBar {
        sessions = Sessions.running()
        sessionRefs.removeAll()
        let sessionIDs = sessions.indices.map {
            NSTouchBarItem.Identifier(sessionItemPrefix + "\($0)")
        }
        let bar = NSTouchBar(); bar.delegate = self
        bar.defaultItemIdentifiers = [.back, .flexibleSpace]
            + (sessionIDs.isEmpty ? [.noSessions] : sessionIDs)
            + [.flexibleSpace, .refresh]
        return bar
    }

    func touchBar(_ touchBar: NSTouchBar,
                  makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case .title:
            let stack = NSStackView(views: [
                NSImageView(image: Self.icon(size: 18) ?? NSImage()),
                Self.label("Claude Code", 13, .semibold)])
            stack.spacing = 5
            return wrap(identifier, stack)

        case .back:
            let b = NSButton(title: "Menu",
                             image: Self.symbol("chevron.left") ?? NSImage(),
                             target: self, action: #selector(showMenu))
            b.imagePosition = .imageLeading
            return wrap(identifier, b)

        case .usageBtn:
            let b = NSButton(title: "  Usage",
                             image: Self.symbol("chart.bar.fill") ?? NSImage(),
                             target: self, action: #selector(showUsage))
            b.imagePosition = .imageLeading
            return wrap(identifier, b)

        case .sessionsBtn:
            let n = Sessions.running().count
            let b = NSButton(title: "  Sessions (\(n))",
                             image: Self.symbol("bolt.horizontal.fill") ?? NSImage(),
                             target: self, action: #selector(showSessions))
            b.imagePosition = .imageLeading
            return wrap(identifier, b)

        case .currentBtn:
            let b = NSButton(title: "  Current Usage",
                             image: Self.symbol("gauge.with.needle") ?? NSImage(),
                             target: self, action: #selector(showCurrent))
            b.imagePosition = .imageLeading
            return wrap(identifier, b)

        case .total: return wrap(identifier, stacked(totalField, Self.caption("30-day tokens")))
        case .cost:  return wrap(identifier, stacked(costField,  Self.caption("est. cost")))
        case .today: return wrap(identifier, stacked(todayField, Self.caption("today")))

        case .spark:
            spark.translatesAutoresizingMaskIntoConstraints = false
            spark.widthAnchor.constraint(equalToConstant: 170).isActive = true
            spark.heightAnchor.constraint(equalToConstant: 24).isActive = true
            return wrap(identifier, spark)

        case .noSessions:
            return wrap(identifier, Self.label("No running sessions", 13, .regular))

        case .refresh:
            let b = NSButton(image: Self.symbol("arrow.clockwise") ?? NSImage(),
                             target: self, action: #selector(refreshTapped))
            return wrap(identifier, b)

        case .quit:
            return wrap(identifier, NSButton(title: "Quit", target: self,
                                             action: #selector(quitTapped)))

        case .permCmd:
            let command = currentRequest?.command ?? ""
            let risky = Self.isRisky(command)
            let cmd = Self.label((risky ? "⚠ " : "$ ") + command, 14, .regular)
            cmd.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
            cmd.textColor = risky ? .systemRed : .white
            cmd.lineBreakMode = .byTruncatingMiddle
            cmd.cell?.truncatesLastVisibleLine = true
            cmd.translatesAutoresizingMaskIntoConstraints = false
            cmd.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
            return wrap(identifier, cmd)

        case .permDeny:
            return wrap(identifier, Self.actionButton("Deny", symbol: "xmark.circle.fill",
                                                      color: .systemRed, target: self,
                                                      action: #selector(denyTapped)))
        case .permAllow:
            return wrap(identifier, Self.actionButton("Allow", symbol: "checkmark.circle.fill",
                                                      color: .systemGreen, target: self,
                                                      action: #selector(allowTapped)))
        case .permAlways:
            return wrap(identifier, Self.actionButton("Always", symbol: "infinity.circle.fill",
                                                      color: .systemBlue, target: self,
                                                      action: #selector(alwaysTapped)))

        case .doneAnim:
            let view = doneAnimView ?? DoneAnimationView(frame: .zero)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: 520).isActive = true
            view.heightAnchor.constraint(equalToConstant: 30).isActive = true
            return wrap(identifier, view)

        case .compactProg:
            let view = compactionView ?? CompactionProgressView(frame: .zero)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: 560).isActive = true
            view.heightAnchor.constraint(equalToConstant: 30).isActive = true
            return wrap(identifier, view)

        case .dayUsage:
            let limits = RateLimits.current()
            return wrap(identifier, limitColumn(title: "Session", window: limits.session))
        case .weekUsage:
            let limits = RateLimits.current()
            return wrap(identifier, limitColumn(title: "Week", window: limits.week))

        default:
            // Per-session item: "com.claudebar.session.<index>"
            guard identifier.rawValue.hasPrefix(sessionItemPrefix),
                  let idx = Int(identifier.rawValue.dropFirst(sessionItemPrefix.count)),
                  idx < sessions.count else { return nil }
            return wrap(identifier, sessionView(sessions[idx]))
        }
    }

    // MARK: Actions

    @objc private func sessionTapped(_ sender: NSButton) {
        TerminalFocus.focus(pid: sender.tag)
        if let bar = currentBar { ControlStrip.dismissModal(bar) }
        screen = .none
        restorePresence()
    }

    @objc private func refreshTapped() {
        switch screen {
        case .sessions: showSessions()
        case .current:  showCurrent()
        default:        showUsage()
        }
    }

    @objc private func quitTapped() {
        if let bar = currentBar { ControlStrip.dismissModal(bar) }
        NSApp.terminate(nil)
    }

    private func updateUsageViews() {
        totalField.stringValue = compact(store.totalTokens)
        costField.stringValue  = String(format: "$%.2f", store.totalCost)
        todayField.stringValue = compact(store.todayTokens)
        spark.values = Array(store.days.suffix(14)).map(\.totalTokens)
    }

    /// Update the open Sessions screen without re-presenting (live context bars).
    private func refreshSessionsInPlace() {
        let live = Sessions.running()
        // Membership changed → rebuild the bar so items match.
        if Set(live.map(\.pid)) != Set(sessionRefs.keys) {
            present(makeSessionsBar())
            return
        }
        for s in live {
            guard let ref = sessionRefs[s.pid] else { continue }
            let busy = s.status == "busy"
            ref.bar.fraction = CGFloat(s.contextFraction)
            ref.name.stringValue = (busy ? "● " : "○ ") + s.folder
            ref.name.textColor = busy ? .systemGreen : .white
            ref.pct.stringValue = s.contextTokens > 0
                ? "\(Int((s.contextFraction * 100).rounded()))%" : "—"
        }
    }

    // MARK: Session item view

    private func sessionView(_ s: Session) -> NSView {
        let busy = s.status == "busy"

        let name = Self.label((busy ? "● " : "○ ") + s.folder, 12, .semibold)
        name.textColor = busy ? .systemGreen : .white

        let bar = ContextBarView()
        bar.fraction = CGFloat(s.contextFraction)
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: 64).isActive = true
        bar.heightAnchor.constraint(equalToConstant: 6).isActive = true

        let pctText = s.contextTokens > 0
            ? "\(Int((s.contextFraction * 100).rounded()))%"
            : "—"
        let pct = Self.label(pctText, 10, .regular)
        pct.textColor = .secondaryLabelColor

        let gauge = NSStackView(views: [bar, pct])
        gauge.orientation = .horizontal
        gauge.spacing = 5
        gauge.alignment = .centerY

        sessionRefs[s.pid] = (bar: bar, name: name, pct: pct)

        let content = stacked(name, gauge)
        content.translatesAutoresizingMaskIntoConstraints = false

        // Wrap in a borderless button so tapping focuses the session's terminal.
        let button = NSButton(title: "", target: self, action: #selector(sessionTapped(_:)))
        button.isBordered = false
        button.tag = s.pid
        button.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 6),
            content.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -6),
            content.topAnchor.constraint(equalTo: button.topAnchor),
            content.bottomAnchor.constraint(equalTo: button.bottomAnchor)])
        return button
    }

    // MARK: View helpers

    private func wrap(_ id: NSTouchBarItem.Identifier, _ view: NSView) -> NSCustomTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: id)
        item.view = view
        return item
    }

    private func stacked(_ top: NSView, _ bottom: NSView) -> NSStackView {
        let s = NSStackView(views: [top, bottom])
        s.orientation = .vertical
        s.spacing = 0
        s.alignment = .leading
        return s
    }

    static func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> NSTextField {
        let f = NSTextField(labelWithString: text)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = .white
        return f
    }

    static func caption(_ text: String) -> NSTextField {
        let f = NSTextField(labelWithString: text)
        f.font = .systemFont(ofSize: 9, weight: .regular)
        f.textColor = .secondaryLabelColor
        return f
    }

    static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    /// A filled, colored button with an icon and a text label.
    static func actionButton(_ title: String, symbol name: String, color: NSColor,
                             target: AnyObject, action: Selector) -> NSButton {
        let b = NSButton(title: " " + title, image: symbol(name) ?? NSImage(),
                         target: target, action: action)
        b.imagePosition = .imageLeading
        b.bezelColor = color
        b.contentTintColor = .white
        return b
    }

    private static let mascotRaw: NSImage? = {
        guard let url = Bundle.main.url(forResource: "working", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    /// One frame of the mascot hopping in place (for the busy icon).
    private static func mascotIcon(phase: CGFloat, size: CGFloat = 24) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        if let raw = mascotRaw {
            let aspect = raw.size.width / max(1, raw.size.height)
            let drawW = size
            let drawH = drawW / aspect
            let hop = abs(sin(phase))                         // 0…1
            let yOff = hop * (size * 0.16)
            let squash = 1 - (1 - hop) * 0.18
            raw.draw(in: NSRect(x: (size - drawW) / 2, y: yOff, width: drawW, height: drawH * squash))
        }
        img.unlockFocus()
        return img
    }

    static func icon(size: CGFloat) -> NSImage? {
        guard let url = Bundle.main.url(forResource: "claudecode", withExtension: "png"),
              let raw = NSImage(contentsOf: url) else { return nil }
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        raw.draw(in: NSRect(x: 0, y: 0, width: size, height: size),
                 from: .zero, operation: .sourceOver, fraction: 1)
        img.unlockFocus()
        return img
    }

    /// The Control Strip icon with a status dot: green = busy, red = waiting.
    private static func statusIcon(_ state: IconState, size: CGFloat = 22) -> NSImage {
        let base = icon(size: size) ?? NSImage(size: NSSize(width: size, height: size))
        guard state != .idle else { return base }
        let color: NSColor
        switch state {
        case .pending:   color = .systemRed
        case .attention: color = .systemBlue
        default:         color = .systemGreen
        }

        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        base.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        let d = size * 0.5
        let dot = NSRect(x: size - d, y: 0, width: d, height: d)
        NSColor.black.withAlphaComponent(0.85).setFill()
        NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
        color.setFill()
        NSBezierPath(ovalIn: dot).fill()
        img.unlockFocus()
        return img
    }
}
