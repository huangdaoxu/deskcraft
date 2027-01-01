// 临时挡一下：把屏幕上这一块现在的样子盖在上面，底下的面板怎么弹、怎么挪都看不见。不到半秒就撤，画面不存。
import AppKit

extension NSWindow {
    /// 收起来，而且不让系统再提回来。鼠标按在窗口上的前后二十毫秒里收它，系统随后总会把它提回最前面，
    /// 我们这边却以为它已经没了（量过，十二次里十二次）。等这一下过去再收一次就好
    func putAway() {
        orderOut(nil)
        for wait in [0.03, 0.08, 0.2, 0.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                MainActor.assumeIsolated { if let self, !self.isVisible { self.orderOut(nil) } } // 这期间又正经亮出来了，就不管
            }
        }
    }
}

extension NSPanel {
    /// 盖在菜单栏上、盖在面板上的画面都用这种窗口：没有边框和阴影，不抢焦点，每个桌面和全屏里都在。
    /// 系统默认会给窗口加动画：出现时从 98% 弹到原大，收起时糊着淡掉，各 0.2 秒。画面里是整条菜单栏，
    /// 一弹，所有图标就跟着抖一下。云主机上系统关着这个动画，只有在真机上才看得到
    static func covering(_ area: NSRect = .zero) -> NSPanel {
        let window = NSPanel(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.animationBehavior = .none
        window.ignoresMouseEvents = false // 明着说要，空着的地方才接得住点击，不会漏给底下的真图标
        window.level = Cover.level; window.hasShadow = false; window.hidesOnDeactivate = false; window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        return window
    }
}

@MainActor final class Cover {
    /// 比系统菜单高一层，也就高过气泡：它的小三角会探进菜单栏下沿两三点，要盖得住。下方那一条比它再高一层，一直看得见
    static let level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
    private let window: NSPanel

    /// 点击到这里为止，不能漏给底下看不见的真菜单
    private final class Picture: NSImageView {
        var clicked: () -> Void = {}
        override func mouseDown(with event: NSEvent) { clicked() }
        override func rightMouseDown(with event: NSEvent) { clicked() }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    /// area 以主屏左上角为原点。clicked：这会儿点在上面，就是点了别处
    init(_ picture: CGImage, _ area: CGRect, clicked: @escaping () -> Void) {
        window = .covering(area.flipped)
        let view = Picture(frame: NSRect(origin: .zero, size: area.size)); view.clicked = clicked
        view.image = NSImage(cgImage: picture, size: area.size); view.imageScaling = .scaleAxesIndependently
        window.contentView = view; window.orderFrontRegardless()
        // 保底：不管那边卡在哪，到点一定撤，不能一直挡着
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak window] in MainActor.assumeIsolated { window?.putAway() } }
    }
    func drop() { window.putAway() }
}
