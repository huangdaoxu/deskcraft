// 装着下方那一条的窗口：摆在折栏图标下面，点别处、切走、鼠标离开久了就关。
import AppKit
import Combine
import SwiftUI

/// 不抢走当前 App 的面板，材质和系统菜单一样。
final class ShelfPanel: NSPanel {
    private(set) var model: ShelfModel?
    var onKey: () -> Bool = { false }
    var onLeave: () -> Void = {}
    /// 点了别的 App 的窗口
    var onClick: () -> Void = {}
    /// 弹出来的东西要占用这一条的地方时，先隐去
    var isCovered = false {
        didSet {
            if isCovered != oldValue { alphaValue = isCovered ? 0 : 1 }
        }
    }
    private static let cornerMask = mask(radius: 14)
    private static var shared: ShelfPanel?
    private let glass: NSVisualEffectView
    private let host: NSHostingView<AnyView>
    private var stay: () -> Double
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var away = 0.0
    private var watches: Set<AnyCancellable> = []
    private var ground: NSScreen?
    private var dismissed = false
    private var generation = 0
    private var inSession = false
    private(set) var anchor: NSRect?

    /// 趁空闲先把窗口和毛玻璃备好，第一次点开时不用现建。
    static func warmUp() {
        guard shared == nil else { return }
        let panel = ShelfPanel(EmptyView(), model: nil, stay: { 0 })
        // 透明且不吃鼠标地悄悄亮一下再撤走，让系统把毛玻璃表面也一并备好
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        panel.orderFrontRegardless()
        panel.orderOut(nil)
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        shared = panel
    }

    /// 复用同一个窗口，每次打开只换内容和大小，不再新建窗口和毛玻璃。
    static func reuse(_ content: some View, model: ShelfModel?, stay: @escaping () -> Double) -> ShelfPanel {
        if let existing = shared {
            existing.reconfigure(content, model: model, stay: stay)
            return existing
        }
        let made = ShelfPanel(content, model: model, stay: stay)
        shared = made
        return made
    }

