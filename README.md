# Portolan

**Know what your coding sessions left running on your Mac and whether any of it is open to your network.**

When you build fast with AI coding tools and terminal agents, it is easy to lose track of what is still running behind the scenes: a dev server orphaned when a tab closed, an LLM or preview endpoint accidentally bound to `0.0.0.0` on public Wi-Fi, or a background process holding a port macOS needs for AirPlay or Screen Sharing.

Portolan is a native, local-only macOS app (window + menu bar) that keeps **listening TCP ports first** and **active terminal commands** alongside them, so you can spot unexpected exposure, understand what each process is for, and stop what shouldn't be running.

---

## Download

**[Download Portolan.dmg (macOS 14+, Universal)](https://github.com/niteeshy/portolan/releases/latest/download/Portolan.dmg)**

Open `Portolan.dmg` and drag **Portolan** into **Applications**.

> If macOS shows an unnotarized-developer warning on first launch, right-click **Portolan.app** in Applications and choose **Open** (or allow it under **System Settings → Privacy & Security → Open Anyway**). You can also build directly from source below.

---

## Why Use Portolan

- **Catch accidental `0.0.0.0` / LAN exposure:** Generated configs and dev flags (`--host`, `host="0.0.0.0"`, `::`, `*`) frequently expose local servers beyond `127.0.0.1`. Portolan marks non-loopback listeners as `network` and flags them with *"Open to your network"*.
- **Find forgotten and orphaned processes:** Surfaces detached CLI servers (`ppid <= 1`) and non-idle TTY commands left behind by agents or closed terminals, complete with full command lines, users, parent processes, and working directories.
- **Flag macOS feature conflicts:** Warns when a non-system program holds ports reserved for AirPlay (`5000`, `7000`), Screen Sharing (`5900`), Remote Management (`3283`), file sharing (`137`–`139`, `445`, `548`), Bonjour (`5353`), DNS (`53`), printing (`631`), or Kerberos (`88`).
- **Separate your tools from OS noise (`Mine` vs. `All`):** Hides macOS system services by default so anything unfamiliar stands out immediately, with a one-click toggle to inspect system listeners.
- **Background menu bar companion:** Closing the window (`⌘W`) keeps Portolan running quietly in the menu bar (hiding the Dock icon until you reopen it) with a live count of active ports and terminal tasks. Clicking any item in the menu copies its address (or command for terminal tasks) to your clipboard, and **Launch at Login** can be toggled right from the menu.
- **Safe, confirmed stopping:** Stopping a process (`SIGTERM`) always asks first. If it ignores terminate, Portolan offers a second confirmed **Force quit** (`SIGKILL`). System services cannot be stopped from the UI.
- **Strictly local:** All inspection runs on your Mac. Nothing is sent off the machine.

### What Portolan Does *Not* Do

Portolan is a **runtime exposure and process-visibility tool**, not an application security scanner or firewall:
- It does not audit source code, dependencies, secrets, auth middleware, or CORS/CSRF rules.
- A server marked `local` (`127.0.0.1`) is hidden from your LAN, not from other processes or browser tabs on the same Mac.
- It inspects listening TCP sockets and TTY processes for your user; it does not monitor outbound connections, UDP, or Unix domain sockets, and cannot signal `root`-owned daemons.

---

## Features

### Recognized Tools & Services
Portolan maps bare binaries and flags to plain-language descriptions, including:
- **Dev servers & runtimes:** Vite, Next.js, Python (`http.server` and scripts), Node.js, Bun, Deno, Ruby
- **Local AI & databases:** Ollama, `llama-server` (llama.cpp), PostgreSQL, Redis, MySQL / MariaDB
- **Desktop & system apps:** Plex, Google Drive, Claude, Dia, Epson Scan to Computer, AirPlay receiver (`ControlCenter`), Apple Continuity (`rapportd`), AirDrop (`sharingd`)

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

Portolan refreshes every 3 seconds (and when the window becomes active) using built-in macOS tools and kernel APIs:
- `/usr/sbin/lsof -nP +c 0 -iTCP -sTCP:LISTEN -F pcunP` for listening TCP sockets
- `/bin/ps -ax -o pid=,ppid=,tty=,uid=` for process relationships and TTYs
- `sysctl(KERN_PROCARGS2)`, `proc_pidpath`, and `proc_pidinfo` for full command lines, executable paths, and working directories

Dual-stack IPv4/IPv6 listeners belonging to the same process, port, and bind scope are merged into one row, while idle interactive shells (`zsh`, `bash`, `fish`, etc.) and `login` session wrappers are filtered out of the terminal task list.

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
