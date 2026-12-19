# Better Engine

A native macOS live wallpaper engine inspired by Wallpaper Engine — built with Swift, AppKit, SwiftUI, AVFoundation, WebGL, and ScreenCaptureKit.

## Features

- **All 4 Wallpaper Types**
  - **Scene (2D & 3D):** Unified 60 FPS WebGL compositor with built-in 3D shaders, particle systems, custom JS scripts, and an interactive **Scene Editor**.
  - **Steam Workshop Scenes (`.pkg` / `.tex`):** Native `PKGV` + `TEXV`/`TEXB`/`TEXS` decoder (LZ4, DXT1/3/5, RGBA, animated spritesheets) with real painted effect masks (`shake`, `foliagesway`, `waterwaves`, `waterripple`, `waterflow`, `scroll`, `pulse`, `spin`) and native `particles/*.json` emitters.
  - **Video:** Hardware-accelerated `AVQueuePlayer` + `AVPlayerLooper` (`MP4`, `MOV`, `M4V`) with WebKit fallback (`WebM`, `GIF`, `WebP`).
  - **Web:** Local HTML/folders and live URLs with Wallpaper Engine audio & property shims and native mouse tracking.
  - **Application:** Live macOS window mirroring via ScreenCaptureKit (`IOSurface`) or local app runner.
- **Steam Workshop Browser & Downloader**
  - Built-in Workshop browser for Wallpaper Engine (`431960`) with 1-click download & import via `steamcmd` (silent cached login or Terminal fallback) and batch queue support.
- **Rainmeter-Style Desktop Widgets**
  - 5 customizable desktop widget skins (including **Mond** with bundled **Anurati** & **Quicksand** fonts + 18 more open-source Rainmeter fonts), independent weekday/date/time sizing, live CPU/RAM/Battery telemetry, and per-wallpaper widget colors.
- **Smart Performance & macOS Integration**
  - Multi-monitor support, smart auto-pause/auto-mute on battery, Low Power Mode, lock/sleep, or fullscreen apps, on-demand mouse tracking (0% cursor overhead when unused), and clean menu bar controls.

---

## Installation

1. Download **`Better-Engine-macOS.zip`** from the [Releases](https://github.com/8yahya9/Better-Engine/releases) page and unzip it.
2. Drag **`Better Engine.app`** into your **`/Applications`** folder.
3. Because the app is ad-hoc signed (not Apple-notarized), macOS may warn on first launch. Open Terminal once and run:
   ```bash
   xattr -cr "/Applications/Better Engine.app" && open "/Applications/Better Engine.app"
   ```
4. *(Optional)* To download Steam Workshop wallpapers directly inside the app, install `steamcmd`:
   ```bash
   brew install --cask steamcmd
   ```

---

## Build from Source

### Requirements
- macOS 14.0 (Sonoma) or newer
- Xcode Command Line Tools (`xcode-select --install`)

### Build & Package
```bash
./Scripts/build_app.sh
```
This compiles the release binary, generates `AppIcon.icns`, bundles the 20 Rainmeter fonts, ad-hoc signs the bundle, and outputs:
```
dist/Better Engine.app
```

To install your local build to `/Applications`:
```bash
rm -rf "/Applications/Better Engine.app" && cp -R "dist/Better Engine.app" "/Applications/Better Engine.app" && open "/Applications/Better Engine.app"
```

---

## Data Storage
Wallpapers, thumbnails, and settings are stored locally in:
```
~/Library/Application Support/AuraEngine/
```
No Steam passwords are ever stored by the app.

## License
MIT License — see [LICENSE](LICENSE).
