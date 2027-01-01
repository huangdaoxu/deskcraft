// 真桌面测试用的假 App：菜单栏上放一个图标。Info.plist 里的 Kind 决定它点开是什么。
import AppKit

@MainActor final class FakeApp: NSObject, NSApplicationDelegate {
    private let kind = Bundle.main.object(forInfoDictionaryKey: "Kind") as! String, symbol = Bundle.main.object(forInfoDictionaryKey: "Symbol") as! String
    private var item: NSStatusItem!, panel: NSPanel?, monitor: Any?
    private let pop = NSPopover()

    func applicationDidFinishLaunching(_ n: Notification) {
        if kind == "full" { return goFullScreen() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let button = item.button!
        if kind != "wide" { button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        switch kind {
        case "wide": // 像 iStat Menus：很宽，数字每秒变，点开是大面板
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium); button.target = self; button.action = #selector(togglePanel); tick()
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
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
        new.level = .popUpMenu; new.hidesOnDeactivate = false; new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        new.orderFrontRegardless(); panel = new
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { if self?.panel != nil { self?.togglePanel() } } }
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
