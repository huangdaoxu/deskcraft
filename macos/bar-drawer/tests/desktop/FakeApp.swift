// 真桌面测试用的假 App：菜单栏上放一个图标。Info.plist 里的 Kind 决定它点开是什么。
import AppKit

@MainActor final class FakeApp: NSObject, NSApplicationDelegate {
    private let kind = Bundle.main.object(forInfoDictionaryKey: "Kind") as? String ?? (CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "menu")
    private let symbol = Bundle.main.object(forInfoDictionaryKey: "Symbol") as? String ?? "-"
    private var item: NSStatusItem!, panel: NSPanel?, monitor: Any?
    private let pop = NSPopover()

    func applicationDidFinishLaunching(_ n: Notification) {
        if kind == "full" { return goFullScreen() }
        if kind == "notch" { return makeNotchWall() }
        if kind == "plain" { return makePlain() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let button = item.button!
        if kind != "wide" { button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        switch kind {
        case "fixed": // 没有开关记录的常驻宽图标（裸二进制运行，没有 bundle ID）
            let len = CommandLine.arguments.count > 2 ? (Double(CommandLine.arguments[2]) ?? 110) : 110
            item.length = CGFloat(len)
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = "FIXED  BAR"
        case "wide": // 像 iStat Menus：很宽，数字每秒变，点开是大面板
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium); button.target = self; button.action = #selector(togglePanel); tick()
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            DistributedNotificationCenter.default().addObserver(forName: .init("lab.fake.back"), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.goHome() } }
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: nil, queue: nil) { [weak self] n in let window = n.object as? NSWindow; MainActor.assumeIsolated { self?.wasMoved(window) } }
        case "popover":
            button.target = self; button.action = #selector(togglePopover)
            pop.behavior = .transient; pop.contentViewController = NSViewController(); pop.contentViewController!.view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 180))
        default:
            let menu = NSMenu(); for title in ["First", "Second", "Settings…"] { menu.addItem(withTitle: title, action: #selector(nothing), keyEquivalent: "").target = self }
            item.menu = menu
        }
    }
    private func tick() { item.button!.title = "CPU \(Int.random(in: 1...99))%  MEM \(Int.random(in: 30...60))%  ↓\(Int.random(in: 1...999)) KB/s" }
    @objc private func nothing() {}
    /// Delay：答应得很快，过这么多秒才弹出来
    @objc private func togglePopover() {
        if pop.isShown { return pop.close() }
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        let delay = CFPreferencesCopyAppValue("Delay" as CFString, kCFPreferencesCurrentApplication) as? Double ?? 0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in pop.show(relativeTo: item.button!.bounds, of: item.button!, preferredEdge: .minY) }
    }
    @objc private func togglePanel() {
        if let panel { panel.orderOut(nil); self.panel = nil; monitor.map(NSEvent.removeMonitor); monitor = nil; return }
        let icon = item.button!.window!.frame
        let new = NSPanel(contentRect: NSRect(x: icon.midX - 150, y: icon.minY - 504, width: 300, height: 500), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.level = .mainMenu // 真的 iStat 就在这一层。再高几层的话，有些毛病测不出来
        new.hidesOnDeactivate = false; new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        new.orderFrontRegardless(); panel = new; home = new.frame.origin
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { if self?.panel != nil { self?.togglePanel() } } }
    }
    /// iStat 有时会自己把面板摆回图标底下。测试打个招呼（lab.fake.back），这里就照做，再记下过了多少毫秒才被挪走
    private var home = NSPoint.zero, wentHome: Double?, stays: [Int] = []
    private func goHome() { guard let panel else { return }; panel.setFrameOrigin(home); wentHome = ProcessInfo.processInfo.systemUptime }
    private func wasMoved(_ window: NSWindow?) {
        guard let window, window === panel, window.frame.origin != home, let since = wentHome else { return }
        wentHome = nil; stays.append(Int((ProcessInfo.processInfo.systemUptime - since) * 1000))
        CFPreferencesSetAppValue("Stays" as CFString, stays as CFArray, kCFPreferencesCurrentApplication); CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    }
    /// 普普通通的一个窗口，用来看别的窗口有没有被推开
    private func makePlain() {
        let new = NSWindow(contentRect: NSRect(x: 560, y: 110, width: 260, height: 120), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        new.title = "Plain"; new.isReleasedWhenClosed = false; new.orderFrontRegardless(); window = new
    }
    /// 占满左上角菜单栏到约 550 处，让系统自己也放不下 Stats，只有常驻图标让位后才放得下。
    /// 测试打个招呼（lab.fake.longer），菜单就再长一截，谁让位都放不下。换一个菜单更长的 App 不行：后开的抢不到前台
    private func makeNotchWall() {
        NSApp.setActivationPolicy(.regular)
        let bar = NSMenu()
        func add(_ title: String) {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: ""), sub = NSMenu(title: title)
            sub.addItem(withTitle: "Item", action: nil, keyEquivalent: ""); top.submenu = sub; bar.addItem(top)
        }
        for title in ["Notch", "File", "Edit", "View", "Navigate", "Editor", "Product", "Window", "Help"] { add(title) }
        DistributedNotificationCenter.default().addObserver(forName: .init("lab.fake.longer"), object: nil, queue: .main) { _ in MainActor.assumeIsolated { add("Extensions") } }
        NSApp.mainMenu = bar
        let new = NSWindow(contentRect: NSRect(x: 80, y: 120, width: 450, height: 350), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        new.title = "Notch"
        new.isReleasedWhenClosed = false
        new.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window = new
    }
    /// 一个铺满屏幕的窗口
    private var window: NSWindow?
    private func goFullScreen() {
        NSApp.setActivationPolicy(.regular)
        let new = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 700, height: 500), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        new.collectionBehavior = .fullScreenPrimary; new.backgroundColor = .systemTeal; new.isReleasedWhenClosed = false
        new.makeKeyAndOrderFront(nil); NSApp.activate(); window = new
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { new.toggleFullScreen(nil) }
    }
}

@main struct Main {
    @MainActor static func main() { let app = NSApplication.shared, d = FakeApp(); app.delegate = d; app.setActivationPolicy(.accessory); withExtendedLifetime(d) { app.run() } }
}
