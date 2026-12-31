// 折栏图标下面弹出的那一条：列出收起来的图标，点哪个就用哪个。
import Combine
import SwiftUI

@MainActor enum Shelf {
    /// 折栏图标在屏幕上的位置，由 Handle 告诉。
    static var anchor: () -> NSRect? = { nil }
    /// 打开或关掉以后通知 Handle 换图案。
    static var changed: () -> Void = {}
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
    static var isOpen: Bool { panel != nil }
    static var justClosed: Bool { awakeTime() - closedAt < 0.4 }

    static func open(_ engine: FoldEngine, all: Bool = false, byKey: Bool = false) {
        if panel != nil, stage != nil { return close { open(engine, all: all, byKey: byKey) } } // 已经弹着一条：先收干净
        let model = ShelfModel(engine, all: all, numbers: byKey), new = ShelfPanel(ShelfView(model: model) { pick($0, engine) }, model: model, stay: { serving == nil ? Double(engine.settings.autoFold) : 0 })
        model.chooseRight = { pick($0, engine, right: true) }
        show(new); Trace.add("打开那一条")
        // 先用上次拍的画出来，再到后台去看现在的样子
        let work = Task { [line] () -> Backstage? in
            await line?.value // 上一条可能还没收完
            guard panel === new, engine.mode == .folded, let made = await Backstage.open(engine, on: .underMouse, clicked: { clickedAbove($0, right: $1) }) else { return nil }
            if panel === new { return made }
            made.close(); return nil
        }
        stage = work
        Task { if let made = await work.value, panel === new, serving == nil { made.play(model.apps.map(\.id)) } }
    }
    /// 只说一句话，三秒后自己消失。
    static func hint(_ text: String, at x: CGFloat? = nil) {
        show(ShelfPanel(Text(text).font(.callout).padding(.horizontal, 8).padding(.vertical, 5), model: nil, stay: { 3 }), at: x)
    }