    init(_ content: some View, model: ShelfModel?, stay: @escaping () -> Double) {
        self.model = model
        self.stay = stay
        host = NSHostingView(rootView: AnyView(content.padding(6).id(0)))
        glass = NSVisualEffectView(frame: .zero)
        glass.material = .menu
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = Self.cornerMask
        host.autoresizingMask = [.width, .height]
        glass.addSubview(host)
        let size = host.fittingSize
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Cover.level.rawValue + 1)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        glass.frame = NSRect(origin: .zero, size: frame.size)
        host.frame = glass.bounds
        contentView = glass
        bind(model)
    }

    /// 原地换掉内容、尺寸和监听；如果上一次还在淡出，立刻停掉并恢复不透明。
    func reconfigure(_ content: some View, model: ShelfModel?, stay: @escaping () -> Double) {
        generation += 1
        detach()
        anchor = nil
        ground = nil
        away = 0
        dismissed = false
        // 之前是能接键盘的那一条，换成纯文字提示时先退掉焦点，免得提示条抢键盘
        if model == nil, isKeyWindow { orderOut(nil) }
        self.model = model
        self.stay = stay
        // 每次打开换一个新的视图编号，让界面重新量格子位置、清掉上次的悬停状态
        host.rootView = AnyView(content.padding(6).id(generation))
        NSAccessibility.post(element: host, notification: .layoutChanged)
        let size = host.fittingSize
        if abs(size.width - frame.width) > 0.5 || abs(size.height - frame.height) > 0.5 {
            setFrame(NSRect(origin: frame.origin, size: size), display: false)
            glass.frame = NSRect(origin: .zero, size: size)
            host.frame = glass.bounds
            invalidateShadow()
        } else {
            host.needsLayout = true
        }
        isCovered = false
        ignoresMouseEvents = false
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0
            animator().alphaValue = 1
        }
        alphaValue = 1
        bind(model)
    }

    private func bind(_ model: ShelfModel?) {
        watches.removeAll()
        appearance = nil
        guard let model else { return }
        let gen = generation
        // 图标上的字跟着桌面背景变深变浅，底色要配得上
        LookBook.shared.$darkInk.sink { [weak self] dark in
            guard let self, self.generation == gen else { return }
            let hasRealIcons = !LookBook.shared.looks.isEmpty || Camera.allowed
            self.appearance = hasRealIcons ? NSAppearance(named: dark ? .aqua : .darkAqua) : nil
        }.store(in: &watches)
        // 只在格子真的变宽或增减时调窗口大小，每秒刷新实时数字不惊动布局
        model.$widths.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, self.generation == gen, !self.dismissed else { return }
            self.fit()
        }.store(in: &watches)
        LookBook.shared.$blank.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, self.generation == gen, !self.dismissed else { return }
            self.fit()
        }.store(in: &watches)
    }

    private func detach() {
        endSessionIfNeeded()
        clearRuntime()
        watches.removeAll()
        onKey = { false }
        onLeave = {}
        onClick = {}
        makeFirstResponder(nil)
    }

    private func endSessionIfNeeded() {
        guard inSession else { return }
        inSession = false
        LookBook.shared.endSession()
    }

    private func clearRuntime() {
        timer?.invalidate()
        timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach { $0.removeObserver($1) }
        observers = []
    }

    /// 首次见到某个宽图标、非变宽不可时调大小；鼠标正停在某格上时稳住那一格不动。
    private func fit() {
        guard isVisible, let ground else { return }
        let size = host.fittingSize
        guard abs(size.width - frame.width) > 0.5 || abs(size.height - frame.height) > 0.5 else { return }
        let pin: (oldMidX: CGFloat, newLocalMidX: CGFloat)? = app(at: NSEvent.mouseLocation).flatMap { id in
            guard let old = rect(of: id),
                  let next = model?.predictedMidX(of: id, blank: LookBook.shared.blank) else { return nil }
            return (old.midX, next)
        }
        let origin = Self.placeResized(
            size,
            under: anchor,
            mouse: NSPoint(x: frame.midX, y: frame.midY),
            screen: ground.frame,
            barHeight: ground.menuBarHeight,
            pin: pin
        )
        setFrame(NSRect(origin: origin, size: size), display: true)
    }

    static func placeResized(
        _ size: NSSize,
        under handle: NSRect?,
        mouse: NSPoint,
        screen: NSRect,
        barHeight: CGFloat,
        pin: (oldMidX: CGFloat, newLocalMidX: CGFloat)?
    ) -> NSPoint {
        var origin = place(size, under: handle, mouse: mouse, screen: screen, barHeight: barHeight)
        if let pin {
            origin.x = min(max(pin.oldMidX - pin.newLocalMidX, screen.minX + 8), screen.maxX - size.width - 8)
        }
        return origin
    }

    /// 某一格在屏幕上的位置
    func rect(of id: String) -> NSRect? {
        model?.frames[id].map {
            NSRect(x: frame.minX + $0.minX, y: frame.maxY - $0.maxY, width: $0.width, height: $0.height)
        }
    }

    func app(at point: NSPoint) -> String? {
        model?.apps.map(\.id).first { rect(of: $0)?.contains(point) == true }
    }

    /// 鼠标在那一格从左到右的几分之几。键盘选的算正中间
    func ratio(_ id: String) -> Double {
        guard let r = rect(of: id), r.contains(NSEvent.mouseLocation) else { return 0.5 }
        return (NSEvent.mouseLocation.x - r.minX) / r.width
    }

    func layout(_ id: String, _ icon: CGRect) -> Layout? {
        guard let cell = rect(of: id), let ground else { return nil }
        return Layout(
            icon: icon,
            cell: cell.flipped,
            row: frame.flipped,
            screen: ground.frame.flipped,
            barHeight: ground.menuBarHeight
        )
    }

    override var canBecomeKey: Bool { !dismissed && model != nil }

    override func keyDown(with event: NSEvent) {
        guard !dismissed else { return }
        if !onKey() { super.keyDown(with: event) }
    }

    // 右键也交给图标自己，很多 App 右键才出菜单
    override func sendEvent(_ event: NSEvent) {
        if !dismissed, event.type == .rightMouseUp,
           let model, let app = model.apps.first(where: { $0.id == model.hovered }) {
            return model.chooseRight(app)
        }
        super.sendEvent(event)
    }

    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) {
            NSColor.black.setFill()
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// 贴在菜单栏下面，对准折栏图标；靠近屏幕边上时往里挪。
    static func place(_ size: NSSize, under handle: NSRect?, mouse: NSPoint, screen: NSRect, barHeight: CGFloat) -> NSPoint {
        // 折栏图标自己也被系统藏起来时，读到的是屏幕外的坐标，改用鼠标的位置
        let middle = handle.flatMap { screen.contains(NSPoint(x: $0.midX, y: $0.midY)) ? $0.midX : nil } ?? mouse.x
        let x = min(max(middle - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        return NSPoint(x: x, y: screen.maxY - barHeight - size.height - 5)
    }

    func show(under handle: NSRect?) {
        let targetScreen = handle.flatMap { h in
            NSScreen.screens.first { $0.frame.contains(NSPoint(x: h.midX, y: h.midY)) }
        } ?? NSScreen.underMouse
        guard let screen = targetScreen else { return }
        clearRuntime()
        endSessionIfNeeded()
        anchor = handle
        ground = screen
        if model != nil {
            LookBook.shared.beginSession()
            inSession = true
        }
        let origin = Self.place(
            frame.size,
            under: handle,
            mouse: NSEvent.mouseLocation,
            screen: screen.frame,
            barHeight: screen.menuBarHeight
        )
        setFrameOrigin(origin)
        orderFrontRegardless()
        if model != nil { makeKey() }
        // 点别处就关。点在自己上面的不算，全局监听也收不到自己的点击
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            MainActor.assumeIsolated {
                if !IconPresser.isMine(event) { self?.onClick() }
            }
        }) {
            monitors.append(monitor)
        }
        // 换了桌面、插拔了显示器，位置都不对了；屏幕要睡了，也别留着
        let system = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (system, NSWorkspace.activeSpaceDidChangeNotification),
            (system, NSWorkspace.screensDidSleepNotification),
            (system, NSWorkspace.sessionDidResignActiveNotification),
            (.default, NSApplication.didChangeScreenParametersNotification),
        ]
        for (center, name) in events {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onLeave() }
            }
            observers.append((center, observer))
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard stay() > 0 else { away = 0; return } // 内容开着，或者用户选了从不：不计时
        let near = model != nil && (frame.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation) || BarWindow.pointerOnMenuBar())
        away = near ? 0 : away + 0.5
        if away >= stay() { onLeave() }
    }

    /// 保险：选完菜单里的一项、收掉以后，偶尔还透明地挂在屏幕上，看不见，但会一直占着。原因没查明，再收一次
    private func makeSureGone(_ gen: Int) {
        guard generation == gen, dismissed, SystemBar.tags(of: [windowNumber]).contains(where: \.onScreen) else { return }
        Trace.add("那一条收了却还在：可见 \(isVisible) 透明度 \(alphaValue) 接键盘 \(isKeyWindow)")
        alphaValue = 0; orderFrontRegardless(); orderOut(nil); alphaValue = 1
    }

    func dismiss() {
        guard !dismissed else { return }
        dismissed = true
        generation += 1
        let gen = generation
        detach()
        ignoresMouseEvents = true
        let finish = { [weak self] in
            guard let self, self.generation == gen else { return }
            self.orderOut(nil)
            self.isCovered = false
            self.alphaValue = 1
            self.ignoresMouseEvents = false
            self.anchor = nil
            self.ground = nil
            self.model = nil
            self.host.rootView = AnyView(EmptyView())
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.makeSureGone(gen) }
        }
        guard isVisible, !isCovered, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            return finish()
        }
        // 和系统菜单一样：打开无动画，关掉时很快淡出
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.08
            animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated { finish() }
        })
    }
}
