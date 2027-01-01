// 收起来的图标怎么拿出来用：放回菜单栏原处，或者在下方弹出一条，点哪个就只放回哪个，再替用户点开它。
import AppKit
import ApplicationServices
import Synchronization

/// 一个只会从否变成是的记号，哪个线程都能设、能看。比如「用户改主意了」：界面上设，后台线程看
final class Flag: Sendable {
    private let flag = Atomic(false)
    var isSet: Bool { flag.load(ordering: .relaxed) }
    func set() { flag.store(true, ordering: .relaxed) }
}

/// 问别的 App 的事都放到后台线程，它弹着菜单时不回话。
func inBackground<T: Sendable>(_ job: @escaping @Sendable () -> T) async -> T { await Task.detached(priority: .userInitiated) { job() }.value }

extension NSScreen {
    /// 鼠标所在的那块屏幕。接了几块屏时，以点击的那块为准。
    static var underMouse: NSScreen? { screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main }
    /// 刘海右边离这块屏幕左边多远，没有刘海就是 nil
    var notchEdge: Double? { Self.pretendedNotch ?? auxiliaryTopRightArea.map { $0.minX - frame.minX } }
    /// 测试用：GitHub 的机器都没有刘海，启动时带上 --notch 就当有一个。这样测的正是要发布的那个包
    private static let pretendedNotch: Double? = CommandLine.arguments.contains("--notch") ? 560 : nil
    var hasNotch: Bool { notchEdge != nil }
    var displayID: CGDirectDisplayID { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID() }
    /// 菜单栏多高。设了自动隐藏时，系统说它不占地方，就去问它那个窗口有多高，刘海高度兜底，下边那条线再加一点
    var menuBarHeight: CGFloat {
        let taken = frame.maxY - visibleFrame.maxY
        if taken > 0 { return max(taken, NSStatusBar.system.thickness) }
        let key = "\(displayID)/\(frame.size)" // 换了分辨率，高度也会变
        if let known = Self.barHeights[key] { return known }
        let window = SystemBar.height(in: SystemBar.windows(all: true).tags, on: CGDisplayBounds(displayID))
        let height = max(window ?? 0, safeAreaInsets.top, NSStatusBar.system.thickness) + 1
        if window != nil { Self.barHeights[key] = height }
        return height
    }
    private static var barHeights: [String: CGFloat] = [:]
}

extension FoldEngine {
    /// 收起来的图标是在下方弹出一条，还是放回菜单栏。
    var opensBelow: Bool {
        switch settings.style {
        case .below: true
        case .inBar: false
        case .onNotch: NSScreen.underMouse?.hasNotch == true
        }
    }
    /// 左键和快捷键做的事。一个都收放不了时，打开排列页看看为什么。
    func primaryAction(all: Bool = false, byKey: Bool = false) {
        if !canToggle(all: all) { return Windows.showSettings(self) }
        if !opensBelow { return toggle(all: all) }
        // 点图标时，那一条会先因为「点了别处」而关掉，不能紧接着又打开
        if Shelf.isOpen || Shelf.justClosed { return Shelf.close(force: byKey) } // 按快捷键不算点了别处，面板不会自己关
        if mode != .folded { fold() }
        Shelf.open(self, all: all, byKey: byKey)
    }
    /// 只把这一个放回菜单栏，别的照旧收着。
    func reveal(_ id: String) {
        guard !stopped, settings.arrangement.zone(of: id) != .keep else { return }
        reconcile { mode = .one(id); showsNever = false }
        baseline = floating(shownPids); used = false; quietSince = world.now()
    }
    /// 同时放出这几个，别的照旧收着。solo：常驻的也先收起来（后台一次拍多个用）。
    func reveal(_ ids: Set<String>, solo: Bool = false) {
        guard !stopped, (!solo || (phase == .ready && settings.enabled)) else { return }
        let valid = solo ? ids : ids.filter { settings.arrangement.zone(of: $0) != .keep }
        guard !valid.isEmpty else { return }
        reconcile { mode = .some(valid, solo: solo); if !solo { showsNever = false } }
        if !solo { baseline = floating(shownPids); used = false; quietSince = world.now() }
    }
    /// 给它单独拍照：别的全收起来，常驻的也收。nil 是一个都不留。暂停时不动。
    func solo(_ id: String?) { if !stopped, phase == .ready, settings.enabled { reconcile { mode = .solo(id) } } }
    /// 拍完，回到原来的样子。
    func back(to old: Mode) { reconcile { mode = old; if old == .folded { showsNever = false } } }
    func canPress(_ app: BarApp) -> Bool { world.canPress((processes[app.id] ?? []).map(\.id)) }
    /// 在下方那一条里点了它：放回菜单栏，替用户点开。at：真图标的位置，后台已经把它放出来了才有。
    func use(_ app: BarApp, right: Bool = false, at spot: CGPoint? = nil) {
        let pids = (processes[app.id] ?? []).map(\.pid)
        func show() { if mode == .one(app.id) { quietSince = world.now() } else { reveal(app.id) } }
        if canPress(app) {
            show()
            return Task.detached(priority: .userInitiated) { IconPresser.press(pids, right: right) }.discard()
        }
        // 没有权限替用户点，就先把怎么允许说清楚；一允许，刚才点的马上打开
        if !Windows.askedToPress { return Windows.showPressGuide(app.name, allowed: { [weak self] in self?.canPress(app) == true }) { [weak self] in self?.use(app, right: right) } }
        show()
        if let spot {
            CGWarpMouseCursorPosition(spot)
            Shelf.hint(String(localized: "还没允许折栏替你点，请直接点它"), at: spot.x)
        } else {
            Shelf.hint(String(localized: "「\(app.name)」回到菜单栏了，请直接点它"))
        }
    }
    /// 菜单栏自己收着、替不了用户点：放回去，告诉他怎么点
    func handBack(_ app: BarApp) {
        reveal(app.id)
        Shelf.hint(String(localized: "「\(app.name)」回到菜单栏了。把鼠标移到屏幕最上边，点它就行"))
    }
}

