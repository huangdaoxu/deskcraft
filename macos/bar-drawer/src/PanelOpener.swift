// 替用户按下真图标，认出弹出来的是什么，把面板挪到那一条下面。
import AppKit
import ApplicationServices

extension NSPoint {
    /// 窗口列表和 AX 以主屏左上角为原点，AppKit 以左下角为原点。来回换都是它
    @MainActor var flipped: CGPoint { CGPoint(x: x, y: (NSScreen.screens.first?.frame.height ?? 0) - y) }
}
extension NSRect {
    @MainActor var flipped: CGRect { CGRect(origin: NSPoint(x: minX, y: maxY).flipped, size: size) }
}

/// 摆放用的几个框，都以主屏左上角为原点。
struct Layout: Sendable {
    /// 真图标、被点的那一格、那一条、屏幕
    var icon: CGRect, cell: CGRect, row: CGRect, screen: CGRect, barHeight: CGFloat
    /// 图标还收着，直接按的。系统把收着的图标停在屏幕顶上两个菜单栏高的地方，跟着它开的面板也在那么高，露不全
    var isResting = false

    /// 挂在菜单栏下面、离图标不远的，才是图标弹出来的面板或气泡。App 自己的大窗口不是。
    func hangs(_ f: CGRect) -> Bool {
        (isResting ? -barHeight * 2 - 24...60 : -16...60).contains(f.minY - screen.minY - barHeight) && f.width > 40 && f.height > 40 && f.width < 900 && abs(f.midX - icon.midX) < f.width / 2 + 200
    }
    /// 顶上露不全
    func isCut(_ f: CGRect) -> Bool { isResting && f.minY - screen.minY - barHeight < -16 }
    /// 该放在哪：和图标的左右关系不变，只是改成对着那一格，贴在那一条下面。
    /// 气泡挪走后小三角会歪着指原图标，能藏进那一条下面时就把顶上 13 点藏进去；放不下或那一条盖不住小三角时退回原来的放法。
    func spot(_ f: CGRect, popover: Bool = false) -> CGPoint {
        let x = max(min(f.minX + cell.midX - icon.midX, screen.maxX - f.width - 6), screen.minX + 6)
        let y = popover && canTuck(f, at: x) ? row.maxY - Self.popoverInset
            : fits(f) ? row.maxY + Self.gap : screen.minY + barHeight + 2
        return CGPoint(x: x, y: y)
    }
    func fits(_ f: CGRect) -> Bool { row.maxY + Self.gap + f.height <= screen.maxY - 6 }
    /// 气泡四周各有 13 点空白（含顶上小三角）；放得下、且那一条正好盖住歪掉的小三角时才藏进去。
    func canTuck(_ f: CGRect, at x: CGFloat) -> Bool {
        let top = row.maxY - Self.popoverInset
        guard top >= screen.minY + barHeight, top + f.height - Self.popoverInset <= screen.maxY - 6 else { return false }
        guard row.height >= Self.popoverInset, f.width >= 40 else { return false }
        let arrowX = min(max(icon.midX, x + 20), x + f.width - 20)
        return arrowX >= row.minX + 20 && arrowX <= row.maxX - 20
    }
    /// 那一条和弹出来的东西之间空多少
    static let gap: CGFloat = 5
    /// 气泡窗口四周的外边距（顶上含小三角），藏进那一条下面后气泡身子正好紧贴那一条下边
    static let popoverInset: CGFloat = 13
    /// 点开时要挡住的一块：图标左右各 width 点，从菜单栏底下往下 height 点
    func reach(_ width: CGFloat = 480, _ height: CGFloat = 4000) -> CGRect {
        CGRect(x: icon.midX - width, y: screen.minY + barHeight, width: width * 2, height: height).intersection(screen).integral
    }
}

/// 点真图标，看它弹出了什么。都在后台线程调用。
enum PanelOpener {
    /// window 是 nil：挪不了，留在它自己弹出来的地方
    struct Panel: Sendable {
        let id: Int; var natural: CGRect, placed: CGRect; let window: AXItem?
        var isPopover = false, isTucked = false
        /// 去掉气泡窗口四周 13 点空白和小三角后，身子真正占的区域（用来判断要不要隐去那一条）
        var body: CGRect {
            guard isTucked else { return placed }
            let m = Layout.popoverInset
            return CGRect(x: placed.minX + m, y: placed.minY + m + 0.5, width: max(0, placed.width - m * 2), height: max(0, placed.height - m * 2 - 0.5))
        }
    }
    enum Result: Sendable, CustomStringConvertible {
        case panel(Panel), menu(BarWindow), window, nothing
        var description: String {
            switch self {
            case .panel(let p): "\(p.isPopover ? "气泡" : "面板") \(p.placed)\(p.window == nil ? "，挪不了" : "")" // 日志
            case .menu(let w): "临时弹的菜单 \(w.frame)" // 日志
            case .window: "App 自己的窗口" // 日志
            case .nothing: "没有弹出东西" // 日志
            }
        }
    }

