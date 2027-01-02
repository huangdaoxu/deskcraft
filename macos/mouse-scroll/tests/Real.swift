// 真机测试：打开下载来的 App，真的滚几下，看窗口收到的方向。由 real.sh 启动，只在 GitHub 的云主机上跑。
import AppKit

/// 收滚动的窗口。记下来的是别的软件真正看到的数
final class Pad: NSView {
    var got = CGPoint.zero
    override func scrollWheel(with event: NSEvent) { got.x += event.scrollingDeltaX; got.y += event.scrollingDeltaY }
}

@main @MainActor final class Real: NSObject, NSApplicationDelegate {
    static let me = Real()
    static func main() { NSApplication.shared.delegate = me; NSApp.setActivationPolicy(.accessory); NSApp.run() }
    let tool = URL(fileURLWithPath: CommandLine.arguments[1]), pad = Pad(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
    let window = NSPanel(contentRect: NSRect(x: 40, y: 60, width: 240, height: 240), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    var failed = 0

    func applicationDidFinishLaunching(_ n: Notification) {
        setvbuf(stdout, nil, _IOLBF, 0)
        window.level = .floating; window.hidesOnDeactivate = false; window.contentView = pad; window.orderFrontRegardless()
        Task { await go(); print(failed == 0 ? "全部通过" : "\(failed) 项失败"); exit(failed == 0 ? 0 : 1) }
    }
    func check(_ name: String, _ ok: Bool, _ more: String = "") { print(ok ? "通过" : "失败", name, more); if !ok { failed += 1 } }
    func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    /// 鼠标滚轮一格一格地滚，触控板按像素连着滚。返回窗口收到的：x 左右，y 上下
    func scroll(_ unit: CGScrollEventUnit, up: Int32, side: Int32 = 0) async -> CGPoint {
        pad.got = .zero
        CGEvent(scrollWheelEvent2Source: nil, units: unit, wheelCount: 2, wheel1: up, wheel2: side, wheel3: 0)!.post(tap: .cghidEventTap)
        await pause(0.35); return pad.got
    }
    /// 命令行，和用户在终端里敲的一样
    @discardableResult func say(_ words: String...) -> String {
        let p = Process(), out = Pipe(); p.executableURL = tool; p.arguments = words; p.standardOutput = out
        guard (try? p.run()) != nil else { return "启动不了" }
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: data, as: UTF8.self)
    }
    var copies: Int { NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == "com.local.MouseScroll" }.count }

    func go() async {
        await pause(1)
        let middle = CGPoint(x: window.frame.midX, y: NSScreen.screens[0].frame.maxY - window.frame.minY - 120)
        CGWarpMouseCursorPosition(middle); CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: middle, mouseButton: .left)?.post(tap: .cghidEventTap); await pause(0.5)
        // 没开它的时候是什么样
        let wheel = await scroll(.line, up: 3), side = await scroll(.line, up: 0, side: 3), finger = await scroll(.pixel, up: 40)
        check("没开 MouseScroll：滚轮和触控板都收得到", wheel.y != 0 && side.x != 0 && finger.y != 0, "滚轮 \(wheel)，左右 \(side)，触控板 \(finger)")
        guard failed == 0 else { return }
        func same(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.01 }

        // 还在安装窗口里就打开：只请用户先拖走，什么都不做
        let open = Process(); open.executableURL = URL(fileURLWithPath: "/usr/bin/open"); open.arguments = [CommandLine.arguments[2]]; try? open.run()
        func asks() -> Bool { (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains { $0[kCGWindowOwnerName as String] as? String == "MouseScroll" } }
        for _ in 0..<25 where !asks() { await pause(0.2) }
        let asked = asks()
        var now = await scroll(.line, up: 3)
        check("在安装窗口里打开：请用户先拖走，滚轮不动", asked && same(now.y, wheel.y), "\(now.y)")
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == "com.local.MouseScroll" { app.forceTerminate() }
        for _ in 0..<25 where copies > 0 { await pause(0.2) }

        // 打开它
        let opened = try? await NSWorkspace.shared.openApplication(at: tool.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(), configuration: .init())
        check("打得开", opened != nil)
        for _ in 0..<20 { now = await scroll(.line, up: 3); if same(now.y, -wheel.y) { break } }
        check("滚轮反过来了", same(now.y, -wheel.y), "原来 \(wheel.y)，现在 \(now.y)")
        now = await scroll(.line, up: -2); check("往另一边滚也反过来了", now.y * wheel.y > 0, "\(now.y)")
        now = await scroll(.pixel, up: 40); check("触控板一点没变", same(now.y, finger.y), "原来 \(finger.y)，现在 \(now.y)")
        now = await scroll(.line, up: 0, side: 3); check("左右方向默认不动", same(now.x, side.x), "原来 \(side.x)，现在 \(now.x)")
        let window = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).first { $0[kCGWindowOwnerPID as String] as? pid_t == opened?.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0 }
        check("设置窗口出来了", window != nil, "\(window?[kCGWindowBounds as String] ?? "")")

        // 命令行一改，马上生效
        say("off"); await pause(0.5); now = await scroll(.line, up: 3); check("off：滚轮恢复原样", same(now.y, wheel.y), "\(now.y)")
        say("on"); await pause(0.5); now = await scroll(.line, up: 3); check("on：又反过来", same(now.y, -wheel.y), "\(now.y)")
        say("horizontal", "on"); await pause(0.5); now = await scroll(.line, up: 0, side: 3); check("horizontal on：左右也反过来", same(now.x, -side.x), "\(now.x)")
        say("vertical", "off"); await pause(0.5); now = await scroll(.line, up: 3); check("vertical off：上下恢复原样", same(now.y, wheel.y), "\(now.y)")
        say("vertical", "on"); say("horizontal", "off"); await pause(0.5)
        let status = say("status"); check("status 说得出话", status.split(separator: "\n").count == 4, status.replacingOccurrences(of: "\n", with: "；"))

        // 再开一份：不能两份一起反，反两次等于没反
        say("--background"); await pause(1); now = await scroll(.line, up: 3)
        check("再开一份，还是只反一次", copies == 1 && same(now.y, -wheel.y), "\(copies) 份，\(now.y)")
        say("quit"); for _ in 0..<25 where copies > 0 { await pause(0.2) }
        now = await scroll(.line, up: 3); check("quit：退干净，滚轮恢复原样", copies == 0 && same(now.y, wheel.y), "\(copies) 份，\(now.y)")
    }
}
