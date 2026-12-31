// 点开了下方那一条里的一个图标以后：真图标在背后被点开，弹出来的面板挪到那一条下面，对着被点的那一格；守着它，直到关掉。
// 弹的是系统菜单，就照着弹一个一样的（RealMenu.swift）。
import AppKit
import ApplicationServices
import Synchronization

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

    /// 挂在菜单栏下面、离图标不远的，才是图标弹出来的面板。App 自己的大窗口不是。
    func hangs(_ f: CGRect) -> Bool {
        (-6...60).contains(f.minY - screen.minY - barHeight) && f.width > 40 && f.height > 40 && f.width < 900 && abs(f.midX - icon.midX) < f.width / 2 + 200
    }
    /// 该放在哪：和图标的左右关系不变，只是改成对着那一格，贴在那一条下面。太高放不下，就贴着菜单栏放。
    func spot(_ f: CGRect) -> CGPoint {
        let x = f.minX + cell.midX - icon.midX
        return CGPoint(x: max(min(x, screen.maxX - f.width - 6), screen.minX + 6), y: fits(f) ? row.maxY + Self.gap : screen.minY + barHeight + 2)
    }
    func fits(_ f: CGRect) -> Bool { row.maxY + Self.gap + f.height <= screen.maxY - 6 }
    /// 那一条和弹出来的东西之间空多少
    static let gap: CGFloat = 5
    /// 点开时要挡住的一块：图标左右各 width 点，从菜单栏底下往下 height 点
    func reach(_ width: CGFloat = 480, _ height: CGFloat = 4000) -> CGRect {
        CGRect(x: icon.midX - width, y: screen.minY + barHeight, width: width * 2, height: height).intersection(screen).integral
    }
}

/// 用户改主意了。界面上设，后台线程看
final class ChangedMind: Sendable {
    private let flag = Atomic(false)
    var isSet: Bool { flag.load(ordering: .relaxed) }
    func set() { flag.store(true, ordering: .relaxed) }
}

/// 点真图标，看它弹出了什么。都在后台线程调用。
enum PanelOpener {
    /// window 是 nil：挪不了，留在它自己弹出来的地方
    struct Panel: Sendable { let id: Int; var natural: CGRect, placed: CGRect; let window: AXItem? }
    enum Result: Sendable, CustomStringConvertible {
        case panel(Panel), menu(BarWindow), window, nothing
        var description: String {
            switch self {
            case .panel(let p): "面板 \(p.placed)\(p.window == nil ? "，挪不了" : "")" // 日志
            case .menu(let w): "临时弹的菜单 \(w.frame)" // 日志
            case .window: "App 自己的窗口" // 日志
            case .nothing: "没有弹出东西" // 日志
            }
        }
    }

