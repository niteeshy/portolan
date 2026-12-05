# Portolan

A Mac app that lists what is listening on this machine: the port, the command holding it, and whether that program is open to the network.

It stays on this Mac. Nothing is sent off the machine.

Requires macOS 14.

## Build

```sh
xcodegen generate
xcodebuild -scheme Portolan -destination 'platform=macOS' -configuration Release CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO build
```

If you have a Developer ID Application certificate configured for the project team:

```sh
xcodegen generate
xcodebuild -scheme Portolan -destination 'platform=macOS' -configuration Release build
```

## Test

```sh
xcodebuild test -scheme Portolan -destination 'platform=macOS'
```

The built app is `Portolan.app`.
