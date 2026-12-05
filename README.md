# Portolan

A Mac app that lists what is listening on this machine: the port, the command holding it, and whether that program is open to the network.

It stays on this Mac. Nothing is sent off the machine.

Requires macOS 14.

## Build

```
xcodegen generate
xcodebuild -scheme Portolan -destination 'platform=macOS' -configuration Release build
```

The app is `Portolan.app`.
