**Fuck Bartender. This is the open-source Bartender.** / **Fuck Bartender —— 这就是开源版的 Bartender。**

[English](#english) · [简体中文](#简体中文)

## English

BarDrawer folds the menu bar icons you choose behind a single icon. Click it and they drop down in a row; click one and its menu or panel opens right below.

**Requires macOS 27 or later on Apple silicon.**

1. Download `BarDrawer-0.1.2.zip` below, unzip it, and drag BarDrawer into Applications.
2. Open it. macOS says it can't verify the developer, because the app isn't signed with a paid Apple certificate. Click Done, then go to System Settings → Privacy & Security and click Open Anyway. You only do this once.
3. Follow the welcome steps.

**New in 0.1.2**

- Fixed: on a MacBook with a notch and a full menu bar, wide icons such as iStat Menus couldn't be opened from the row. 0.1.0 and 0.1.1 both had this.
- Fixed: the same over a full-screen app, where macOS hides the menu bar behind a black strip on these screens.
- Fixed: icons couldn't be opened over a full-screen app when you brought up the row with the keyboard shortcut. On notch screens macOS reports no icons at all until the pointer touches the top edge, so BarDrawer now does that for you and puts the pointer back.
- Fixed: the menu bar shook a little each time you pressed the fold icon.
- Fixed: Repair could leave two copies of an app running, iStat Menus for one. Clicking it then threw the whole menu bar around. If you used Repair in 0.1.0 or 0.1.1, restart your Mac once.
- Wide icons such as iStat Menus now open without coming out to the menu bar first, so they open faster and don't need free space there.
- New icon: a solid bar for the menu bar, with a half-transparent one below it for the fold. Folded, the lower bar only peeks out; open, it slides out fully.
- If an icon has to come out and there's still no room after the others step aside, BarDrawer uses macOS's own « button. Both sides of the notch stay covered, so you don't see any of this.
- Fixed: some ordinary icons, such as a moon, a calendar or a cloud, were mistaken for macOS's « button. They opened slowly, and live numbers in the row stood still for a few seconds.
- Fixed: the rows on the Arrange page turned black towards the bottom.
- Fixed: colorful icons looked like photo negatives in the row over a full-screen app.
- Fixed: a black bar stayed over the menu bar for about half a second when you left a full-screen app.
- Fixed: over a full-screen app on a screen without a notch, a thin line in the color of the page could stay along the bottom edge of the menu bar.
- Panels no longer jump up to the menu bar and back while they're open.
- Fixed: after you clicked the wallpaper, the row sometimes opened off screen, so the fold icon seemed to do nothing.
- Clicking the wallpaper to close the row now only closes the row. Before, macOS also pushed all your windows aside.
- Fixed: when an app took more than a second and a half to show its popover, the row closed and the popover was left behind at the top of the screen.
- Fixed: some icons, such as ChatGPT, stayed in the menu bar after you folded them and showed up in the row as well. macOS had listed the wrong program for them. BarDrawer now corrects that on its own, without restarting the app.

Updating: quit BarDrawer, then replace the old app with the new one. macOS may ask for the permissions again.

This is an early version, tested mainly on one M1 Pro MacBook. Not there yet: changing the order of icons, and a self-check after macOS upgrades. If anything goes wrong, quit BarDrawer and every icon goes back to the menu bar.

[Full guide](https://github.com/huangdaoxu/deskcraft/blob/bar-drawer-v0.1.2/macos/bar-drawer/README.md)

## 简体中文

折栏把你挑的菜单栏图标收到一个图标后面。点一下，它们在下面排成一条；点哪个，它的菜单或面板就在下面打开。

**需要 macOS 27 及以上，Apple 芯片。**

1. 下载下面的 `BarDrawer-0.1.2.zip`，解压后把 BarDrawer 拖进「应用程序」。
2. 打开它。macOS 会说无法验证开发者，因为没有买苹果的开发者证书。点「完成」，再到「系统设置 → 隐私与安全性」点「仍要打开」。只需要这一次。
3. 跟着欢迎页走完就能用。

**0.1.2 更新**

- 修好：刘海屏的 MacBook 上，菜单栏图标一多，iStat Menus 这样的宽图标从那一条里点不开。0.1.0 和 0.1.1 都有这个问题。
- 修好：在全屏的 App 里也点不开。刘海屏上全屏时，macOS 是拿一条黑的压住菜单栏，以前没认出来。
- 修好：在全屏的 App 里用快捷键打开那一条，图标点不开。刘海屏上，鼠标没碰到屏幕顶边时，macOS 不报任何图标的位置。现在折栏会替你碰一下，再把鼠标放回原处。
- 修好：每次按折栏图标，菜单栏都会轻轻抖一下。
- 修好：「修复」可能让一个 App 多开一份，比如 iStat Menus。之后一点它，整条菜单栏就乱跳。在 0.1.0 或 0.1.1 里用过「修复」的，重启一次电脑就好。
- iStat Menus 这样的宽图标，现在不用先放回菜单栏就能打开，更快，也不用腾地方。
- 换了新图标「叠栏」：上面一条是菜单栏，下面半透明的一条是折栏。收起时下面那条只露个边，展开时整条滑出来。
- 非得放出来、别的图标都让了位还放不下时，折栏会替你按系统自带的「«」。刘海两边都盖着，这个过程你看不见。
- 修好：月亮、日历、云朵这样的普通图标，有的会被当成系统的「«」，点开很慢，那一条里的实时数字也会停上几秒。
- 修好：「排列」页每一行下半截发黑。
- 修好：在全屏的 App 里，那一条里的彩色图标像照片底片。
- 修好：从全屏回到桌面时，菜单栏上会留一块黑的，半秒多才没。
- 修好：在没有刘海的屏幕上用全屏的 App 时，菜单栏底边有时多一条细线，颜色和后面的网页一样。
- 面板开着时，不再跳到菜单栏底下又跳回来。
- 修好：点过墙纸以后，那一条有时开在屏幕外面，看着像点了没反应。
- 点墙纸收掉那一条时，只收掉它。以前 macOS 会顺带把你的窗口全推到屏幕边上。
- 修好：有的 App 弹气泡慢，超过一秒半，那一条就先收了，气泡孤零零留在屏幕顶上。
- 修好：有的图标（比如 ChatGPT）拖进折栏后，菜单栏上还有一个，里外各一个。原因是 macOS 的名单里登记错了程序。现在折栏会自己改对，不用重开那个 App。

更新方法：先退出折栏，再用新的换掉旧的。macOS 可能会再要一次权限。

这是抢先版，主要在一台 M1 Pro 的 MacBook 上试过。还没做的：给图标排先后，系统升级后的自检。万一出问题，退出折栏，所有图标都会回到菜单栏。

[完整说明](https://github.com/huangdaoxu/deskcraft/blob/bar-drawer-v0.1.2/macos/bar-drawer/README.zh-CN.md)
