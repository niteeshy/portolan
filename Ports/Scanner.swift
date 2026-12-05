import Darwin
import Foundation

enum BindScope: String, Hashable, Sendable {
    case loopback
    case any
    case specific
}

struct PortRecord: Identifiable, Hashable, Sendable {
    var id: String
    var pid: Int32
    var title: String
    var subtitle: String
    var commandLine: String
    var use: PortUse?
    var interference: MacInterference?
    var cwd: String?
    var user: String
    var parentName: String?
    var orphaned: Bool
    var proto: String
    var host: String
    var port: Int
    var scope: BindScope
    var isSystem: Bool

    var isExposed: Bool { scope != .loopback }

    var scopeLabel: String {
        if isSystem { return "system" }
        return isExposed ? "network" : "local"
    }

    var bindText: String {
        switch scope {
        case .loopback where host == "::1":
            return "[::1]:\(port)"
        case .loopback:
            return "127.0.0.1:\(port)"
        case .any:
            return "*:\(port)"
        case .specific:
            return host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
        }
    }

    var copyText: String {
        scope == .any ? "localhost:\(port)" : bindText
    }

    var browserURL: URL? {
        let hostPart: String
        switch scope {
        case .loopback where host == "::1":
            hostPart = "[::1]"
        case .loopback, .any:
            hostPart = "127.0.0.1"
        case .specific:
            hostPart = host.contains(":") ? "[\(host)]" : host
        }
        return URL(string: "http://\(hostPart):\(port)/")
    }
}

struct TerminalTask: Identifiable, Hashable, Sendable {
    var id: String
    var pid: Int32
    var tty: String
    var title: String
    var subtitle: String
    var commandLine: String
    var cwd: String?
    var user: String
    var parentName: String?

    var shortTTY: String {
        tty.hasPrefix("tty") ? String(tty.dropFirst(3)) : tty
    }
}

struct ScanResult: Sendable {
    var ports: [PortRecord]
    var tasks: [TerminalTask]
    var error: String?
}

enum Scanner {
    static func scan() -> ScanResult {
        let briefs = processTable()
        let listed = Shell.run(
            "/usr/sbin/lsof",
            ["-nP", "+c", "0", "-iTCP", "-sTCP:LISTEN", "-F", "pcunP"]
        )
        if let error = listed.error {
            return ScanResult(ports: [], tasks: [], error: error)
        }

        let raw = parseLsof(listed.text)
        if listed.status != 0 && listed.status != 1 && raw.isEmpty {
            return ScanResult(
                ports: [],
                tasks: [],
                error: "lsof stopped with status \(listed.status). Refresh to try again."
            )
        }

        let listenerPIDs = Set(raw.map(\.pid))
        let ports = makePorts(from: raw, briefs: briefs)
        let tasks = makeTasks(briefs: briefs, excluding: listenerPIDs)
        return ScanResult(ports: ports, tasks: tasks, error: nil)
    }

    struct Brief {
        var ppid: Int32
        var tty: String
        var uid: uid_t
    }

    struct RawListen {
        var pid: Int32
        var command: String
        var uid: uid_t
        var proto: String
        var host: String
        var port: Int
    }

