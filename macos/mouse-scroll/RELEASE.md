**The mouse wheel one way, the trackpad the other.** / **鼠标滚轮和触控板，各走各的方向。**

[English](#english) · [简体中文](#简体中文)

## English

macOS has one Natural Scrolling switch for both the mouse and the trackpad. MouseScroll reverses only the mouse wheel and leaves the trackpad alone.

**Requires macOS 13 or later, on Apple silicon or Intel.**

1. Download `MouseScroll-1.0.1.dmg` below, open it, and drag MouseScroll onto Applications next to it.
2. Open it from Applications. macOS stops it and says Apple could not verify it is free of malware, because the app isn't signed with a paid Apple certificate. Click Done, not the blue Move to Trash. Then go to System Settings → Privacy & Security and click Open Anyway, click it once more in the box that appears, and confirm with your password or Touch ID.
3. Click Open System Settings in the MouseScroll window and allow it. The light turns green by itself.

**New in 1.0.1**

- The download is now a disk image: open it, drag, done. Nothing to unzip.
- Updates keep the permission from now on. Every version is signed with the same certificate, so macOS knows it's still MouseScroll.
- If you open MouseScroll straight from the disk image, it asks you to drag it into Applications first. Left there, it couldn't open at login.

**Updating from 1.0.0:** quit MouseScroll, drag the new one onto Applications, and choose Replace. Then allow the permission one last time: in the list where you allowed it, remove the old MouseScroll with **–** and add it again. The old entry looks switched on but no longer counts.

GitHub built this file from the source in this repository, then opened it on macOS 15, 26 and 27 and scrolled for real before publishing it. macOS 13 and 14 haven't been tried.

[Full guide](https://github.com/huangdaoxu/deskcraft/blob/mouse-scroll-v1.0.1/macos/mouse-scroll/README.md)

## 简体中文

macOS 只有一个「自然滚动」开关，鼠标和触控板共用。MouseScroll 只把鼠标滚轮反过来，触控板一点不动。

**需要 macOS 13 及以上，Apple 芯片和 Intel 都行。**

1. 下载下面的 `MouseScroll-1.0.1.dmg`，打开后把 MouseScroll 拖到旁边的「应用程序」上。
2. 到「应用程序」里打开它。macOS 会拦下来，说「Apple无法验证」它是否包含恶意软件，因为没有买苹果的开发者证书。点「完成」，别点蓝色的「移到废纸篓」。再到「系统设置 → 隐私与安全性」点「仍要打开」，弹框里再点一次，用密码或触控 ID 确认。
3. 在 MouseScroll 的窗口里点「打开系统设置授权」，允许它。灯会自己变绿。

**1.0.1 更新**

- 下载的包换成了 dmg：打开，拖一下，就装好了，不用再解压。
- 从这一版起，更新后权限还在。每一版都用同一张证书签名，macOS 认得出还是 MouseScroll。
- 在安装窗口里直接打开 MouseScroll，它会请你先拖进「应用程序」。留在那里的话，登录时启动不了。

**从 1.0.0 更新：** 先退出 MouseScroll，把新的拖到「应用程序」上，选「替换」。然后权限要最后重新给一次：在当初允许它的那个列表里，用 **–** 删掉旧的 MouseScroll，再加一次。旧的那条看着是开的，其实已经不算数了。

这个文件是 GitHub 用本仓库的源码编译的，发布前在 macOS 15、26、27 上都打开过，真的滚过。macOS 13 和 14 还没试过。

[完整说明](https://github.com/huangdaoxu/deskcraft/blob/mouse-scroll-v1.0.1/macos/mouse-scroll/README.zh-CN.md)
