<p align="center">
  <img src="assets/icon-preview.png" width="128" height="128" alt="DockOtter Icon" />
</p>

<h1 align="center">DockOtter</h1>

<p align="center">
  <strong>Keep macOS "Show recent apps in Dock" enabled — without leaving quit apps lingering behind.</strong><br/>
  <strong>开启 macOS「显示最近使用的 App」，但不让已彻底关闭的应用继续滞留在程序坞中。</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-blue?style=flat-square" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-brightgreen?style=flat-square" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/License-MIT-lightgrey?style=flat-square" alt="MIT License" />
</p>

---

## Why DockOtter? / 为什么做 DockOtter？

When **"Show suggested and recent apps in Dock"** is enabled on macOS, apps you open appear in the right section of the Dock — and **stay there even after you completely quit (`⌘Q`) them**.

**DockOtter** is a tiny native macOS menu bar utility that sweeps away **only the apps that have already quit**, smoothly and without restarting or flickering your Dock.

当你开启 macOS 的「在程序坞中显示建议 App 和最近使用的 App」后，即使你用 `⌘Q` 彻底退出了某个软件，它的图标依然会滞留在 Dock 栏右侧。**DockOtter（码头水獭）** 是一款极简原生菜单栏工具，帮你无痕扫走「已彻底退出」的滞留图标，同时完整保留正在运行的应用，全程不重启 Dock、零抖动。

## Features / 核心功能

- **Zero-Flicker Native Removal / 零抖动原生平滑移除**：Uses macOS Accessibility API to trigger Dock's native "Remove from Dock" action — **no `killall Dock`, no Dock restart or flicker**.
- **Single-Click Popover & Double-Click Clean / 单击看面板，双击直接清理**：Single-click the menu bar otter icon to inspect status, or **double-click** it to sweep quit apps immediately (or press **`⌃⌥⌘D`** anywhere).
- **App Whitelist with Full Search / 全量扫描白名单**：Browse and search all installed apps on your Mac, and pin favorites to the whitelist so they are never removed.
- **Optional Auto-Clean on Quit / 退出后自动清理（可选）**：Listens to `NSWorkspace.didTerminateApplicationNotification` with configurable debounce delay (`1s / 1.5s / 3s`).
- **Playful Water-Shake Launch Animation / 水獭抖水启动动画**：A 2-second native SwiftUI Canvas animation where the otter shakes off water droplets on launch.
- **Smart Dock Icon & Bilingual UI / 智能 Dock 图标与中英双语**：Shows the Dock icon while the main window is open and hides quietly to the menu bar when closed. Auto-adapts to English / Simplified Chinese (with manual override).
- **Online Update Check / 在线检查更新**：Check for new GitHub Releases right from the About tab.

## Installation / 下载与安装

1. Download the latest **`DockOtter-v1.0.0-universal.dmg`** from [GitHub Releases](https://github.com/bingo0105/DockOtter/releases) (supports both **Apple Silicon** and **Intel** Macs, macOS 13.0+).
2. Open the `.dmg` and drag **DockOtter.app** into **Applications**.
3. **First Launch Notice / 首次打开说明（未公证开源软件）**：
   Because this free open-source app is not signed with a paid Apple Developer ID (\$99/yr), macOS Gatekeeper may show *"cannot be verified"* or *"is damaged"* on first launch. Run this single command in Terminal after dragging it to Applications:

   ```bash
   xattr -cr /Applications/DockOtter.app
   ```

4. **Grant Accessibility Permission / 开启辅助功能权限（必需）**：
   Enable `DockOtter` in **System Settings → Privacy & Security → Accessibility** so it can smoothly remove closed Dock items without restarting the Dock.

## Build from Source / 从源码编译

Requires macOS 13+ and Xcode Command Line Tools (`swift`).

```bash
chmod +x scripts/build_app.sh
./scripts/build_app.sh
```

Outputs:
- `dist/DockOtter.app` (Universal `arm64 + x86_64`)
- `dist/DockOtter-v1.0.0-universal.dmg`

## How It Works / 实现原理

DockOtter reads `recent-apps` from `com.apple.dock` (read-only) to identify unpinned apps that have already quit (`NSWorkspace.shared.runningApplications`), locates only the matching non-running items **to the right of the Dock separator** via macOS Accessibility (`AXUIElement`), and triggers Dock's native **"Remove from Dock"** menu action. Your pinned apps on the left are never touched, and the Dock never restarts or flickers.

## License

[MIT](LICENSE)
