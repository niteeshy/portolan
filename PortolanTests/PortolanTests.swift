import XCTest
@testable import Portolan

final class PortolanTests: XCTestCase {
    func testParseLsofMultipleProcessesAndAddresses() {
        let output = """
        p123
        cnode
        u501
        PTCP
        n127.0.0.1:3000 (LISTEN)
        n[::1]:3000 (LISTEN)
        p456
        cpython3
        u0
        PTCP
        n*:8080 (LISTEN)
        """

        let parsed = Scanner.parseLsof(output)
        XCTAssertEqual(parsed.count, 3)

        XCTAssertEqual(parsed[0].pid, 123)
        XCTAssertEqual(parsed[0].command, "node")
        XCTAssertEqual(parsed[0].uid, 501)
        XCTAssertEqual(parsed[0].proto, "TCP")
        XCTAssertEqual(parsed[0].host, "127.0.0.1")
        XCTAssertEqual(parsed[0].port, 3000)

        XCTAssertEqual(parsed[1].host, "::1")
        XCTAssertEqual(parsed[1].port, 3000)

        XCTAssertEqual(parsed[2].pid, 456)
        XCTAssertEqual(parsed[2].command, "python3")
        XCTAssertEqual(parsed[2].uid, 0)
        XCTAssertEqual(parsed[2].host, "*")
        XCTAssertEqual(parsed[2].port, 8080)
    }

    func testParseAddressVariants() {
        XCTAssertEqual(Scanner.parseAddress("127.0.0.1:8080 (LISTEN)")?.host, "127.0.0.1")
        XCTAssertEqual(Scanner.parseAddress("127.0.0.1:8080 (LISTEN)")?.port, 8080)
        XCTAssertEqual(Scanner.parseAddress("[::1]:5173 (LISTEN)")?.host, "::1")
        XCTAssertEqual(Scanner.parseAddress("[::1]:5173 (LISTEN)")?.port, 5173)
        XCTAssertEqual(Scanner.parseAddress("*:5000")?.host, "*")
        XCTAssertEqual(Scanner.parseAddress("*:5000")?.port, 5000)

        XCTAssertNil(Scanner.parseAddress("invalid"))
        XCTAssertNil(Scanner.parseAddress("[::1]"))
        XCTAssertNil(Scanner.parseAddress(":8080"))
    }

    func testScopeAndPortRecordFormatting() {
        XCTAssertEqual(Scanner.scope(for: "127.0.0.1"), .loopback)
        XCTAssertEqual(Scanner.scope(for: "127.0.1.1"), .loopback)
        XCTAssertEqual(Scanner.scope(for: "::1"), .loopback)
        XCTAssertEqual(Scanner.scope(for: "localhost"), .loopback)
        XCTAssertEqual(Scanner.scope(for: "*"), .any)
        XCTAssertEqual(Scanner.scope(for: "0.0.0.0"), .any)
        XCTAssertEqual(Scanner.scope(for: "::"), .any)
        XCTAssertEqual(Scanner.scope(for: "[::]"), .any)
        XCTAssertEqual(Scanner.scope(for: "192.168.1.25"), .specific)

        let anyPort = makePortRecord(host: "*", port: 3000, scope: .any, isSystem: false)
        XCTAssertEqual(anyPort.bindText, "*:3000")
        XCTAssertEqual(anyPort.copyText, "localhost:3000")
        XCTAssertEqual(anyPort.browserURL?.absoluteString, "http://127.0.0.1:3000/")
        XCTAssertTrue(anyPort.isExposed)
        XCTAssertEqual(anyPort.scopeLabel, "network")

        let ipv6Loopback = makePortRecord(host: "::1", port: 5173, scope: .loopback, isSystem: false)
        XCTAssertEqual(ipv6Loopback.bindText, "[::1]:5173")
        XCTAssertEqual(ipv6Loopback.copyText, "[::1]:5173")
        XCTAssertEqual(ipv6Loopback.browserURL?.absoluteString, "http://[::1]:5173/")
        XCTAssertFalse(ipv6Loopback.isExposed)
        XCTAssertEqual(ipv6Loopback.scopeLabel, "local")

        let systemPort = makePortRecord(host: "*", port: 7000, scope: .any, isSystem: true)
        XCTAssertEqual(systemPort.scopeLabel, "system")
    }

