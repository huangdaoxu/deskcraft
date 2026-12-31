# DeskCraft

[English](./README.md) | 简体中文

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Platform](https://img.shields.io/badge/Platform-macOS%20%7C%20Windows-lightgrey.svg)](#工具目录)

**专为 macOS 与 Windows 打造的轻量、透明、可本地自编译的桌面小工具合集。**

DeskCraft 是一个个人开源工具库，专门解决日常桌面系统中的各种小痛点——拒绝臃肿的厂商套件、拒绝后台遥测和黑盒安装包，每一个工具都力求代码精简、边界透明、随时可以自己审查并在本机一键编译。

## 设计理念

- **小而专注**：每个工具放在独立子目录中，只把一件小事做到顺手、稳定。
- **源码可审计**：代码短小直观，几分钟就能通读完，直接用系统自带工具链在本机编译。
- **纯本地、零冗余**：不做多余的联网请求、无统计上报、无后台静默更新，极低内存与 CPU 占用。
- **图形界面 + 命令行兼顾**：提供简洁清爽的原生设置页面，同时按需提供高效的命令行控制能力。

## 工具目录

### macOS 工具（`macos/`）

| 工具 | 简介 | 技术栈 | 文档 |
| :--- | :--- | :--- | :--- |
| **[折栏 BarDrawer](./macos/bar-drawer/)** | Fuck Bartender，这就是开源版的 Bartender。把菜单栏图标收到一个图标后面，点一下排成一条，点哪个就在下面打开它的菜单或面板，和平时一样用。只拨 macOS 自带的开关，不用私有接口；零联网，约 1.5 MB。[下载](https://github.com/huangdaoxu/deskcraft/releases?q=BarDrawer) | Swift · SwiftUI · ScreenCaptureKit | [简体中文](./macos/bar-drawer/README.zh-CN.md) · [English](./macos/bar-drawer/README.md) |
| **[MouseScroll](./macos/mouse-scroll/)** | 独立反转外接鼠标滚轮方向，完全不影响 MacBook 触控板。自带原生 SwiftUI 设置页面、顶部菜单栏图标、实时设备识别栏及命令行控制；零联网、编译产物仅 ~500 KB。 | Swift · SwiftUI · CoreGraphics | [简体中文](./macos/mouse-scroll/README.zh-CN.md) · [English](./macos/mouse-scroll/README.md) |

### Windows 工具（`windows/`）

| 工具 | 简介 | 技术栈 | 文档 |
| :--- | :--- | :--- | :--- |
| *持续更新中* | 后续开发的 Windows 轻量桌面小工具将统一收录在此目录。 | — | [简体中文](./windows/README.zh-CN.md) · [English](./windows/README.md) |

## 仓库结构

```text
deskcraft/
├── README.md                  # 英文总览
├── README.zh-CN.md            # 简体中文总览（本文件）
├── LICENSE                    # MIT 开源协议
├── .github/workflows/         # 自动编译、测试和发布
├── macos/                     # macOS 原生小工具
│   ├── bar-drawer/            # 开源版 Bartender：折叠菜单栏图标
│   └── mouse-scroll/          # 外接鼠标独立滚轮反转工具
│       ├── README.md          # 工具文档（英文）
│       ├── README.zh-CN.md    # 工具文档（简体中文）
│       ├── build.sh           # 一键本地编译与安装脚本
│       └── src/               # 精简可审计源码
└── windows/                   # Windows 原生小工具
    ├── README.md
    └── README.zh-CN.md
```

## 新增工具规范

后续往 DeskCraft 收录新工具时统一遵循以下约定：

1. 按平台放入 `macos/<tool-name>/` 或 `windows/<tool-name>/`（目录名采用小写短横线命名）。
2. 每个子目录同时提供 `README.md`（英文）与 `README.zh-CN.md`（简体中文），写清适用场景、权限说明、编译安装、用法与彻底卸载方式。
3. 提供一键本地编译脚本（如 `build.sh` 或 `build.ps1`），让任何使用者都能自行核验并从源码构建。要另外提供下载的，由 GitHub Actions 从标签编译，发到 [Releases](https://github.com/huangdaoxu/deskcraft/releases) 页面。
4. 同步更新根目录中英文 README 中的 [工具目录](#工具目录) 表格。

## 开源协议

基于 MIT 协议开源，详见 [LICENSE](./LICENSE)。
