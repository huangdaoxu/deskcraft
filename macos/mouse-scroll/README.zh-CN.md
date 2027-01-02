<p align="center"><img src="./images/icon.png" width="112" alt=""></p>
<h1 align="center">MouseScroll</h1>
<p align="center"><b>鼠标滚轮和触控板，各走各的方向。</b></p>
<p align="center">
  <a href="https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg"><img src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-MouseScroll-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="下载 MouseScroll"></a>
</p>
<p align="center">macOS 13 及以上 · Apple 芯片和 Intel 都行 · 不到 1 MB · 免费开源</p>
<p align="center"><a href="./README.md">English</a> · 简体中文 · <a href="../../README.zh-CN.md">DeskCraft 的其他工具</a></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./images/window-dark.zh-CN.webp">
    <img src="./images/window.zh-CN.webp" width="520" alt="MouseScroll 的窗口：鼠标滚轮已经反转，触控板不受影响">
  </picture>
</p>

macOS 只有一个「自然滚动」开关，鼠标和触控板共用。触控板调顺了，鼠标滚轮就是反的；鼠标调顺了，触控板又反了。

MouseScroll 只把鼠标滚轮反过来，触控板一点不动。

## 能做什么

- **只改鼠标。** 触控板的滚动原样放过去。
- **上下、左右分开管。** 各有各的开关，能左右拨的滚轮、拇指滚轮也能用，比如罗技 MX 系列。
- **看得见有没有生效。** 滚一下，窗口底下就告诉你这一下是鼠标还是触控板，反没反过来。
- **设一次就不用管。** 可以登录时自动启动，安静待在菜单栏。睡眠唤醒之类的时候，macOS 偶尔会让它停下，它会自己恢复。
- **没有藏着的东西。** 不联网，只用苹果自带的框架，全部代码 800 行左右。

## 安装

1. [下载 MouseScroll](https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg)，打开后把它拖到旁边的「应用程序」上。
2. 到「应用程序」里打开它。macOS 会拦下来，说「Apple无法验证」它是否包含恶意软件，因为 MouseScroll 没有买苹果的开发者证书。点「完成」，别点蓝色的「移到废纸篓」。再到「系统设置 → 隐私与安全性」，往下找到 MouseScroll，点「仍要打开」，弹框里再点一次，用密码或触控 ID 确认。
3. 在 MouseScroll 的窗口里点「**打开系统设置授权**」，允许它：
   - **macOS 27.3 及以上：** 在「系统与App保护覆盖」里点 **+**，选 MouseScroll。系统弹框时点「**覆盖系统保护**」，别点蓝色的「选取App」，不然在有的软件里不起作用。再按提示确认。
   - **更早的系统：** 在「辅助功能」里打开 MouseScroll 的开关。
4. 窗口里的灯变绿就好了。系统设置里的「自然滚动」保持打开，鼠标和触控板就都顺手了。

**更新：** 先退出 MouseScroll，再用同样的办法装上新版，问到时选「替换」。设置和权限都还在，「仍要打开」可能要再点一次。

从 1.0.0 更新，权限要最后重新给一次，因为 1.0.1 换了签名：在第 3 步的列表里，先用 **–** 删掉旧的 MouseScroll（它看着是开的，其实已经不算数了），再加一次。

## 为什么要这个权限

macOS 没有「只管滚动」的权限。凡是要改滚动方向的软件，都得要这个大的；有了它，一个软件本来还能做很多别的事，比如操作其他 App。所以别只听我们说，可以自己核对：

- 它只向 macOS 要滚动事件，不看键盘，不看点击，不看屏幕。就在 [`ScrollEngine.swift`](./src/ScrollEngine.swift) 里，一行写明，旁边就是反转的代码。
- 下载的包是 GitHub 用这里的源码编译的，每一步都公开在 [Actions](https://github.com/huangdaoxu/deskcraft/actions/workflows/mouse-scroll.yml) 里。
- 装好以后，在自己电脑上也能查：

```bash
# 只用了苹果自带的框架
otool -L /Applications/MouseScroll.app/Contents/MacOS/MouseScroll
# 没有任何网络连接：什么都不会打印
lsof -nP -i -a -p "$(pgrep -x MouseScroll)"
```

还是不放心，就[自己编译](#自己编译)，几秒钟的事。

## 目前的限制

- 有的鼠标不是一格一格滚，而是连续地滚，比如苹果的妙控鼠标。macOS 把它当成触控板，所以不会反转。鼠标驱动里的「平滑滚动」也可能造成这种情况。
- 每个新版本都在 macOS 15、26、27 上试过。13 和 14 应该能用，但还没人试，欢迎[告诉我们](https://github.com/huangdaoxu/deskcraft/issues)结果。

## 命令行

改了马上生效，窗口里也会跟着变。

```bash
alias mousescroll=/Applications/MouseScroll.app/Contents/MacOS/MouseScroll
mousescroll status            # 有没有在运行，现在的设置
mousescroll on                # 反转鼠标滚轮；off 是暂停
mousescroll vertical off      # 上下方向：on 或 off
mousescroll horizontal on     # 左右方向：on 或 off
mousescroll show              # 打开窗口
mousescroll quit              # 退出
```

## 卸载

先在窗口里关掉「登录时自动启动」，再从菜单栏图标退出 MouseScroll，把它拖进废纸篓。设置也不要的话，运行 `defaults delete com.local.MouseScroll`。

## 自己编译

需要 Xcode 或它的命令行工具（`xcode-select --install`）。

```bash
git clone https://github.com/huangdaoxu/deskcraft.git
cd deskcraft/macos/mouse-scroll
./build.sh --install
open -a MouseScroll
```

自己编译的不会被 macOS 拦，重新编译后权限也不用再给。

<details>
<summary>给想改它的人</summary>

```text
mouse-scroll/
├── src/
│   ├── ScrollEngine.swift   # 收滚动事件，反过来
│   ├── SettingsView.swift   # 窗口
│   └── main.swift           # 菜单栏图标、登录时启动、命令行
├── lang/                    # 中英文界面文字
├── tests/                   # run.sh 测反转的规则，lang.sh 查两种语言有没有对齐
└── build.sh                 # 编译、安装、打包
```

`tests/real.sh` 会打开打好的包，真的滚几下。它会改系统权限，所以只在 GitHub 的 Mac 上跑，每次改动都要过这一关。

怎么分清鼠标和触控板：鼠标滚轮一格一格地动，macOS 给它的事件标的是 `scrollWheelEventIsContinuous == 0`；触控板的不是 0，原样放过去。

</details>

## 开源协议

MIT，见 [LICENSE](../../LICENSE)。
