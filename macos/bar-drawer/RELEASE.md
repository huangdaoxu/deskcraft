**Fuck Bartender. This is the open-source Bartender.** / **Fuck Bartender —— 这就是开源版的 Bartender。**

[English](#english) · [简体中文](#简体中文)

## English

BarDrawer folds the menu bar icons you choose behind a single icon. Click it and they drop down in a row; click one and its menu or panel opens right below.

**Requires macOS 27 or later on Apple silicon.**

1. Download `BarDrawer-0.1.3.dmg` below, open it, and drag BarDrawer onto Applications next to it.
2. Open it from Applications. macOS stops it and says Apple could not verify it is free of malware, because the app isn't signed with a paid Apple certificate. Click Done, not the blue Move to Trash. Then go to System Settings → Privacy & Security and click Open Anyway, click it once more in the box that appears, and confirm with your password or Touch ID.
3. Follow the welcome steps.

**New in 0.1.3**

- The download is now a disk image: open it, drag, done. Nothing to unzip.
- Updates keep your permissions from now on. Every version is signed with the same certificate, so macOS knows it's still BarDrawer.
- If you open BarDrawer straight from the disk image, it asks you to drag it into Applications first. Left there, it would lose its permissions.

**Updating from 0.1.2 or earlier:** quit BarDrawer, drag the new one onto Applications, and choose Replace. Then allow the permissions one last time: in System Settings → Privacy & Security, under Screen Recording and under System & App Protection Override (called Accessibility before 27.3), remove the old BarDrawer with **–**, and follow BarDrawer's steps. The old entry looks switched on but no longer counts. Your arrangement and settings stay.

This is an early version, tested mainly on one M1 Pro MacBook. Not there yet: changing the order of icons, and a self-check after macOS upgrades. If anything goes wrong, quit BarDrawer and every icon goes back to the menu bar.

[Full guide](https://github.com/huangdaoxu/deskcraft/blob/bar-drawer-v0.1.3/macos/bar-drawer/README.md)

## 简体中文

折栏把你挑的菜单栏图标收到一个图标后面。点一下，它们在下面排成一条；点哪个，它的菜单或面板就在下面打开。

**需要 macOS 27 及以上，Apple 芯片。**

1. 下载下面的 `BarDrawer-0.1.3.dmg`，打开后把 BarDrawer 拖到旁边的「应用程序」上。
2. 到「应用程序」里打开它。macOS 会拦下来，说「Apple无法验证」它是否包含恶意软件，因为没有买苹果的开发者证书。点「完成」，别点蓝色的「移到废纸篓」。再到「系统设置 → 隐私与安全性」点「仍要打开」，弹框里再点一次，用密码或触控 ID 确认。
3. 跟着欢迎页走完就能用。

**0.1.3 更新**

- 下载的包换成了 dmg：打开，拖一下，就装好了，不用再解压。
- 从这一版起，更新后权限还在。每一版都用同一张证书签名，macOS 认得出还是折栏。
- 在安装窗口里直接打开折栏，它会请你先拖进「应用程序」。留在那里的话，给过的权限存不住。

**从 0.1.2 或更早的版本更新：** 先退出折栏，把新的拖到「应用程序」上，选「替换」。然后权限要最后重新给一次：到「系统设置 → 隐私与安全性」，在「录屏」和「系统与 App 保护覆盖」（27.3 以前叫辅助功能）里，用 **–** 删掉旧的折栏，再照折栏的提示允许。旧的那条看着是开的，其实已经不算数了。图标怎么排、别的设置，都还在。

这是抢先版，主要在一台 M1 Pro 的 MacBook 上试过。还没做的：给图标排先后，系统升级后的自检。万一出问题，退出折栏，所有图标都会回到菜单栏。

[完整说明](https://github.com/huangdaoxu/deskcraft/blob/bar-drawer-v0.1.3/macos/bar-drawer/README.zh-CN.md)
