// 点开了下方那一条里的一个图标以后：真图标在背后被点开，弹出来的面板挪到那一条下面（PanelOpener.swift），对着被点的那一格；守着它，直到关掉。
// 弹的是系统菜单，就照着弹一个一样的（RealMenu.swift）。
import AppKit
import ApplicationServices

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
    private(set) var icon: IconPresser.Icon?, panel: PanelOpener.Panel?, popup: MenuPopup?
    let mind = Flag()
    private let mover = PanelWatch() // 它的窗口一动就知道
    var nudge: Nudge? // 替用户碰过屏幕顶边，点开后放回鼠标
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
        if !right, let icons = await resting(stage) {
            stage?.hold()
            if let ending = await open(icons, stage, right: false, ratio, row) { return ending }
            Self.deaf.insert(id); Trace.add("\(id) 直接按不行，放出来再按") // 日志
        }
        guard !isOver, let icons = await expose(stage, row), !icons.isEmpty else { return isOver ? .done : .crowded }
        return await open(icons, stage, right: right, ratio, row) ?? .done
    }
    /// 按下去，把弹出来的放到那一条下面，守到它关掉。nil：直接按一个收着的，什么都没弹出来
    private func open(_ icons: [IconPresser.Icon], _ stage: Backstage?, right: Bool, _ ratio: Double, _ row: ShelfPanel) async -> Ending? {
        let active = stage?.isActive == true ? stage : nil; self.stage = active
        pids.formUnion((engine.processes[id] ?? []).map(\.pid)); mover.follow(pids) // 它可能刚重启过
        let icon = IconPresser.choose(icons, ratio), pids = pids, mind = mind; self.icon = icon
        guard !isOver, var layout = row.layout(id, icon.frame) else { return .done }
        layout.isResting = icon.isResting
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
        let result = await inBackground { [layout] in PanelOpener.open(icon, right: right, pids, layout, mind, through: through) { DispatchQueue.main.async { cover?.drop() } } } // 等久了先撤掉挡着的截图，别让用户对着不动的画面
        nudge?.finish(); Trace.add("\(id) 点开了：\(result)")
        switch result {
        case .window: return .done
        case .nothing:
            if isOver { sweep(icon) } else if icon.isResting { cover?.drop(); return nil }
            return await inBackground { SystemBar.isAway(at: spot) } && !isOver ? .unreachable : .done
        case .menu(let window):
            // 点了才临时弹的菜单：照样在遮挡后面读完、关掉，照着弹
            real.isBrief = true
            if let active, cover != nil, let open = await inBackground({ [real] in real.read(window) }), let entries = await real.look(active, id, open) {
                cover?.drop(); return isOver ? .done : await menu(real, entries, isRead: true, active, layout, row)
            }
            if !isOver, layout.isCut(window.frame), await drawBack(window, real) { return isOver ? .done : nil }
            cover?.drop(); return await watch(PanelOpener.Panel(id: window.id, natural: window.frame, placed: window.frame, window: nil), layout, row)
        case .panel(let panel):
            self.panel = panel
            if isOver { await shut(); return .done } // 等它弹出来的工夫，用户已经点了别处
            if panel.window == nil, layout.isCut(panel.placed), await drawBack(nil, real) { return isOver ? .done : nil }
            try? await Task.sleep(for: .milliseconds(20)) // 新位置画出来要一两帧
            cover?.drop(); return await watch(panel, layout, row)
        }
    }
    private func expose(_ stage: Backstage?, _ row: ShelfPanel) async -> [IconPresser.Icon]? {
        if let stage, stage.isActive {
            if let icons = await stage.serve(id), !icons.isEmpty { return icons }
            guard !isOver else { return nil }
            // 幕布好好的，画面上却没认出它来：不看画面，按它自己报的位置点
            if stage.isActive, !stage.wentUnseen, let icons = await stage.exposeUnseen(id), !icons.isEmpty { return icons }
            guard !isOver else { return nil }
            // 再放一次也在幕布后面做。认不出图标不意味着幕布坏了。
            if stage.isActive {
                guard await stage.vacate(stage.turn), !isOver else { return nil }
                let icons = await stage.exposeUnseen(id)
                guard !isOver, icons == nil, stage.cannotCoverArrow else { return icons }
                stage.close()
            }
            if stage.didSpill || stage.cannotCoverArrow { await Backstage.settled() }
            guard !isOver else { return nil }
            if stage.cannotCoverArrow { return await exposeBare(on: row.screen?.displayID, isTight: true) }
        }
        return await exposeBare(on: row.screen?.displayID) // 没有「录屏」权限、或拍不到当前菜单栏：盖不住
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
        let copy = MenuPopup(entries, pictures: MenuBook.pictures(id)); popup = copy; nudge?.finish()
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
        /// 问 App 它现在在哪，不对就再放一次。不能照屏幕上看到的来：气泡弹出来时，看到的大小一直在变
        func tidy(_ window: AXItem) async {
            guard let now = await inBackground({ AXUIElementSetMessagingTimeout(window.element, 0.3); return BarReader.frame(window.element) }) else { return } // 它忙着不回话，就下一轮再问
            // 图标挪了几点，它摆回去的地方也跟着差几点：高低一样、左右不远，就是 App 摆的，不是用户拖的
            let isBack = abs(now.minY - panel.natural.minY) < 3 && abs(now.minX - panel.natural.minX) < 60 && abs(now.minY - panel.placed.minY) > 3
            guard isBack || abs(now.width - panel.placed.width) > 1 || abs(now.height - panel.placed.height) > 1 else { return }
            panel.natural.size = now.size
            let to = layout.spot(panel.natural, popover: panel.isPopover)
            panel.placed = CGRect(origin: to, size: now.size)
            panel.isTucked = panel.isPopover && layout.canTuck(panel.natural, at: to.x)
            if hypot(now.minX - to.x, now.minY - to.y) > 1 { _ = await inBackground { PanelOpener.move(window, to) } }
        }
        while !isOver, missing < 3 {
            // 面板太高、或者挪不了，要占用那一条的地方时，那一条先隐去，不压在它上面
            row.isCovered = panel.body.intersects(layout.row)
            // 刚打开时盯紧一点。系统一说它动了，就马上问它。这时去看屏幕还太早，看到的是挪之前的位置，要白等一轮，它就在错的地方多停 0.1 秒
            if await mover.wait(awakeTime() - start < 0.8 ? 16 : 100), let window = panel.window { await tidy(window) }
            let pids = pids, before = before, panelID = panel.id
            open = await inBackground { BarWindow.onScreen().filter { pids.contains($0.pid) && $0.isVisible && !before.contains($0.id) && ($0.layer > 0 || $0.id == panelID) } }
            guard let item = open.first(where: { $0.id == panel.id }) else { missing += 1; continue }
            let now = item.frame, old = panel.placed; missing = 0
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
            // 动了没通知的，在这里补上
            if let window = panel.window, max(abs(now.minX - old.minX), abs(now.minY - old.minY), abs(now.width - old.width), abs(now.height - old.height)) > 1 { await tidy(window) }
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
}
