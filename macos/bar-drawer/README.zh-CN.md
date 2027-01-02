<p align="center"><img src="./images/icon.png" width="112" alt=""></p>
<h1 align="center">折栏 BarDrawer</h1>
<p align="center"><b>Fuck Bartender —— 这就是开源版的 Bartender。</b></p>
<p align="center">
  <a href="https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg"><img src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-%E6%8A%98%E6%A0%8F-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="下载折栏"></a>
</p>
<p align="center">macOS 27 及以上 · Apple 芯片 · 约 2 MB · 免费开源</p>
<p align="center"><a href="./README.md">English</a> · 简体中文 · <a href="../../README.zh-CN.md">DeskCraft 的其他工具</a></p>

<p align="center"><img src="./images/demo.zh-CN.webp" width="640" alt="点一下折栏图标：收起来的图标排成一条，系统监控的面板和网盘的菜单就在下面打开"><br><sub>在 macOS 27 上实录，图标是示例，停顿剪短过</sub></p>

菜单栏图标太多，就把它们收进折栏。点一下折栏图标，下面弹出一条，收起来的图标原样排在里面；点哪个，它的菜单或面板就在那一条下面打开，和平时一样用。上面的菜单栏一动不动。

## 为什么做它

Bartender 收费，也不开源。出了问题只能等它更新，macOS 一升级，还可能要再买新版：[Bartender 6 不支持 macOS 27，得用 Bartender 7](https://macbartender.com/Bartender6/support)。

折栏换了个做法：macOS 的「系统设置 → 菜单栏」里，本来就给每个 App 准备了「允许在菜单栏显示」的开关。折栏只是替你拨这些开关，不用私有接口，不改系统别的地方，所以系统升级后不容易坏。真坏了，代码全在这里，八千七百行左右的 Swift，谁都能改。

## 能做什么

- **想收哪个收哪个。** 把图标拖到三栏里：留在菜单栏、收进折栏、始终隐藏。
- **收起来照样用。** 图标是它在菜单栏上真实的样子，数字会实时变；左键、右键、菜单、大面板都能用。iStat Menus 这样又宽又一直在变的也可以。
- **不怕刘海。** 刘海旁边放不下的图标，收进折栏就都能点到。
- **全屏里也能用。** 鼠标移到屏幕最上边，点折栏就行。菜单栏自己收走以后，那一条还在，照样能点开。
- **一定放得回来。** 退出时全部放回菜单栏。就算它崩溃或被强制退出，也有另一个小进程在一秒内替它放回。不想用了，你也随时能在系统设置里自己打开。
- **不打扰。** App 约 2 MB，不联网，不收集任何数据。
- **中文和英文。** 跟着系统语言走，简体中文系统显示中文，其他显示英文。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./images/arrange-dark.zh-CN.webp">
    <img src="./images/arrange.zh-CN.webp" width="720" alt="排列页：拖动图标，决定谁留下、谁收起">
  </picture>
</p>

## 安装

### 直接下载

1. [下载折栏](https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg)，打开后把 BarDrawer 拖到旁边的「应用程序」上。
2. 到「应用程序」里打开它。macOS 会拦下来，说「Apple无法验证」它是否包含恶意软件，因为折栏没有买苹果的开发者证书。点「完成」，别点蓝色的「移到废纸篓」。再到「系统设置 → 隐私与安全性」，往下找到折栏，点「仍要打开」，弹框里再点一次，用密码或触控 ID 确认。
3. 跟着欢迎页走完，把图标拖进「收进折栏」。

下载的包是 GitHub 用这个仓库的源码自动编译的，过程在 [Actions](https://github.com/huangdaoxu/deskcraft/actions/workflows/bar-drawer.yml) 里都能看到。

**更新：** 先退出折栏，再用同样的办法装上新版，问到时选「替换」。设置和权限都还在，「仍要打开」可能要再点一次。

从 0.1.2 或更早的版本更新，权限要最后重新给一次，因为 0.1.3 换了签名。到「系统设置 → 隐私与安全性」，在「录屏」和「系统与 App 保护覆盖」里，先用 **–** 删掉旧的折栏（它看着是开的，其实已经不算数了），再照折栏的提示允许。

### 自己编译

需要 Xcode 27 或对应的命令行工具（`xcode-select --install`）。

```bash
git clone https://github.com/huangdaoxu/deskcraft.git
cd deskcraft/macos/bar-drawer
./build.sh --install
open -a BarDrawer
```

自己编译的不会被 macOS 拦，重新编译后权限也不用再给。

## 怎么用

| 操作 | 结果 |
| :--- | :--- |
| 点折栏图标 | 弹出那一条，再点收起 |
| 点那一条里的图标 | 打开它的菜单或面板；再点一次关掉。右键也可以 |
| 按住 `⌥` 点折栏图标 | 连「始终隐藏」的一起显示 |
| 按 `⌃⌥M` | 不用鼠标弹出那一条；数字键直接选，方向键移动，回车打开，`Esc` 关掉 |
| 右键点折栏图标 | 排列、设置、暂停、退出 |

第一次用时，按住 `⌘` 把折栏图标拖到最右边，挨着控制中心，以后它就不会动了。

## 需要哪些权限

| 权限 | 要不要 | 用来做什么 |
| :--- | :--- | :--- |
| 菜单栏开关文件 | 必须，第一次使用时选一下 | 读写「允许在菜单栏显示」的开关 |
| 录屏 | 可选 | 显示图标真实的样子，让面板在那一条下面打开。只截菜单栏和弹出的位置，图片只留在本机。不给的话显示 App 图标 |
| 系统与 App 保护覆盖（27.3 以前叫辅助功能） | 可选 | 替你点开图标。不给的话，图标会回到菜单栏，由你自己再点一下 |

给了录屏权限以后，第一次点开折栏时，macOS 还会弹一个框，问能不能让它直接访问屏幕和音频，点「允许」就行，以后隔一阵可能还会再问。这是系统的统一说法，折栏不录音。

那一条开着的时候，菜单栏最右边会亮一个紫色小点，时钟跟着挪 3 点。这是 macOS 在告诉你「有 App 在看屏幕」，凡是看屏幕的 App 都会亮，[Bartender 也一样](https://www.macbartender.com/Bartender5/ScreenCaptureMenuBarItem/)，谁也关不掉。收掉那一条，几秒后它自己就没了。

第三项权限很大，有了它，一个 App 能操作这台 Mac 上的所有 App。折栏只用它来点菜单栏图标，相关代码在 [`Reveal.swift`](./src/Reveal.swift) 和 [`RealMenu.swift`](./src/RealMenu.swift)，建议看过再给。

## 目前的限制

- 只在一台 M1 Pro、macOS 27.3 的 MacBook 上长期试过，别的机器欢迎试了告诉我。
- 时钟、控制中心这些系统图标收不了，苹果没给开关。
- 开关是按 App 算的，同一个 App 的几个图标只能一起收。
- 少数带滑块、按钮的菜单照不出来，会在它原来的位置打开。
- 还不能给图标排先后。

## 命令行

```bash
alias bardrawer=/Applications/BarDrawer.app/Contents/MacOS/BarDrawer
bardrawer fold        # 收起
bardrawer unfold      # 全部展开
bardrawer open iStat  # 打开一个收起来的图标，名字写一部分就行
bardrawer restore     # 出问题时用：全部放回菜单栏，并暂停折栏
bardrawer status      # 打印诊断信息，提 issue 时附上（里面有你装的 App 名字，介意就先删掉）
```

## 卸载

右键点折栏图标，选「退出折栏」，图标会全部放回，再把 App 拖进废纸篓。开过「登录时自动启动」的，先在设置里关掉。

设置留在 `~/Library/Application Support/BarDrawer`，不要的话一起删。自己编译的可以直接运行 `./build.sh --uninstall`，会一次清干净。

<details>
<summary>给想改它的人</summary>

```text
bar-drawer/
├── src/                 # 全部源码，只用苹果自带的框架
├── lang/                # 中英文界面文字
├── tests/               # 测试，不碰你真的菜单栏
├── build.sh             # 编译、安装、打包、卸载
├── prototype.html       # 可以点的原型，双击就能看，和 App 现在的样子一致
├── PRD.zh-CN.md         # 需求：要做成什么样，哪些还没做
└── DESIGN.zh-CN.md      # 方案：为什么这么做，踩过的坑
```

跑测试：`tests/run.sh`（收放逻辑）、`tests/ui.sh`（界面）、`tests/app_test.sh`（启动、退出、崩溃后放回）、`tests/lang.sh`（两种语言有没有对齐）。`tests/desktop/run.sh` 用真鼠标点一遍、逐帧看菜单栏有没有动，会改系统权限，所以只在 GitHub 的云主机上跑；加上 `MONKEY=1` 就改成乱点六分钟，打印出来的种子能照着重放。每次提交，除了乱点这一项，GitHub 上都会自动全跑一遍。

</details>

## 开源协议

MIT，见 [LICENSE](../../LICENSE)。和 Bartender 及其开发商没有任何关系。