    /// 连同点开的面板一起收掉。菜单栏恢复原样以后做 then。force：面板不会自己关（不是因为点了别处），替它关。
    static func close(force: Bool = false, then: @escaping () -> Void = {}) {
        guard let old = panel else { return }
        panel = nil; closedAt = awakeTime(); turn += 1; Trace.add("收掉那一条")
        old.dismiss(); changed()
        let work = stage, last = serving; stage = nil; serving = nil; last?.stop()
        line = Task { [line] in
            await line?.value
            let made = await work?.value
            if force { await last?.dismiss(clicked: false) }
            // 点了别处，面板多半自己就关了。用户钉住的还开着，就让它留在菜单栏上
            if let last, await !last.gone(within: 0.6) { made?.leave(Set(last.open.map(\.id))); return then() }
            if let made { made.close(then: then) } else { last?.putBack(); then() }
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
                // 点的就是开着的那个：关掉就好，不再打开
                if last.id == app.id, !right {
                    guard mine == turn else { return }
                    serving = nil; model.opened = nil
                    if let made = await stage?.value, mine == turn { made.play(model.apps.map(\.id)) }
                    return
                }
            }
            let made = await stage?.value
            guard mine == turn else { return }
            model.opened = app.id
            let ending = await next.run(made, right: right, ratio: ratio, row)
            Trace.add("\(app.name) 完了：\(ending)\(mine == turn ? "" : "，已经换了别的")")
            guard mine == turn else { return }
            model.opened = nil
            /// 内容关了，那一条留着：接着看别的图标。没有幕布时，要把放回菜单栏的那个收回去
            @MainActor func stays() { serving = nil; if let made { made.play(model.apps.map(\.id)) } else { next.putBack() } }
            switch ending {
            case .another(let id): serving = nil; if made == nil { next.putBack() }; if let other = model.apps.first(where: { $0.id == id }) { pick(other, engine) }
            case .escaped: stays()
            case .closed where row.frame.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation): stays()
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
            let made = await stage?.value, spot = await made?.bring(app.id)
            guard mine == turn else { return } // 等的时候又点了别的，或者已经收掉了
            made?.leave([]); stage = nil
            panel?.dismiss(); panel = nil; changed(); engine.use(app, right: right, at: spot)
        }
    }
    /// 点了盖在菜单栏上的画面：先收掉。点的是别的图标，等菜单栏恢复了再替用户点下去。
    private static func clickedAbove(_ point: NSPoint, right: Bool) {
        let there = point.flipped, again = { if BarReader.allowed { Task { Trace.add("替用户点菜单栏 \(await inBackground { IconPresser.clickBar(at: there, right: right) })") } } }
        if let panel { close(then: panel.anchor?.contains(point) == true ? {} : again) } else { Task { await Backstage.settled(); again() } }
    }

    private static func show(_ new: ShelfPanel, at x: CGFloat? = nil) {
        panel?.dismiss(); panel = new
        new.onKey = { [weak new] in new.map(handle) ?? false }
        new.onLeave = { [weak new] in if panel === new { close(force: true) } }
        new.onClick = { [weak new] in if panel === new, serving?.contains(NSEvent.mouseLocation) != true { close() } }
        let top = NSScreen.underMouse?.frame.maxY ?? 0
        new.show(under: x.map { NSRect(x: $0 - 1, y: top - 2, width: 2, height: 2) } ?? anchor()); changed()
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
    let extra: [BarApp], fold: [BarApp]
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
        extra = all ? row(engine.settings.arrangement.never) : []; fold = row(engine.settings.arrangement.fold)
        self.numbers = numbers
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
        .onReceive(book.$looks) { looks in for (id, look) in looks where look.size.width > model.widths[id] ?? 0 { model.widths[id] = look.size.width } }
    }

    /// 一行放不下就换行
    private var rows: [[Int]] {
        var rows: [[Int]] = [[]], used = 0.0
        for i in model.apps.indices where book.blank[model.apps[i].id] == nil {
            let width = (model.widths[model.apps[i].id] ?? 30) + 10
            if used + width > 720, !rows[rows.count - 1].isEmpty { rows.append([]); used = 0 }
            rows[rows.count - 1].append(i); used += width
        }
        return rows
    }

    @ViewBuilder private func cell(_ i: Int) -> some View {
        let app = model.apps[i], lit = model.hovered == app.id || model.selected == i, isOpen = model.opened == app.id
        if i == model.extra.count, i > 0 { Divider().frame(height: 22).padding(.horizontal, 3) }
        Button { pick(app) } label: {
            face(app)
                .frame(minWidth: (model.widths[app.id] ?? 28) + 8, minHeight: 34)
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

/// 不抢走当前 App 的面板，材质和系统菜单一样。
final class ShelfPanel: NSPanel {
    let model: ShelfModel?
    var onKey: () -> Bool = { false }
    var onLeave: () -> Void = {}
    /// 点了别的 App 的窗口
    var onClick: () -> Void = {}
    /// 弹出来的东西要占用这一条的地方时，先隐去
    var isCovered = false { didSet { if isCovered != oldValue { alphaValue = isCovered ? 0 : 1 } } }
    private let host: NSHostingView<AnyView>
    private let stay: () -> Double
    private var monitors: [Any] = [], observers: [(NotificationCenter, NSObjectProtocol)] = [], timer: Timer?, away = 0.0
    private var watches: Set<AnyCancellable> = [], ground: NSScreen?
    private(set) var anchor: NSRect?

    init(_ content: some View, model: ShelfModel?, stay: @escaping () -> Double) {
        self.model = model; self.stay = stay
        host = NSHostingView(rootView: AnyView(content.padding(6)))
        super.init(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        level = NSWindow.Level(rawValue: Cover.level.rawValue + 1); hidesOnDeactivate = false; isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        glass.material = .menu; glass.blendingMode = .behindWindow; glass.state = .active
        glass.maskImage = Self.mask(radius: 14)
        host.frame = glass.bounds; host.autoresizingMask = [.width, .height]
        glass.addSubview(host)
        contentView = glass
        guard model != nil else { return }
        // 图标上的字是跟着桌面背景变深变浅的，底色要配得上
        LookBook.shared.$darkInk.sink { [weak self] dark in if !LookBook.shared.looks.isEmpty || Camera.allowed { self?.appearance = NSAppearance(named: dark ? .aqua : .darkAqua) } }.store(in: &watches)
        LookBook.shared.$looks.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.fit() }.store(in: &watches)
    }
    /// 图标一个个换成真实的样子，宽度会变；中间对准折栏图标不动
    private func fit() {
        guard isVisible, let ground else { return }
        let size = host.fittingSize
        guard abs(size.width - frame.width) > 0.5 || abs(size.height - frame.height) > 0.5 else { return }
        setFrame(NSRect(origin: Self.place(size, under: anchor, mouse: NSPoint(x: frame.midX, y: frame.midY), screen: ground.frame, barHeight: ground.menuBarHeight), size: size), display: true)
    }
    /// 某一格在屏幕上的位置
    func rect(of id: String) -> NSRect? { model?.frames[id].map { NSRect(x: frame.minX + $0.minX, y: frame.maxY - $0.maxY, width: $0.width, height: $0.height) } }
    func app(at point: NSPoint) -> String? { model?.apps.map(\.id).first { rect(of: $0)?.contains(point) == true } }
    /// 鼠标在那一格从左到右的几分之几。键盘选的算正中间
    func ratio(_ id: String) -> Double {
        guard let r = rect(of: id), r.contains(NSEvent.mouseLocation) else { return 0.5 }
        return (NSEvent.mouseLocation.x - r.minX) / r.width
    }
    func layout(_ id: String, _ icon: CGRect) -> Layout? {
        guard let cell = rect(of: id), let ground else { return nil }
        return Layout(icon: icon, cell: cell.flipped, row: frame.flipped, screen: ground.frame.flipped, barHeight: ground.menuBarHeight)
    }
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) { if !onKey() { super.keyDown(with: event) } }
    // 右键也交给图标自己，很多 App 右键才出菜单
    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseUp, let model, let app = model.apps.first(where: { $0.id == model.hovered }) { return model.chooseRight(app) }
        super.sendEvent(event)
    }

    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { NSColor.black.setFill(); NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill(); return true }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius); image.resizingMode = .stretch
        return image
    }

    /// 贴在菜单栏下面，对准折栏图标；靠近屏幕边上时往里挪。
    static func place(_ size: NSSize, under handle: NSRect?, mouse: NSPoint, screen: NSRect, barHeight: CGFloat) -> NSPoint {
        // 折栏图标自己也被系统藏起来时，读到的是屏幕外的坐标，改用鼠标的位置
        let middle = handle.flatMap { screen.contains(NSPoint(x: $0.midX, y: $0.midY)) ? $0.midX : nil } ?? mouse.x
        return NSPoint(x: min(max(middle - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8), y: screen.maxY - barHeight - size.height - 5)
    }
    func show(under handle: NSRect?) {
        guard let screen = handle.flatMap({ h in NSScreen.screens.first { $0.frame.contains(NSPoint(x: h.midX, y: h.midY)) } }) ?? NSScreen.underMouse else { return }
        anchor = handle; ground = screen
        setFrameOrigin(Self.place(frame.size, under: handle, mouse: NSEvent.mouseLocation, screen: screen.frame, barHeight: screen.menuBarHeight))
        orderFrontRegardless(); if model != nil { makeKey() }
        // 点别处就关。点在自己上面的不算，全局监听也收不到自己的点击
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] event in MainActor.assumeIsolated { if !IconPresser.isMine(event) { self?.onClick() } } }) { monitors.append(m) }
        // 换了桌面、插拔了显示器，位置都不对了；屏幕要睡了，也别留着
        let system = NSWorkspace.shared.notificationCenter
        for (center, name) in [(system, NSWorkspace.activeSpaceDidChangeNotification), (system, NSWorkspace.screensDidSleepNotification), (system, NSWorkspace.sessionDidResignActiveNotification), (.default, NSApplication.didChangeScreenParametersNotification)] {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.onLeave() } }))
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }
    private func tick() {
        guard stay() > 0 else { away = 0; return } // 内容开着，或者用户选了从不：不计时
        let near = model != nil && (frame.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation) || BarWindow.pointerOnMenuBar())
        away = near ? 0 : away + 0.5
        if away >= stay() { onLeave() }
    }
    func dismiss() {
        timer?.invalidate(); timer = nil
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        observers.forEach { $0.removeObserver($1) }; observers = []
        orderOut(nil)
    }
}
