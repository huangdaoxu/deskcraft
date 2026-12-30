# MouseScroll

English | [简体中文](./README.zh-CN.md) | [← Back to DeskCraft](../../README.md)

**A tiny (~500 KB), zero-network, self-compiled macOS utility that reverses external mouse wheel scrolling without touching your MacBook trackpad.**

## Why This Exists

On macOS, the built-in **Natural Scrolling** setting is shared globally between the trackpad and external mice (`com.apple.swipescrolldirection`). Changing it for a traditional mouse wheel flips the MacBook trackpad the wrong way.

Instead of installing heavy vendor drivers (like Logi Options+) or trusting opaque prebuilt binaries with high-privilege macOS input permissions, **MouseScroll** gives you ~400 lines of plain, auditable Swift code that you can inspect yourself and compile locally in seconds.

## Features

- **Independent mouse wheel reversal** — Distinguishes discrete mouse wheels (`scrollWheelEventIsContinuous == 0`) from continuous trackpad gestures (`!= 0`), reversing only the mouse while passing trackpad events through untouched.
- **Vertical & horizontal toggles** — Reverse vertical scroll (enabled by default) and optionally reverse horizontal tilt-wheel / thumb-wheel scroll.
- **Native SwiftUI settings UI & menu bar icon** — Clean macOS settings window, optional menu bar quick toggle, single-instance protection, and a live device monitor showing whether your last scroll came from a mouse or the trackpad.
- **CLI control built in** — Check status or toggle settings directly from the terminal with real-time sync to the running app.
- **Launch at Login** — Transparent user-level `~/Library/LaunchAgents/com.local.MouseScroll.plist` toggle, starting quietly in the menu bar (`--background`).
- **Auto-recovery** — Automatically re-enables the event tap if macOS temporarily times it out or after waking from sleep.

## Security & Auditability

Because macOS requires an Accessibility-level permission to modify global scroll events, MouseScroll is intentionally minimal so you can audit the entire codebase in 2 minutes:

- **Zero networking** — No `URLSession`, sockets, analytics, crash reporters, or auto-updaters.
- **Zero third-party dependencies** — Links only Apple system frameworks (`Cocoa`, `SwiftUI`, `CoreGraphics`).
- **Minimal event mask** — Subscribes strictly to `CGEventType.scrollWheel`. It never subscribes to keyboard input, mouse clicks, or screen content.
- **Verify it yourself** after building:
  ```bash
  # Inspect linked frameworks (only Apple /System/Library and /usr/lib)
  otool -L /Applications/MouseScroll.app/Contents/MacOS/MouseScroll

  # Verify zero open network sockets while running
  lsof -nP -i -a -p "$(pgrep -x MouseScroll)"
  ```

## Requirements

- macOS 13.0 (Ventura) or later (tested on Apple Silicon / macOS 27.3)
- Xcode Command Line Tools (`xcode-select --install`) or Xcode

## Quick Start (Build & Install)

```bash
git clone https://github.com/huangdaoxu/deskcraft.git
cd deskcraft/macos/mouse-scroll

# Compile locally and install to /Applications/MouseScroll.app
./build.sh --install

# Launch the settings window
open -a MouseScroll
```

> If you only want to build without installing to `/Applications`, run `./build.sh`. The compiled bundle will be at `build/MouseScroll.app`.

## First-Time macOS Permission Setup

Keep macOS **System Settings → Trackpad → Natural Scrolling** **ON** (normal trackpad direction), then grant MouseScroll permission to modify scroll events:

1. In the **MouseScroll** window, click the **Open System Settings** button (or open **System Settings → Privacy & Security** manually).
2. Depending on your macOS version:
   - **macOS 27+**: Open **Override System and App Protections** (中文：`系统与App保护覆盖`), click **`+`**, select **MouseScroll** from `/Applications`, choose **Override System Protection** (do *not* select specific apps only, otherwise scrolling won't reverse system-wide), and confirm with Touch ID / password.
   - **macOS 13 – 26**: Open **Accessibility** (中文：`辅助功能`), click **`+`**, select **MouseScroll** from `/Applications`, and enable its toggle.
3. Within 1–2 seconds the status dot in MouseScroll will turn green (**Running**) automatically — no restart needed.
4. Roll your mouse wheel and swipe your trackpad to confirm in the live indicator at the bottom of the window.
5. Enable **Start at Login** if desired, then close the window (the app stays quietly in the menu bar).

## Command-Line Usage

While `MouseScroll.app` is running, you can also control it from any shell (changes apply immediately and sync with the GUI):

```bash
APP=/Applications/MouseScroll.app/Contents/MacOS/MouseScroll

$APP status              # Show process state and current settings
$APP on                  # Enable mouse scroll reversal
$APP off                 # Pause mouse scroll reversal
$APP vertical on|off     # Toggle vertical (up/down) scroll reversal
$APP horizontal on|off   # Toggle horizontal (left/right) scroll reversal
$APP show                # Bring the GUI settings window to the front
$APP quit                # Quit the running MouseScroll app
$APP --help              # Print CLI help
```

Optional convenience alias in `~/.zshrc`:

```bash
alias mousescroll="/Applications/MouseScroll.app/Contents/MacOS/MouseScroll"
```

## Source Structure

```text
macos/mouse-scroll/
├── build.sh                 # Compiles Swift sources, generates AppIcon.icns, signs & installs
└── src/
    ├── ScrollEngine.swift   # Core CGEventTap scroll-wheel interceptor & persistence
    ├── SettingsView.swift   # Native SwiftUI settings UI & live scroll monitor
    └── main.swift           # App entry point, menu bar icon, LaunchAgent manager, CLI handler
```

> Note: The in-app UI labels are currently written in Simplified Chinese. PRs or forks adding localized strings are welcome.

## Uninstall

To completely remove MouseScroll and all of its local files:

```bash
pkill -x MouseScroll 2>/dev/null || true
rm -rf /Applications/MouseScroll.app
rm -f ~/Library/LaunchAgents/com.local.MouseScroll.plist
rm -f ~/Library/Preferences/com.local.MouseScroll.plist
```

You can also remove **MouseScroll** from **System Settings → Privacy & Security → Override System and App Protections** (or **Accessibility**).