    /// 屏幕上冒出来的一个窗口是什么。window、popover：带着能挪它的把手；none：App 说都不是；busy：它还没回话
    enum Kind: Equatable, Sendable { case window(AXItem), popover(AXItem), menu, none, busy }
    static func kind(of w: BarWindow) -> Kind {
        func isSame(_ f: CGRect) -> Bool { abs(f.minX - w.frame.minX) < 2 && abs(f.minY - w.frame.minY) < 2 && abs(f.width - w.frame.width) < 2 && abs(f.height - w.frame.height) < 2 }
        if let own = windows(w.pid).first(where: { BarReader.frame($0.element).map(isSame) ?? false }) { return .window(own) }
        let there = kind(at: CGPoint(x: w.frame.midX, y: w.frame.midY), w.pid)
        // 用户点过墙纸，窗口都被系统推开时，气泡画在屏幕边上，App 却以为在原处，按画出来的位置去问就什么都没有。
        // 这时顺着图标找：气泡和图标并排挂着。认不出来的话，那一条先收了，气泡没人管
        if there == .none, w.layer > 0, let pop = popover(of: w.pid, like: w.frame.size) { return .popover(pop) }
        return there
    }
    private static func popover(of pid: pid_t, like size: CGSize) -> AXItem? {
        BarReader.elements(pid).first { BarReader.role($0) == kAXPopoverRole && BarReader.frame($0).map { abs($0.width - size.width) < 3 && abs($0.height - size.height) < 3 } == true }.map { AXItem(element: $0) }
    }
    /// 没回话，还是明确说没有
    static func kind(_ error: AXError) -> Kind { [.cannotComplete, .noValue, .failure, .invalidUIElement].contains(error) ? .busy : .none }
    /// 冒出来的这个怎么办。nil：还说不准，再看一眼。waited：它冒出来多久了
    enum Verdict: Equatable { case menu, plain, move(AXItem, isPopover: Bool), stay }
    static func verdict(_ kind: Kind, isHigh: Bool, hangs: Bool, waited: Double) -> Verdict? {
        switch kind {
        case .menu: return .menu
        case .popover(let grip): return .move(grip, isPopover: true)
        case .window(let grip): return hangs ? .move(grip, isPopover: false) : .plain
        // 层级和菜单一样高的，也可能是 App 自己画的面板，只是刚冒出来、还没登记到窗口名单里。不能只看层级就当它是菜单
        case .none, .busy:
            if !isHigh, !hangs { return .plain }
            guard waited > (kind == .busy ? 0.8 : 0.35) else { return nil }
            return isHigh ? .menu : .stay
        }
    }

    /// 点了以后最多等多久。用户改了主意，那一下点击可能让它刚开就自己关了，等不到的，但也不能不等：慢半拍弹出来就没人管了。
    /// 它连话都没回，就是还在忙着弹（头一次弹气泡要一秒多），一定要等到，再替它关
    static func patience(answered: Bool, changedMind: Bool) -> Double { !answered ? 2.5 : changedMind ? 0.6 : 1.5 }
    /// 到了上面那个点，用户还等着，就再等到这么久：慢的电脑上，App 头一次弹气泡要两秒多，这时收掉那一条，它就孤零零留在原位了
    static let longest = 4.0

