// 盖在菜单栏上的一层画面：图标停在拉上的那一刻，背后的桌面一直是活的，所以看不出接缝。
// 折栏图标这一格从截图里擦掉并单独画在最上面：既不冻住系统按下高亮，关掉时也能立刻换图案。
import AppKit

@MainActor final class Curtain {
    private static var active: [Curtain] = []
    private static var handleState = (folded: true, problem: false, disabled: false)

    private let window = NSPanel.covering()
    // 「«」翻开时，系统也可能占用刘海左边的 App 菜单。只在翻开前补上这一截，
    // 不伸缩正在显示的窗口，也不把左边算进能摆图标的空地。
    private var leftImage: CGImage?, leftWindow: NSPanel?
    private var panels: [NSPanel] { [window] + [leftWindow].compactMap { $0 } }
    private var leftArea: CGRect { CGRect(x: 0, y: 0, width: area.minX, height: area.height) }
    var leftPicture: (image: CGImage, area: CGRect)? {
        guard leftWindow != nil, !isRetired, !isSliding, let leftImage else { return nil }
        return (leftImage, leftArea)
    }
    private let view = NSImageView(), camera: Camera, fill: CGImage?, icons: CGImage, area: CGRect, handleArea: CGRect?
    /// 菜单栏和它下面一截。窗口在这一段里，阴影才投得到菜单栏上
    private let band: CGRect, displayBounds: CGRect, restFrame: NSRect, hasScreenAbove: Bool
    private let clicked: (NSPoint, Bool) -> Void
    private var handleView: NSImageView?, handleInk: NSColor?, shown: CGImage?
    /// 画在上面的图（折栏自己那一格是空的），盖着哪一块（像素）
    var picture: (image: CGImage, area: CGRect)? { isRetired || isSliding ? nil : shown.map { ($0, area) } }
    /// 折栏自己那一格（点，从这块屏幕左边算起），两边各放宽一点
    var ownCell: ClosedRange<Double>? { handleArea.map { ($0.minX + area.minX) / camera.scale - 1...($0.maxX + area.minX) / camera.scale + 1 } }
    /// 画面不用再跟着背后的桌面变：底色不透明，背后的看不见；或者直接用了整屏截图
    private var isFixed: Bool, isHiddenForMenuBar = false, lead = Lead()
    /// 在全屏和普通桌面之间换了：画的是另一条菜单栏，底色都不一样，不再露面
    private var isRetired = false
    /// 正在滑走，先藏着
    private var isSliding = false
    /// 看到过菜单栏露着；拉上时开没开着全屏
    var sawBar = false, isFull = false
    private var monitor: Any?, keeper: Task<Void, Never>?, pending: Task<Void, Never>?, observers: [NSObjectProtocol] = []
    /// 让鼠标穿过去，点到下面真的图标
    var letsThrough: Bool { get { window.ignoresMouseEvents } set { panels.forEach { $0.ignoresMouseEvents = newValue } } }

    /// 折栏图标状态变了：如果正盖着幕布，马上在幕布上换图案，不等揭幕。
    static func setHandle(folded: Bool, problem: Bool, disabled: Bool) {
        let same = handleState.folded == folded && handleState.problem == problem && handleState.disabled == disabled
        handleState = (folded, problem, disabled)
        guard !same else { return }
        active.forEach { $0.drawHandle() }
    }

