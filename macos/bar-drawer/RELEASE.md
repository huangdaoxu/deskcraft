**Fuck Bartender. This is the open-source Bartender.** / **Fuck Bartender —— 这就是开源版的 Bartender。**

[English](#english) · [简体中文](#简体中文)

## English

BarDrawer folds the menu bar icons you choose behind a single icon. Click it and they drop down in a row; click one and its menu or panel opens right below.

**Requires macOS 27 or later on Apple silicon.**

1. Download `BarDrawer-0.1.1.zip` below, unzip it, and drag BarDrawer into Applications.
2. Open it. macOS says it can't verify the developer, because the app isn't signed with a paid Apple certificate. Click Done, then go to System Settings → Privacy & Security and click Open Anyway. You only do this once.
3. Follow the welcome steps.

**New in 0.1.1**

- Popovers open right below the row, under the icon you clicked. They used to stay up by the menu bar and push the row out of the way.
- Icon pictures refresh several at a time: four take about 1.7 seconds instead of 4, and live numbers keep moving meanwhile.
- Fixed: over a full-screen app, folded icons could show in the real menu bar if it slid away at just the wrong moment.
- Fixed: now and then folded icons stayed visible in the real menu bar for up to five minutes, mostly with wide icons such as iStat Menus.
- Fixed: folded icons could show for half a second if you clicked another menu bar icon right after opening the row.
- Fixed: now and then a panel opened up by the menu bar instead of below the row.
- Fixed: if you clicked elsewhere while a panel was still opening, the panel or a frozen patch of the screen could be left behind.

Updating: quit BarDrawer, then replace the old app with the new one. macOS may ask for the permissions again.

This is an early version, tested mainly on one M1 Pro MacBook. Not there yet: changing the order of icons, and a self-check after macOS upgrades. If anything goes wrong, quit BarDrawer and every icon goes back to the menu bar.

[Full guide](https://github.com/huangdaoxu/deskcraft/blob/bar-drawer-v0.1.1/macos/bar-drawer/README.md)

## 简体中文

折栏把你挑的菜单栏图标收到一个图标后面。点一下，它们在下面排成一条；点哪个，它的菜单或面板就在下面打开。

**需要 macOS 27 及以上，Apple 芯片。**

1. 下载下面的 `BarDrawer-0.1.1.zip`，解压后把 BarDrawer 拖进「应用程序」。
2. 打开它。macOS 会说无法验证开发者，因为没有买苹果的开发者证书。点「完成」，再到「系统设置 → 隐私与安全性」点「仍要打开」。只需要这一次。
3. 跟着欢迎页走完就能用。

**0.1.1 更新**

- 气泡面板也开在那一条正下方、对着你点的图标。以前它留在菜单栏底下，那一条只好让开。
- 图标的样子一次刷新好几个：4 个约 1.7 秒，以前要 4 秒，期间数字照样在变。
- 修好：在全屏的 App 里，菜单栏正好在那一瞬间滑走时，收着的图标会露在真菜单栏里。
- 修好：收着的图标偶尔会露在真菜单栏里，最长五分钟。iStat Menus 这样的宽图标最容易碰上。
- 修好：刚打开那一条就去点菜单栏上别的图标，收着的图标会露出来半秒。
- 修好：偶尔有面板开在菜单栏底下，没有挪到那一条下面。
- 修好：面板还没弹出来就去点别处，有时会留下那个面板，或者一块不动的画面。

更新方法：先退出折栏，再用新的换掉旧的。macOS 可能会再要一次权限。

这是抢先版，主要在一台 M1 Pro 的 MacBook 上试过。还没做的：给图标排先后，系统升级后的自检。万一出问题，退出折栏，所有图标都会回到菜单栏。

[完整说明](https://github.com/huangdaoxu/deskcraft/blob/bar-drawer-v0.1.1/macos/bar-drawer/README.zh-CN.md)
