# Changelog

All notable changes to this project are documented here. Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [0.0.6] - 2026-12-25

Prerelease — **macOS and Linux** (see the `macos` and `linux` tags); a Windows build may be added to this release later. Security hardening and a fix that makes downloaded layers actually work. The macOS app is still **unsigned** (signing and notarization are set up but not used for this release).

### ⚠️ Breaking — macOS
- **The macOS app is now sandboxed, so it starts with no data.** 0.0.5.1 and earlier kept projects and downloads in `~/Library/Application Support/com.huntingmapgenerator.app/`; the sandboxed app uses its own container and can't see that folder. To bring projects across, export each one as a `.huntmap` from the old version and import it in 0.0.6. County data must be downloaded again. (A custom data location set in `settings.json` is also no longer reachable.)

### Fixed
- **Downloaded layers never showed as downloaded, so they never drew** (0.0.5–0.0.5.1). The backend sent the download manifest, download progress and disk usage in snake_case while the UI reads camelCase, so the Data screen listed nothing as downloaded, showed a blank progress line and 0 bytes used. Existing snake_case `manifest.json` files still load.

### Security
- **Signing ready, not yet used**: `scripts/build-release.sh` can now sign with a Developer ID, use the hardened runtime and notarize. `scripts/sign-and-notarize.sh` takes credentials from a notarytool keychain profile, so the app-specific password is never on the command line or in a file, and checks the result with Gatekeeper. The 0.0.6 DMG is built with `--unsigned`, which ad-hoc signs the app so the sandbox and hardened runtime still apply.
- **App Sandbox** on macOS: network access plus files and folders the user picks in a dialog. The always-on Downloads-folder access was removed.
- **Content Security Policy** (it was off): only the app's own scripts run, and the page can reach only the USGS basemap, Census TIGERweb and OpenStreetMap Nominatim.
- **Navigation lock**: the window can no longer navigate to any page but the app's own, so a remote page can never get the app's commands.
- **Ids that become file paths** (projects, snapshots, presets, states, layers) are validated, so `..` or path separators can't reach files outside the data folder.
- **Exports always end in `.pdf`**, so a crafted file name can't write e.g. a Linux autostart entry into a chosen folder.
- **Reveal in Finder/Files/Explorer** only accepts an existing absolute path and uses the system API instead of running `open`, `xdg-open` or `explorer`.
- Removed the unused shell plugin and the frontend's opener and SQL-write permissions.
- **Linux build pins**: the Ubuntu image by digest, and Node, rustup, the Rust toolchain and the AppImage helpers by version and SHA-256. CI actions are pinned to commit SHAs.
- Release binaries no longer contain the builder's home folder path, and the build scripts check for it.
- Tauri 2.12→2.13 moves the Linux GTK bindings from glib 0.18 to 0.22, fixing the glib advisory (Dependabot alert #1). `cookie` 0.18.3 (#45) uses OS-generated nonces for private cookies.

### Swift build
- At parity with the Tauri app: `read_layer_data`, ArcGIS paging, multi-source layers (`additionalDownloadUrls`), byte-level download progress, a 90-second stall timeout, and default project fields for older `project.json` files (a missing `settingsGeneration` made every save fail). The SQLite catalog check now runs only under Tauri.
- Builds a proper `.app` (`scripts/build-swift-app.sh`) and a signed, notarized DMG (`--release`); same sandbox, CSP and navigation lock as the Tauri app; its own bundle id (`com.huntingmapgenerator.swift`).
- The scheme handler refuses paths outside `dist/` and no longer sends a wildcard CORS header; `save_export` sanitises file names like the Rust version.

### Dependencies
- `@tauri-apps/api`/`cli` 2.13.0, `tauri` 2.13.0 and plugins to match, `maplibre-gl` 6.20.0, `vite` 8.4.0, `@types/react` 19.3.3 (#44); `cookie` 0.18.3 (#45).
- `sha2` 0.11.3 (#46); `maplibre-gl` 6.21.0, `@vitejs/plugin-react`, `vite` (#47).
- `tauri` 2.13.1, `tauri-build` 2.8.1, `serde` 1.0.230, `serde_json` 1.0.157, `chrono` 0.4.46, `tokio` 1.54.2 (#50); `@tauri-apps/cli` 2.13.1, `maplibre-gl` 6.23.0, `typescript` 7.1.2, `vite` 8.4.4, `@types/react` 19.3.4 (#51).

## [0.0.5.1] - 2026-10-26

Prerelease — **macOS and Linux only** (see the `macos` and `linux` tags; there is no Windows build of this release, so the `windows` tag stays on 0.0.5). Dependency update; no app behaviour changes beyond what the upgraded libraries bring.

The app's own version is `0.0.5+1`: Cargo, Tauri and npm require three-part semver, so the fourth number is carried as build metadata. Debian and RPM order it after 0.0.5, so the Linux packages upgrade in place.

### Security
- `vite` 8.3.2→8.3.4 (#31) fixes six advisories in the Vite dev server and its `launch-editor` dependency (GHSA-rq7h-c2jc-7f22, GHSA-9jrq-w75r-8gcw, GHSA-vfpm-58rq-9qcg, GHSA-587h-7wmj-h5pm, GHSA-r825-w8mm-5pxw, GHSA-698v-4r3x-3vcv). They affect development machines only — Vite is not part of the shipped app.

### Dependencies
Merged Dependabot PRs, verified together (typecheck, Rust tests, clippy with `-D warnings`, fmt, and a full `tauri build`):
- Rust (#30): `tauri` 2.12.1→2.12.2, `tauri-build` 2.7.1→2.7.2, `tauri-plugin-dialog` 2.8.1→2.8.3, `tauri-plugin-opener` 2.7.0→2.7.2, `tauri-plugin-shell` 2.4.0→2.5.0, `tauri-plugin-sql` 2.5.0→2.6.0, `serde_json` 1.0.151→1.0.154, `uuid` 1.27.0→1.28.0, `tokio` 1.53.2→1.53.3.
- npm (#31): `@tauri-apps/api` 2.12.1→2.12.4, `@tauri-apps/cli` 2.12.1→2.12.3, `@tauri-apps/plugin-dialog` 2.8.1→2.8.3, `@tauri-apps/plugin-sql` 2.5.0→2.6.0, `maplibre-gl` 6.11.2→6.14.0, `react`/`react-dom` 19.3.0→19.3.1, `@vitejs/plugin-react` 6.1.1→6.1.2, `vite` 8.3.2→8.3.4. #30 and #31 must land together — `tauri build` refuses mismatched plugin versions.
- `sha2` 0.10.9→0.11.0 (#26) and `sqlx` 0.8.6→0.9.0 (#28), both used only by the catalog migration-checksum repair (`src-tauri/src/migrations.rs`). `tauri-plugin-sql` itself still uses sqlx 0.8, so both versions are linked until it moves to 0.9; they share one `libsqlite3-sys`.
- Closed #32 (`vite` 8.3.3), superseded by #31.

## [0.0.5] - 2026-10-12

Prerelease — draws downloaded county data on the map. **First Linux release** (see the `linux` tag), alongside macOS.

### Added
- **Linux packages**: `.deb` (Ubuntu 22.04+/Debian 12+), `.rpm` (Fedora/RHEL/openSUSE), an AppImage (any distribution, no install) and a Flatpak (GNOME 51 runtime — the manifest was pinned to 47, which reached end-of-life in October 2025) for x86_64. `scripts/build-linux-docker.sh` builds all four from macOS in an Ubuntu 22.04 container; `build-linux.sh` gained `.rpm` output and clears stale bundles before building. The Flatpak's AppStream metadata now carries the real licence (Unlicense) and project links. README has Linux install instructions.
- **Downloaded layers are drawn.** Layers fetched on the Data screen (State Wildlife Areas, Walk-In Access, State Trust Land, GMUs, WGFD hunt/access areas, …) can now be switched on in the Layers tab and appear on the map, in the Preview and in the exported PDF, styled from each layer's config (the same colours as its swatch and legend entry), with the per-layer opacity slider. Data is read back with a new `read_layer_data` command and cached per download. Layers that need a download stay disabled until they've been downloaded.
- Preview and Export now load the project's **state** layer config as well as the national one, so state layers reach the legend and the print.

### Fixed
- **No GeoJSON overlay drew in the packaged app.** MapLibre v6 only locates its web worker itself when the page is served over http(s); the macOS app is served from `tauri://`, so every worker failed to load. This affected the print-area outline as well as the new layers. The worker is now bundled by Vite and registered explicitly (`src/lib/maplibreWorker.ts`).

### Known limitation
- Downloaded layers are drawn with each layer's fixed style; they aren't yet run through the land-access classification (the access rules expect PAD-US field names that these agency datasets don't use), so the Area tab's access-category overlay is still empty.

## [0.0.4] - 2026-10-12

Prerelease — **Windows and macOS** (see the `windows` and `macos` tags). Fixes county data downloads.

### Fixed
- **"Download Selected" always failed** with `missing field layer_id`. Tauri only converts top-level command argument names; the nested `DownloadItem` fields arrived as `layerId`/`layerName`/`downloadUrl` and didn't deserialize. `DownloadItem` now renames its fields to camelCase. Before 0.0.2 the failure was silent ("nothing happens"); 0.0.2–0.0.3 showed the error but still couldn't download. Affects every earlier release on both platforms.
- macOS capability schema (`src-tauri/gen/schemas/macOS-schema.json`) regenerated for Tauri 2.11.6 — generated output, no behaviour change.
- **Every county-data download URL was broken** (HTTP 400/403/404 — placeholder `opendata.arcgis.com` and `wgfd.wyo.gov` paths that never existed), so even with the fix above nothing could download. Repointed to the agencies' live ArcGIS feature services: CPW `CPWAdminData` (managed public-access properties, Walk-In Access, big-game GMUs), the Colorado State Land Board's surface ownership, WGFD Hunter Management Areas / Walk-In Hunting / Public Access Areas / Elk Hunt Areas, and OSLI state surface ownership. Verified against the live services: every layer downloads completely (feature totals match each service's record count).
- Downloads page through ArcGIS query results (1,000 features per request) instead of one request — four layers exceed the services' 2,000-record limit (WY state trust land is 19,319 parcels) — and treat ArcGIS's HTTP-200 error responses as errors. A layer can list `additionalDownloadUrls` to merge several sources into one file (OSLI splits state surface land across two services).
- Wyoming "Game Management Districts" is now **Elk Hunt Areas** — WGFD publishes per-species hunt areas, not a single district layer. **Checkerboard Ownership** is no longer offered for download: no public statewide dataset exists.
- **"Storage error: migration 1 was previously applied but has been modified"** on Windows builds 0.0.2–0.0.4. sqlx checksums the migration's exact text, and the Windows checkout embedded it with CRLF line endings, so it no longer matched catalogs created by LF builds. The migration is now always handed to sqlx with LF endings, a startup repair rewrites a CRLF-era checksum in place (data untouched), and `.gitattributes` pins `*.sql` to LF.

### Known limitation
- Downloaded layers are saved to disk but **not yet drawn on the map** — nothing reads them back, and the access rules expect PAD-US field names these agency datasets don't use. Wiring the offline overlays is planned work.

## [0.0.3] - 2026-10-11

Prerelease — **Windows and macOS** (see the `windows` and `macos` tags). Dependency update; no app behaviour changes beyond what the upgraded libraries bring.

### Dependencies
Merged Dependabot PRs, verified together against `master` (typecheck, Rust tests, clippy with `-D warnings`, fmt, and a full `tauri build` — CI alone doesn't run `tauri build`, which is what checks that the Rust plugin crates and their npm packages are on matching versions):
- Rust (#22): `tauri` 2.11.5→2.11.6, `tauri-build` 2.6.3→2.7.1, `tauri-plugin-dialog` 2.7.3→2.8.1, `tauri-plugin-opener` 2.5.5→2.7.0, `tauri-plugin-shell` 2.3.6→2.4.0, `tauri-plugin-sql` 2.4.1→2.5.0, `uuid` 1.26.0→1.27.0, `tokio` 1.53.1→1.53.2.
- npm (#23): `@tauri-apps/api` 2.11.1→2.12.1, `@tauri-apps/cli` 2.11.5→2.12.1, `@tauri-apps/plugin-dialog` 2.7.3→2.8.1, `@tauri-apps/plugin-sql` 2.4.1→2.5.0, `vite` 8.3.1→8.3.2. #22 and #23 must land together — `tauri build` refuses mismatched plugin versions.
- `rustls` 0.23.43→0.23.45 (#24), `source-map-js` 1.2.1→1.2.2 (#25).
- Regenerated Tauri capability schemas (`src-tauri/gen/schemas/`) for the new plugin versions.

## [0.0.2] - 2026-10-11

Prerelease. **Windows only** — see the `windows` tag; an x86_64 NSIS installer (per-user, no Administrator prompt). Unsigned, so Windows SmartScreen warns on first run (More info → Run anyway). Fixes from Windows 11 testing.

### Fixed
- **Magnetic declination was wrong**, not just stale: the WMM2025 Legendre recursion mixed fully-normalised constants into a Schmidt seed, and the geodetic rotation had a sign error. Denver read ~9.2°E and Seattle ~19.4°E; now 7.5°E / 14.9°E, matching NOAA. The compass rose shows the epoch it was computed for (e.g. "WMM2025 · 2026.8").
- **Map element toggles didn't affect the export.** The Preview checkboxes only changed the on-screen mock-up — unticking the title block still printed it. Elements are now saved per project (`elements` in project.json, `save_map_elements` command) and the PDF honours them. Every element can be turned off, including the access disclaimer.
- **`get_settings` dropped every key `AppSettings` doesn't list** — `hide_access_disclaimer`, `experience_level`, the export preferences and the first-run acknowledgement were saved but never read back, so those settings appeared to do nothing. It now returns all stored keys over the defaults.
- **Scale drift** (e.g. 1:49,909 for a chosen 1:50,000): moving the area box re-derived the scale from the moved box's degree extents. Moving no longer changes the scale; back-computed scales snap within 1%, and drifted custom scales saved by older builds are repaired on load.
- **Print layout overlaps**: the ratio text ran into the warning box, warning text overflowed its box, coordinate labels sat under the neatline and inside the title block, and the legend could overlap the map. Layout now comes from one module (`src/lib/pageLayout.ts`) with reserved space for every band and label; the legend wraps into columns. Checked across 1,280 paper/layout/scale/element combinations with no text overlaps.
- Multi-sheet overview page was stretched for non-square grids (2×1, 3×2); it now keeps its true aspect ratio.
- Data downloads gave no feedback on slow networks and hid failures: the error was only rendered inside the progress view, which vanished as soon as the download stopped. The button now shows "Starting…", progress shows bytes received, results/errors stay on screen, and the 120s total timeout is replaced by connect + 90s stall timeouts (files stream to disk).
- Project names with characters the PDF fonts can't encode (e.g. emoji) no longer make export fail.
- Windows: export paths with `\` separators display correctly; "Show in Finder" reads "Show in folder".

### Changed
- **Preview renders the real page**: drawing goes through a small painter interface (`src/lib/painter.ts`) with pdf-lib and SVG back ends, so the preview and the exported PDF come from the same code. Added zoom (buttons, Ctrl+scroll, Fit page/width, 100%) and drag-to-pan.
- Preview element changes are staged behind a **Save & Apply** button; the Preview re-reads the project on each visit.
- Layers tab fits and outlines the printed area (and follows it when the area changes) instead of centring once at a fixed zoom.
- Area tab shades the parts of the paper footprint that won't print as map, so the clear window is exactly the printed extent.

### Added
- Settings → Display: **Text size** (Normal / Large / Larger / Largest; default Large, via native webview zoom — new `core:webview:allow-set-webview-zoom` capability) and **Wide / curved screen** layout (Auto-detects 21:9+ monitors, or On/Off) that centres the app in a comfortable-width column.
- Settings dialog **Save & Close** button; settings changes broadcast so open screens update immediately.

## [0.0.1] - 2026-08-18

Initial prerelease. **macOS only** — see the `macos` tag; a universal (arm64 + x86_64) build. Unsigned/not notarized, so Gatekeeper requires right-click → Open on first launch. The Xcode/Swift build (`swift-app/`) isn't packaged in this release — its signing isn't set up yet.

### Added
- Initial commit of the Tauri v2 desktop app: custom paper size/scale/multi-sheet layouts, land-access overlays, USFS road/trail data, magnetic declination (WMM2025) and compass rose, offline-first county data download.
- `README.md`, documenting the dual Tauri/Swift build architecture and current state coverage (Colorado, Wyoming).
- Dependabot: version updates (`.github/dependabot.yml`, npm/cargo/GitHub Actions, weekly), security updates, and alerts.
- `code-quality.yml` CI workflow (frontend typecheck+build via Yarn, `cargo check`/`clippy`/`fmt` for the Rust backend) as a practical substitute for GitHub's native Code Quality product, which needs GitHub Advanced Security (not available on this repo's plan for a private repo — same blocker affects code scanning and secret scanning).

### Fixed
- CI workflow used `npm ci` against a Yarn-only project (no `package-lock.json`) — switched to `yarn install`/`yarn build`.
- CI pinned Node 20; a dependency (`@mapbox/jsonlint-lines-primitives`, pulled in by maplibre-gl) requires Node ≥22 — bumped the workflow.
- Existing Rust source wasn't `rustfmt`-clean — applied `cargo fmt` (whitespace only).
- `tauri.conf.json`'s version wasn't bumped along with `package.json`/`Cargo.toml` for the 0.0.1 release — corrected.
- App icon (`icon.jpeg`) had a checkerboard "transparency placeholder" baked into its pixels (JPEG has no alpha channel), visible behind the logo in every generated icon size. `scripts/strip_icon_checkerboard.py` rebuilds it: strip the checkerboard to real transparency, then composite onto an opaque cream/parchment background per Apple's macOS HIG (macOS icons must be fully opaque and fill the canvas themselves — a transparent icon is nearly invisible against the Dock's dark material in dark mode). `make_icons.sh` now sources the corrected `icon.png`. Not shipped in the 0.0.1 build — lands with the next code release.

### Dependencies
Bumped via Dependabot (individual PR commit history for these was lost during a later `git filter-repo` identity rewrite — see below — but the resulting versions are unchanged and verified against the live files):
- `actions/checkout` 4→7, `actions/setup-node` 4→7
- `uuid` 1.24.0→1.24.1 (Rust)
- `@vitejs/plugin-react` 4.7.0→5.2.0
- `typescript` 5.9.3→7.0.2
- `maplibre-gl` 4.7.1→6.3.0 — required real code fixes: v6 dropped the default export entirely (`import * as maplibregl` instead of a default import, across 4 files), the global `GeoJSON.*` namespace disappeared (it had only ever arrived via a triple-slash reference inside maplibre-gl v4's own types — added `@types/geojson` as an explicit dependency instead), and `preserveDrawingBuffer` moved into a nested `canvasContextAttributes` object.
- `react`/`react-dom`/`@types/react` 18→19 — required a real code fix: the global `JSX` namespace moved to `React.JSX` (switched to `ReactElement` from `"react"`). Also caught and fixed a related gap Dependabot's grouping missed: `@types/react-dom` stayed on ^18 while everything else moved to ^19.

### Repository housekeeping
- Renamed the default branch from `main` to `master`.
- Rewrote all commit authors/committers across every branch to `scotCW <299917302+scotCW@users.noreply.github.com>` — earlier commits had accidentally picked up a real name and university email from local git config. This was a hard history rewrite (new SHAs, force-pushed); it's why the five dependency-bump PRs above don't show individual commits in the current history even though their changes are all present.
