# Hunting Map Generator — Swift/WKWebView build (Option B)

This directory is the **native Swift shell** for Hunting Map Generator.
It hosts the same React/TypeScript frontend (from `src/`) as the Tauri build,
but replaces the Rust/Tauri backend with equivalent Swift code and bridges
JS↔Swift IPC using `WKScriptMessageHandler`.

## Architecture

```
swift-app/
├── Package.swift                           SPM manifest
├── Sources/HuntingMapGenerator/
│   ├── main.swift                          Entry point (NSApplication)
│   ├── AppDelegate.swift                   Window setup, Storage.initDirectories()
│   ├── MapGenViewController.swift          WKWebView host + WKScriptMessageHandler
│   ├── MapGenSchemeHandler.swift           Serves dist/ via mapgen:// custom scheme
│   ├── IPCHandler.swift                    JS→Swift command dispatcher
│   ├── Storage.swift                       AppSettings + data-directory helpers
│   ├── Projects.swift                      Project CRUD (mirrors projects.rs)
│   └── Resources/
│       └── dist/                           Populated by build-swift-app.sh
└── Info.plist                              Bundle metadata for Xcode builds
```

The React frontend lives in `src/` and is shared between both builds.
The IPC abstraction in `src/lib/ipc.ts` auto-detects the runtime:

| Runtime | Detection | Transport |
|---------|-----------|-----------|
| Tauri | `window.__TAURI_INTERNALS__` | `@tauri-apps/api/core` |
| Swift/WKWebView | `window.webkit.messageHandlers.invoke` | `WKScriptMessageHandler` |
| Browser dev | neither | rejects with a clear error |

## Building

```bash
# From the repo root:
./scripts/build-swift-app.sh            # universal .app, ad-hoc signed (local use)
./scripts/build-swift-app.sh --release  # Developer ID signed + notarized DMG
./scripts/build-swift-app.sh --debug    # debug build, native arch
```

The app bundle is assembled at `dist-macos/swift/Hunting Map Generator (Swift).app`: the universal binary, `Info.plist` (versions taken from `src-tauri/tauri.conf.json`), the icon, and the frontend in `Contents/Resources/dist`. The frontend is not an SPM resource, because SPM's generated `Bundle.module` accessor embeds the absolute build path in the binary. Signing setup is described in [BUILDING.md](../BUILDING.md#macos-code-signing-and-notarization).

## Opening in Xcode

```bash
./scripts/build-swift-app.sh --debug   # builds the frontend into Resources/dist
open swift-app/Package.swift
```

Select the `HuntingMapGenerator` scheme and **My Mac**, then ⌘R. Debug builds load the frontend from `Sources/HuntingMapGenerator/Resources/dist`; rerun the script (or `yarn build` and copy `dist/` there) after frontend changes. Xcode runs and debugs the package, but a Swift package builds a bare executable, so Xcode can't archive it into a distributable app. Use `--release` for that; it signs with your Developer ID certificate without any Xcode signing settings.

## Security

- **App Sandbox** (`App.entitlements`): network client access plus files the user picks in an open/save dialog. Data lives in `~/Library/Containers/com.huntingmapgenerator.swift/`.
- The web view only loads the app's own `mapgen://localhost` pages, under the same Content Security Policy as the Tauri build (`WebPolicy.swift`), and IPC messages are accepted only from that main frame.
- The scheme handler refuses paths outside `dist/`; all ids that become file paths are checked (`DataStore.validateId`).

## Relationship to the Tauri build

| Aspect | Tauri (Option A) | Swift (Option B) |
|--------|-----------------|------------------|
| Frontend | `src/` | `src/` (same) |
| IPC | Rust via `invoke()` | Swift via `WKScriptMessageHandler` |
| Backend | `src-tauri/` | `swift-app/Sources/` |
| Build | `yarn tauri build` | `./scripts/build-swift-app.sh` |
| Data dir | sandbox container of `com.huntingmapgenerator.app` | sandbox container of `com.huntingmapgenerator.swift` |
| project.json schema | same (camelCase JSON) | same |
