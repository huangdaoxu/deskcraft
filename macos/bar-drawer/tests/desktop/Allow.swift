// 第一次截屏时，macOS 会弹框问要不要让折栏绕过窗口选择器。等它出来，点「Allow」，和用户做的一样。
import AppKit

@main struct Allow {
    static func find(_ e: AXUIElement, _ deep: Int = 0) -> AXUIElement? {
        if value(e, kAXRoleAttribute) as? String == kAXButtonRole, value(e, kAXTitleAttribute) as? String == "Allow" { return e }
        guard deep < 8 else { return nil }
        for c in value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let hit = find(c, deep + 1) { return hit } }
        return nil
    }
    static func main() {
        let end = now() + 15
        while now() < end {
            for pid in Set(windows().filter { (200...500).contains($0.frame.width) && $0.frame.height > 150 }.map(\.pid)) {
                for w in value(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                    if let button = find(w) { AXUIElementPerformAction(button, kAXPressAction as CFString); print("点了 Allow"); exit(0) }
                }
            }
            usleep(300_000)
        }
        print("没有弹框")
    }
}