    func testCommandPresentationAndIdleShellDetection() {
        let httpShown = Scanner.present(
            processName: "python3",
            args: ["/usr/bin/python3", "-m", "http.server", "--directory", "/private/tmp/site"],
            cwd: "/private/tmp"
        )
        XCTAssertEqual(httpShown.title, "http.server")
        XCTAssertEqual(httpShown.subtitle, "/tmp/site")

        let nodeShown = Scanner.present(
            processName: "node",
            args: ["/opt/homebrew/bin/node", "/tmp/app/server.js"],
            cwd: "/tmp/app"
        )
        XCTAssertEqual(nodeShown.title, "server.js")

        let shellShown = Scanner.present(
            processName: "zsh",
            args: ["zsh", "-c", "npm run dev"],
            cwd: "/tmp/app"
        )
        XCTAssertEqual(shellShown.title, "npm run dev")
        XCTAssertEqual(shellShown.subtitle, "zsh")

        XCTAssertTrue(Scanner.isIdleShell(args: ["-zsh"], name: "zsh"))
        XCTAssertTrue(Scanner.isIdleShell(args: ["/bin/bash", "-l"], name: "bash"))
        XCTAssertFalse(Scanner.isIdleShell(args: ["zsh", "-c", "sleep 10"], name: "zsh"))
        XCTAssertTrue(Scanner.isAgentWrapper("eval dump_zsh_state"))
        XCTAssertTrue(Scanner.isSystem(path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", name: "ControlCenter"))
        XCTAssertFalse(Scanner.isSystem(path: "/opt/homebrew/bin/node", name: "node"))
    }

    func testSortAndCapTasksDeterministic() {
        let tasks = (1...50).reversed().map { index in
            TerminalTask(
                id: "tty-\(index)",
                pid: Int32(index),
                tty: "ttys001",
                title: String(format: "task-%02d", index),
                subtitle: "cmd",
                commandLine: "cmd",
                cwd: nil,
                user: "user",
                parentName: "zsh"
            )
        }

        let capped = Scanner.sortAndCapTasks(tasks, limit: 40)
        XCTAssertEqual(capped.count, 40)
        XCTAssertEqual(capped.first?.title, "task-01")
        XCTAssertEqual(capped.last?.title, "task-40")
    }

    func testShellRunHandlesLargeOutputWithoutDeadlock() {
        let result = Shell.run("/bin/sh", ["-c", "head -c 163840 /dev/zero | tr '\\0' 'a'"], timeout: 4)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.status, 0)
        XCTAssertGreaterThanOrEqual(result.text.count, 163_840)
    }

    func testShellRunTimeout() {
        let result = Shell.run("/bin/sleep", ["2"], timeout: 0.2)
        XCTAssertNotNil(result.error)
        XCTAssertEqual(result.status, -1)
    }

    func testPortUseCatalogAndInterference() {
        let unrelatedAgent = PortUseCatalog.describe(
            port: 9000,
            name: "agent-server",
            executable: "/usr/local/bin/agent-server",
            args: ["/usr/local/bin/agent-server"],
            cwd: nil
        )
        XCTAssertNil(unrelatedAgent)

        let diaAgent = PortUseCatalog.describe(
            port: 9000,
            name: "agent-server",
            executable: "/Applications/Dia.app/Contents/Resources/agent-server",
            args: ["/Applications/Dia.app/Contents/Resources/agent-server"],
            cwd: nil
        )
        XCTAssertEqual(diaAgent?.label, "Dia’s local agent")

        let airplay = PortUseCatalog.describe(
            port: 5000,
            name: "ControlCenter",
            executable: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter",
            args: [],
            cwd: nil
        )
        XCTAssertEqual(airplay?.label, "AirPlay receiver")

        let featureInterference = MacInterferenceCatalog.describe(port: 5000, isSystem: false, scope: .loopback)
        XCTAssertEqual(featureInterference?.kind, .feature)
        XCTAssertEqual(featureInterference?.label, "Can break AirPlay")

        XCTAssertNil(MacInterferenceCatalog.describe(port: 5000, isSystem: true, scope: .any))

        let exposedInterference = MacInterferenceCatalog.describe(port: 3000, isSystem: false, scope: .any)
        XCTAssertEqual(exposedInterference?.kind, .exposed)
    }

    @MainActor
    func testAppModelStopErrorFormattingAndPersistenceAcrossAutoScan() {
        let model = AppModel.shared
        model.dismissError()

        let task = TerminalTask(
            id: "tty-999999",
            pid: 999_999,
            tty: "ttys009",
            title: "ghost-task",
            subtitle: "ghost",
            commandLine: "ghost",
            cwd: nil,
            user: "niteesh",
            parentName: nil
        )
        model.apply(ScanResult(ports: [], tasks: [task], error: nil))
        model.stop(pid: 999_999, name: "ghost-task", force: false)

        XCTAssertNotNil(model.actionError)
        XCTAssertTrue(model.actionError?.contains(". Refresh and try again.") == true)

        // Auto-scan while the target PID is still present keeps the stop error visible.
        model.apply(ScanResult(ports: [], tasks: [task], error: nil))
        XCTAssertNotNil(model.error)

        // Once the target PID exits, the stale stop error clears automatically.
        model.apply(ScanResult(ports: [], tasks: [], error: nil))
        XCTAssertNil(model.error)
    }

    @MainActor
    func testAppDelegateKeepsRunningInMenuBarWhenWindowCloses() {
        let delegate = AppDelegate()
        XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }

    private func makePortRecord(host: String, port: Int, scope: BindScope, isSystem: Bool) -> PortRecord {
        PortRecord(
            id: "100-TCP-\(port)-\(scope.rawValue)",
            pid: 100,
            title: "node",
            subtitle: "node",
            commandLine: "node server.js",
            use: nil,
            interference: nil,
            cwd: "/tmp",
            user: "niteesh",
            parentName: "zsh",
            orphaned: false,
            proto: "TCP",
            host: host,
            port: port,
            scope: scope,
            isSystem: isSystem
        )
    }
}
