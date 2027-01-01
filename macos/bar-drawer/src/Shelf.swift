// 折栏图标下面弹出的那一条：列出收起来的图标，点哪个就用哪个。
import Combine
import SwiftUI

@MainActor enum Shelf {
    /// 折栏图标在屏幕上的位置，由 Handle 告诉。
    static var anchor: () -> NSRect? = { nil }
    /// 打开或关掉以后通知 Handle 换图案。
    static var changed: () -> Void = {}
    /// 菜单栏上的字现在是不是深色，问折栏自己的图标
    static var darkInk: () -> Bool? = { nil }
    private static var wrongGuesses = 0
    /// 菜单栏太挤时，折栏图标自己先让位（上面盖着画面，看不出来）。
    static var stepAside: (Bool) -> Void = { _ in }
    private static var panel: ShelfPanel?
    private static var stage: Task<Backstage?, Never>?
    /// 正开着的那个图标
    private static var serving: Serving?
    /// 每点一次、每关一次加一。等的时候又点了别的，前面那次就作废
    private static var turn = 0
    /// 排着队的活：一个图标收拾完才轮到下一个，都收拾完了才能收掉。两个抢着换图标的话，先点开的那个没人管，面板会留在屏幕上
    private static var line: Task<Void, Never>?
    private static var closedAt = -1.0
    private static var openID = 0
    static var isOpen: Bool { panel != nil }
    static var justClosed: Bool { awakeTime() - closedAt < 0.4 }

    /// 不等截图，先把深浅配对，那一条一出来就是对的颜色
    static func guessInk() { if !isOpen, wrongGuesses < 2, let dark = darkInk() { LookBook.shared.ink(dark: dark) } }
    /// 截图看到的才算数。连着两次和猜的不一样，就不再猜了，免得每次打开都变一下色
    static func sawInk(dark: Bool) {
        if let guess = darkInk() { wrongGuesses = guess == dark ? 0 : wrongGuesses + 1 }
        LookBook.shared.ink(dark: dark)
    }
    /// 趁空闲先把窗口准备好，再问问没见过的图标有多宽
    static func prepare(_ engine: FoldEngine) {
        ShelfPanel.warmUp()
        let a = engine.settings.arrangement, book = LookBook.shared
        let new = engine.apps.filter { $0.isRunning && (a.fold + a.never).contains($0.id) && book.width(of: $0.id) == nil && engine.canPress($0) }.map { ($0.id, (engine.processes[$0.id] ?? []).map(\.pid)) }
        guard !new.isEmpty else { return }
        Task {
            let found = await inBackground { new.map { ($0.0, IconPresser.icons($0.1).map(\.frame)) } }
            // 它报的宽度两边带着空白，拍下来的图只留四点
            for (id, frames) in found { if let a = frames.first, let b = frames.last { book.expect(id, width: b.maxX - a.minX - 10) } }
        }
    }
    static func open(_ engine: FoldEngine, all: Bool = false, byKey: Bool = false) {
        waiting?.set() // 又打开了，前面等着替他点的那一下不算了
        if panel != nil, stage != nil {
            let mark = turn + 1
            return close { if turn == mark { open(engine, all: all, byKey: byKey) } }
        } // 已经弹着一条：先收干净
        guessInk()
        let model = ShelfModel(engine, all: all, numbers: byKey), new = ShelfPanel.reuse(ShelfView(model: model) { pick($0, engine) }, model: model, stay: { serving == nil ? Double(engine.settings.autoFold) : 0 })
        model.choose = { pick($0, engine) }
        model.chooseRight = { pick($0, engine, right: true) }
        let mine = show(new); Trace.add("打开那一条\(sincePress())")
        // 如果之前误把有图标的 App 记进了 blank，而 AX 能看到它报了图标，立刻恢复显示
        let blankApps = model.apps.filter { LookBook.shared.blank[$0.id] != nil && engine.canPress($0) }.map { ($0.id, (engine.processes[$0.id] ?? []).map(\.pid)) }
        if !blankApps.isEmpty {
            Task {
                let alive = await inBackground { blankApps.filter { !IconPresser.icons($0.1).isEmpty }.map(\.0) }
                if !alive.isEmpty { LookBook.shared.unblank(alive) }
            }
        }
        // 先用上次拍的画出来，再到后台去看现在的样子
        let work = Task { [line] () -> Backstage? in
            await line?.value // 上一条可能还没收完
            guard openID == mine, engine.mode == .folded, let made = await Backstage.open(engine, on: .underMouse, clicked: { clickedAbove(engine, $0, right: $1) }) else { return nil }
            if openID == mine { return made }
            made.close(); return nil
        }
        stage = work
        Task { if let made = await work.value, made.isActive, openID == mine, serving == nil { made.play(model.all) } }
    }
    /// 从按下鼠标到现在过了多久，排查卡不卡用
    private static func sincePress() -> String {
        guard let press = NSApp.currentEvent, [.leftMouseDown, .rightMouseDown].contains(press.type) else { return "" }
        return "，离按下 \(Int((ProcessInfo.processInfo.systemUptime - press.timestamp) * 1000)) 毫秒" // 日志
    }
    /// 只说一句话，三秒后自己消失。
    static func hint(_ text: String, at x: CGFloat? = nil) {
        show(ShelfPanel.reuse(Text(text).font(.callout).padding(.horizontal, 8).padding(.vertical, 5), model: nil, stay: { 3 }), at: x)
    }

