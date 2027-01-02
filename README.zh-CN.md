<h1 align="center">DeskCraft</h1>
<p align="center"><b>专治 Mac 上那些烦人小毛病的免费小工具。</b></p>
<p align="center">开源 · 不联网 · 不用注册 · 最大的也只有 2 MB</p>
<p align="center"><a href="./README.md">English</a> · 简体中文</p>

| | 治什么 | 下载 |
| :---: | :--- | :--- |
| <img src="./macos/bar-drawer/images/icon.png" width="48" alt=""> | **[折栏 BarDrawer](#折栏-bardrawer)**<br>菜单栏图标太多，还被刘海挡掉一半 | **[下载折栏](https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg)**<br>macOS 27 及以上，Apple 芯片 |
| <img src="./macos/mouse-scroll/images/icon.png" width="48" alt=""> | **[MouseScroll](#mousescroll)**<br>鼠标滚轮和触控板，总有一个方向是反的 | **[下载 MouseScroll](https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg)**<br>macOS 13 及以上，Apple 芯片和 Intel |

## 折栏 BarDrawer

**Fuck Bartender —— 这就是开源版的 Bartender。**

把平时用不着看的菜单栏图标，收到一个图标后面。点一下，它们在下面排成一条，样子和在菜单栏上一模一样；再点哪个，它的菜单或面板就在下面打开。

<p align="center"><img src="./macos/bar-drawer/images/demo.zh-CN.webp" width="640" alt="点一下折栏图标：收起来的图标排成一条，系统监控的面板和网盘的菜单就在下面打开"><br><sub>在 macOS 27 上实录，图标是示例，停顿剪短过</sub></p>

- 拖一拖图标，就决定了谁留下、谁收起、谁一直藏着。
- 收起来照样用，iStat Menus 这样又宽又一直在变的也行。
- 有刘海的屏幕能用，全屏的 App 里也能用。
- 它只是替你拨 macOS 自带的开关，系统升级后不容易坏。
- 退出它，所有图标都回到原来的地方。

**[下载折栏](https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg)** · [使用说明](./macos/bar-drawer/README.zh-CN.md)

## MouseScroll

**鼠标滚轮和触控板，各走各的方向。**

macOS 只有一个「自然滚动」开关，两样共用，所以总有一样是反的。MouseScroll 只把鼠标滚轮反过来，触控板一点不动。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./macos/mouse-scroll/images/window-dark.zh-CN.webp">
    <img src="./macos/mouse-scroll/images/window.zh-CN.webp" width="460" alt="MouseScroll 的窗口：鼠标滚轮已经反转，触控板不受影响">
  </picture>
</p>

- 上下、左右分开管，各有各的开关。
- 滚一下，它就告诉你这一下是鼠标还是触控板。
- 设一次就不用管，登录时自己启动，不打扰。

**[下载 MouseScroll](https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg)** · [使用说明](./macos/mouse-scroll/README.zh-CN.md)

## 第一次打开

1. 打开下载的 dmg，把 App 拖到旁边的「应用程序」上。
2. 到「应用程序」里打开它。macOS 会拦下来，说「Apple无法验证」它是否包含恶意软件，因为这些工具没有买苹果的开发者证书。点「完成」，别点蓝色的「移到废纸篓」。
3. 到「系统设置 → 隐私与安全性」，往下找，点「仍要打开」。弹框里再点一次「仍要打开」，用密码或触控 ID 确认。

以后更新，用同样的办法换上新的就行，设置和权限都还在。

不想这样，也可以自己编译，一条命令就行，每个工具的说明里都写了。自己编译的，macOS 不会拦。

## 凭什么相信它们

这些工具要的权限都不小，所以得让你查得到。

- **代码都在这里。** 全是 Swift，没有用第三方的库。MouseScroll 总共 800 行左右。
- **不联网。** 没有账号，不做统计，也不会在后台偷偷更新。
- **你下载的，就是测过的那一份。** GitHub 用这里的代码编译，在它自己的 Mac 上用过一遍，再把同一个文件发出来。[每一次都公开](https://github.com/huangdaoxu/deskcraft/actions)。
- **冒名的拿不到你给过的权限。** 每一版都用同一张证书签名，macOS 靠它认出更新后还是同一个工具。证书是自己做的，[公开在这里](./macos/release/certificate.pem)。

## 下一个治什么？

电脑上有什么天天让你心烦的小事？[告诉我](https://github.com/huangdaoxu/deskcraft/issues/new)，哪里不好用也可以说。Windows 的工具也打算做，现在还没有能下载的。

要是哪个工具帮到了你，点个 ⭐，别人也更容易找到它。

<details>
<summary>给开发者</summary>

```text
deskcraft/
├── macos/
│   ├── bar-drawer/        # 收起菜单栏图标
│   ├── mouse-scroll/      # 只反转鼠标滚轮
│   └── release/           # 给下载的包签名，打成 dmg
├── windows/               # 还没有东西
└── .github/workflows/     # 自动编译、测试和发布
```

每个工具一个文件夹，源码、测试、编译脚本都在里面，互不依赖。新加一个，要有：

1. `macos/` 或 `windows/` 下的一个文件夹，名字用小写字母加短横线。
2. `README.md` 和 `README.zh-CN.md`：治什么，要哪些权限、为什么要，怎么装、怎么用、怎么删干净。
3. 一条命令就能编译的脚本，比如 `build.sh` 或 `build.ps1`。
4. 要提供下载的，用 `macos/release/package.sh` 签名、打成 dmg，再加一份自动编译和测试的配置，推标签时把测过的那个文件发出来。
5. 在这个目录的两份 README 里各加一条。

</details>

## 开源协议

MIT，见 [LICENSE](./LICENSE)。和 Bartender 及其开发商没有任何关系。