    static func open(_ icon: IconPresser.Icon, right: Bool, _ pids: Set<pid_t>, _ layout: Layout, _ mind: Flag, through: @escaping @Sendable (Bool) -> Void, isSlow: @escaping @Sendable () -> Void = {}) -> Result {
        if mind.isSet { return .nothing }
        let start = awakeTime()
        func list() -> [BarWindow] { BarWindow.onScreen().filter { pids.contains($0.pid) && $0.isVisible } }
        func isFront() -> Bool { NSWorkspace.shared.frontmostApplication.map { pids.contains($0.processIdentifier) } ?? false }
        let before = Set(list().map(\.id)), old = pids.flatMap(windows), wasFront = isFront()
        func fresh() -> [BarWindow] { list().filter { !before.contains($0.id) } }
        func place(_ w: AXItem, natural f: CGRect, isPopover: Bool) -> Result {
            let to = layout.spot(f, popover: isPopover), moved = move(w, to), placed = moved ? CGRect(origin: to, size: f.size) : f
            let tucked = moved && isPopover && layout.canTuck(f, at: to.x)
            func off(_ g: CGRect) -> CGFloat { hypot(g.minX - placed.minX, g.minY - placed.minY) }
            var panel: BarWindow?
            for _ in 0..<40 { // 等屏幕上那个也到位
                panel = fresh().min { off($0.frame) < off($1.frame) }
                if let panel, off(panel.frame) < 2 { break }
                usleep(5000)
            }
            return panel.map { .panel(Panel(id: $0.id, natural: f, placed: placed, window: moved ? w : nil, isPopover: isPopover, isTucked: tucked)) } ?? .nothing
        }
        let answered = Flag()
        Thread { if IconPresser.click(icon, right: right, through: through) { answered.set() } }.start()
        var seen: BarWindow?, seenAt = 0.0, didTell = false
        while true {
            let spent = awakeTime() - start
            if spent >= patience(answered: answered.isSet, changedMind: mind.isSet) {
                // 收着直接按的不多等，放出来再按更靠得住
                guard seen == nil, !mind.isSet, !icon.isResting, spent < longest else { break }
                if !didTell { didTell = true; isSlow() }
            }
            for w in pids.flatMap(windows) where !old.contains(w) {
                guard let f = BarReader.frame(w.element), layout.hangs(f) else { continue }
                return place(w, natural: f, isPopover: false)
            }
            if let c = fresh().first {
                if seen == nil { seenAt = awakeTime() }
                seen = c
                switch verdict(kind(of: c), isHigh: RealMenu.isMenu(c), hangs: layout.hangs(c.frame), waited: awakeTime() - seenAt) {
                case .menu: return .menu(c)
                case .plain: return .window
                case .move(let grip, let isPopover): return place(grip, natural: BarReader.frame(grip.element) ?? c.frame, isPopover: isPopover)
                case .stay: return .panel(Panel(id: c.id, natural: c.frame, placed: c.frame, window: nil))
                case nil: break
                }
            }
            // 切到了前台，却没有东西挂在图标下面：开的是普通窗口
            if seen == nil, !wasFront, awakeTime() - start > 0.5, isFront() { return .window }
            usleep(8000)
        }
        guard let seen else { return .nothing }
        return RealMenu.isMenu(seen) ? .menu(seen) : .panel(Panel(id: seen.id, natural: seen.frame, placed: seen.frame, window: nil))
    }
    /// 沿父元素链往上，找到 wanted 里的哪一种就停，最多查 12 层。
    static func climb<T>(_ start: T, to wanted: [String], role: (T) -> String?, parent: (T) -> T?) -> (T, String)? {
        var cur = start
        for _ in 0..<12 {
            if let role = role(cur), wanted.contains(role) { return (cur, role) }
            guard let up = parent(cur) else { return nil }
            cur = up
        }
        return nil
    }
    /// 气泡和菜单都不在 App 的窗口名单里，只能按位置问：这一点上是什么
    private static func kind(at point: CGPoint, _ pid: pid_t) -> Kind {
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.2)
        var hit: AXUIElement?
        let error = AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit)
        guard error == .success, let hit else { return kind(error) }
        var busy = false
        func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
            AXUIElementSetMessagingTimeout(e, 0.2)
            var v: CFTypeRef?
            let r = AXUIElementCopyAttributeValue(e, name as CFString, &v)
            if r == .cannotComplete || r == .invalidUIElement { busy = true }
            return r == .success ? v : nil
        }
        guard let firstRole = attr(hit, kAXRoleAttribute) as? String else { return busy ? .busy : .none }
        // 冷启动时窗口刚建好还没挂进 AX 树，会先落到 App 自己头上，当成还没回话
        if firstRole == kAXApplicationRole { return .busy }
        let found = climb(hit, to: [kAXPopoverRole, kAXMenuRole], role: { attr($0, kAXRoleAttribute) as? String }, parent: {
            guard let up = attr($0, kAXParentAttribute), CFGetTypeID(up) == AXUIElementGetTypeID() else { return nil }
            return (up as! AXUIElement)
        })
        guard let (element, role) = found else { return busy ? .busy : .none }
        return role == kAXMenuRole ? .menu : .popover(AXItem(element: element))
    }
    private static func windows(_ pid: pid_t) -> [AXItem] {
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.2)
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &result) == .success ? (result as? [AXUIElement] ?? []).map(AXItem.init) : []
    }
    @discardableResult static func move(_ window: AXItem, _ to: CGPoint) -> Bool {
        var p = to
        return AXValueCreate(.cgPoint, &p).map { AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, $0) == .success } ?? false
    }
}
