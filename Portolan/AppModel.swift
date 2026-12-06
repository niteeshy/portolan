import AppKit
import Observation

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var ports: [PortRecord] = []
    var tasks: [TerminalTask] = []
    var selection: String?
    var query = ""
    var showSystem = false
    var scanError: String?
    var actionError: String?
    var notice: String?
    var hasLoaded = false
    var pendingStop: Set<Int32> = []

    var error: String? { actionError ?? scanError }

    @ObservationIgnored private var started = false
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var scanAgain = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var actionErrorPID: Int32?
    @ObservationIgnored let status = StatusController()

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        status.install(model: self)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func refresh(userInitiated: Bool = false) {
        if userInitiated {
            actionError = nil
            actionErrorPID = nil
        }
        if scanTask != nil {
            scanAgain = true
            return
        }
        scanTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Scanner.scan()
            }.value
            apply(result)
            scanTask = nil
            if scanAgain {
                scanAgain = false
                refresh()
            }
        }
    }

    func dismissError() {
        actionError = nil
        actionErrorPID = nil
        scanError = nil
    }

    func filteredPorts() -> [PortRecord] {
        ports.filter { port in
            if !showSystem && port.isSystem { return false }
            return matches(query, port.title, port.subtitle, port.commandLine, port.use?.label, port.use?.detail, port.interference?.label, port.interference?.detail, port.cwd, port.user, port.bindText, String(port.port))
        }
    }

    func filteredTasks() -> [TerminalTask] {
        tasks.filter { task in
            matches(query, task.title, task.subtitle, task.commandLine, task.cwd, task.user, task.tty, String(task.pid))
        }
    }

    var selectedPort: PortRecord? {
        guard let selection else { return nil }
        return filteredPorts().first { $0.id == selection }
    }

    var selectedTask: TerminalTask? {
        guard let selection else { return nil }
        return filteredTasks().first { $0.id == selection }
    }

    var summary: String {
        if let notice { return notice }
        let visiblePorts = filteredPorts()
        let visibleTasks = filteredTasks()
        let exposed = visiblePorts.filter(\.isExposed).count
        var parts: [String] = []
        parts.append(visiblePorts.count == 1 ? "1 port" : "\(visiblePorts.count) ports")
        if exposed > 0 {
            parts.append(exposed == 1 ? "1 on the network" : "\(exposed) on the network")
        }
        if !visibleTasks.isEmpty {
            parts.append(visibleTasks.count == 1 ? "1 terminal task" : "\(visibleTasks.count) terminal tasks")
        }
        if !showSystem {
            let hidden = ports.filter(\.isSystem).count
            if hidden > 0 {
                parts.append(hidden == 1 ? "1 system hidden" : "\(hidden) system hidden")
            }
        }
        return parts.joined(separator: " · ")
    }

    var menuSummary: String {
        let mine = ports.filter { !$0.isSystem }
        let exposed = mine.filter(\.isExposed).count
        if mine.isEmpty && tasks.isEmpty { return "Nothing listening" }
        var parts: [String] = []
        if !mine.isEmpty {
            parts.append(mine.count == 1 ? "1 port" : "\(mine.count) ports")
        }
        if exposed > 0 {
            parts.append(exposed == 1 ? "1 on the network" : "\(exposed) on the network")
        }
        if !tasks.isEmpty {
            parts.append(tasks.count == 1 ? "1 terminal task" : "\(tasks.count) terminal tasks")
        }
        return parts.joined(separator: " · ")
    }

    var badgeCount: Int {
        ports.filter { !$0.isSystem }.count + tasks.count
    }

    func copy(_ text: String, fromMenu: Bool = false) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notice = "Copied \(text)"
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .milliseconds(1400))
            if notice == "Copied \(text)" { notice = nil }
        }
        if fromMenu { status.flashCopied() }
    }

    func copyItem(id: String, fromMenu: Bool) {
        if let port = ports.first(where: { $0.id == id }) {
            copy(port.copyText, fromMenu: fromMenu)
            selection = id
        } else if let task = tasks.first(where: { $0.id == id }) {
            copy(task.commandLine, fromMenu: fromMenu)
            selection = id
        }
    }

    func reveal(path: String) {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    func open(url: URL) {
        NSWorkspace.shared.open(url)
    }

    func stop(pid: Int32, name: String, force: Bool) {
        actionError = nil
        actionErrorPID = nil
        let signal = force ? SIGKILL : SIGTERM
        if kill(pid, signal) != 0 {
            let code = errno
            let reason = String(cString: strerror(code))
            let punctuated = reason.hasSuffix(".") || reason.hasSuffix("!") || reason.hasSuffix("?")
                ? reason
                : "\(reason)."
            actionError = "Couldn’t stop \(name). \(punctuated) Refresh and try again."
            actionErrorPID = pid
            return
        }
        if force {
            pendingStop.remove(pid)
        } else {
            pendingStop.insert(pid)
        }
        refresh()
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            refresh()
        }
    }

    func apply(_ result: ScanResult) {
        if let failure = result.error {
            scanError = failure
            hasLoaded = true
            status.updateCount()
            return
        }
        let nextPorts = result.ports.sorted(by: Self.portOrder)
        let nextTasks = result.tasks.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        if nextPorts != ports { ports = nextPorts }
        if nextTasks != tasks { tasks = nextTasks }
        scanError = nil
        hasLoaded = true
        let live = Set(nextPorts.map(\.pid)).union(nextTasks.map(\.pid))
        pendingStop = pendingStop.filter { live.contains($0) }
        if let failedPID = actionErrorPID, !live.contains(failedPID) {
            actionError = nil
            actionErrorPID = nil
        }
        reconcileSelection()
        status.updateCount()
    }

    func refreshSelection() {
        reconcileSelection()
    }

    func moveSelection(by delta: Int) {
        let ids = filteredPorts().map(\.id) + filteredTasks().map(\.id)
        guard !ids.isEmpty else { return }
        let current = selection.flatMap { ids.firstIndex(of: $0) } ?? (delta < 0 ? ids.count : -1)
        let next = min(max(current + delta, 0), ids.count - 1)
        selection = ids[next]
    }

    private func reconcileSelection() {
        let ids = Set(filteredPorts().map(\.id) + filteredTasks().map(\.id))
        if let selection, ids.contains(selection) { return }
        selection = filteredPorts().first?.id ?? filteredTasks().first?.id
    }

    private func matches(_ query: String, _ fields: String?...) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let needle = trimmed.lowercased()
        return fields.contains { field in
            field?.lowercased().contains(needle) == true
        }
    }

    private static func portOrder(_ lhs: PortRecord, _ rhs: PortRecord) -> Bool {
        if lhs.port != rhs.port { return lhs.port < rhs.port }
        if lhs.title != rhs.title {
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        return lhs.pid < rhs.pid
    }
}

@MainActor
enum WindowBridge {
    static var open: () -> Void = {}

    static func show() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let window = mainWindow() {
            window.makeKeyAndOrderFront(nil)
            AppModel.shared.refresh()
            return
        }
        open()
    }

    static func hideToMenuBar() {
        let anyVisible = NSApp.windows.contains {
            $0.styleMask.contains(.titled) && $0.level == .normal && $0.isVisible
        }
        if !anyVisible {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private static func mainWindow() -> NSWindow? {
        NSApp.windows.first {
            $0.styleMask.contains(.titled) && $0.level == .normal
        }
    }
}
