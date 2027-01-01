// 系统自带的「«」：菜单栏放不下时，macOS 把几个图标藏起来，连位置都不报，只留一个「«」。按一下，藏着的就露出来，占别人的地方，它变成「»」。
// 靠系统给它起的名字认，合着和翻开的名字不一样，所以不会按反。27.3 以前它没有名字，就认那一排里唯一一个十几点宽的按钮，当它合着。
// 哪天苹果改了名字，就当没有它，别的都照旧。
import AppKit
import ApplicationServices

enum Overflow {
    /// 这块屏幕上的「«」，没有就是都放得下。opened：找翻开以后的「»」。display 是 nil 时哪块都算。都要在后台线程调用
    static func arrow(on display: CGDirectDisplayID?, opened: Bool = false) -> AXUIElement? {
        let bounds = display.map { CGDisplayBounds($0) }, wanted = "menu-bar-overflow-indicator" + (opened ? "-expanded" : "")
        for agent in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent") {
            for e in BarReader.elements(agent.processIdentifier) where BarReader.role(e) == kAXButtonRole {
                guard let f = BarReader.frame(e), isArrow(BarReader.name(e), wanted, f.width) else { continue }
                if bounds?.contains(CGPoint(x: f.midX, y: f.midY)) ?? true { return e }
            }
        }
        return nil
    }
    private static func isArrow(_ name: String, _ wanted: String, _ width: CGFloat) -> Bool {
        if name == wanted { return true }
        if #available(macOS 27.3, *) { return false }
        return name.isEmpty && !wanted.hasSuffix("-expanded") && (8...20).contains(width)
    }
    /// 替用户翻开。返回按没按到。movedOn：找它的工夫用户又改了主意，就不按了
    static func open(on display: CGDirectDisplayID?, unless movedOn: Flag) -> Bool {
        guard let arrow = arrow(on: display), !movedOn.isSet else { return false }
        return press(arrow)
    }
    /// 翻开过的，收尾时合上。平常用不着：宽图标一收，都放得下，它自己就没了。菜单栏本来就放不下的，它会一直翻着
    static func close(on display: CGDirectDisplayID?) { if let arrow = arrow(on: display, opened: true) { _ = press(arrow) } }

    private static func press(_ arrow: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(arrow, 0.5)
        let result = AXUIElementPerformAction(arrow, kAXPressAction as CFString)
        return result == .success || result == .cannotComplete
    }
}
