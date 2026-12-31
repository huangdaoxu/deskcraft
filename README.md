# DeskCraft

English | [简体中文](./README.zh-CN.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Platform](https://img.shields.io/badge/Platform-macOS%20%7C%20Windows-lightgrey.svg)](#catalog)

**Handcrafted, lightweight, self-compiled desktop utilities for macOS and Windows.**

DeskCraft is a public monorepo of small, focused desktop utilities built to solve everyday OS annoyances without installing bloated vendor suites, background telemetry daemons, or black-box binaries.

## Design Principles

- **Small & single-purpose** — Each tool lives in its own self-contained folder and solves one problem well.
- **Auditable source code** — Clean, concise source code you can read in minutes and compile locally on your own machine.
- **Local-first & zero bloat** — No unnecessary network calls, no telemetry, no hidden updaters, minimal memory and CPU footprint.
- **GUI + CLI friendly** — Clean native settings UI where helpful, paired with simple command-line controls whenever practical.

## Catalog

### macOS (`macos/`)

| Tool | Description | Stack | Docs |
| :--- | :--- | :--- | :--- |
| **[BarDrawer](./macos/bar-drawer/)** | Fuck Bartender: this is the open-source Bartender. Folds menu bar icons behind one icon and drops them down in a row, where each one opens its menu or panel as usual. Uses macOS's own switches, no private APIs. Zero networking, under 2 MB. [Download](https://github.com/huangdaoxu/deskcraft/releases?q=BarDrawer) | Swift · SwiftUI · ScreenCaptureKit | [English](./macos/bar-drawer/README.md) · [简体中文](./macos/bar-drawer/README.zh-CN.md) |
| **[MouseScroll](./macos/mouse-scroll/)** | Reverse external mouse scroll wheel direction independently without affecting the MacBook trackpad. Native SwiftUI settings UI, menu bar icon, live device monitor, and CLI control. Zero networking, ~500 KB compiled app. | Swift · SwiftUI · CoreGraphics | [English](./macos/mouse-scroll/README.md) · [简体中文](./macos/mouse-scroll/README.zh-CN.md) |

### Windows (`windows/`)

| Tool | Description | Stack | Docs |
| :--- | :--- | :--- | :--- |
| *Coming soon* | Lightweight Windows desktop utilities will be added here. | — | [English](./windows/README.md) · [简体中文](./windows/README.zh-CN.md) |

## Repository Structure

```text
deskcraft/
├── README.md                  # English overview (this file)
├── README.zh-CN.md            # Simplified Chinese overview
├── LICENSE                    # MIT License
├── .github/workflows/         # Builds, tests and releases
├── macos/                     # macOS native utilities
│   ├── bar-drawer/            # Open-source Bartender: folds menu bar icons
│   └── mouse-scroll/          # Independent external mouse scroll reverser
│       ├── README.md          # Tool docs (English)
│       ├── README.zh-CN.md    # Tool docs (Chinese)
│       ├── build.sh           # Local build & install script
│       └── src/               # Minimal auditable source code
└── windows/                   # Windows native utilities
    ├── README.md
    └── README.zh-CN.md
```

## Conventions for Adding New Tools

Every tool added to DeskCraft follows a consistent structure:

1. Place it under `macos/<tool-name>/` or `windows/<tool-name>/` (use lowercase kebab-case).
2. Include both `README.md` (English) and `README.zh-CN.md` (Simplified Chinese) with clear build steps, required OS permissions, usage, and uninstall instructions.
3. Provide a one-command local build script (e.g., `build.sh` or `build.ps1`) so users never have to trust opaque prebuilt binaries. If you also offer a download, let GitHub Actions build it from a tag and publish it on the [Releases](https://github.com/huangdaoxu/deskcraft/releases) page.
4. Add an entry to the [Catalog](#catalog) table in both root READMEs.

## License

MIT — see [LICENSE](./LICENSE).
