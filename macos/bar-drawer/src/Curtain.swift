// 盖在菜单栏上的一层画面：图标停在拉上的那一刻，背后的桌面一直是活的，所以看不出接缝。
import AppKit

@MainActor final class Curtain {
    private let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let view = NSImageView(), camera: Camera, icons: CGImage, area: CGRect
    private let clicked: (NSPoint, Bool) -> Void
    private var monitor: Any?, keeper: Task<Void, Never>?
    /// 让鼠标穿过去，点到下面真的图标
    var letsThrough: Bool { get { window.ignoresMouseEvents } set { window.ignoresMouseEvents = newValue } }

    /// icons：拉上那一刻的图标，底是透明的。clicked：点在画面上的哪里（屏幕坐标），是不是右键。
    init(_ camera: Camera, _ icons: CGImage, _ runs: Runs, on screen: NSScreen, clicked: @escaping (NSPoint, Bool) -> Void) {
        self.camera = camera; self.icons = icons
        let span = runs.changing(notch: screen.auxiliaryTopRightArea.map { $0.minX - screen.frame.minX }), height = screen.menuBarHeight, s = camera.scale
        // 窗口只能放在整点上，刘海的边却在半点。不先取整，图标会偏半个点，拉上、撤掉时就抖一下
        let left = span.lowerBound.rounded(.down), wide = span.upperBound.rounded(.down) - left
        area = CGRect(x: left * s, y: 0, width: wide * s, height: height * s)
        window.setFrame(NSRect(x: screen.frame.minX + left, y: screen.frame.maxY - height, width: wide, height: height), display: false)
        view.imageScaling = .scaleAxesIndependently; window.contentView = view
        window.level = .statusBar; window.hasShadow = false; window.hidesOnDeactivate = false; window.isReleasedWhenClosed = false
        window.isOpaque = false; window.backgroundColor = .clear
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        self.clicked = clicked
    }
    /// 背后的桌面重拍一次：窗口换了前后，投在菜单栏上的阴影就变了。返回拍没拍到。
    @discardableResult func refresh() async -> Bool {
        guard let ground = await camera.ground(), let picture = Self.compose(ground, icons, area) else { return false }
        view.image = NSImage(cgImage: picture, size: window.frame.size); return true
    }
    /// 图标叠在桌面上，只取 area 这一块。颜色空间跟着截图走，不然会有色差。
    static func compose(_ ground: CGImage, _ icons: CGImage, _ area: CGRect) -> CGImage? {
        guard let a = ground.cropping(to: area), let b = icons.cropping(to: area),
              let c = CGContext(data: nil, width: a.width, height: a.height, bitsPerComponent: 8, bytesPerRow: 0, space: a.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: a.width, height: a.height)
        c.draw(a, in: all); c.draw(b, in: all)
        return c.makeImage()
    }
    func show() {
        window.orderFrontRegardless()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak window, clicked] event in
            guard event.window === window else { return event }
            if IconPresser.isMine(event) { return nil } // 自己替用户点的，不算用户点了这里
            clicked(NSEvent.mouseLocation, event.type == .rightMouseDown); return nil
        }
        keeper = Task { await keep() }
    }
    /// 从拉上到撤掉，每秒重拍一次背后的桌面：窗口开了、关了、挪了，投在菜单栏上的阴影会变
    private func keep() async {
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { await refresh() } }
    }
    func drop() { keeper?.cancel(); keeper = nil; if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; window.orderOut(nil) }
}
