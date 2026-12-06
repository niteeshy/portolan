import AppKit
import SwiftUI

enum RaycastPalette {
    static let background = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let selection = Color.white.opacity(0.10)
    static let hairline = Color.white.opacity(0.10)
    static let secondary = Color.white.opacity(0.64)
    static let keycap = Color.white.opacity(0.10)
    static let critical = Color(red: 1, green: 0.39, blue: 0.39)
}

private struct StopTarget {
    let pid: Int32
    let title: String
    let isFeatureInterference: Bool
}

struct PortsScreen: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var keyMonitor: Any?
    @State private var confirmStop = false
    @State private var confirmForce = false
    @State private var pendingTarget: StopTarget?

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Rectangle().fill(RaycastPalette.hairline).frame(height: 1)
            if let error = model.error, !showsEmptyScanError {
                HStack(spacing: 8) {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(RaycastPalette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: model.dismissError) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(RaycastPalette.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss error")
                    .accessibilityLabel("Dismiss error")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Rectangle().fill(RaycastPalette.hairline).frame(height: 1)
            }
            content
            Rectangle().fill(RaycastPalette.hairline).frame(height: 1)
            footer
        }
        .background(RaycastPalette.background)
        .background(WindowCloseAccessor())
        .preferredColorScheme(.dark)
        .frame(minWidth: 680, minHeight: 460)
        .onAppear {
            model.start()
            WindowBridge.open = { openWindow(id: "main") }
            installKeyMonitor()
        }
        .onDisappear(perform: removeKeyMonitor)
        .onChange(of: model.query) { _, _ in
            model.refreshSelection()
        }
        .onChange(of: model.showSystem) { _, _ in
            model.refreshSelection()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
        .alert(stopTitle, isPresented: $confirmStop, presenting: pendingTarget) { target in
            Button("Stop", role: .destructive) {
                model.stop(pid: target.pid, name: target.title, force: false)
                pendingTarget = nil
            }
            Button("Cancel", role: .cancel) {
                pendingTarget = nil
            }
        } message: { target in
            Text(stopExplanation(for: target))
        }
        .alert(forceTitle, isPresented: $confirmForce, presenting: pendingTarget) { target in
            Button("Force quit", role: .destructive) {
                model.stop(pid: target.pid, name: target.title, force: true)
                pendingTarget = nil
            }
            Button("Cancel", role: .cancel) {
                pendingTarget = nil
            }
        } message: { target in
            Text("Ends process \(target.pid) immediately. Unsaved work in that process is lost.")
        }
    }

    private var showsEmptyScanError: Bool {
        model.actionError == nil
            && model.scanError != nil
            && model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && model.ports.isEmpty
            && model.tasks.isEmpty
    }

    private var stopTitle: String {
        if let target = pendingTarget { return "Stop \(target.title)?" }
        return "Stop this process?"
    }

    private var forceTitle: String {
        if let target = pendingTarget { return "Force quit \(target.title)?" }
        return "Force quit this process?"
    }

    private func stopExplanation(for target: StopTarget) -> String {
        var message = "Sends terminate to process \(target.pid). It can ignore the request."
        if target.isFeatureInterference {
            message += " Stopping it can let that macOS feature work again."
        }
        return message
    }

    private func requestStop(pid: Int32, title: String, isFeatureInterference: Bool) {
        pendingTarget = StopTarget(pid: pid, title: title, isFeatureInterference: isFeatureInterference)
        if model.pendingStop.contains(pid) {
            confirmForce = true
        } else {
            confirmStop = true
        }
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 62, height: 1)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(RaycastPalette.secondary)
            ZStack(alignment: .leading) {
                if model.query.isEmpty {
                    Text("Search ports, processes, or commands")
                        .font(.system(size: 20))
                        .foregroundStyle(RaycastPalette.secondary)
                        .allowsHitTesting(false)
                }
                TextField("", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .tint(.white)
            }
            scopeToggle
            Button {
                model.refresh(userInitiated: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(RaycastPalette.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("r", modifiers: .command)
            .help("Refresh")
            .accessibilityLabel("Refresh")
        }
        .padding(.trailing, 16)
        .padding(.vertical, 14)
    }

    private var scopeToggle: some View {
        HStack(spacing: 2) {
            scopeButton("Mine", selected: !model.showSystem) { model.showSystem = false }
            scopeButton("All", selected: model.showSystem) { model.showSystem = true }
        }
        .padding(2)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .help("Mine hides macOS services. All includes them.")
        .accessibilityLabel("Show")
    }

    private func scopeButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : RaycastPalette.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.white.opacity(0.12))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if model.filteredPorts().isEmpty && model.filteredTasks().isEmpty {
            emptyState
        } else {
            GeometryReader { geo in
                if geo.size.width >= 760 {
                    HStack(spacing: 0) {
                        results.frame(width: min(max(geo.size.width * 0.48, 340), 460))
                        Rectangle().fill(RaycastPalette.hairline).frame(width: 1)
                        detail
                    }
                } else {
                    VStack(spacing: 0) {
                        results
                        Rectangle().fill(RaycastPalette.hairline).frame(height: 1)
                        detail.frame(height: min(280, geo.size.height * 0.46))
                    }
                }
            }
        }
    }

    private var results: some View {
        let ports = model.filteredPorts()
        let tasks = model.filteredTasks()
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !ports.isEmpty {
                        if !tasks.isEmpty {
                            sectionLabel("Listening")
                        }
                        ForEach(ports) { port in
                            Button {
                                model.selection = port.id
                            } label: {
                                PortRow(port: port, selected: model.selection == port.id)
                            }
                            .buttonStyle(.plain)
                            .id(port.id)
                        }
                    }
                    if !tasks.isEmpty {
                        sectionLabel("In a terminal")
                        ForEach(tasks) { task in
                            Button {
                                model.selection = task.id
                            } label: {
                                TaskRow(task: task, selected: model.selection == task.id)
                            }
                            .buttonStyle(.plain)
                            .id(task.id)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .onChange(of: model.selection) { _, selectedID in
                guard let selectedID else { return }
                proxy.scrollTo(selectedID)
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(RaycastPalette.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 2)
    }

    @ViewBuilder
    private var detail: some View {
        if let port = model.selectedPort {
            PortDetail(port: port, model: model)
                .id(port.id)
        } else if let task = model.selectedTask {
            TaskDetail(task: task, model: model)
                .id(task.id)
        } else {
            Text("Choose a listener")
                .font(.system(size: 13))
                .foregroundStyle(RaycastPalette.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        let query = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(spacing: 8) {
            if !model.hasLoaded && model.error == nil {
                ProgressView()
                    .controlSize(.small)
                Text("Looking up listeners")
            } else if !query.isEmpty {
                Text("No matches for “\(query)”")
            } else if let error = model.scanError, model.ports.isEmpty, model.tasks.isEmpty {
                Text("Couldn’t list ports")
                    .foregroundStyle(.white)
                Text(error)
                Button("Refresh") { model.refresh(userInitiated: true) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
            } else if !model.showSystem && model.ports.contains(where: \.isSystem) {
                Text("Nothing of yours is listening")
                    .foregroundStyle(.white)
                Text("macOS services are hidden.")
                Button("Show all ports") { model.showSystem = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
            } else {
                Text("Nothing is listening")
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(RaycastPalette.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            if let port = model.selectedPort {
                RaycastAction(symbols: ["return"], title: "Copy address", primary: true) {
                    model.copy(port.copyText)
                }
                .keyboardShortcut(.defaultAction)
                RaycastAction(symbols: ["command", "shift"], letter: "C", title: "Copy command") {
                    model.copy(port.commandLine)
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                if let url = port.browserURL {
                    RaycastAction(symbols: ["command"], letter: "O", title: "Open") {
                        model.open(url: url)
                    }
                    .keyboardShortcut("o", modifiers: .command)
                }
                if let cwd = port.cwd, PortRow.isUsefulDirectory(cwd) {
                    RaycastAction(title: "Reveal") {
                        model.reveal(path: cwd)
                    }
                }
                if !port.isSystem {
                    RaycastAction(symbols: ["command", "delete.left"], title: model.pendingStop.contains(port.pid) ? "Force quit" : "Stop") {
                        requestStop(
                            pid: port.pid,
                            title: port.title,
                            isFeatureInterference: port.interference?.kind == .feature
                        )
                    }
                    .keyboardShortcut(.delete, modifiers: .command)
                }
            } else if let task = model.selectedTask {
                RaycastAction(symbols: ["return"], title: "Copy command", primary: true) {
                    model.copy(task.commandLine)
                }
                .keyboardShortcut(.defaultAction)
                if let cwd = task.cwd, PortRow.isUsefulDirectory(cwd) {
                    RaycastAction(title: "Reveal") {
                        model.reveal(path: cwd)
                    }
                }
                RaycastAction(symbols: ["command", "delete.left"], title: model.pendingStop.contains(task.pid) ? "Force quit" : "Stop") {
                    requestStop(pid: task.pid, title: task.title, isFeatureInterference: false)
                }
                .keyboardShortcut(.delete, modifiers: .command)
            }
            Spacer(minLength: 12)
            Text(model.summary)
                .font(.system(size: 12))
                .foregroundStyle(RaycastPalette.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !confirmStop,
                  !confirmForce,
                  NSApp.modalWindow == nil,
                  let window = event.window,
                  window.isKeyWindow,
                  window.attachedSheet == nil,
                  window.title == "Portolan",
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else {
                return event
            }
            switch event.keyCode {
            case 125:
                model.moveSelection(by: 1)
                return nil
            case 126:
                model.moveSelection(by: -1)
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }
}

struct RaycastAction: View {
    var symbols: [String] = []
    var letter: String?
    var title: String
    var primary = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if !symbols.isEmpty || letter != nil {
                    HStack(spacing: 1) {
                        ForEach(symbols, id: \.self) { name in
                            Image(systemName: name)
                                .font(.system(size: 10, weight: .semibold))
                        }
                        if let letter {
                            Text(letter)
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .foregroundStyle(primary ? Color.white : RaycastPalette.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(RaycastPalette.keycap, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                Text(title)
                    .font(.system(size: 12, weight: primary ? .semibold : .regular))
                    .foregroundStyle(primary ? Color.white : RaycastPalette.secondary)
            }
        }
        .buttonStyle(.plain)
    }
}

struct PortRow: View {
    let port: PortRecord
    var selected: Bool
    private var model: AppModel { AppModel.shared }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(String(port.port))
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(selected ? Color.white : RaycastPalette.secondary)
                .frame(width: 52, alignment: .trailing)

            VStack(alignment: .leading, spacing: 1) {
                Text(port.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let line = secondaryLine {
                    Text(line)
                        .font(.system(size: 12))
                        .foregroundStyle(port.interference?.kind == .feature ? RaycastPalette.critical : RaycastPalette.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if port.interference != nil {
                Image(systemName: "exclamationmark.octagon.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(RaycastPalette.critical)
                    .help(port.interference?.detail ?? "")
            } else {
                Text(port.scopeLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(RaycastPalette.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(RaycastPalette.selection)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(port.port), \(port.title), \(secondaryLine ?? port.bindText), \(port.scopeLabel)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Copy address") { model.copy(port.copyText) }
            Button("Copy command") { model.copy(port.commandLine) }
            if let cwd = port.cwd, Self.isUsefulDirectory(cwd) {
                Button("Reveal in Finder") { model.reveal(path: cwd) }
            }
        }
    }

    private var secondaryLine: String? {
        if port.interference?.kind == .feature { return port.interference?.label }
        if let use = port.use { return use.label }
        if let interference = port.interference { return interference.label }
        return detailLine
    }

    private var detailLine: String? {
        let detail = port.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if detail.isEmpty || detail == "/" || detail == "~" { return nil }
        if detail.caseInsensitiveCompare(port.title) == .orderedSame { return nil }
        if detail.count > 52 || detail.contains(" --") { return nil }
        return detail
    }

    static func isUsefulDirectory(_ path: String) -> Bool {
        path != "/" && path != "/System" && path != "/private" && !path.isEmpty
    }
}

struct TaskRow: View {
    let task: TerminalTask
    var selected: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(task.shortTTY)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(RaycastPalette.secondary)
                .frame(width: 52, alignment: .trailing)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(task.subtitle)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(RaycastPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)
            Text("terminal")
                .font(.system(size: 12))
                .foregroundStyle(RaycastPalette.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(RaycastPalette.selection)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Terminal \(task.tty), \(task.title), \(task.subtitle)")
        .contextMenu {
            Button("Copy command") { AppModel.shared.copy(task.commandLine) }
            if let cwd = task.cwd, PortRow.isUsefulDirectory(cwd) {
                Button("Reveal in Finder") { AppModel.shared.reveal(path: cwd) }
            }
        }
    }
}

struct PortDetail: View {
    let port: PortRecord
    var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(port.title)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(port.bindText)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(RaycastPalette.secondary)
                        .textSelection(.enabled)
                }

                if let interference = port.interference {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(RaycastPalette.critical)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(interference.label)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(interference.detail)
                                .font(.system(size: 13))
                                .foregroundStyle(RaycastPalette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let use = port.use {
                    Text(use.detail)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                } else if port.isExposed {
                    Text(port.scope == .any
                         ? "Reachable from other devices on your network."
                         : "Bound to \(port.host).")
                        .font(.system(size: 13))
                        .foregroundStyle(RaycastPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    meta("Protocol", port.proto)
                    meta("Process", String(port.pid))
                    meta("User", port.user)
                    if !port.orphaned, let parent = port.parentName, !parent.isEmpty {
                        meta("Parent", parent)
                    }
                    if let cwd = port.cwd, PortRow.isUsefulDirectory(cwd) {
                        meta("Directory", Scanner.shortenPath(cwd))
                    }
                }

                if port.orphaned && !port.isSystem {
                    Text("Detached from the process that started it. It keeps running until you stop it.")
                        .font(.system(size: 13))
                        .foregroundStyle(RaycastPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if port.commandLine.count > port.title.count + 16 {
                    Text(port.commandLine)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(RaycastPalette.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }

                if port.isSystem {
                    Text("macOS service. Stop isn’t offered here.")
                        .font(.system(size: 13))
                        .foregroundStyle(RaycastPalette.secondary)
                } else if model.pendingStop.contains(port.pid) {
                    Text("Terminate was sent. If it’s still here, force quit.")
                        .font(.system(size: 13))
                        .foregroundStyle(RaycastPalette.secondary)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func meta(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(RaycastPalette.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .textSelection(.enabled)
        }
    }
}

struct TaskDetail: View {
    let task: TerminalTask
    var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(task.tty)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(RaycastPalette.secondary)
                        .textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 8) {
                    meta("Process", String(task.pid))
                    meta("User", task.user)
                    if let parent = task.parentName, !parent.isEmpty {
                        meta("Parent", parent)
                    }
                    if let cwd = task.cwd, PortRow.isUsefulDirectory(cwd) {
                        meta("Directory", Scanner.shortenPath(cwd))
                    }
                }
                Text(task.commandLine)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(RaycastPalette.secondary)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func meta(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(RaycastPalette.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .textSelection(.enabled)
        }
    }
}

private struct WindowCloseAccessor: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            context.coordinator.attach(to: view?.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { [weak nsView] in
            context.coordinator.attach(to: nsView?.window)
        }
    }

    @MainActor
    final class Coordinator {
        let proxy = WindowCloseProxy()

        func attach(to window: NSWindow?) {
            guard let window else { return }
            window.isReleasedWhenClosed = false
            if window.delegate !== proxy {
                proxy.upstream = window.delegate
                window.delegate = proxy
            }
        }
    }
}

@MainActor
private final class WindowCloseProxy: NSObject, NSWindowDelegate {
    nonisolated(unsafe) weak var upstream: (any NSWindowDelegate)?

    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return upstream?.responds(to: aSelector) ?? false
    }

    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let upstream, upstream.responds(to: aSelector) {
            return upstream
        }
        return super.forwardingTarget(for: aSelector)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if AppDelegate.isTerminating {
            return upstream?.windowShouldClose?(sender) ?? true
        }
        sender.orderOut(nil)
        WindowBridge.hideToMenuBar()
        return false
    }
}
