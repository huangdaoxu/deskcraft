// 窗口入口。外壳只通过这两个函数打开窗口。
import AppKit
import SwiftUI

enum SettingsPage: CaseIterable {
    case arrange, reveal, general
    var title: String { switch self { case .arrange: String(localized: "排列"); case .reveal: String(localized: "tab.reveal", defaultValue: "展开"); case .general: String(localized: "通用") } }
    var symbol: String { switch self { case .arrange: "rectangle.grid.1x2"; case .reveal: "menubar.arrow.down.rectangle"; case .general: "gearshape" } }
}

@MainActor enum Windows {
    private static var settings: SettingsController?
    private static var welcome: WelcomeController?

    /// 打开设置窗口并切到某一页；已经开着就拿到最前面。
    static func showSettings(_ engine: FoldEngine, page: SettingsPage = .arrange) {
        if settings == nil { settings = SettingsController(engine) }
        RunningApp.invalidate(); engine.refresh() // 没在运行的 App 可能换过、删过，名字和图标重新查
        settings?.show(page)
    }
    /// 用户说过「以后再说」
    static var askedToPress: Bool { PressGuideWindow.declined }
    /// 说明怎么允许「点一下就打开」。一允许就接着做 then。
    static func showPressGuide(_ name: String?, allowed: @escaping () -> Bool = { BarReader.allowed }, then: @escaping () -> Void = {}) {
        PressGuideWindow.show(name: name, allowed: allowed, then: then)
    }
    /// 首次使用的几步。走完后把 settings.welcomed 设为 true。
    static func showWelcome(_ engine: FoldEngine) {
        if welcome == nil {
            // 关掉就丢掉，下次从第一步开始。等窗口关完再释放。
            welcome = WelcomeController(engine) { DispatchQueue.main.async { welcome = nil } }
        }
        welcome?.show()
    }
}

/// 这个 App 没有主菜单，⌘Z、⌘W、⌘Q 要窗口自己接。
class FoldWindow: NSWindow {
    var onUndo: (() -> Void)?
    /// 红色按钮、⌘W、代码里关，全都走 close()
    var onClose: (() -> Void)?
    /// 作为 sheet 时，⌘W 能不能关掉它
    var canCloseSheet: (() -> Bool)?

    override func close() { onClose?(); super.close() }

    // 焦点不在任何控件上时按 Tab，进到第一个图标。SwiftUI 的宿主视图不会替里面的 AppKit 控件做这一步。
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 48, !(firstResponder is NSControl), let tile = contentView.flatMap(ZoneView.firstTile) {
            makeFirstResponder(tile)
        } else {
            super.sendEvent(event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command {
            switch event.charactersIgnoringModifiers {
            case "q": NSApp.terminate(nil); return true
            case "w":
                if let parent = sheetParent { if canCloseSheet?() != false { parent.endSheet(self) } }
                else if attachedSheet == nil { close() }
                return true
            case "z" where onUndo != nil: onUndo?(); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// 设置窗口：三页工具栏标签。排列页开着时不许自动收起，这件事只在 syncHold 一处决定。
final class SettingsController: NSTabViewController, NSWindowDelegate {
    private let engine: FoldEngine
    private(set) var window: FoldWindow!
    private var isOpen = false
    private let mirror: Mirror
    var page: SettingsPage { SettingsPage.allCases[max(0, selectedTabViewItemIndex)] }

    init(_ engine: FoldEngine) {
        self.engine = engine; mirror = Mirror(engine)
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        for page in SettingsPage.allCases {
            let view: AnyView = switch page {
            case .arrange: AnyView(ArrangePage(engine: engine, mirror: mirror))
            case .reveal: AnyView(RevealPage(engine: engine))
            case .general: AnyView(GeneralPage(engine: engine))
            }
            let host = NSHostingController(rootView: view)
            host.title = page.title
            host.sizingOptions = [.preferredContentSize]
            let item = NSTabViewItem(viewController: host)
            item.label = page.title
            item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
            addTabViewItem(item)
        }
        window = FoldWindow(contentViewController: self)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace // 从菜单栏打开时到眼前来，不把人带到别的桌面
        window.autorecalculatesKeyViewLoop = true
        window.delegate = self
        window.onClose = { [weak self] in self?.isOpen = false; self?.syncHold() }
        window.onUndo = { [weak self] in if self?.page == .arrange { engine.undo() } }
        for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(syncHold), name: name, object: nil)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ page: SettingsPage) {
        let first = !window.isVisible
        open(page)
        if first { window.center() }
        window.makeKeyAndOrderFront(nil)
        // 刚打开时不要有图标自己带着焦点框，按 Tab 才进去
        if first { window.makeFirstResponder(nil) }
        NSApp.activate()
        window.orderFrontRegardless() // 用快捷键打开时系统可能不让激活，窗口也不能被压在下面
    }
    /// 除了把窗口显示出来之外的全部步骤。测试走这里，不往屏幕上放东西。
    func open(_ page: SettingsPage) {
        isOpen = true
        selectedTabViewItemIndex = SettingsPage.allCases.firstIndex(of: page)!
        engine.refresh()
        syncHold()
        fit(animate: false)
    }

    @objc private func syncHold() {
        let hold = isOpen && !NSApp.isHidden && page == .arrange
        if engine.holdOpen != hold { engine.holdOpen = hold }
        if hold { mirror.start() } else { mirror.stop() }
    }
    // 用户可能刚在系统设置里拨过开关
    func windowDidBecomeKey(_ notification: Notification) { if page == .arrange { engine.refresh() } }

    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        guard isViewLoaded, window != nil else { return }
        if page == .arrange, isOpen { engine.refresh() }
        syncHold()
        fit(animate: true)
    }
    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        fit(animate: true)
    }

    /// 窗口高度跟着当前页走，左上角不动。
    private func fit(animate: Bool) {
        guard let window, let current = tabViewItems[max(0, selectedTabViewItemIndex)].viewController else { return }
        var size = current.preferredContentSize
        if size.width < 1 || size.height < 1 { size = current.view.fittingSize }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if frame == window.frame { return }
        window.setFrame(frame, display: true, animate: animate && window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}

/// 请用户亲手选一次开关文件。macOS 靠这一下给权限。
@MainActor enum SwitchFile {
    enum Outcome: Equatable {
        case cancelled, wrong, unreadable, ok
        /// 要告诉用户的话；选对了或取消了就没有
        var message: String? {
            switch self {
            case .wrong: String(localized: "选的不是开关文件。\n请再选一次，打开后直接按「允许」。")
            case .unreadable: String(localized: "还是读不到开关名单。请再选一次。")
            case .cancelled, .ok: nil
            }
        }
    }
    static func check(_ url: URL?, _ engine: FoldEngine) -> Outcome {
        guard let url else { return .cancelled }
        guard url.resolvingSymlinksInPath().path == engine.store.file.resolvingSymlinksInPath().path else { return .wrong }
        return engine.fileChosen() ? .ok : .unreadable
    }
    static func choose(_ engine: FoldEngine, in window: NSWindow?, done: @escaping (Outcome) -> Void) {
        let panel = NSOpenPanel()
        panel.directoryURL = engine.store.file // 系统会打开它所在的文件夹并选中它
        panel.prompt = String(localized: "允许")
        panel.message = String(localized: "开关文件已经选好，直接按「允许」。")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let finish = { (response: NSApplication.ModalResponse) in done(check(response == .OK ? panel.url : nil, engine)) }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }
}