    /// 连同点开的面板一起收掉。菜单栏恢复原样以后做 then。force：面板不会自己关（不是因为点了别处），替它关。
    static func close(force: Bool = false, then: @escaping () -> Void = {}) {
        guard let old = panel else { turn += 1; openID += 1; return then() }
        panel = nil; closedAt = awakeTime(); turn += 1; openID += 1; Trace.add("收掉那一条")
        old.dismiss(); changed()
        let work = stage, last = serving; stage = nil; serving = nil; last?.stop()
        line = Task { [line] in
            await line?.value
            let made = await work?.value
            // 气泡靠 AXPress 点开时 App 往往没被激活，点别处不会自己关；等一会还不关就替它关
            if force || last?.isPopover == true { await last?.dismiss(clicked: !force) }
            // 点了别处，面板多半自己就关了。用户钉住的还开着，就让它留在菜单栏上
            // 收着直接按开的，面板不靠菜单栏上的图标，照常收就行
            if let last, last.icon?.isResting != true, await !last.gone(within: 0.6) {
                if let made, made.isActive { made.leave(Set(last.open.map(\.id))) } else { last.leaveOpen() }
                return then()
            }
            if let made, made.isActive { made.close(then: then) } else { last?.putBack(); then() }
        }
    }
    static func pick(_ app: BarApp, _ engine: FoldEngine, right: Bool = false) {
        guard let row = panel, let model = row.model else { return engine.use(app, right: right) }
        // 双击当成一下，不然刚打开就关了
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1, serving?.id == app.id { return }
        guard engine.canPress(app) else { return pickWithoutPermission(app, engine, right) }
        turn += 1
        let mine = turn, last = serving, next = Serving(app.id, engine), ratio = row.ratio(app.id), clicked = [.leftMouseUp, .rightMouseUp].contains(NSApp.currentEvent?.type)
        last?.stop(); serving = next; Trace.add("点了 \(app.name)\(right ? "（右键）" : "")")
        line = Task { [line] in
            await line?.value
            if let last {
                await last.dismiss(clicked: clicked)
                guard mine == turn else { return last.putBack() } // 还没轮到自己就作废了，前一个放出来的要替它收好
                // 点的就是开着的那个：关掉就好，不再打开
                if last.id == app.id, !right {
                    serving = nil; model.opened = nil; row.isCovered = false
                    if let made = await stage?.value, made.isActive, mine == turn { made.play(model.all) } else { last.putBack() }
                    return
                }
            }
            var made = await stage?.value
            if made?.isActive != true, mine == turn, let nudge = await Nudge.wake(row.screen, x: row.frame.midX, row: row.frame.flipped) {
                next.nudge = nudge
                // 刚才菜单栏收着，没拉成幕布。现在露出来了，再拉一次
                if mine == turn {
                    let again = Task { await Backstage.open(engine, on: row.screen, clicked: { clickedAbove(engine, $0, right: $1) }) }
                    stage = again; made = await again.value
                }
            }
            defer { next.nudge?.finish() }
            let active = made?.isActive == true ? made : nil
            // 没有幕布时，前一个是自己放回菜单栏的，先还回去。不然它请别人让的位没人归还，折栏自己也跟着不见
            if active == nil || mine != turn { last?.putBack() }
            guard mine == turn else { return }
            model.opened = app.id; row.isCovered = false
            let ending = await next.run(active, right: right, ratio: ratio, row)
            Trace.add("\(app.name) 完了：\(ending)\(mine == turn ? "" : "，已经换了别的")")
            guard mine == turn else { return }
            model.opened = nil
            /// 内容关了，那一条留着：接着看别的图标。没有幕布时，要把放回菜单栏的那个收回去
            @MainActor func stays() { serving = nil; row.isCovered = false; if let active, active.isActive { active.play(model.all) } else { next.putBack() } }
            switch ending {
            case .another(let id): serving = nil; if active?.isActive != true { next.putBack() }; if let other = model.apps.first(where: { $0.id == id }) { pick(other, engine) }
            case .escaped: stays()
            case .closed where row.frame.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation): stays()
            case .unreachable: close { engine.handBack(app) }
            case .crowded: close(); hint(String(localized: "「\(app.name)」这次没能露出来，再点一次试试"))
            case .changed: close(); hint(String(localized: "「\(app.name)」的菜单刚变了，没有替你点，请再选一次"))
            case .closed, .done: close() // 收尾还要用到 serving，由它来清
            }
        }
    }
    /// 没有权限替用户点：先说清楚怎么允许，一允许就接着打开。用户说过「以后再说」，就把图标放回菜单栏让他自己点。
    private static func pickWithoutPermission(_ app: BarApp, _ engine: FoldEngine, _ right: Bool) {
        if !Windows.askedToPress {
            close(); return Windows.showPressGuide(app.name, allowed: { engine.canPress(app) }) { open(engine); pick(app, engine, right: right) }
        }
        turn += 1
        let mine = turn
        Task {
            let made = await stage?.value, active = made?.isActive == true ? made : nil, spot = await active?.bring(app.id)
            guard mine == turn else { return } // 等的时候又点了别的，或者已经收掉了
            active?.leave([]); stage = nil; openID += 1
            panel?.dismiss(); panel = nil; changed(); engine.use(app, right: right, at: spot)
        }
    }
    /// 正等着替用户补点的那一下。设上就是不用点了：等的时候他又点了别处
    private static var waiting: Flag?
    /// 点了盖在菜单栏上的画面：先收掉。点的是别的图标，等菜单栏恢复了再替用户点下去。
    private static func clickedAbove(_ engine: FoldEngine, _ point: NSPoint, right: Bool) {
        waiting?.set()
        let there = point.flipped, onHandle = (panel?.anchor ?? anchor())?.contains(point) == true, movedOn = Flag()
        waiting = onHandle ? nil : movedOn
        let monitor = onHandle ? nil : NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { if !IconPresser.isMine($0) { movedOn.set() } }
        func again() {
            Task {
                if BarReader.allowed, !movedOn.isSet { Trace.add("替用户点菜单栏 \(await inBackground { IconPresser.clickBar(at: there, right: right, unless: movedOn) })") }
                if let monitor { NSEvent.removeMonitor(monitor) }
            }
        }
        if panel != nil {
            close(then: onHandle ? {} : again)
            // 用户等着点别的图标：收着的一淡完就揭，不再核对画面，免得让他多等
            if !onHandle { Task { try? await Task.sleep(for: .seconds(0.3)); await Backstage.settled(atOnce: true) } }
            return
        }
        // 刚关掉、画面还没揭开，又点了折栏：马上打开，不等揭开
        if onHandle, !right { return open(engine, all: NSEvent.modifierFlags.contains(.option)) }
        Task { await Backstage.settled(atOnce: true); again() }
    }

    /// 正开着、或者正要点开的是不是它
    static func isServing(_ id: String) -> Bool { serving?.id == id }

    @discardableResult private static func show(_ new: ShelfPanel, at x: CGFloat? = nil) -> Int {
        if let old = panel, old !== new { old.dismiss() }
        openID += 1; let mine = openID; panel = new
        new.onKey = { [weak new] in new.map(handle) ?? false }
        new.onLeave = { if openID == mine { close(force: true) } }
        new.onClick = { if openID == mine, serving?.contains(NSEvent.mouseLocation) != true { close() } }
        let top = NSScreen.underMouse?.frame.maxY ?? 0
        new.show(under: x.map { NSRect(x: $0 - 1, y: top - 2, width: 2, height: 2) } ?? anchor()); changed()
        return mine
    }
    /// 数字键直接选，方向键移动，回车打开，Esc 关掉。
    private static func handle(_ panel: ShelfPanel) -> Bool {
        guard let event = NSApp.currentEvent else { return false }
        if event.keyCode == 53 {
            if let id = serving?.id, let app = panel.model?.apps.first(where: { $0.id == id }) { panel.model?.choose(app) } else { close() }
            return true
        }
        guard let model = panel.model, !model.apps.isEmpty else { return false }
        let last = model.apps.count - 1
        switch event.keyCode {
        case 123: model.selected = model.selected.map { max(0, $0 - 1) } ?? last
        case 124, 48: model.selected = model.selected.map { min(last, $0 + 1) } ?? 0
        case 36, 76, 49: if let i = model.selected { model.pick(i) }
        default:
            guard let digit = event.charactersIgnoringModifiers.flatMap(Int.init) else { return false }
            let i = (digit + 9) % 10 // 1 是第一个，0 是第十个
            if i <= last { model.pick(i) }
        }
        return true
    }
}