    static func open(_ icon: IconPresser.Icon, right: Bool, _ pids: Set<pid_t>, _ layout: Layout, _ mind: ChangedMind) -> Result {
        if mind.isSet { return .nothing }
        let start = awakeTime()
        func list() -> [BarWindow] { BarWindow.onScreen().filter { pids.contains($0.pid) && $0.isVisible } }
        func isFront() -> Bool { NSWorkspace.shared.frontmostApplication.map { pids.contains($0.processIdentifier) } ?? false }
        let before = Set(list().map(\.id)), old = pids.flatMap(windows), wasFront = isFront()
        func fresh() -> [BarWindow] { list().filter { !before.contains($0.id) } }
        Thread { IconPresser.click(icon, right: right) }.start()
        // 改主意的那一下点击，可能让它刚开就自己关了，等不到的。但也不能不等：它要是慢半拍才弹出来，就没人管了
        while awakeTime() - start < (mind.isSet ? 0.6 : 1.5) {
            for w in pids.flatMap(windows) where !old.contains(w) {
                guard let f = BarReader.frame(w.element), layout.hangs(f) else { continue }
                let to = layout.spot(f), moved = move(w, to), placed = moved ? CGRect(origin: to, size: f.size) : f
                func off(_ g: CGRect) -> CGFloat { hypot(g.minX - placed.minX, g.minY - placed.minY) }
                var panel: BarWindow?
                for _ in 0..<40 { // 等屏幕上那个也到位
                    panel = fresh().min { off($0.frame) < off($1.frame) }
                    if let panel, off(panel.frame) < 2 { break }
                    usleep(5000)
                }
                return panel.map { .panel(Panel(id: $0.id, natural: f, placed: placed, window: moved ? w : nil)) } ?? .nothing
            }
            if let c = fresh().first {
                if RealMenu.isMenu(c) { return .menu(c) } // 系统菜单不在 App 的窗口名单里，也挪不了
                if !layout.hangs(c.frame) { return .window }
                if awakeTime() - start > 0.6 { return .panel(Panel(id: c.id, natural: c.frame, placed: c.frame, window: nil)) }
            }
            if !wasFront, awakeTime() - start > 0.5, isFront() { return .window }
            usleep(8000)
        }
        return .nothing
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
    private let engine: FoldEngine, pids: Set<pid_t>
    /// 点开之前就在的窗口
    private var before: Set<Int> = []
    private var icon: IconPresser.Icon?, panel: PanelOpener.Panel?, popup: MenuPopup?
    private let mind = ChangedMind()
    /// 没有幕布，图标是自己放回菜单栏的
    private var isOut = false
    private var isOver: Bool { mind.isSet }
    private weak var stage: Backstage?
    /// 它开着的面板，连旁边再弹出来的小面板
    private(set) var open: [BarWindow] = []

    init(_ id: String, _ engine: FoldEngine) {
        self.id = id; self.engine = engine; pids = Set((engine.processes[id] ?? []).map(\.pid))
    }
    /// 点在它的面板里，不算点了别处
    func contains(_ point: NSPoint) -> Bool { let p = point.flipped; return open.contains { $0.frame.insetBy(dx: -4, dy: -4).contains(p) } }

    /// ratio：点在那一格从左到右的几分之几。一个 App 放了好几个图标时，靠它知道点的是哪个。
    func run(_ stage: Backstage?, right: Bool, ratio: Double, _ row: ShelfPanel) async -> Ending {
        self.stage = stage
        before = Set(await inBackground { BarWindow.onScreen().map(\.id) })
        guard !isOver else { return .done }
        guard let icons = await expose(stage, row), !icons.isEmpty else { return isOver ? .done : .crowded }
        let active = stage?.isActive == true ? stage : nil
        self.stage = active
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
        active?.letThrough(true) // 不认「按一下」的图标要真的点，鼠标得穿过盖着的画面
        let result = await inBackground { PanelOpener.open(icon, right: right, pids, layout, mind) }
        active?.letThrough(false); Trace.add("\(id) 点开了：\(result)")
        switch result {
        case .window: return .done
        case .nothing: return await inBackground { SystemBar.isAway(at: spot) } && !isOver ? .unreachable : .done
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
        if let stage, stage.isActive {
            if let icons = await stage.serve(id) { return icons }
            if !stage.isBlind { return nil }
        }
        // 没有「录屏」权限、或拍不到当前菜单栏：盖不住菜单栏，就直接只放回这一个
        engine.reveal(id); isOut = true; let list = Array(pids), display = row.screen.map { CGDisplayBounds($0.displayID) }
        return await inBackground {
            // 问不出是不是真露着时，它报了图标就试着按
            IconPresser.find(list, within: 1, unseen: display.map { SystemBar.isAway(on: $0) } ?? false) ?? { $0.isEmpty ? nil : $0 }(IconPresser.icons(list))
        }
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
        var panel = first, missing = 0
        let start = awakeTime(); self.panel = first
        while !isOver, missing < 3 {
            // 面板太高、或者挪不了，要占用那一条的地方时，那一条先隐去，不压在它上面
            row.isCovered = panel.placed.intersects(layout.row)
            try? await Task.sleep(for: .milliseconds(awakeTime() - start < 0.8 ? 16 : 100)) // 刚打开时盯紧一点
            let pids = pids, before = before, panelID = panel.id
            open = await inBackground { BarWindow.onScreen().filter { pids.contains($0.pid) && $0.isVisible && !before.contains($0.id) && ($0.layer > 0 || $0.id == panelID) } }
            guard let now = open.first(where: { $0.id == panel.id })?.frame else { missing += 1; continue }
            missing = 0
            guard let window = panel.window else { continue }
            let isBack = hypot(now.minX - panel.natural.minX, now.minY - panel.natural.minY) < 3, isResized = abs(now.width - panel.placed.width) > 1 || abs(now.height - panel.placed.height) > 1
            guard isBack || isResized else { continue }
            panel.natural.size = now.size; panel.placed = CGRect(origin: layout.spot(panel.natural), size: now.size)
            let to = panel.placed.origin
            if hypot(now.minX - to.x, now.minY - to.y) > 1 { _ = await inBackground { PanelOpener.move(window, to) } }
        }
        if !isOver { row.isCovered = false }
        return isOver ? .done : .closed
    }

    /// 没有幕布时是自己放出来的，自己收回去。别人放的不动，所以随时可以叫
    func putBack() { if isOut, engine.mode == .one(id) { engine.fold() }; isOut = false }
    /// 没有幕布、但面板没关（用户钉住了）：交给引擎守着，关掉后马上收回
    func leaveOpen() { engine.baseline.subtract(Set(open.map(\.id))); engine.used = !open.isEmpty }
    /// 用户改主意了：还没点下去的就不点了，已经点下去的等它弹出来就关掉。要当场调用，晚几毫秒就点下去了。
    /// 停下来以后要等 run 返回，才能动图标：图标先没了，弹出来的东西就没人管，会留在屏幕上
    func stop() { mind.set(); popup?.cancel(); stage?.interrupt() }
    /// 关掉它。鼠标点了那一条，多半的面板自己就在关了，等一等，不然又给点开了；还开着才再点一下图标。
    func dismiss(clicked: Bool) async { if await !gone(within: clicked ? 0.45 : 0) { await shut() } }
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
    /// 再点一下图标，把面板关掉
    private func shut() async {
        guard let icon, await !gone(within: 0) else { return }
        _ = await inBackground { AXUIElementSetMessagingTimeout(icon.item.element, 0.5); return AXUIElementPerformAction(icon.item.element, kAXPressAction as CFString) }
        _ = await gone(within: 0.4)
    }
}
