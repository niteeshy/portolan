# Portolan

A native macOS app that shows what is still running on your Mac — **listening TCP ports first**, with **active terminal commands** alongside them.

When a port is already in use, a dev server was left behind, or an unfamiliar program is open to your local network, Portolan replaces hunting through Terminal with `lsof` and `ps`. You can see what holds each port, what it is for, whether it interferes with macOS features or exposes itself on the network, copy its address or command, open it in a browser, reveal its working directory, or stop it safely.

**Strictly local:** all inspection runs on your Mac. Nothing is sent off the machine.

---

## Why Portolan

- **Port list first, terminal tasks second:** Local TCP listeners lead the list. Non-idle commands still attached to a TTY appear in an *"In a terminal"* section when present.
- **Plain-language context:** Recognizes common servers and local apps so you know *why* a port is open instead of staring at a bare binary name.
- **Spot macOS conflicts & network exposure:** Flags non-system programs holding ports reserved by macOS features (such as AirPlay, Screen Sharing, file sharing, printing, DNS, or Bonjour) and highlights listeners bound beyond loopback (`*`, `0.0.0.0`, `::`, or LAN IPs).
- **Mine vs. All:** Hides macOS system services by default so your own servers and tools stay in focus, with a one-click toggle to show everything.
- **Menu bar companion:** Shows a live count of your active ports and terminal tasks in the menu bar. Clicking any item in the menu copies its address (or command for terminal tasks) directly to the clipboard.
- **Safe process stopping:** Stopping a process (`SIGTERM`) always asks for confirmation first. If it ignores terminate, Portolan offers a second confirmed **Force quit** (`SIGKILL`). macOS system services cannot be stopped from the app.

---

## Features

### Recognized Tools & Services
Portolan labels known listeners automatically, including:
- **Dev servers & runtimes:** Vite, Next.js, Python (`http.server` and scripts), Node.js, Bun, Deno, Ruby
- **Local AI & databases:** Ollama, `llama-server` (llama.cpp), PostgreSQL, Redis, MySQL / MariaDB
- **Desktop & system apps:** Plex, Google Drive, Claude, Dia, Epson Scan to Computer, AirPlay receiver (`ControlCenter`), Apple Continuity (`rapportd`), AirDrop (`sharingd`)

### macOS Feature Conflict Warnings
Portolan warns when a non-system process listens on ports macOS relies on:
- **AirPlay:** `5000`, `7000`
- **File sharing:** `137`, `138`, `139`, `445`, `548`
- **Screen Sharing / Remote Management:** `5900`, `3283`
- **Bonjour / DNS:** `5353`, `53`
- **Printing / Kerberos:** `631`, `88`

### Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `↑` / `↓` | Move selection through the list |
| `Return` | Copy address (`localhost:<port>` for wildcard binds) or terminal command |
| `⇧⌘C` | Copy full command line |
| `⌘O` | Open selected listener in your browser |
| `⌘⌫` | Stop (or Force quit if terminate was already sent) |
| `⌘R` | Refresh listeners and terminal tasks |

---

## How It Works

Portolan scans locally every 3 seconds (and whenever the window becomes active) using built-in macOS tools and kernel APIs:
- `/usr/sbin/lsof -nP +c 0 -iTCP -sTCP:LISTEN -F pcunP` for listening TCP sockets
- `/bin/ps -ax -o pid=,ppid=,tty=,uid=` for process relationships and TTYs
- `sysctl(KERN_PROCARGS2)`, `proc_pidpath`, and `proc_pidinfo` for full command lines, executable paths, and working directories

Dual-stack IPv4/IPv6 listeners belonging to the same process, port, and bind scope are merged into a single entry, and idle interactive shells (`zsh`, `bash`, `fish`, etc.) and `login` session wrappers are filtered out of the terminal task list.

---

## Requirements

- **macOS 14.0** (Sonoma) or later
- **Xcode** and **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** (to build from source)

---

## Build & Test

### Build from source (local / ad-hoc signed)

```sh
xcodegen generate
xcodebuild -scheme Portolan -destination 'platform=macOS' -configuration Release CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build
```

### Build with Developer ID signing

If you have a Developer ID Application certificate configured for the team in `project.yml`:

```sh
xcodegen generate
xcodebuild -scheme Portolan -destination 'platform=macOS' -configuration Release build
```

The built application bundle is `Portolan.app`.

### Run tests

```sh
xcodebuild test -scheme Portolan -destination 'platform=macOS'
```

---

## Project Layout

```text
.
├── Portolan/            # macOS app source, assets, and Info.plist
├── PortolanTests/       # Unit tests for scanning, parsing, and state logic
├── Portolan.xcodeproj/  # Generated Xcode project and scheme
├── project.yml          # XcodeGen project specification
├── PRODUCT.md           # Product scope and design principles
└── LICENSE              # MIT License
```

---

## License

[MIT](LICENSE)