@MainActor final class ShelfModel: ObservableObject {
    @Published var selected: Int?
    /// 每个图标见过的最大宽度
    @Published var widths: [String: Double] = [:]
    /// 「始终隐藏」的排在前面，中间隔一条线
    var extra: [BarApp] { hidden.filter { !outside.contains($0.id) } }
    var fold: [BarApp] { folded.filter { !outside.contains($0.id) } }
    private let hidden: [BarApp], folded: [BarApp]
    /// 收不走、还在菜单栏上的。这里再画一个，就成了两个
    @Published private(set) var outside: Set<String> = []
    private var watch: AnyCancellable?
    /// 连收不走的也算上，每次打开都重新看一眼
    var all: [String] { (hidden + folded).map(\.id) }
    let numbers: Bool
    var choose: (BarApp) -> Void = { _ in }
    var chooseRight: (BarApp) -> Void = { _ in }
    /// 鼠标指着的，和正开着的
    @Published var hovered: String?
    @Published var opened: String?
    /// 每一格在那一条里的位置，左上角是原点
    var frames: [String: CGRect] = [:]
    var apps: [BarApp] { extra + fold }
    func pick(_ i: Int) { choose(apps[i]) }

    init(_ engine: FoldEngine, all: Bool, numbers: Bool) {
        // 没在运行的没有图标可用，不列
        func row(_ ids: [String]) -> [BarApp] { ids.compactMap { id in engine.apps.first { $0.id == id && $0.isRunning } } }
        hidden = all ? row(engine.settings.arrangement.never) : []; folded = row(engine.settings.arrangement.fold)
        self.numbers = numbers
        // 建好那一条之前就填上最近 5 次见过的最大宽度，一出来就是最终大小，不再二次撑宽
        let book = LookBook.shared
        widths = Dictionary((hidden + folded).compactMap { app in book.room(for: app.id).map { (app.id, $0) } }, uniquingKeysWith: max)
        // 修好了的马上就能列出来
        watch = engine.$outside.combineLatest(engine.$apps) { seen, apps in seen.intersection(apps.filter { $0.health == .stale }.map(\.id)) }.removeDuplicates().sink { [weak self] now in
            for id in now { self?.frames[id] = nil }
            if self?.outside != now { self?.outside = now; self?.selected = nil }
        }
    }

