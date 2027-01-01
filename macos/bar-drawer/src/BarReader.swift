// 读菜单栏上真实的图标：谁的、在哪里、多宽。要「系统与App保护覆盖」权限。
import AppKit
import ApplicationServices

/// 菜单栏上的一个图标。坐标以主屏左上角为原点，和截图一致。
struct BarIcon: Codable, Equatable {
    let app: String, pid: pid_t, title: String
    let x: Double, y: Double, width: Double, height: Double
    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

enum BarReader {
    /// 能不能操作所有 App
    static var allowed: Bool {
        if #available(macOS 27.3, *) { return allowed([kAXTrustedCheckTargetAllApplications as String]) }
        return AXIsProcessTrusted()
    }
    /// 能不能操作这几个 App。macOS 27.3 起用户可以只允许其中几个，所以要指名道姓地问。
    static func allowed(_ ids: [String]) -> Bool { check(ids, ask: false) }
    private static func check(_ ids: [String], ask: Bool) -> Bool {
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": ask]
        if #available(macOS 27.3, *) { options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = ids }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
    /// 打开系统设置里的那一页。先请求一次，27.3 上不会弹窗，但会把折栏列进「最近请求」。
    @MainActor static func request() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if #available(macOS 27.3, *) { _ = check([kAXTrustedCheckTargetAllApplications as String], ask: true) }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!)
    }

    /// 问这些进程各放了哪些图标，同时问，每个最多等 0.3 秒。要在后台线程调用。
    static func icons(_ apps: [(id: String, pid: pid_t)]) -> [BarIcon] {
        nonisolated(unsafe) var found = [[BarIcon]](repeating: [], count: apps.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { i in
            let mine = elements(apps[i].pid).compactMap { element in
                frame(element).map { BarIcon(app: apps[i].id, pid: apps[i].pid, title: text(element), x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
            }
            lock.withLock { found[i] = mine }
        }
        return found.flatMap { $0 }.sorted { $0.x < $1.x }
    }
    /// 系统菜单栏自己放的：提示标志、无线局域网、控制中心、时钟。它报的是要去的位置，正在滑动时画面还没到
    static func system() -> [CGRect] {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").flatMap { elements($0.processIdentifier).compactMap(frame) }
    }
    /// 这个进程放在菜单栏上的图标
    static func elements(_ pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let bar = value(app, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    static func frame(_ element: AXUIElement) -> CGRect? {
        var frame = CGRect.zero
        guard let raw = value(element, "AXFrame"), CFGetTypeID(raw) == AXValueGetTypeID(), AXValueGetValue(raw as! AXValue, .cgRect, &frame) else { return nil }
        return frame
    }
    /// 系统给它起的名字，不会显示出来
    static func name(_ element: AXUIElement) -> String { value(element, "AXIdentifier") as? String ?? "" }
    static func role(_ element: AXUIElement) -> String { value(element, kAXRoleAttribute) as? String ?? "" }
    private static func text(_ element: AXUIElement) -> String {
        for name in [kAXTitleAttribute, kAXDescriptionAttribute, "AXIdentifier"] { if let s = value(element, name) as? String, !s.isEmpty { return s } }
        return ""
    }
    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success ? result : nil
    }
}

/// `BarDrawer status` 打印的内容，排查问题用。写在 home 里，命令行读完就删。
struct Report: Codable {
    var accessibility = BarReader.allowed, screenRecording = CGPreflightScreenCaptureAccess()
    var mode = "", phase = "", closed: [String] = [], fold: [String] = [], never: [String] = []
    var screens: [String] = [], handle = "", icons: [BarIcon] = [], milliseconds = 0, trace: [String] = []
    static func file(_ home: URL) -> URL { home.appendingPathComponent("status.json") }

    @MainActor static func write(_ engine: FoldEngine) {
        var r = Report()
        r.mode = "\(engine.mode)"; r.phase = "\(engine.phase)"; r.closed = engine.closed.sorted()
        r.fold = engine.settings.arrangement.fold; r.never = engine.settings.arrangement.never
        r.screens = NSScreen.screens.map { "\($0.frame) 刘海右边 \($0.notchEdge.map { "\($0)" } ?? "无")" } // 日志
        r.handle = Shelf.anchor().map { "\($0)" } ?? "无"; r.trace = Trace.lines
        let apps = NSWorkspace.shared.runningApplications.compactMap { a in a.bundleIdentifier.map { (id: $0, pid: a.processIdentifier) } }, home = engine.home, draft = r
        DispatchQueue.global().async {
            var r = draft; let start = awakeTime()
            if r.accessibility { r.icons = BarReader.icons(apps) }
            r.milliseconds = Int((awakeTime() - start) * 1000)
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? e.encode(r).write(to: file(home), options: .atomic)
        }
    }
}
