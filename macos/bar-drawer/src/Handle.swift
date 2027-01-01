// 菜单栏上的折栏图标：图案、左键、右键菜单。
import AppKit
import Combine

@MainActor final class Handle: NSObject {
    private let engine: FoldEngine
    // 宽度固定：换图案时它自己和两边的图标都不动
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var watch: AnyCancellable?, inkWatch: AnyCancellable?
    private static var cache: [Int: NSImage] = [:]
    private var lastDrawn: (folded: Bool, problem: Bool, disabled: Bool, state: String)?
    private var wasShelfOpen = false

    init(engine: FoldEngine) {
        self.engine = engine
        super.init()
        // 系统按这个名字记住用户按住 ⌘ 把它拖到了哪里
        item.autosaveName = "bardrawer.handle"
        // 让位让到一半程序死了，系统会记住「不显示」，所以每次启动都先放回来
        item.isVisible = true
        item.button?.target = self
        item.button?.action = #selector(click)
        // 和系统菜单栏图标（控制中心、Wi-Fi、时钟、带菜单的状态栏项）一致：按下立刻响应，不等松手
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: String(localized: "打开菜单"), target: self, selector: #selector(openMenu))])
        // objectWillChange 在改之前发，晚一拍再读
        watch = engine.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.draw() }
        // 系统按菜单栏的底色告诉图标该用深色还是浅色的笔画。让位时问到的不作数
        Shelf.darkInk = { [weak self] in
            guard let self, item.isVisible, let button = item.button else { return nil }
            return button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua
        }
        // 切换桌面时会连着变好几次，停下来再问
        inkWatch = item.button?.publisher(for: \.effectiveAppearance).debounce(for: .seconds(1), scheduler: DispatchQueue.main).sink { _ in Shelf.guessInk() }
        Shelf.anchor = { [weak self] in self?.item.button?.window?.frame }
        Shelf.changed = { [weak self] in self?.draw() }
        Shelf.stepAside = { [weak self] in if self?.item.isVisible == $0 { self?.item.isVisible = !$0 } }
        draw()
    }

    private func draw() {
        let folded = engine.isFolded && !Shelf.isOpen
        let problem = engine.phase != .ready
        let disabled = !engine.settings.enabled
        let closingShelf = wasShelfOpen && !Shelf.isOpen
        wasShelfOpen = Shelf.isOpen
        // 幕布盖着时也立刻在幕布上换图案，打开和关掉都不等揭幕
        Curtain.setHandle(folded: folded, problem: problem, disabled: disabled)
        // 排列页后台拍照时（原本就没开下方那一条）：自己的图案不能变，不然会被当成多出来的图标
        if engine.staged, !Shelf.isOpen, !closingShelf { return }
        let state = Self.state(of: engine)
        if let last = lastDrawn, last.folded == folded, last.problem == problem, last.disabled == disabled, last.state == state { return }
        lastDrawn = (folded, problem, disabled, state)
        let key = (problem ? 2 : 0) | (folded ? 1 : 0)
        let img = Self.cache[key] ?? { let made = Self.image(folded: folded, problem: problem); Self.cache[key] = made; return made }()
        item.button?.image = img
        item.button?.appearsDisabled = disabled
        item.button?.toolTip = String(localized: "折栏：\(state)")
        item.button?.setAccessibilityLabel(String(localized: "折栏，\(state)"))
    }

    /// 提示文字和旁白念的话
    static func state(of engine: FoldEngine) -> String {
        let a = engine.settings.arrangement
        return switch engine.phase {
        case .needsFile: String(localized: "还没选开关文件，点一下去设置")
        case .unknownFormat: String(localized: "系统的名单格式变了，已经停手，图标照常显示")
        case .ready:
            if !engine.settings.enabled { String(localized: "已暂停，图标照常显示") }
            else if engine.canToggle() { engine.isFolded || engine.opensBelow ? String(localized: "已收起，点一下拿出来") : String(localized: "已展开，点一下收起") }
            else if engine.canToggle(all: true) { String(localized: "只有始终隐藏的图标，按住 ⌥ 点一下拿出来") }
            else if a.fold.isEmpty && a.never.isEmpty { String(localized: "还没有要收的图标，点一下去排列") }
            else { String(localized: "要收的图标现在都收不了，点一下看看原因") }
        }
    }

    @objc private func click() {
        let event = NSApp.currentEvent, keys = event?.modifierFlags ?? []
        if keys.contains(.command) { return } // ⌘ 是在拖图标
        if event?.type == .rightMouseDown || event?.type == .rightMouseUp || keys.contains(.control) { return openMenu() }
        engine.primaryAction(all: keys.contains(.option))
        draw()
    }

    @objc private func openMenu() {
        item.menu = Self.menu(for: engine, target: self)
        item.button?.performClick(nil)
        item.menu = nil
    }

    static func menu(for engine: FoldEngine, target: Handle?) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        @discardableResult func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = target
            return entry
        }
        add(engine.isFolded ? String(localized: "展开") : String(localized: "收起"), #selector(toggle)).isEnabled = engine.canToggle()
        add(String(localized: "排列图标…"), #selector(arrange))
        add(String(localized: "折栏设置…"), #selector(preferences))
        menu.addItem(.separator())
        add(engine.settings.enabled ? String(localized: "暂停折栏") : String(localized: "继续折栏"), #selector(pause))
        menu.addItem(.separator())
        add(String(localized: "退出折栏（图标会全部放回）"), #selector(quit))
        return menu
    }

    @objc private func toggle() { engine.isFolded ? engine.primaryAction() : engine.fold() }
    @objc private func arrange() { Windows.showSettings(engine, page: .arrange) }
    @objc private func preferences() { Windows.showSettings(engine, page: .general) }
    @objc private func pause() { engine.setEnabled(!engine.settings.enabled) }
    @objc private func quit() { NSApp.terminate(nil) }

    /// 叠栏：上面一条是菜单栏，下面半透明的一条是折栏。收起时只露个边，展开时整条滑出来。出问题时两条让出右边，放感叹号。
    /// 模板图，系统按菜单栏深浅上色。
    nonisolated static func image(folded: Bool, problem: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            drawGlyph(folded: folded, problem: problem, color: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// 上面那条从哪里开始、多高。都落在整点上，1 倍屏上也清楚。幕布靠它认出系统把图标画在了哪
    nonisolated static func barTop(folded: Bool) -> CGFloat { folded ? 3 : 1 }
    nonisolated static let barHeight: CGFloat = 6

    /// 供状态栏按钮和幕布共用同一套矢量路径，保证线条粗细和位置一模一样。画布 18×16，y 向下。
    nonisolated static func drawGlyph(folded: Bool, problem: Bool, color: NSColor) {
        func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat = barHeight) { NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: min(width, height) / 2, yRadius: min(width, height) / 2).fill() }
        let wide: CGFloat = problem ? 10.5 : 16
        color.set()
        pill(1, barTop(folded: folded), wide)
        if problem { pill(13.6, 2, 2.2, 7.4); pill(13.45, 11, 2.5, 2.5) }
        color.withAlphaComponent(color.alphaComponent * 0.5).set()
        guard folded else { return pill(1, 8.5, wide) }
        // 藏在后面的那条，两头各缩进两点，只露下面一截
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: NSRect(x: 0, y: 10.5, width: 18, height: 5.5)).addClip()
        pill(3, 7, wide - 4)
    }
}
