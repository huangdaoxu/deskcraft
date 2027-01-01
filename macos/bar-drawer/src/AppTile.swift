// 排列页里的一个图标：点一下出菜单，拖动换栏，键盘和旁白都能用。
import AppKit

/// 一个 App 一格。点一下出菜单，拖动换栏。
final class AppTile: NSButton, NSDraggingSource {
    static let pasteboardType = NSPasteboard.PasteboardType("local.bardrawer.app")
    static var refocus: String?
    /// 弹菜单的办法。测试时换掉，免得菜单真的出现在屏幕上。
    static var present: (NSMenu, NSView) -> Void = { menu, view in menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.maxY + 4), in: view) }

    private(set) var app: BarApp
    private var zone: Zone = .keep
    private var move: (String, Zone) -> Void = { _, _ in }
    private var repair: (String) -> Void = { _ in }
    private var point: (String?) -> Void = { _ in }
    private var style = ZoneStyle.grid
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true; point(isHovered ? app.name : nil) } } }
    private let badge = NSImageView()
    private var pressed: NSPoint?

    init(_ app: BarApp) {
        self.app = app
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(showMenu)
        let style = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold).applying(.init(paletteColors: [.white, .systemOrange]))
        badge.image = NSImage(systemSymbolName: "exclamationmark.circle.fill", accessibilityDescription: String(localized: "开关失灵"))?.withSymbolConfiguration(style)
        badge.setAccessibilityElement(false)
        addSubview(badge)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ app: BarApp, _ item: ZoneItem, _ style: ZoneStyle, zone: Zone, move: @escaping (String, Zone) -> Void, repair: @escaping (String) -> Void, point: @escaping (String?) -> Void) {
        self.app = app; self.zone = zone; self.move = move; self.repair = repair; self.point = point; self.style = style

        let running = app.isRunning, source = item.face ?? app.icon, faint = item.isFaint
        let size = item.face?.size ?? (style.isStrip ? NSSize(width: 18, height: 18) : NSSize(width: 32, height: 32))
        image = NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: faint ? 0.35 : 1)
            return true
        }
        imagePosition = style.isStrip ? .imageOnly : .imageAbove
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        attributedTitle = NSAttributedString(string: style.isStrip ? "" : app.name, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: running ? NSColor.labelColor : NSColor.tertiaryLabelColor,
            .paragraphStyle: paragraph])
        badge.isHidden = app.health != .stale

        toolTip = switch (app.health, running) {
        case (.stale, _): String(localized: "\(app.name)：开关失灵了。点一下，选「修复…」。")
        case (.noEffect, _): String(localized: "\(app.name)：已经收起，但菜单栏没有变化，它可能本来就没有图标。图标明明还在的话，点一下，选「修复…」。")
        case (.ok, false): String(localized: "\(app.name)：没在运行。它的位置会保留。")
        case (.ok, true): item.isCrowdedOut ? String(localized: "\(app.name)：菜单栏放不下，被系统藏起来了。") : app.name
        }
        // 旁白读的是按钮的 cell，不是按钮本身
        cell?.setAccessibilityTitle("")
        cell?.setAccessibilityLabel([app.name, zone.title, app.health == .stale ? String(localized: "开关失灵") : nil, running ? nil : String(localized: "没在运行"), item.isCrowdedOut ? String(localized: "菜单栏放不下，被系统藏起来了") : nil].compactMap { $0 }.joined(separator: String(localized: "，")))
        var actions = Zone.allCases.filter { $0 != zone }.map { to in
            NSAccessibilityCustomAction(name: String(localized: "移到「\(to.title)」")) { [weak self] in self?.send(to: to); return true }
        }
        if app.health != .ok { actions.append(NSAccessibilityCustomAction(name: String(localized: "修复…")) { [weak self] in self?.startRepair(); return true }) }
        cell?.setAccessibilityCustomActions(actions)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let icon = (cell as? NSButtonCell)?.imageRect(forBounds: bounds) else { return }
        badge.frame = style.isStrip ? NSRect(x: bounds.maxX - 14, y: 2, width: 13, height: 13) : NSRect(x: icon.midX + 6, y: icon.midY - 19, width: 16, height: 16)
    }

    // 和菜单栏上一样，指着的那个后面垫一块底
    override func draw(_ dirtyRect: NSRect) {
        if case .strip(_, let dark) = style, isHovered {
            NSColor(white: dark ? 0 : 1, alpha: 0.12).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 4), xRadius: 6, yRadius: 6).fill()
        }
        super.draw(dirtyRect)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { isHovered = false } }

    // MARK: 菜单
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        for to in Zone.allCases {
            let item = NSMenuItem(title: to.title, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = to
            item.state = to == zone ? .on : .off
            menu.addItem(item)
        }
        if app.health != .ok {
            menu.addItem(.separator())
            let item = NSMenuItem(title: String(localized: "修复…"), action: #selector(startRepair), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }
    @objc func showMenu() { Self.present(makeMenu(), self) }
    override func menu(for event: NSEvent) -> NSMenu? { makeMenu() }
    @objc private func pick(_ item: NSMenuItem) { if let to = item.representedObject as? Zone { send(to: to) } }
    private func send(to: Zone) {
        guard to != zone else { return }
        if window?.firstResponder === self { Self.refocus = app.id }
        move(app.id, to)
    }
    @objc private func startRepair() { repair(app.id) }

    // MARK: 键盘
    // 不管系统的「键盘导航」开没开，Tab 都能走到每个图标
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { point(app.name); return super.becomeFirstResponder() }
    override func resignFirstResponder() -> Bool { if !isHovered { point(nil) }; return super.resignFirstResponder() }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill() }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49, 36, 76, 125: showMenu() // 空格、回车、小键盘回车、向下箭头
        case 48: // Tab 和 ⇧Tab
            window?.recalculateKeyViewLoop()
            if event.modifierFlags.contains(.shift) { window?.selectKeyView(preceding: self) } else { window?.selectKeyView(following: self) }
        default: super.keyDown(with: event)
        }
    }

    // MARK: 鼠标
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return showMenu() }
        pressed = event.locationInWindow
        highlight(true)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let from = pressed, hypot(event.locationInWindow.x - from.x, event.locationInWindow.y - from.y) > 4 else { return }
        pressed = nil; isHovered = false
        highlight(false)
        let item = NSPasteboardItem()
        item.setString(app.id, forType: Self.pasteboardType)
        let drag = NSDraggingItem(pasteboardWriter: item)
        drag.setDraggingFrame((cell as? NSButtonCell)?.imageRect(forBounds: bounds) ?? bounds, contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
    }
    override func mouseUp(with event: NSEvent) {
        highlight(false)
        guard pressed != nil else { return }
        pressed = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)) { showMenu() }
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }
}
