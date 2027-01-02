<p align="center"><img src="./images/icon.png" width="112" alt=""></p>
<h1 align="center">BarDrawer</h1>
<p align="center"><b>Fuck Bartender. This is the open-source Bartender.</b></p>
<p align="center">
  <a href="https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg"><img src="https://img.shields.io/badge/Download-BarDrawer-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="Download BarDrawer"></a>
</p>
<p align="center">macOS 27 or later · Apple silicon · about 2 MB · free and open source</p>
<p align="center">English · <a href="./README.zh-CN.md">简体中文</a> · <a href="../../README.md">More tools from DeskCraft</a></p>

<p align="center"><img src="./images/demo.webp" width="640" alt="Clicking the BarDrawer icon: the folded icons drop down in a row, and a system monitor and a cloud drive menu open right below it"><br><sub>Recorded on macOS 27 with sample apps. Pauses are trimmed.</sub></p>

Too many menu bar icons? Fold them into BarDrawer. Click its icon and the folded ones drop down in a row right below, looking exactly as they do in the menu bar. Click one, and its menu or panel opens under that row and works as usual. The menu bar above doesn't move.

## Why

Bartender costs money and its source is closed. When something breaks, all you can do is wait, and a new macOS can mean a new version to buy: [Bartender 6 doesn't cover macOS 27, Bartender 7 does](https://macbartender.com/Bartender6/support).

BarDrawer works differently. In System Settings → Menu Bar, macOS already has an "Allow in the Menu Bar" switch for every app, and BarDrawer simply flips those switches for you. It uses no private APIs and changes nothing else in the system, so macOS upgrades are less likely to break it. If one does, the code is all here, about 8,700 lines of Swift, and anyone can fix it.

## What it does

- **Fold what you like.** Drag icons between three rows: Stay in Menu Bar, Fold into BarDrawer, Always Hidden.
- **Folded icons still work.** They look the way they do in the menu bar, and live numbers keep updating. Left click, right click, menus and large panels all work, even for something as wide and busy as iStat Menus.
- **No more notch trouble.** Icons that don't fit beside the notch are all reachable once they're folded.
- **Works in full screen.** Move the pointer to the top of the screen and click BarDrawer. The row stays and keeps working after the menu bar has slid away.
- **Everything comes back.** Quitting puts every icon back in the menu bar. If BarDrawer crashes or is force quit, a small helper process puts them back within a second. And you can always turn the switches on yourself in System Settings.
- **Light and quiet.** The app is about 2 MB. It never goes online and collects nothing.
- **English and Simplified Chinese.** It follows your system language: Simplified Chinese on Simplified Chinese systems, English everywhere else.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./images/arrange-dark.webp">
    <img src="./images/arrange.webp" width="720" alt="The Arrange page: drag icons to decide which stay and which fold">
  </picture>
</p>

## Install

### Download

1. [Download BarDrawer](https://github.com/huangdaoxu/deskcraft/releases/download/bar-drawer-v0.1.3/BarDrawer-0.1.3.dmg), open it, and drag BarDrawer onto Applications next to it.
2. Open it from Applications. macOS stops it and says Apple could not verify it is free of malware, because BarDrawer isn't signed with a paid Apple certificate. Click Done, not the blue Move to Trash. Then open System Settings → Privacy & Security, scroll down to BarDrawer, and click Open Anyway. Click it once more in the box that appears, and confirm with your password or Touch ID.
3. Follow the welcome steps, then drag icons into "Fold into BarDrawer".

The download is built by GitHub from the source in this repository, and you can see every step in [Actions](https://github.com/huangdaoxu/deskcraft/actions/workflows/bar-drawer.yml).

**Updating:** quit BarDrawer, install the new version the same way, and choose Replace. Your settings and permissions stay. You may have to click Open Anyway again.

Coming from 0.1.2 or earlier, allow the permissions one last time, because 0.1.3 is signed differently. In System Settings → Privacy & Security, under Screen Recording and under System & App Protection Override, first remove the old BarDrawer with **–** (it looks switched on but no longer counts), then follow BarDrawer's steps.

### Build it yourself

You need Xcode 27 or the matching command line tools (`xcode-select --install`).

```bash
git clone https://github.com/huangdaoxu/deskcraft.git
cd deskcraft/macos/bar-drawer
./build.sh --install
open -a BarDrawer
```

macOS doesn't block an app you built yourself, and its permissions survive rebuilding.

## Using it

| Do this | And this happens |
| :--- | :--- |
| Click the BarDrawer icon | The row drops down. Click again to close it |
| Click an icon in the row | Its menu or panel opens. Click again to close it. Right click works too |
| `⌥`-click the BarDrawer icon | The always-hidden icons show as well |
| Press `⌃⌥M` | Opens the row without the mouse. Number keys pick an icon, arrow keys move, Return opens, `Esc` closes |
| Right-click the BarDrawer icon | Arrange, settings, pause, quit |

The first time, hold `⌘` and drag the BarDrawer icon to the right, next to Control Center. After that it stays put.

## Permissions

| Permission | Needed? | What it's for |
| :--- | :--- | :--- |
| The menu bar switch file | Yes. You choose it once, on first use | Reading and flipping the "Allow in the Menu Bar" switches |
| Screen Recording | Optional | Showing icons as they really look, and opening panels right below the row. Only the menu bar and the area where things open are captured, and images never leave your Mac. Without it you see app icons |
| System & App Protection Override (called Accessibility before 27.3) | Optional | Clicking icons for you. Without it, the icon returns to the menu bar and you click it there |

After you turn on Screen Recording, macOS asks once more the first time you open the row: may BarDrawer directly access your screen and audio? Choose Allow. It may ask again from time to time. That is the system's standard wording. BarDrawer never records sound.

While the row is open, macOS lights a small purple dot at the right end of the menu bar, and the clock moves over by 3 points. That is macOS telling you an app is reading the screen. Every app that does so gets the dot, [Bartender included](https://www.macbartender.com/Bartender5/ScreenCaptureMenuBarItem/), and no app can turn it off. It goes away a few seconds after the row closes.

The third one is powerful: an app that has it can control every app on your Mac. BarDrawer only uses it to click menu bar icons. The code is in [`Reveal.swift`](./src/Reveal.swift) and [`RealMenu.swift`](./src/RealMenu.swift), and it's worth a look before you agree.

## Current limits

- It has only been used day to day on one Mac, an M1 Pro MacBook on macOS 27.3. Reports from other machines are welcome.
- System icons such as the clock and Control Center can't be folded, because Apple gives them no switch.
- The switches work per app, so several icons from one app fold together.
- A few menus with sliders or buttons can't be redrawn below the row, so they open in their original place.
- You can't change the order of icons yet.

## Command line

```bash
alias bardrawer=/Applications/BarDrawer.app/Contents/MacOS/BarDrawer
bardrawer fold        # fold the icons
bardrawer unfold      # show them all
bardrawer open iStat  # open a folded icon; part of its name is enough
bardrawer restore     # if something goes wrong: put everything back and pause BarDrawer
bardrawer status      # diagnostics for a bug report (lists your apps, so trim it if you mind)
```

## Uninstall

Right-click the BarDrawer icon and choose "Quit BarDrawer". All icons go back, and you can drag the app to the Trash. If you turned on "Open at login", turn it off in the settings first.

Settings are kept in `~/Library/Application Support/BarDrawer`, which you can delete too. If you built it yourself, `./build.sh --uninstall` cleans up everything in one go.

<details>
<summary>For developers</summary>

```text
bar-drawer/
├── src/                 # All source code, using only Apple's frameworks
├── lang/                # Interface text in English and Chinese
├── tests/               # Tests, which never touch your real menu bar
├── build.sh             # Build, install, package, uninstall
├── prototype.html       # A clickable mock-up of the app as it is now. Just double-click it (Chinese)
├── PRD.zh-CN.md         # Requirements, including what isn't done yet (Chinese)
└── DESIGN.zh-CN.md      # Why it works this way, and pitfalls we hit (Chinese)
```

Tests: `tests/run.sh` (folding logic), `tests/ui.sh` (interface), `tests/app_test.sh` (launch, quit, recovery after a crash) and `tests/lang.sh` (both languages in step). `tests/desktop/run.sh` clicks through the real thing with a real pointer and checks every frame of the menu bar. With `MONKEY=1` it clicks around at random for six minutes instead, and prints a seed that replays the same clicks. It changes system permissions, so it only runs on GitHub's machines. GitHub runs all of them on every change, except the random one.

</details>

## License

MIT, see [LICENSE](../../LICENSE). Not affiliated with Bartender or its makers.