private extension Task { func discard() {} }

/// AX 元素只是个句柄，可以交给别的线程用。
struct AXItem: @unchecked Sendable, Equatable {
    let element: AXUIElement
    static func == (a: Self, b: Self) -> Bool { CFEqual(a.element, b.element) }
}

/// 找到菜单栏上真的图标，替用户点它。要「系统与App保护覆盖」权限（macOS 27.3 以前叫「辅助功能」）。
/// App 弹着菜单时不回话，所以都要在后台线程调用。
enum IconPresser {
    /// isResting：它还收着，报的是上次露面的地方，那里现在站着别人。只能按，绝不能真的去点那个位置
    struct Icon: Sendable, Equatable { let item: AXItem, frame: CGRect; var isResting = false }
    /// 它们报在菜单栏上的图标，从左到右。藏着的也会报一个旧位置，所以不能证明真的露着。
    static func icons(_ pids: [pid_t]) -> [Icon] {
        pids.flatMap(BarReader.elements).compactMap { e in BarReader.frame(e).flatMap { $0.width > 0 && onSomeMenuBar($0) ? Icon(item: AXItem(element: e), frame: $0) : nil } }.sorted { $0.frame.minX < $1.frame.minX }
    }
    /// 等它真的露出来、不动了，最多等 seconds 秒，返回从左到右的图标。菜单栏上不能盖着东西。
    /// unseen：菜单栏自己收着（全屏），看不出露没露，等一小会儿、它报的位置不变就算
    /// unless：等了 0.35 秒还没露出来时问一声，true 就是不用等了
    static func find(_ pids: [pid_t], within seconds: Double, unseen: Bool = false, unless isHopeless: () -> Bool = { false }) -> [Icon]? {
        let start = awakeTime()
        var last: [Icon] = []
        repeat {
            let now = icons(pids)
            if !now.isEmpty, now == last, unseen ? awakeTime() - start > 0.1 : now.allSatisfy({ isShowing($0, pids) }) { return now }
            if awakeTime() - start > 0.35, isHopeless() { return nil }
            last = now; usleep(40_000)
        } while awakeTime() - start < seconds
        return nil
    }
    private static func isShowing(_ icon: Icon, _ pids: [pid_t]) -> Bool { owner(of: CGPoint(x: icon.frame.midX, y: icon.frame.midY)).map(pids.contains) ?? false }
    /// 屏幕上这一点现在是哪个程序的
    static func owner(of point: CGPoint) -> pid_t? {
        var hit: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success, let hit, AXUIElementGetPid(hit, &pid) == .success else { return nil }
        return pid
    }
    /// 替用户点菜单栏上的这一点。幕布刚撤的半秒里系统的菜单栏还没缓过来，点了不理人；
    /// 问得出这一点是谁的（而且不是自己），才是好了。movedOn：等的时候用户又点了别处，就不点了
    static func clickBar(at point: CGPoint, right: Bool, unless movedOn: Flag) -> String {
        let start = awakeTime()
        while !movedOn.isSet, awakeTime() - start < 1.5 { if let who = owner(of: point), who != getpid() { break }; usleep(20_000) }
        if movedOn.isSet { return "用户又点了别处，不点了" } // 日志
        click(at: point, right: right)
        return "x\(Int(point.x))，等了 \(Int((awakeTime() - start) * 1000)) 毫秒，点在 \(owner(of: point).flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier } ?? "不知道谁") 上" // 日志
    }
    /// 点在这几个图标从左到右的几分之几，点的是哪个
    static func choose(_ icons: [Icon], _ ratio: Double) -> Icon {
        let all = icons.dropFirst().reduce(icons[0].frame) { $0.union($1.frame) }, x = all.minX + all.width * ratio
        return icons.min { max($0.frame.minX - x, x - $0.frame.maxX, 0) < max($1.frame.minX - x, x - $1.frame.maxX, 0) }!
    }
    /// 放回菜单栏再点，不管弹出什么。没有下方那一条时用。
    static func press(_ pids: [pid_t], right: Bool = false) {
        if let icons = find(pids, within: 2), icons.count == 1 { click(icons[0], right: right) { _ in } } // 有好几个图标时分不清要哪个
    }
    private static func onSomeMenuBar(_ frame: CGRect) -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), count: UInt32 = 0
        CGGetActiveDisplayList(8, &ids, &count)
        return ids.prefix(Int(count)).map(CGDisplayBounds).contains { $0.minX < frame.minX && frame.maxX <= $0.maxX && abs(frame.midY - $0.minY) < 40 }
    }
    /// 返回它回没回话。false：点到了，但它还在忙，东西可能过一会儿才弹出来。
    /// through：要不要让鼠标穿过盖着的画面。只在真的动鼠标的那一刻放开，不然用户这时点一下，会点到底下看不见的真图标
    @discardableResult static func click(_ icon: Icon, right: Bool, through: (Bool) -> Void) -> Bool {
        if !right {
            AXUIElementSetMessagingTimeout(icon.item.element, 0.5)
            let result = AXUIElementPerformAction(icon.item.element, kAXPressAction as CFString)
            // 弹着菜单的 App 顾不上回话，等到超时也算点到了
            if result == .success || result == .cannotComplete { return result == .success }
        }
        if icon.isResting { return true }
        // 右键没有对应的动作，自己画的图标也可能不认上面那个，就真的点一下那个位置，再把鼠标放回去。
        // 菜单栏自己收着时不能这样：那里现在是全屏的那个 App，会点到它身上
        let point = CGPoint(x: icon.frame.midX, y: icon.frame.midY)
        guard !SystemBar.isAway(at: point) else { return true }
        through(true)
        usleep(60_000) // 刚说好让鼠标穿过，要一小会儿才生效
        // 它报的可能是老地方，那里现在站着别人：宁可没反应，也不能点开别人的
        var mine: pid_t = 0
        if let who = owner(of: point), who != getpid(), AXUIElementGetPid(icon.item.element, &mine) == .success, who != mine { through(false); return true }
        click(at: point, right: right)
        through(false)
        return true
    }
    /// 自己发的点击带着这个记号，免得被当成用户点了别处
    private static let mark: Int64 = 0x42617244
    static func isMine(_ event: NSEvent) -> Bool { event.cgEvent?.getIntegerValueField(.eventSourceUserData) == mark }
    static func click(at point: CGPoint, right: Bool = false) {
        let back = CGEvent(source: nil)?.location
        for type in right ? [CGEventType.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: right ? .right : .left)
            event?.setIntegerValueField(.eventSourceUserData, value: mark); event?.post(tap: .cghidEventTap)
            usleep(30_000)
        }
        if let back { CGWarpMouseCursorPosition(back) }
    }
}