    private static func processTable() -> [Int32: Brief] {
        let listed = Shell.run("/bin/ps", ["-ax", "-o", "pid=,ppid=,tty=,uid="])
        guard listed.error == nil else { return [:] }
        var table: [Int32: Brief] = [:]
        for line in listed.text.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 4,
                  let pid = Int32(parts[0]),
                  let ppid = Int32(parts[1]),
                  let uid = uid_t(parts[3]) else { continue }
            table[pid] = Brief(ppid: ppid, tty: String(parts[2]), uid: uid)
        }
        return table
    }

    static func parseLsof(_ text: String) -> [RawListen] {
        struct Acc {
            var pid: Int32 = 0
            var command = ""
            var uid: uid_t = 0
            var proto = "TCP"
            var sockets: [(String, String)] = []
        }

        var current = Acc()
        var groups: [Acc] = []

        func flush() {
            if current.pid > 0 { groups.append(current) }
        }

        for lineSub in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(lineSub)
            guard let kind = line.first else { continue }
            let value = String(line.dropFirst())
            switch kind {
            case "p":
                flush()
                current = Acc()
                current.pid = Int32(value) ?? 0
            case "c":
                current.command = value.trimmingCharacters(in: .whitespaces)
            case "u":
                current.uid = uid_t(value) ?? 0
            case "P":
                current.proto = value.isEmpty ? "TCP" : value
            case "n":
                current.sockets.append((current.proto, value))
            default:
                break
            }
        }
        flush()

        var sockets: [RawListen] = []
        for group in groups {
            for (proto, name) in group.sockets {
                guard let parsed = parseAddress(name) else { continue }
                sockets.append(RawListen(
                    pid: group.pid,
                    command: group.command,
                    uid: group.uid,
                    proto: proto,
                    host: parsed.host,
                    port: parsed.port
                ))
            }
        }
        return sockets
    }

    static func parseAddress(_ name: String) -> (host: String, port: Int)? {
        var raw = name
        if let range = raw.range(of: " (") {
            raw = String(raw[..<range.lowerBound])
        }
        if raw.hasPrefix("[") {
            guard let end = raw.range(of: "]:") else { return nil }
            let host = String(raw[raw.index(after: raw.startIndex)..<end.lowerBound])
            let port = Int(raw[end.upperBound...])
            guard let port, !host.isEmpty else { return nil }
            return (host, port)
        }
        guard let colon = raw.lastIndex(of: ":") else { return nil }
        let host = String(raw[..<colon])
        let port = Int(raw[raw.index(after: colon)...])
        guard let port, !host.isEmpty else { return nil }
        return (host, port)
    }

    static func scope(for host: String) -> BindScope {
        switch host {
        case "*", "0.0.0.0", "::", "[::]":
            return .any
        case "127.0.0.1", "::1", "localhost":
            return .loopback
        default:
            if host.hasPrefix("127.") { return .loopback }
            return .specific
        }
    }

    private static func makePorts(from sockets: [RawListen], briefs: [Int32: Brief]) -> [PortRecord] {
        struct Key: Hashable {
            var pid: Int32
            var proto: String
            var port: Int
            var scope: BindScope
        }

        var grouped: [Key: [RawListen]] = [:]
        for socket in sockets {
            let key = Key(pid: socket.pid, proto: socket.proto, port: socket.port, scope: scope(for: socket.host))
            grouped[key, default: []].append(socket)
        }

        return grouped.map { key, items in
            let sample = items[0]
            let host = chooseHost(items.map(\.host), bind: key.scope)
            let args = arguments(sample.pid)
            let cwd = workingDirectory(sample.pid)
            let executable = executablePath(sample.pid)
            let shown = present(processName: sample.command, args: args, cwd: cwd)
            let ppid = parentPID(sample.pid, briefs: briefs)
            let system = isSystem(path: executable, name: sample.command)
            let isAppBundle = executable.contains(".app/")
            let orphaned = ppid <= 1 && !isAppBundle && !system
            let parent = ppid <= 1 ? nil : processName(ppid)
            return PortRecord(
                id: "\(key.pid)-\(key.proto)-\(key.port)-\(key.scope.rawValue)",
                pid: key.pid,
                title: shown.title,
                subtitle: shown.subtitle,
                commandLine: shown.command,
                use: PortUseCatalog.describe(
                    port: key.port,
                    name: sample.command,
                    executable: executable,
                    args: args,
                    cwd: cwd
                ),
                interference: MacInterferenceCatalog.describe(
                    port: key.port,
                    isSystem: system,
                    scope: key.scope
                ),
                cwd: cwd,
                user: userName(sample.uid),
                parentName: parent,
                orphaned: orphaned,
                proto: key.proto,
                host: host,
                port: key.port,
                scope: key.scope,
                isSystem: system
            )
        }
    }

    private static func chooseHost(_ hosts: [String], bind: BindScope) -> String {
        switch bind {
        case .loopback:
            if hosts.contains("127.0.0.1") { return "127.0.0.1" }
            return hosts.first ?? "127.0.0.1"
        case .any:
            return "*"
        case .specific:
            return hosts.first(where: { scope(for: $0) == .specific }) ?? hosts[0]
        }
    }

    static func makeTasks(briefs: [Int32: Brief], excluding: Set<Int32>) -> [TerminalTask] {
        var tasks: [TerminalTask] = []
        let selfPID = Int32(getpid())
        for (pid, brief) in briefs where pid != selfPID && !excluding.contains(pid) && isTerminal(brief.tty) {
            let args = arguments(pid)
            let name = processName(pid)
            let exe = URL(fileURLWithPath: args.first ?? name).lastPathComponent.lowercased()
            let command = commandLine(from: args, fallback: name)
            if isIdleShell(args: args, name: name) || isAgentWrapper(command) || isAgentWrapper(args.joined(separator: " ")) {
                continue
            }
            if name == "login" || exe == "login" || name == "lsof" || name == "ps" || name == "Ports" || name == "Portolan" { continue }
            let cwd = workingDirectory(pid)
            let shown = present(processName: name.isEmpty ? command : name, args: args, cwd: cwd)
            let ppid = brief.ppid
            tasks.append(TerminalTask(
                id: "tty-\(pid)",
                pid: pid,
                tty: brief.tty,
                title: shown.title,
                subtitle: shown.subtitle,
                commandLine: shown.command,
                cwd: cwd,
                user: userName(brief.uid),
                parentName: ppid > 1 ? processName(ppid) : nil
            ))
        }
        return sortAndCapTasks(tasks)
    }

    static func sortAndCapTasks(_ tasks: [TerminalTask], limit: Int = 40) -> [TerminalTask] {
        let sorted = tasks.sorted { lhs, rhs in
            let order = lhs.title.localizedStandardCompare(rhs.title)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.pid < rhs.pid
        }
        if sorted.count > limit {
            return Array(sorted.prefix(limit))
        }
        return sorted
    }

    private static func isTerminal(_ tty: String) -> Bool {
        tty != "??" && tty != "?" && tty != "-" && tty != "console"
    }

    private static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "dash", "nu", "pwsh", "csh", "tcsh"]

    static func isIdleShell(args: [String], name: String) -> Bool {
        let exe = URL(fileURLWithPath: args.first ?? name).lastPathComponent.lowercased()
        let base = exe.hasPrefix("-") ? String(exe.dropFirst()) : exe
        guard shells.contains(base) || shells.contains(name.lowercased()) else { return false }
        return !args.dropFirst().contains(where: { !$0.hasPrefix("-") })
    }

    static func isAgentWrapper(_ command: String) -> Bool {
        command.contains("dump_zsh_state")
            || command.contains("__cursor_command")
            || command.contains("CURSOR_SANDBOX")
            || command.contains("__CURSOR_ZSH_STATE")
    }

    static func present(processName: String, args: [String], cwd: String?) -> (title: String, subtitle: String, command: String) {
        if args.contains(where: { $0.hasPrefix("--type=") || $0.hasPrefix("--enable-features=") }) {
            let place = cwd.map(shortenPath) ?? processName
            return (processName, place, processName)
        }

        let command = commandLine(from: args, fallback: processName)
        let exe = URL(fileURLWithPath: args.first ?? processName).lastPathComponent
        let rest = Array(args.dropFirst())
        var title = processName.isEmpty ? exe : processName
        var subtitle = ""
        let exeLower = exe.lowercased()

        if exeLower.hasPrefix("python") {
            if let moduleIndex = rest.firstIndex(of: "-m"), moduleIndex + 1 < rest.count {
                title = rest[moduleIndex + 1]
                if let directory = rest.firstIndex(of: "--directory"), directory + 1 < rest.count {
                    subtitle = shortenPath(rest[directory + 1])
                }
            } else if let script = rest.first(where: { !$0.hasPrefix("-") }) {
                title = URL(fileURLWithPath: script).lastPathComponent
            }
        } else if ["node", "bun", "deno", "ruby", "php"].contains(exeLower) {
            if let script = rest.first(where: { !$0.hasPrefix("-") }) {
                title = URL(fileURLWithPath: script).lastPathComponent
            }
        } else if shells.contains(exeLower), let flag = rest.firstIndex(of: "-c"), flag + 1 < rest.count {
            let script = rest[flag + 1].replacingOccurrences(of: "\n", with: " ")
            if script.count > 80 {
                title = exe
                subtitle = String(script.prefix(78)) + "…"
            } else if !script.isEmpty {
                title = script
                subtitle = exe
            }
        }

        if subtitle.isEmpty {
            if command.caseInsensitiveCompare(title) != .orderedSame {
                subtitle = command
            } else if let cwd {
                subtitle = shortenPath(cwd)
            } else {
                subtitle = exe
            }
        }
        if subtitle == title, let cwd {
            subtitle = shortenPath(cwd)
        }
        return (title, subtitle, command)
    }

    static func commandLine(from args: [String], fallback: String) -> String {
        guard !args.isEmpty else { return fallback }
        if args.contains(where: { $0.hasPrefix("--type=") || $0.hasPrefix("--enable-features=") }) {
            return URL(fileURLWithPath: args[0]).lastPathComponent
        }
        let parts = args.enumerated().map { index, token in
            if index == 0 { return URL(fileURLWithPath: token).lastPathComponent }
            return token.hasPrefix("/") ? shortenPath(token) : token
        }
        let line = parts.joined(separator: " ")
        if line.count > 500 { return String(line.prefix(498)) + "…" }
        return line
    }

    private static func parentPID(_ pid: Int32, briefs: [Int32: Brief]) -> Int32 {
        if let brief = briefs[pid] { return brief.ppid }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return Int32(bitPattern: info.pbi_ppid)
    }

    private static func processName(_ pid: Int32) -> String {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return "" }
        return decodeCString(info.pbi_comm)
    }

    static func isSystem(path: String, name: String) -> Bool {
        let prefixes = [
            "/System/",
            "/usr/libexec/",
            "/usr/sbin/",
            "/usr/lib/",
            "/Library/Apple/",
            "/Library/SystemExtensions/"
        ]
        if prefixes.contains(where: { path.hasPrefix($0) }) { return true }
        if path.isEmpty { return systemNames.contains(name) }
        return false
    }

    private static let systemNames: Set<String> = [
        "rapportd", "ControlCenter", "identityservicesd", "sharingd", "mDNSResponder",
        "symptomsd", "trustd", "distnoted", "cfprefsd", "logd", "syslogd", "notifyd",
        "launchd", "kernel_task", "WindowServer", "loginwindow", "UserEventAgent",
        "runningboardd", "coreaudiod", "bluetoothd", "configd", "powerd", "apsd",
        "cloudd", "searchpartyd", "replicatord", "chronod", "AirPlayXPCHelper",
        "universalaccessd", "nsurlstoraged", "syspolicyd", "securityd", "CommCenter"
    ]

    private static let userNamesLock = NSLock()
    private static var userNames: [uid_t: String] = [:]

    private static func userName(_ uid: uid_t) -> String {
        userNamesLock.lock()
        if let known = userNames[uid] {
            userNamesLock.unlock()
            return known
        }
        userNamesLock.unlock()

        var pwd = passwd()
        var result: UnsafeMutablePointer<passwd>?
        let suggested = sysconf(_SC_GETPW_R_SIZE_MAX)
        let bufSize = suggested > 0 ? suggested : 4096
        var buffer = [CChar](repeating: 0, count: bufSize)
        let status = getpwuid_r(uid, &pwd, &buffer, bufSize, &result)
        let name: String
        if status == 0, let result, let cName = result.pointee.pw_name {
            name = String(cString: cName)
        } else {
            name = String(uid)
        }

        userNamesLock.lock()
        userNames[uid] = name
        userNamesLock.unlock()
        return name
    }

    private static func executablePath(_ pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(MAXPATHLEN))
        guard length > 0 else { return "" }
        return String(cString: buffer)
    }

    private static func workingDirectory(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw -> String in
            guard let base = raw.bindMemory(to: CChar.self).baseAddress else { return "" }
            return String(cString: base)
        }
        return path.isEmpty ? nil : path
    }

    private static func arguments(_ pid: Int32) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return [] }

        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        guard argc > 0 else { return [] }
        var offset = MemoryLayout<Int32>.size
        while offset < size, buffer[offset] != 0 { offset += 1 }
        while offset < size, buffer[offset] == 0 { offset += 1 }

        var args: [String] = []
        var remaining = argc
        while remaining > 0, offset < size {
            let start = offset
            while offset < size, buffer[offset] != 0 { offset += 1 }
            if start < offset, let text = String(bytes: buffer[start..<offset], encoding: .utf8), !text.isEmpty {
                args.append(text)
            }
            offset += 1
            remaining -= 1
        }
        return args
    }

    static func shortenPath(_ path: String) -> String {
        var path = path
        if path == "/private/tmp" || path.hasPrefix("/private/tmp/") {
            path = "/tmp" + path.dropFirst("/private/tmp".count)
        }
        let home = NSHomeDirectory()
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private static func decodeCString<T>(_ value: T) -> String {
        withUnsafeBytes(of: value) { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let end = bytes.firstIndex(of: 0) ?? bytes.count
            return String(decoding: bytes.prefix(end), as: UTF8.self)
        }
    }
}

enum Shell {
    struct Output: Sendable {
        var text: String
        var status: Int32
        var error: String?
    }

    private final class DataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Data()

        func set(_ data: Data) {
            lock.lock()
            value = data
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    static func run(_ launchPath: String, _ arguments: [String], timeout: TimeInterval = 4) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        let group = DispatchGroup()
        group.enter()
        process.terminationHandler = { _ in group.leave() }

        do {
            try process.run()
        } catch {
            group.leave()
            return Output(text: "", status: -1, error: "Couldn’t run \(URL(fileURLWithPath: launchPath).lastPathComponent). \(error.localizedDescription)")
        }

        let outBox = DataBox()
        let readQueue = DispatchQueue.global(qos: .userInitiated)
        group.enter()
        readQueue.async {
            outBox.set(stdout.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        readQueue.async {
            _ = stderr.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        if group.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if group.wait(timeout: .now() + 0.5) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = group.wait(timeout: .now() + 0.5)
            }
            return Output(text: "", status: -1, error: "Looking up listeners took too long. Refresh to try again.")
        }

        let text = String(data: outBox.get(), encoding: .utf8) ?? ""
        return Output(text: text, status: process.terminationStatus, error: nil)
    }
}