    func cellWidth(_ id: String) -> CGFloat { CGFloat(widths[id] ?? 28) + 8 }
    /// 一行放不下就换行
    func rows(blank: [String: Date]) -> [[Int]] {
        var rows: [[Int]] = [[]], used = 0.0
        for i in apps.indices where blank[apps[i].id] == nil {
            let width = (widths[apps[i].id] ?? 30) + 10
            if used + width > 720, !rows[rows.count - 1].isEmpty { rows.append([]); used = 0 }
            rows[rows.count - 1].append(i); used += width
        }
        return rows
    }
    /// 推算某格在面板里的水平中心（离面板左缘），非变宽不可时用来稳住鼠标底下的那一格
    func predictedMidX(of id: String, blank: [String: Date]) -> CGFloat? {
        let all = rows(blank: blank)
        let rw = all.map { $0.enumerated().reduce(CGFloat(0)) { $0 + ($1.0 > 0 ? 2 : 0) + ($1.1 == extra.count && $1.1 > 0 ? 9 : 0) + cellWidth(apps[$1.1].id) } }
        let widest = rw.max() ?? 0
        for (r, row) in all.enumerated() {
            var x: CGFloat = 6 + (widest - rw[r])
            for (pos, i) in row.enumerated() {
                x += (pos > 0 ? 2 : 0) + (i == extra.count && i > 0 ? 9 : 0)
                let w = cellWidth(apps[i].id)
                if apps[i].id == id { return x + w / 2 }
                x += w
            }
        }
        return nil
    }
}

