import Foundation

struct PortUse: Hashable, Sendable {
    var label: String
    var detail: String
}

struct MacInterference: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case feature
        case exposed
    }

    var kind: Kind
    var label: String
    var detail: String
}

enum MacInterferenceCatalog {
    static func describe(port: Int, isSystem: Bool, scope: BindScope) -> MacInterference? {
        guard !isSystem else { return nil }
        if let feature = features[port] {
            return MacInterference(
                kind: .feature,
                label: "Can break \(feature)",
                detail: "macOS uses port \(port) for \(feature). While this program holds it, \(feature) on this Mac can fail."
            )
        }
        if scope != .loopback {
            return MacInterference(
                kind: .exposed,
                label: "Open to your network",
                detail: "Other devices on your network can connect to this program. If it is not meant to be reached from outside, that can get in the way of this Mac."
            )
        }
        return nil
    }

    private static let features: [Int: String] = [
        53: "DNS",
        88: "Kerberos sign-in",
        137: "file sharing",
        138: "file sharing",
        139: "file sharing",
        445: "file sharing",
        548: "file sharing",
        631: "printing",
        3283: "Remote Management",
        5000: "AirPlay",
        5353: "Bonjour",
        5900: "Screen Sharing",
        7000: "AirPlay"
    ]
}

enum PortUseCatalog {
    static func describe(port: Int, name: String, executable: String, args: [String], cwd: String?) -> PortUse? {
        let process = name.lowercased()
        let path = executable.lowercased()
        let command = args.joined(separator: " ").lowercased()
        let blob = "\(process) \(path) \(command)"

        if blob.contains("eeventmanager") || blob.contains("epson software/event manager") {
            return PortUse(
                label: "Epson Scan to Computer",
                detail: "An Epson scanner uses this to find this Mac and send a scan when you press Scan to Computer."
            )
        }

        if process.contains("controlcenter"), port == 5000 || port == 7000 {
            return PortUse(
                label: "AirPlay receiver",
                detail: "Other devices can send audio or video to this Mac."
            )
        }

        if process == "rapportd" {
            return PortUse(
                label: "Apple Continuity",
                detail: "Nearby Apple devices use this to hand off and share with this Mac."
            )
        }

        if process == "sharingd" {
            return PortUse(
                label: "AirDrop and sharing",
                detail: "Nearby Apple devices use this to share with this Mac."
            )
        }

        if blob.contains("google drive") {
            return PortUse(
                label: "Google Drive, on this Mac",
                detail: "The Google Drive app uses this to talk to itself."
            )
        }

        if process.contains("llama-server") || blob.contains("llama-server") {
            return PortUse(
                label: "Local language-model server",
                detail: "A llama.cpp server is accepting model requests on this Mac."
            )
        }

        if (process == "ollama" || path.contains("ollama")) && port == 11434 {
            return PortUse(
                label: "Ollama model server",
                detail: "Apps on this Mac send model requests to Ollama here."
            )
        }

        if process == "ollama" || path.contains("/ollama.app/") {
            return PortUse(
                label: "Ollama, on this Mac",
                detail: "The Ollama app uses this to talk to itself. Model requests go to port 11434."
            )
        }

        if blob.contains("plex") && port == 32400 {
            return PortUse(
                label: "Plex media server",
                detail: "Plex is serving a media library from this Mac."
            )
        }

        if blob.contains("plex") {
            return PortUse(
                label: "Plex, on this Mac",
                detail: "Plex uses this to talk to itself on this Mac."
            )
        }

        if let server = httpServer(args) {
            return server
        }

        let tools = args.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() }
        if tools.contains(where: { $0 == "vite" || $0.hasPrefix("vite") }) {
            return PortUse(
                label: "Vite development server",
                detail: "A Vite development server is serving a project on this Mac."
            )
        }

        if tools.contains("next") || process.contains("next-server") {
            return PortUse(
                label: "Next.js development server",
                detail: "A Next.js development server is serving a project on this Mac."
            )
        }

        if blob.contains("/dia.app/") || (process.contains("agent-server") && blob.contains("dia")) {
            return PortUse(
                label: "Dia’s local agent",
                detail: "The Dia browser uses this to talk to its agent on this Mac."
            )
        }

        if process == "claude" || path.contains("/claude.app/") {
            return PortUse(
                label: "Claude, on this Mac",
                detail: "Claude uses this to talk to itself on this Mac."
            )
        }

        if process.contains("postgres") || blob.contains("postgresql") {
            return PortUse(
                label: "PostgreSQL database",
                detail: "A PostgreSQL database is accepting connections."
            )
        }

        if process.contains("redis-server") {
            return PortUse(
                label: "Redis",
                detail: "A Redis server is accepting connections on this Mac."
            )
        }

        if process.contains("mysqld") || process == "mariadbd" {
            return PortUse(
                label: "MySQL database",
                detail: "A MySQL database is accepting connections."
            )
        }

        return scriptUse(name: name, args: args, cwd: cwd)
    }

    private static func scriptUse(name: String, args: [String], cwd: String?) -> PortUse? {
        let executable = URL(fileURLWithPath: args.first ?? name).lastPathComponent.lowercased()
        let language: String
        if executable.hasPrefix("python") {
            language = "Python"
        } else if executable == "node" || executable == "bun" || executable == "deno" || executable == "ruby" {
            language = executable.prefix(1).uppercased() + executable.dropFirst()
        } else {
            return nil
        }
        let script = args.dropFirst().first { !$0.hasPrefix("-") }
            .map { URL(fileURLWithPath: $0).lastPathComponent }
        let folder = cwd.flatMap { PortRow.isUsefulDirectory($0) ? Scanner.shortenPath($0) : nil }
        let label = "\(language) program"
        if let script, let folder {
            return PortUse(label: label, detail: "A \(language) program, \(script), running from \(folder).")
        }
        if let script {
            return PortUse(label: label, detail: "A \(language) program, \(script), running on this Mac.")
        }
        if let folder {
            return PortUse(label: label, detail: "A \(language) program running from \(folder).")
        }
        return PortUse(label: label, detail: "A \(language) program running on this Mac.")
    }

    private static func httpServer(_ args: [String]) -> PortUse? {
        guard let module = args.firstIndex(of: "-m"), module + 1 < args.count, args[module + 1] == "http.server" else {
            return nil
        }
        if let directory = args.firstIndex(of: "--directory"), directory + 1 < args.count {
            let folder = Scanner.shortenPath(args[directory + 1])
            return PortUse(
                label: "Local file server",
                detail: "Python is serving the folder \(folder) on this Mac."
            )
        }
        return PortUse(
            label: "Local file server",
            detail: "Python is serving a folder on this Mac."
        )
    }
}