    /// icons：拉上那一刻的图标，底是透明的。clicked：点在画面上的哪里（屏幕坐标），是不是右键。
    init(_ camera: Camera, _ icons: CGImage, _ runs: Runs, on screen: NSScreen, clicked: @escaping (NSPoint, Bool) -> Void) {
        self.camera = camera; fill = camera.fill; isFixed = Self.isOpaque(camera.fill)
        let span = runs.changing(notch: screen.notchEdge), height = screen.menuBarHeight, s = camera.scale
        // 窗口只能放在整点上，刘海的边却在半点。不先取整，图标会偏半个点，拉上、撤掉时就抖一下
        let left = span.lowerBound.rounded(.down), wide = span.upperBound.rounded(.down) - left
        area = CGRect(x: left * s, y: 0, width: wide * s, height: height * s)
        displayBounds = CGDisplayBounds(screen.displayID)
        restFrame = NSRect(x: screen.frame.minX + left, y: screen.frame.maxY - height, width: wide, height: height)
        hasScreenAbove = NSScreen.screens.contains { $0 != screen && abs($0.frame.minY - screen.frame.maxY) < 4 && $0.frame.maxX > screen.frame.minX && $0.frame.minX < screen.frame.maxX }
        band = CGRect(origin: displayBounds.origin, size: CGSize(width: screen.frame.width, height: height + 120))
        window.setFrame(restFrame, display: false)
        view.imageScaling = .scaleAxesIndependently; window.contentView = view
        window.isOpaque = false; window.backgroundColor = .clear
        self.clicked = clicked

        // 折栏图标落在幕布里：从截图里擦掉这一格（同时擦掉可能的按下高亮），按系统真实颜色和像素位置单独画
        if let anchor = Shelf.anchor(), screen.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)),
           anchor.minX >= window.frame.minX - 1, anchor.maxX <= window.frame.maxX + 1 {
            let localX = anchor.minX - window.frame.minX
            let cropPx = CGRect(x: ((anchor.minX - screen.frame.minX) * s).rounded(), y: 0, width: (anchor.width * s).rounded(), height: CGFloat(icons.height))
            let cal = Self.calibrateHandle(icons: icons, cropPx: cropPx, scale: s, widthPt: anchor.width, heightPt: height)
            self.icons = Self.erase(icons, rect: cropPx) ?? icons
            handleArea = CGRect(x: cropPx.minX - area.minX, y: 0, width: cropPx.width, height: area.height)
            handleInk = cal.ink
            let overlay = NSImageView(frame: NSRect(x: localX + cal.dx, y: height - cal.topY - 16, width: 18, height: 16))
            overlay.imageScaling = .scaleNone
            view.addSubview(overlay)
            handleView = overlay
            drawHandle()
        } else {
            self.icons = icons
            handleArea = nil
        }
    }

    private func drawHandle() {
        guard let handleView, let ink = handleInk else { return }
        let st = Self.handleState
        let color = st.disabled ? ink.withAlphaComponent(ink.alphaComponent * 0.45) : ink
        handleView.image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            Handle.drawGlyph(folded: st.folded, problem: st.problem, color: color)
            return true
        }
    }

    /// 背后的桌面重拍一次：窗口换了前后，投在菜单栏上的阴影就变了。返回拍没拍到。
    @discardableResult func refresh() async -> Bool {
        if view.image != nil, isFixed { return true }
        guard let ground = await camera.ground() else { return false }
        let fill = fill, icons = icons, area = area, handleArea = handleArea
        // 上一场的幕布还没撤时，眼前看到的是它，不能拿来对照
        let seen = fill != nil && view.image == nil && Self.active.isEmpty ? await camera.view() : nil
        guard let picked = await inBackground({ Self.pick(ground: ground, fill: fill, icons: icons, view: seen, area: area, handleLocal: handleArea) }) else { return false }
        if picked.usesView { isFixed = true; Trace.add("拼出来的画面和眼前的不一样，改用整屏截图") }
        shown = picked.image; view.image = NSImage(cgImage: picked.image, size: window.frame.size); return true
    }
    func show() {
        isHiddenForMenuBar = false
        drawHandle()
        window.orderFrontRegardless()
        if !Self.active.contains(where: { $0 === self }) { Self.active.append(self) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, clicked] event in
            guard let self, let hit = event.window, self.panels.contains(where: { $0 === hit }) else { return event }
            if IconPresser.isMine(event) { return nil } // 自己替用户点的，不算用户点了这里
            clicked(NSEvent.mouseLocation, event.type == .rightMouseDown); return nil
        }
        // 切窗口、隐藏/显示 App、换空间时马上更新背后阴影
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refreshSoon() } })
        }
        observers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.checkSpace() } })
        keeper = Task { await keep() }
    }
    /// 菜单栏自己滑走了，幕布跟着走，不然会孤零零留在屏幕上边；它回来，幕布也回来。offset 是它离原位多远，nil 是看不见了
    private func follow(_ offset: CGFloat?) {
        guard !isRetired else { return }
        guard let next = Self.curtainFrame(rest: restFrame, offset: lead.next(offset), hasScreenAbove: hasScreenAbove) else {
            if !isHiddenForMenuBar { isHiddenForMenuBar = true; panels.forEach { $0.putAway() } }
            return
        }
        for panel in panels where abs(panel.frame.minY - next.minY) > 0.5 {
            panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: next.minY))
        }
        if isHiddenForMenuBar { isHiddenForMenuBar = false; panels.forEach { $0.orderFrontRegardless() } }
    }
    /// 等窗口列表也确认两截都在菜单栏前面，再让系统翻开。全屏收着时一起藏着、一起回来。
    func protectOverflow(unless stale: Flag) async -> Bool {
        guard area.minX > 0 else { return true }
        // 现拍，不用开场时的：那一条开着的时候，用户可能换了 App，左边的菜单早就不一样了。这时还没翻开，拍不到冒出来的图标
        if leftWindow == nil {
            leftImage = nil
            for _ in 0..<3 where leftImage == nil { leftImage = await camera.view()?.cropping(to: leftArea) }
        }
        guard let leftImage, leftImage.width == Int(leftArea.width), leftImage.height == Int(leftArea.height),
              !stale.isSet, !isRetired, !isSliding, Self.active.contains(where: { $0 === self }) else { return false }
        if leftWindow == nil {
            let width = leftArea.width / camera.scale
            let frame = NSRect(x: restFrame.minX - width, y: window.frame.minY, width: width, height: restFrame.height)
            let panel = NSPanel.covering(frame)
            let image = NSImageView(frame: NSRect(origin: .zero, size: frame.size))
            image.image = NSImage(cgImage: leftImage, size: frame.size); image.imageScaling = .scaleNone
            panel.contentView = image; panel.ignoresMouseEvents = letsThrough
            leftWindow = panel
            if !isHiddenForMenuBar { panel.orderFrontRegardless(); panel.displayIfNeeded() }
        }
        let display = displayBounds
        for attempt in 0..<6 {
            guard !stale.isSet, !Task.isCancelled, !isRetired, !isSliding else { return false }
            if await isOnTop() { return true }
            if isHiddenForMenuBar, await inBackground({ SystemBar.isAway(on: display) }) { return true }
            if attempt == 2, !stale.isSet, await inBackground({ SystemBar.isResting(in: SystemBar.windows().tags, on: display) }) { raise() }
            try? await Task.sleep(for: .milliseconds(16))
        }
        return false
    }
    /// 问系统的窗口列表（从上到下排的）：幕布露着、不透明、在原位，而且排在菜单栏前面
    func isOnTop() async -> Bool {
        guard shown != nil, !isHiddenForMenuBar else { return false }
        let display = displayBounds, scale = camera.scale
        let expected = panels.map { panel in
            let pixels = panel === window ? area : leftArea
            return (panel.windowNumber, CGRect(x: display.minX + pixels.minX / scale, y: display.minY,
                                               width: pixels.width / scale, height: pixels.height / scale))
        }
        return await inBackground {
            let list = SystemBar.windows().tags
            guard let bar = SystemBar.shown(in: list, on: display), let under = list.firstIndex(where: { $0.id == bar.id }) else { return false }
            return expected.allSatisfy { id, frame in
                guard let me = list[..<under].first(where: { $0.id == id }) else { return false }
                return me.alpha > 0.99 && abs(me.frame.minY - bar.frame.minY) < 1 && me.frame.height >= frame.height
                    && abs(me.frame.minX - frame.minX) < 1 && abs(me.frame.width - frame.width) < 1
            }
        }
    }
    /// 菜单栏好好地待在原位，幕布却没盖住：回原位，重新放到最上面
    func raise() {
        guard !isRetired, !isSliding, Self.active.contains(where: { $0 === self }) else { return }
        // 日志：为什么没盖住，全靠这一行查
        Trace.add("幕布 #\(window.windowNumber) 没盖住：藏着 \(isHiddenForMenuBar) 可见 \(window.isVisible) 露出 \(window.occlusionState.contains(.visible)) 在这个空间 \(window.isOnActiveSpace) 位置 \(Int(window.frame.minX)),\(Int(window.frame.minY)) 应在 \(Int(restFrame.minY))；顶上的窗口 \(SystemBar.atTop(of: displayBounds))")
        isHiddenForMenuBar = false; window.setFrameOrigin(restFrame.origin)
        leftWindow?.setFrameOrigin(NSPoint(x: displayBounds.minX, y: restFrame.minY))
        panels.forEach { $0.orderFrontRegardless() }
    }
    private func retire() { isRetired = true; isHiddenForMenuBar = true; panels.forEach { $0.putAway() } }
    /// 换了桌面空间。从普通桌面到普通桌面，菜单栏长得一样，接着盖；别的就撤
    private func checkSpace() {
        let display = displayBounds, wasFull = isFull
        Task { if await inBackground({ SystemBar.hides(in: SystemBar.windows().tags, on: display) }) != wasFull { retire() } }
    }
    private func refreshSoon() {
        pending?.cancel()
        pending = Task { try? await Task.sleep(for: .milliseconds(30)); if !Task.isCancelled { await refresh() } }
    }
    /// 背后的窗口变了重拍阴影；全屏或开了自动隐藏菜单栏时，同一轮里跟着系统菜单栏一起收起和出现。
    private func keep() async {
        let band = band, display = displayBounds
        let mine = Set([getpid()] + NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").map(\.processIdentifier))
        let desktopHide = SystemBar.hidesOnDesktop
        var last: [Int]?
        while !Task.isCancelled {
            let needLayout = !isFixed
            let snap = await inBackground {
                let s = SystemBar.windows()
                let full = SystemBar.hides(in: s.tags, on: display), autoHide = desktopHide || full
                let offset = autoHide ? SystemBar.offset(in: s.tags, on: display) : 0
                return (full: full, autoHide: autoHide, offset: offset, isSliding: SystemBar.isSliding(in: s.tags, on: display), layout: needLayout ? Self.layout(of: s.bars, in: band, except: mine) : [])
            }
            guard !Task.isCancelled else { return }
            // 正从全屏滑走，先藏起来，不等系统通知。滑到一半又退回来的，停好了照样接着盖；停在别处，就撤
            if snap.isSliding {
                if isFull, !isSliding { isSliding = true; isHiddenForMenuBar = true; panels.forEach { $0.putAway() } }
                try? await Task.sleep(for: .milliseconds(16)); continue
            }
            isSliding = false
            if snap.full != isFull { retire(); return }
            // 先看到过它露着，才跟着它收。认不出菜单栏那个窗口的话，就当它一直在：宁可多盖，也不能让图标露出来
            sawBar = sawBar || snap.offset != nil
            if snap.autoHide, sawBar { follow(snap.offset) }
            if !isFixed, !isHiddenForMenuBar {
                if let last, last != snap.layout { await refresh() }
                last = snap.layout
            } else if isFixed, !snap.autoHide { return }
            // 收着、正在滑、忽然看不到它的时候，只盯菜单栏那几个窗口，跟得紧：慢一两帧，图标就光着了。
            // 隔 0.2 秒还是全看一遍，系统可能新建一个，也可能已经退了全屏
            if snap.autoHide, sawBar, snap.offset != 0 {
                let ids = await inBackground { SystemBar.watched(in: SystemBar.windows(all: true).tags, on: display) }
                for _ in 0..<25 {
                    try? await Task.sleep(for: .milliseconds(8))
                    let offset = await inBackground { SystemBar.offset(in: SystemBar.tags(of: ids), on: display) }
                    guard !Task.isCancelled else { return }
                    follow(offset)
                    if offset == 0 { break }
                }
                continue
            }
            try? await Task.sleep(for: .milliseconds(snap.autoHide ? 30 : 350))
        }
    }
    func drop() {
        isHiddenForMenuBar = false
        Self.active.removeAll { $0 === self }
        keeper?.cancel(); keeper = nil; pending?.cancel(); pending = nil
        let ws = NSWorkspace.shared.notificationCenter
        observers.forEach { ws.removeObserver($0) }; observers = []
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; panels.forEach { $0.putAway() }
    }
}