struct ShelfView: View {
    @ObservedObject var model: ShelfModel
    @ObservedObject var book = LookBook.shared
    let pick: (BarApp) -> Void

    var body: some View {
        Group {
            if model.apps.isEmpty {
                Text("收起来的 App 现在都没在运行").font(.callout).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 6)
            } else if rows == [[]] {
                Text("收起来的 App 现在都没有菜单栏图标").font(.callout).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 6)
            } else {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(rows, id: \.self) { row in HStack(spacing: 2) { ForEach(row, id: \.self, content: cell) } }
                }
            }
        }
        .onAppear { model.choose = pick }
        // 数字一变宽度就跳，只让格子变宽、不变窄
        .onReceive(book.$widths) { known in
            // 数字多一位，宽个几点：格子两边本来就有留白，画得下。整条跟着变宽，看起来就是抖了一下
            for (id, w) in known where w > (model.widths[id] ?? 0) + 6 { model.widths[id] = w }
        }
    }

    private var rows: [[Int]] { model.rows(blank: book.blank) }

    @ViewBuilder private func cell(_ i: Int) -> some View {
        let app = model.apps[i], lit = model.hovered == app.id || model.selected == i, isOpen = model.opened == app.id
        if i == model.extra.count, i > 0 { Divider().frame(height: 22).padding(.horizontal, 3) }
        Button { pick(app) } label: {
            face(app)
                .frame(minWidth: model.cellWidth(app.id), minHeight: 34)
                .background(isOpen ? Color.primary.opacity(0.22) : lit ? Color.primary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topTrailing) {
                    if model.numbers, i < 10 {
                        Text("\((i + 1) % 10)").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 14, height: 14).background(Color.accentColor, in: Circle()).accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { model.hovered = $0 ? app.id : model.hovered == app.id ? nil : model.hovered }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.frames[app.id] = $0 }
        .help(app.name).accessibilityLabel(app.name)
    }
    /// 菜单栏上原来的样子；还没见过的先用 App 图标顶着
    @ViewBuilder private func face(_ app: BarApp) -> some View {
        if let look = book.looks[app.id] { Image(nsImage: look) } else { Image(nsImage: app.icon).resizable().interpolation(.high).frame(width: 22, height: 22) }
    }
}
