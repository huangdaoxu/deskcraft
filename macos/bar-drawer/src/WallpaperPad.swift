// 那一条开着时，在所有窗口底下、桌面图标上面垫一张透明的纸，接住点在墙纸上的那一下。
// macOS 默认「点按墙纸以显示桌面」：点一下墙纸，所有窗口都被推到屏幕边上。这时再点开的气泡也跑到屏幕外面，不经过折栏、直接点那个图标也一样。
// 用户只是想收掉那一条，不该把他的窗口全推开。系统菜单开着时点墙纸，也只是关掉菜单。
import AppKit

@MainActor enum WallpaperPad {
    private final class Sheet: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { WallpaperPad.clicked() }
        override func rightMouseDown(with event: NSEvent) { WallpaperPad.clicked() }
        override func otherMouseDown(with event: NSEvent) { WallpaperPad.clicked() }
    }
    private static var pads: [NSPanel] = []
    private static var clicked: () -> Void = {}

    /// 每块屏幕垫一张。点了就做 clicked
    static func lay(_ clicked: @escaping () -> Void) {
        self.clicked = clicked
        let screens = NSScreen.screens.map(\.frame)
        if pads.map(\.frame) != screens {
            pads.forEach { $0.putAway() }
            pads = screens.map { area in
                let pad = NSPanel.covering(area)
                pad.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
                pad.isOpaque = false; pad.backgroundColor = .clear
                pad.ignoresMouseEvents = false // 明着说要，透明的地方才接得住
                pad.contentView = Sheet(frame: NSRect(origin: .zero, size: area.size))
                return pad
            }
        }
        pads.forEach { $0.orderFrontRegardless() }
    }
    /// 一定要用 putAway：多半就是点在它上面才撤它，只 orderOut 一次的话，系统随后又把它摆回来，以后点墙纸、点桌面上的文件都没反应
    static func lift() { clicked = {}; pads.forEach { $0.putAway() } }
}
