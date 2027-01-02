<p align="center"><img src="./images/icon.png" width="112" alt=""></p>
<h1 align="center">MouseScroll</h1>
<p align="center"><b>The mouse wheel one way, the trackpad the other.</b></p>
<p align="center">
  <a href="https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg"><img src="https://img.shields.io/badge/Download-MouseScroll-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="Download MouseScroll"></a>
</p>
<p align="center">macOS 13 or later · Apple silicon and Intel · under 1 MB · free and open source</p>
<p align="center">English · <a href="./README.zh-CN.md">简体中文</a> · <a href="../../README.md">More tools from DeskCraft</a></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./images/window-dark.webp">
    <img src="./images/window.webp" width="520" alt="The MouseScroll window: the mouse wheel is reversed, the trackpad isn't touched">
  </picture>
</p>

macOS has one Natural Scrolling switch, and your mouse and trackpad share it. Set it for the trackpad and the mouse wheel goes the wrong way. Set it for the mouse and the trackpad does.

MouseScroll reverses only the mouse wheel. Your trackpad stays exactly as it is.

## What you get

- **Only the mouse changes.** Trackpad scrolling goes through untouched.
- **Up and down, left and right.** Each has its own switch, so tilting wheels and thumb wheels work too, such as those on Logitech MX mice.
- **You can see that it works.** Scroll, and the window tells you whether that was the mouse or the trackpad, and whether it was reversed.
- **Set it once.** It can open at login and sit quietly in the menu bar. If macOS pauses it, for example after sleep, it starts again by itself.
- **Nothing hidden.** It never goes online and uses only Apple's own frameworks. The whole thing is about 800 lines of Swift.

## Install

1. [Download MouseScroll](https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg), open it, and drag MouseScroll onto Applications next to it.
2. Open it from Applications. macOS stops it and says Apple could not verify it is free of malware, because MouseScroll isn't signed with a paid Apple certificate. Click Done, not the blue Move to Trash. Then open System Settings → Privacy & Security, scroll down to MouseScroll, and click Open Anyway. Click it once more in the box that appears, and confirm with your password or Touch ID.
3. In the MouseScroll window, click **Open System Settings** and allow it:
   - **macOS 27.3 or later:** in System & App Protection Override, click **+** and choose MouseScroll. When macOS asks, pick **Override System Protections**, not the blue button for choosing apps, or it won't work everywhere. Then confirm.
   - **Earlier versions:** in Accessibility, turn on MouseScroll.
4. The light in the window turns green. Leave Natural Scrolling on in System Settings, and both devices now scroll the way you expect.

**Updating:** quit MouseScroll, install the new version the same way, and choose Replace. Your settings and permission stay. You may have to click Open Anyway again.

Coming from 1.0.0, allow the permission one last time, because 1.0.1 is signed differently: in the list from step 3, first remove the old MouseScroll with **–** (it looks switched on but no longer counts), then add it again.

## Why it needs that permission

macOS has no permission for scrolling alone. Any app that changes the direction needs this big one, and with it an app could do far more, such as controlling other apps. So don't take our word for what MouseScroll does with it:

- It asks macOS for scroll events and nothing else: no keys, no clicks, no screen. That is [one line in `ScrollEngine.swift`](./src/ScrollEngine.swift), next to the code that reverses them.
- The download is built by GitHub from the source you see here. Every step is public in [Actions](https://github.com/huangdaoxu/deskcraft/actions/workflows/mouse-scroll.yml).
- You can check the app on your own Mac:

```bash
# Uses only Apple's frameworks
otool -L /Applications/MouseScroll.app/Contents/MacOS/MouseScroll
# Has no network connections: this prints nothing
lsof -nP -i -a -p "$(pgrep -x MouseScroll)"
```

Still not convinced? [Build it yourself](#build-it-yourself). It takes a few seconds.

## Current limits

- Mice that scroll smoothly instead of in steps, such as Apple's Magic Mouse, look like a trackpad to macOS, so they aren't reversed. A mouse driver's smooth scrolling option can have the same effect.
- Every new version is tested on macOS 15, 26 and 27. It should run on 13 and 14, but nobody has tried yet. [Tell us](https://github.com/huangdaoxu/deskcraft/issues) if you do.

## Command line

Changes apply right away and show up in the window too.

```bash
alias mousescroll=/Applications/MouseScroll.app/Contents/MacOS/MouseScroll
mousescroll status            # is it running, and what are the settings
mousescroll on                # reverse the mouse wheel; off stops it
mousescroll vertical off      # up and down: on or off
mousescroll horizontal on     # left and right: on or off
mousescroll show              # open the window
mousescroll quit
```

## Uninstall

Turn off "Open at login" in the window, quit MouseScroll from its menu bar icon, and drag it to the Trash. To remove its settings as well, run `defaults delete com.local.MouseScroll`.

## Build it yourself

You need Xcode or its command line tools (`xcode-select --install`).

```bash
git clone https://github.com/huangdaoxu/deskcraft.git
cd deskcraft/macos/mouse-scroll
./build.sh --install
open -a MouseScroll
```

macOS doesn't block an app you built yourself, and its permission survives rebuilding.

<details>
<summary>For developers</summary>

```text
mouse-scroll/
├── src/
│   ├── ScrollEngine.swift   # Listens for scrolling and reverses it
│   ├── SettingsView.swift   # The window
│   └── main.swift           # Menu bar icon, open at login, command line
├── lang/                    # Interface text in English and Chinese
├── tests/                   # run.sh: the reversing rules. lang.sh: both languages in step
└── build.sh                 # Build, install, package
```

`tests/real.sh` opens the packaged app and scrolls for real. It changes system permissions, so it only runs on GitHub's Macs, where every change goes through it.

How it tells them apart: a mouse wheel moves in steps, so macOS marks its events with `scrollWheelEventIsContinuous == 0`. Trackpad events have a different value there and are passed on unchanged.

</details>

## License

MIT, see [LICENSE](../../LICENSE).
