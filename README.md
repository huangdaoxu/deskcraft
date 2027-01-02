<h1 align="center">DeskCraft</h1>
<p align="center"><b>Small, free tools that fix what's annoying about the Mac.</b></p>
<p align="center">Open source · never online · no account · 2 MB at most</p>
<p align="center">English · <a href="./README.zh-CN.md">简体中文</a></p>

| | What it fixes | Download |
| :---: | :--- | :--- |
| <img src="./macos/bar-drawer/images/icon.png" width="48" alt=""> | **[BarDrawer](#bardrawer)**<br>Too many menu bar icons, and the notch hides half of them | **[Download BarDrawer](https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg)**<br>macOS 27 or later, Apple silicon |
| <img src="./macos/mouse-scroll/images/icon.png" width="48" alt=""> | **[MouseScroll](#mousescroll)**<br>The mouse wheel or the trackpad always scrolls the wrong way | **[Download MouseScroll](https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg)**<br>macOS 13 or later, Apple silicon and Intel |

## BarDrawer

**Fuck Bartender. This is the open-source Bartender.**

Fold the menu bar icons you don't need to see behind a single one. Click it and they drop down in a row, looking just as they do in the menu bar. Click one, and its menu or panel opens right below.

<p align="center"><img src="./macos/bar-drawer/images/demo.webp" width="640" alt="Clicking the BarDrawer icon: the folded icons drop down in a row, and a system monitor and a cloud drive menu open right below it"><br><sub>Recorded on macOS 27 with sample apps. Pauses are trimmed.</sub></p>

- Drag icons to choose which stay, which fold, and which are always hidden.
- Everything in the row works as usual, even wide, busy icons such as iStat Menus.
- Works beside the notch and over full-screen apps.
- It only flips switches macOS already has, so a system upgrade is less likely to break it.
- Quit it, and every icon goes back where it was.

**[Download BarDrawer](https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg)** · [Guide](./macos/bar-drawer/README.md)

## MouseScroll

**The mouse wheel one way, the trackpad the other.**

macOS has one Natural Scrolling switch for both, so one of them is always backwards. MouseScroll reverses only the mouse wheel. Your trackpad stays exactly as it is.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./macos/mouse-scroll/images/window-dark.webp">
    <img src="./macos/mouse-scroll/images/window.webp" width="460" alt="The MouseScroll window: the mouse wheel is reversed, the trackpad isn't">
  </picture>
</p>

- Up and down, left and right: each has its own switch.
- Scroll, and it tells you whether that was the mouse or the trackpad.
- Set it once. It opens at login and stays out of the way.

**[Download MouseScroll](https://github.com/huangdaoxu/deskcraft/releases/download/mouse-scroll-v1.0.1/MouseScroll-1.0.1.dmg)** · [Guide](./macos/mouse-scroll/README.md)

## First time opening one

1. Open the download and drag the app onto Applications next to it.
2. Open the app from Applications. macOS stops it and says Apple could not verify it is free of malware, because these tools aren't signed with a paid Apple certificate. Click Done, not the blue Move to Trash.
3. Open System Settings → Privacy & Security, scroll down, and click Open Anyway. Click Open Anyway once more in the box that appears, and confirm with your password or Touch ID.

To update, do the same with the new version. Your settings and permissions stay.

Prefer not to? Build it yourself with one command. Each guide shows how, and macOS doesn't block apps you built yourself.

## Why you can trust them

These tools need powerful permissions, so you should be able to check them.

- **Read the code.** It's all here, in plain Swift with no third-party libraries. MouseScroll is about 800 lines.
- **They never go online.** No account, no statistics, no background updates.
- **The download is the file that was tested.** GitHub builds it from this code, tries it out on its own Macs, and only then publishes that same file. [Every run is public](https://github.com/huangdaoxu/deskcraft/actions).
- **Impostors don't get your permissions.** Every version is signed with the same certificate, which is how macOS knows an update is still the same tool. We made the certificate ourselves, and [it's public](./macos/release/certificate.pem).

## What should be fixed next?

Something on your computer that drives you mad every day? [Tell me](https://github.com/huangdaoxu/deskcraft/issues/new), or report what doesn't work. Windows tools are planned too, but there's nothing to download yet.

If one of these tools helped you, a ⭐ helps other people find it.

<details>
<summary>For developers</summary>

```text
deskcraft/
├── macos/
│   ├── bar-drawer/        # Folds menu bar icons
│   ├── mouse-scroll/      # Reverses only the mouse wheel
│   └── release/           # Signs downloads and packs them as a dmg
├── windows/               # Nothing here yet
└── .github/workflows/     # Builds, tests and releases
```

Each tool has its own folder with its source, tests and a build script, and works without the others. A new one needs:

1. A folder in `macos/` or `windows/`, named in lowercase with hyphens.
2. `README.md` and `README.zh-CN.md`: what it's for, which permissions it needs and why, how to install, use and remove it.
3. A script that builds it with one command, such as `build.sh` or `build.ps1`.
4. For a download: `macos/release/package.sh` to sign it and pack it as a dmg, and a workflow that builds and tests it, and publishes that same file when a tag is pushed.
5. An entry in both READMEs in this folder.

</details>

## License

MIT, see [LICENSE](./LICENSE). Not affiliated with Bartender or its makers.
