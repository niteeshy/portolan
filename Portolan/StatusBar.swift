import AppKit
import ServiceManagement

final class StatusController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private weak var model: AppModel?
    private var flashed = false
    private var flashWorkItem: DispatchWorkItem?

    func install(model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        item.button?.image = NSImage(systemSymbolName: "network", accessibilityDescription: "Portolan")
        item.button?.image?.isTemplate = true
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        item.button?.toolTip = "Portolan"
        menu.delegate = self
        item.menu = menu
        updateCount()
    }

    func updateCount() {
        MainActor.assumeIsolated {
            guard !flashed else { return }
            let count = model?.badgeCount ?? 0
            item.button?.title = count > 0 ? " \(count)" : ""
        }
    }

    func flashCopied() {
        flashWorkItem?.cancel()
        flashed = true
        item.button?.title = " Copied"
        let work = DispatchWorkItem { [weak self] in
            self?.flashed = false
            self?.updateCount()
        }
        flashWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            self.populate(menu)
        }
    }

    @MainActor
    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let model else { return }

        let header = NSMenuItem(title: model.menuSummary, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let ports = model.ports.filter { !$0.isSystem }
        if ports.isEmpty && model.tasks.isEmpty {
            menu.addItem(.separator())
            let empty = NSMenuItem(title: "Nothing of yours is listening", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            menu.addItem(.separator())
            for port in ports.prefix(12) {
                menu.addItem(item(title: menuTitle(port), id: port.id))
            }
            if ports.count > 12 {
                let more = NSMenuItem(title: "\(ports.count - 12) more in the window", action: nil, keyEquivalent: "")
                more.isEnabled = false
                menu.addItem(more)
            }
            if !model.tasks.isEmpty {
                menu.addItem(.separator())
                let label = NSMenuItem(title: "In a terminal", action: nil, keyEquivalent: "")
                label.isEnabled = false
                menu.addItem(label)
                for task in model.tasks.prefix(8) {
                    menu.addItem(item(title: task.title, id: task.id))
                }
            }
        }

        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open Portolan", action: #selector(openWindow(_:)), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let refresh = NSMenuItem(title: "Refresh", action: #selector(refresh(_:)), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Portolan", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func item(title: String, id: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(copyItem(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = id
        return item
    }

    private func menuTitle(_ port: PortRecord) -> String {
        var title = "\(port.port)  \(port.title)"
        if let use = port.use { title += " — \(use.label)" }
        if let interference = port.interference { title += "  · \(interference.label)" }
        if port.isExposed { title += "  · network" }
        if title.count > 72 { return String(title.prefix(70)) + "…" }
        return title
    }

    @objc private func copyItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        MainActor.assumeIsolated {
            model?.copyItem(id: id, fromMenu: true)
        }
    }

    @objc private func openWindow(_ sender: Any?) {
        MainActor.assumeIsolated {
            WindowBridge.show()
        }
    }

    @objc private func refresh(_ sender: Any?) {
        MainActor.assumeIsolated {
            model?.refresh(userInitiated: true)
        }
    }

    @objc private func toggleLaunchAtLogin(_ sender: Any?) {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn’t update Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}
