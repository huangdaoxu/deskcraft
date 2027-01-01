// 点开了下方那一条里的一个图标以后：真图标在背后被点开，弹出来的面板挪到那一条下面，对着被点的那一格；守着它，直到关掉。
// 弹的是系统菜单，就照着弹一个一样的（RealMenu.swift）。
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

    /// 挂在菜单栏下面、离图标不远的，才是图标弹出来的面板或气泡。App 自己的大窗口不是。
    func hangs(_ f: CGRect) -> Bool {
        (-16...60).contains(f.minY - screen.minY - barHeight) && f.width > 40 && f.height > 40 && f.width < 900 && abs(f.midX - icon.midX) < f.width / 2 + 200
    }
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
        return kind(at: CGPoint(x: w.frame.midX, y: w.frame.midY), w.pid)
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

    static func open(_ icon: IconPresser.Icon, right: Bool, _ pids: Set<pid_t>, _ layout: Layout, _ mind: Flag, through: @escaping @Sendable (Bool) -> Void) -> Result {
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
        var seen: BarWindow?, seenAt = 0.0
        while awakeTime() - start < patience(answered: answered.isSet, changedMind: mind.isSet) {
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

@MainActor final class Serving {
    enum Ending: Equatable {
        /// 面板关了
        case closed
        /// 用户按键盘关的，那一条留着
        case escaped
        /// 没什么要守着的：选了菜单里的一项、开的是普通窗口、什么都没弹出来，或者点了别处
        case done
        /// 别人都让了位，它还是没露出来
        case crowded
        /// 菜单栏自己收着（全屏），又只能真的点一下才打得开
        case unreachable
        /// 选好以后菜单又变了，找不到选的那一项，没有按
        case changed
        /// 菜单开着时点了那一条里的另一个
        case another(String)
    }
    let id: String
    let engine: FoldEngine
    private(set) var pids: Set<pid_t>
    /// 每个 App 的图标替用户点过几次。晚来的气泡归最后一次管
    private static var presses: [String: Int] = [:]
    /// 点开之前就在的窗口
    private var before: Set<Int> = []
    private var icon: IconPresser.Icon?, panel: PanelOpener.Panel?, popup: MenuPopup?
    let mind = Flag()
    private let mover = PanelWatch() // 它的窗口一动就知道
    /// 挡着面板露面的那张截图。用户一改主意就撤，不能等 App 回话：它卡住的话要等两秒多
    private weak var cover: Cover?
    /// 没有幕布，图标是自己放回菜单栏的
    var isOut = false
    /// 没有幕布、又放不下，只好请别人都让了位。收的时候要请回来
    var madeRoom = false
    /// 在这块屏幕上替用户翻开过「«」
    var opened: CGDirectDisplayID?
    var isOver: Bool { mind.isSet }
    private weak var stage: Backstage?
    /// 它开着的面板，连旁边再弹出来的小面板
    private(set) var open: [BarWindow] = []
    /// 正开着的是不是 NSPopover 气泡
    var isPopover: Bool { panel?.isPopover == true }

    init(_ id: String, _ engine: FoldEngine) {
        self.id = id; self.engine = engine; pids = Set((engine.processes[id] ?? []).map(\.pid))
    }
    /// 点在它的面板里，不算点了别处
    func contains(_ point: NSPoint) -> Bool { let p = point.flipped; return open.contains { $0.frame.insetBy(dx: -4, dy: -4).contains(p) } }

    /// ratio：点在那一格从左到右的几分之几。一个 App 放了好几个图标时，靠它知道点的是哪个。
    func run(_ stage: Backstage?, right: Bool, ratio: Double, _ row: ShelfPanel) async -> Ending {
        self.stage = stage
        mover.follow(pids); defer { mover.stop() }
        before = Set(await inBackground { BarWindow.onScreen().map(\.id) })
        guard !isOver else { return .done }
        guard let icons = await expose(stage, row), !icons.isEmpty else { return isOver ? .done : .crowded }
        let active = stage?.isActive == true ? stage : nil
        self.stage = active
        pids.formUnion((engine.processes[id] ?? []).map(\.pid)); mover.follow(pids) // 它可能刚重启过
        let icon = IconPresser.choose(icons, ratio), pids = pids, mind = mind; self.icon = icon
        guard !isOver, let layout = row.layout(id, icon.frame) else { return .done }
        var real = RealMenu(icon: icon, right: right, pids: pids)
        if let entries = await inBackground({ [real] in real.attached.flatMap { MenuEntry.list($0) } }) { return isOver ? .done : await menu(real, entries, isRead: false, active, layout, row) }
        guard !isOver else { return .done }
        let spot = CGPoint(x: icon.frame.midX, y: icon.frame.midY)
        if right, await inBackground({ SystemBar.isAway(at: spot) }) { return isOver ? .done : .unreachable }
        // 面板会先在真图标底下露面，挪好之前先挡住
        let cover = await active?.cover(layout.reach()); defer { cover?.drop() }
        guard !isOver else { return .done } // 截图的工夫，用户可能已经点了别处
        self.cover = cover
        let through = Backstage.through(active)
        Self.presses[id, default: 0] += 1
        let result = await inBackground { PanelOpener.open(icon, right: right, pids, layout, mind, through: through) }
        Trace.add("\(id) 点开了：\(result)")
        switch result {
        case .window: return .done
        case .nothing:
            if isOver { sweep(icon) }
            return await inBackground { SystemBar.isAway(at: spot) } && !isOver ? .unreachable : .done
        case .menu(let window):
            // 点了才临时弹的菜单：照样在遮挡后面读完、关掉，照着弹
            real.isBrief = true
            if let active, cover != nil, let open = await inBackground({ [real] in real.read(window) }), let entries = await real.look(active, id, open) {
                cover?.drop(); return isOver ? .done : await menu(real, entries, isRead: true, active, layout, row)
            }
            cover?.drop(); return await watch(PanelOpener.Panel(id: window.id, natural: window.frame, placed: window.frame, window: nil), layout, row)
        case .panel(let panel):
            self.panel = panel
            if isOver { await shut(); return .done } // 等它弹出来的工夫，用户已经点了别处
            try? await Task.sleep(for: .milliseconds(20)) // 新位置画出来要一两帧
            cover?.drop(); return await watch(panel, layout, row)
        }
    }
    private func expose(_ stage: Backstage?, _ row: ShelfPanel) async -> [IconPresser.Icon]? {
        var isTight = false
        if let stage, stage.isActive {
            if let icons = await stage.serve(id), !icons.isEmpty { return icons }
            guard !isOver else { return nil }
            // 幕布好好的，画面上却没认出它来：不看画面，按它自己报的位置点
            if stage.isActive, !stage.wentUnseen, let icons = await stage.exposeUnseen(id), !icons.isEmpty { return icons }
            guard !isOver else { return nil }
            // 还是不行，揭开幕布，直接放回菜单栏再找。看得见变化，总比点了没反应好
            if stage.isActive { Trace.add("\(id) 在幕布后面没找到，揭开直接找"); stage.close(immediately: true) } // 日志
            isTight = !stage.isBlind // 让了位都没露出来，就别再试不让位的了
        }
        return await exposeBare(on: row.screen?.displayID, isTight: isTight) // 没有「录屏」权限、或拍不到当前菜单栏：盖不住
    }

    /// 照着弹一个菜单。isRead：刚在遮挡后面看过了，小图标是最新的。
    private func menu(_ real: RealMenu, _ first: [MenuEntry], isRead: Bool, _ stage: Backstage?, _ layout: Layout, _ row: ShelfPanel) async -> Ending {
        var entries = first
        let size = MenuPopup(first).build().size, area = layout.reach(size.width + 130, size.height + 130)
        if !isRead, let stage, MenuBook.isNew(id, first), let cover = await stage.cover(area) {
            if !isOver, let fresh = await real.look(stage, id) { entries = fresh }
            cover.drop()
        }
        guard !isOver, let cell = row.rect(of: id) else { return .done }
        let copy = MenuPopup(entries, pictures: MenuBook.pictures(id)); popup = copy
        let end = await copy.pop(at: NSPoint(x: cell.minX, y: row.frame.minY - Layout.gap)); popup = nil
        if end.entry != nil { row.isCovered = true; return await real.press(end.path, stage, area) ? .done : .changed }
        if end.byKey { return .escaped }
        guard let other = row.app(at: end.mouse) else { return row.frame.contains(end.mouse) ? .closed : .done }
        return other == id ? .closed : .another(other)
    }

    /// 守着面板：App 自己又把它摆回去了，或者变了大小，就再放一次。用户自己拖走的不管。
    private func watch(_ first: PanelOpener.Panel, _ layout: Layout, _ row: ShelfPanel) async -> Ending {
        var panel = first, missing = 0, isStuck = first.window == nil
        let start = awakeTime(); self.panel = first
        while !isOver, missing < 3 {
            // 面板太高、或者挪不了，要占用那一条的地方时，那一条先隐去，不压在它上面
            row.isCovered = panel.body.intersects(layout.row)
            await mover.wait(awakeTime() - start < 0.8 ? 16 : 100) // 刚打开时盯紧一点。它一动就马上看
            let pids = pids, before = before, panelID = panel.id
            open = await inBackground { BarWindow.onScreen().filter { pids.contains($0.pid) && $0.isVisible && !before.contains($0.id) && ($0.layer > 0 || $0.id == panelID) } }
            guard let item = open.first(where: { $0.id == panel.id }) else { missing += 1; continue }
            let now = item.frame; missing = 0
            // 打开时它太忙，没找到把手：头一秒里接着找，找到就补挪到位
            if isStuck, awakeTime() - start < 1 {
                let kind = await inBackground { PanelOpener.kind(of: item) }
                guard case .move(let grip, let isPopover)? = PanelOpener.verdict(kind, isHigh: false, hangs: layout.hangs(now), waited: 0) else { isStuck = kind == .busy; continue }
                isStuck = false
                let to = layout.spot(now, popover: isPopover)
                if await inBackground({ PanelOpener.move(grip, to) }) {
                    panel = PanelOpener.Panel(id: panel.id, natural: now, placed: CGRect(origin: to, size: now.size), window: grip, isPopover: isPopover, isTucked: isPopover && layout.canTuck(now, at: to.x))
                    self.panel = panel; Trace.add("\(id) 补挪了 \(panel.placed)")
                }
                continue
            }
            guard let window = panel.window else { continue }
            // 图标挪了几点，它摆回去的地方也跟着差几点：高低一样、左右不远，就是 App 摆的，不是用户拖的
            let isBack = abs(now.minY - panel.natural.minY) < 3 && abs(now.minX - panel.natural.minX) < 60 && abs(now.minY - panel.placed.minY) > 3, isResized = abs(now.width - panel.placed.width) > 1 || abs(now.height - panel.placed.height) > 1
            guard isBack || isResized else { continue }
            panel.natural.size = now.size
            let to = layout.spot(panel.natural, popover: panel.isPopover)
            panel.placed = CGRect(origin: to, size: now.size)
            panel.isTucked = panel.isPopover && layout.canTuck(panel.natural, at: to.x)
            if hypot(now.minX - to.x, now.minY - to.y) > 1 { _ = await inBackground { PanelOpener.move(window, to) } }
        }
        if !isOver { row.isCovered = false }
        return isOver ? .done : .closed
    }

    /// 用户改主意了：还没点下去的就不点了，已经点下去的等它弹出来就关掉。要当场调用，晚几毫秒就点下去了。
    /// 停下来以后要等 run 返回，才能动图标：图标先没了，弹出来的东西就没人管，会留在屏幕上
    func stop() { mind.set(); popup?.cancel(); stage?.interrupt(); cover?.drop() }
    /// 关掉前等多久让它自己关：气泡要么立刻自己关、要么不会自关，只等 0.15 秒；普通面板等 0.45 秒。
    static func dismissWait(clicked: Bool, isPopover: Bool) -> Double { clicked ? (isPopover ? 0.15 : 0.45) : 0 }
    /// 关掉它。鼠标点了别处或那一条，多半的面板自己就在关了，等一等免得又点开；还开着才再点一下图标。
    func dismiss(clicked: Bool) async {
        if await gone(within: Self.dismissWait(clicked: clicked, isPopover: isPopover)) { return }
        // 正在变淡，就是它自己在关，这时再按一下可能又弹出来
        let id = panel?.id, isFading = await inBackground { BarWindow.onScreen().contains { $0.id == id && $0.alpha < 0.98 } }
        if isFading, await gone(within: 0.4) { return }
        await shut()
    }
    /// 它的面板在 seconds 秒内关没关
    func gone(within seconds: Double) async -> Bool {
        guard let panelID = panel?.id else { return true }
        let end = awakeTime() + seconds
        repeat {
            if await inBackground({ !BarWindow.onScreen().contains { $0.id == panelID } }) { return true }
            try? await Task.sleep(for: .milliseconds(30))
        } while awakeTime() < end
        return false
    }
    /// 点下去了，东西还没弹出来，用户就去点别的了。不让他等，但要在后面守几秒：App 可能答应得很快、弹得很慢，弹出来没人管就一直留在屏幕上
    private func sweep(_ icon: IconPresser.Icon) {
        let id = id, pids = pids, before = before, mine = Self.presses[id], end = awakeTime() + 4
        Task {
            func late() async -> Int? { await inBackground { BarWindow.onScreen().first { pids.contains($0.pid) && $0.layer > 0 && $0.alpha > 0.98 && $0.height > 40 && !before.contains($0.id) }?.id } }
            while awakeTime() < end, Self.presses[id] == mine { // 后来又替用户点过它，就归那一次管
                try? await Task.sleep(for: .milliseconds(60))
                guard !Shelf.isServing(id), let window = await late() else { continue }
                try? await Task.sleep(for: .milliseconds(250)) // 有的会自己关，这时再按反而又弹出来
                guard !Shelf.isServing(id), Self.presses[id] == mine, await late() == window else { continue }
                Trace.add("\(id) 慢半拍才弹出来，替用户关掉")
                _ = await inBackground { AXUIElementSetMessagingTimeout(icon.item.element, 0.5); return AXUIElementPerformAction(icon.item.element, kAXPressAction as CFString) }
                return
            }
        }
    }
    /// 再点一下图标，把面板关掉
    private func shut() async {
        guard let icon, await !gone(within: 0) else { return }
        _ = await inBackground { AXUIElementSetMessagingTimeout(icon.item.element, 0.5); return AXUIElementPerformAction(icon.item.element, kAXPressAction as CFString) }
        _ = await gone(within: 0.4)
    }
}
