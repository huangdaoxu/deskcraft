# MouseScroll

[English](./README.md) | 简体中文 | [← 返回 DeskCraft 总目录](../../README.zh-CN.md)

**一个仅 ~500 KB、零联网、可本地自编译的 macOS 小工具：只反转外接鼠标滚轮方向，完全不影响 MacBook 触控板。**

## 解决什么问题？

在 macOS 中，系统自带的 **「自然滚动」** 开关（`com.apple.swipescrolldirection`）是触控板与外接鼠标全局共用的——把鼠标滚轮调顺手了，触控板方向就反了；调回触控板，鼠标又反了。

相比安装体积庞大且带后台遥测的厂商驱动（如 Logi Options+），或把最高级输入权限交给闭源/第三方预编译软件，**MouseScroll** 全部源码仅约 400 行纯 Swift 代码：你几分钟就能逐行读完，并用苹果自带编译器在本机几秒内亲自编译出来。

## 功能特点

- **只反转外接鼠标，绝不碰触控板**：基于系统事件字段 `scrollWheelEventIsContinuous` 精准区分——触控板连续滚动（`!= 0`）原样放行，外接鼠标离散滚轮（`== 0`）独立取反。
- **垂直 / 水平独立开关**：默认开启垂直（上下）反转；支持按需开启水平（左右）反转，适配带滚轮左右倾斜或侧滚轮的鼠标（如罗技 MX / M 系列）。
- **原生 SwiftUI 设置页面 + 菜单栏小图标**：清爽的原生设置窗口、单实例防重复拦截、菜单栏快速开关，以及底部的**实时识别栏**（滚鼠标或滑触控板时实时提示是否已反转或放行）。
- **同时支持命令行控制**：可在终端直接查询状态、启停或切换开关，并与图形界面实时同步。
- **透明开机自启**：通过标准的 `~/Library/LaunchAgents/com.local.MouseScroll.plist` 实现，登录后静默驻留菜单栏（`--background`）。
- **异常自恢复**：系统偶发超时停用事件拦截或休眠唤醒后自动重新激活，不静默失效。

## 安全与透明（随时可自行核验）

由于 macOS 系统机制要求，任何全局修改滚轮方向的工具都必须申请高权限输入授权。因此 MouseScroll 从设计之初就坚持最小化与完全透明：

- **零联网**：无任何 `URLSession`、Socket、统计上报或自动更新代码。
- **零第三方依赖**：仅链接苹果官方系统框架（`Cocoa`、`SwiftUI`、`CoreGraphics`）。
- **最小事件订阅**：`CGEventTap` 仅订阅 `CGEventType.scrollWheel`（滚轮事件），完全不监听键盘按键、鼠标点击或屏幕内容。
- **编译后自行核验命令**：
  ```bash
  # 检查链接库（全部为苹果系统库 /System/Library 与 /usr/lib）
  otool -L /Applications/MouseScroll.app/Contents/MacOS/MouseScroll

  # 检查运行时的网络连接数（应无任何输出）
  lsof -nP -i -a -p "$(pgrep -x MouseScroll)"
  ```

## 环境要求

- macOS 13.0 及以上（已在 Apple Silicon / macOS 27.3 实测通过）
- 已安装 Xcode 或 Xcode Command Line Tools（如未安装，运行 `xcode-select --install`）

## 快速开始（一键本地编译与安装）

```bash
git clone https://github.com/huangdaoxu/deskcraft.git
cd deskcraft/macos/mouse-scroll

# 本机编译并安装到 /Applications/MouseScroll.app
./build.sh --install

# 启动并打开设置窗口
open -a MouseScroll
```

> 如果只想先编译到本地目录查看产物而不安装到 `/Applications`，直接执行 `./build.sh`，产物位于 `build/MouseScroll.app`。

## 首次使用授权步骤

请先保持 macOS **系统设置 → 触控板 → 自然滚动** 为 **开启** 状态（触控板正常方向），然后按以下步骤授权：

1. 点击 MouseScroll 窗口里的 **「打开系统设置授权」** 按钮（或手动前往 **系统设置 → 隐私与安全性**）。
2. 按你的 macOS 版本操作：
   - **macOS 27 及以上**：进入 **「系统与App保护覆盖」**，点列表左下角 **`+`**，在「应用程序」中选中 **MouseScroll**；在系统弹出的对话框中**不要点蓝色的「选取App」**，请点左边的 **「覆盖系统保护」**（否则无法在所有软件中全局生效），随后按提示点「好」→「允许」并通过触控 ID / 密码验证。
   - **macOS 13 – 26**：进入 **「辅助功能」**，点左下角 **`+`** 添加 **MouseScroll** 并打开开关。
3. 授权完成后 1～2 秒内，窗口顶部状态灯会自动变绿显示 **「运行中」**，无需重启 App。
4. 分别滚一下外接鼠标滚轮、滑一下 MacBook 触控板，确认方向顺手且窗口底部实时识别提示正常。
5. 按需打开 **「登录时自动启动」**，直接关闭窗口即可（程序会在顶部菜单栏静默运行）。

## 命令行用法

在 `MouseScroll.app` 运行期间，也可以直接通过命令行查询或控制（修改会立即生效并同步到设置窗口）：

```bash
APP=/Applications/MouseScroll.app/Contents/MacOS/MouseScroll

$APP status              # 查看进程状态与当前配置
$APP on                  # 开启鼠标滚轮反转
$APP off                 # 暂停鼠标滚轮反转
$APP vertical on|off     # 开启 / 关闭垂直（上下）反转
$APP horizontal on|off   # 开启 / 关闭水平（左右）反转
$APP show                # 唤出图形设置窗口
$APP quit                # 退出后台进程
$APP --help              # 查看帮助信息
```

如果常用命令行，可以在 `~/.zshrc` 里加一行别名：

```bash
alias mousescroll="/Applications/MouseScroll.app/Contents/MacOS/MouseScroll"
```

## 源码结构

```text
macos/mouse-scroll/
├── build.sh                 # 一键编译 Swift 源码、生成图标、自签名并安装
└── src/
    ├── ScrollEngine.swift   # 核心 CGEventTap 滚轮拦截引擎与配置持久化
    ├── SettingsView.swift   # 原生 SwiftUI 设置界面与实时识别状态栏
    └── main.swift           # 程序入口、菜单栏图标、LaunchAgent 开机自启与命令行控制
```

## 彻底卸载

如需完全移除 MouseScroll 及其全部本地配置：

```bash
pkill -x MouseScroll 2>/dev/null || true
rm -rf /Applications/MouseScroll.app
rm -f ~/Library/LaunchAgents/com.local.MouseScroll.plist
rm -f ~/Library/Preferences/com.local.MouseScroll.plist
```

随后可在 **系统设置 → 隐私与安全性 → 系统与App保护覆盖**（或 **辅助功能**）中选中 **MouseScroll** 点 `-` 移除权限记录。
