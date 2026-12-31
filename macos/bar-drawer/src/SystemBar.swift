// 系统的菜单栏现在在哪：露着、正在滑，还是自己收走了。全屏时鼠标一离开顶边，它就收走。
// 看窗口列表就知道：菜单栏是 Window Server 的一个窗口，叫 Menubar；全屏时 WindowManager 会多一个窗口，叫 Fullscreen Backdrop。
// 读窗口名字要「录屏」权限。读不到、或者苹果改了名字，就当菜单栏一直在。
import AppKit

enum SystemBar {
    /// 一个窗口是谁的、叫什么、在哪。以主屏左上角为原点，下同
    struct Tag: Sendable { let owner: String, name: String, layer: Int, onScreen: Bool, frame: CGRect; var alpha = 1.0, id = 0 }

    /// 屏幕上现在的窗口，只问系统一次：bars 给幕布看谁投了阴影，tags 用来找菜单栏。all：连看不见的也要
    static func windows(all: Bool = false) -> (bars: [BarWindow], tags: [Tag]) {
        let raw = CGWindowListCopyWindowInfo(all ? .optionAll : .optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        var bars: [BarWindow] = [], tags: [Tag] = []
        bars.reserveCapacity(raw.count)
        tags.reserveCapacity(raw.count)
        for w in raw {
            guard let b = w[kCGWindowBounds as String] as? [String: Any] else { continue }
            let x = b["X"] as? Double ?? 0, y = b["Y"] as? Double ?? 0
            let width = b["Width"] as? Double ?? 0, height = b["Height"] as? Double ?? 0
            let layer = w[kCGWindowLayer as String] as? Int ?? 0, alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            if let id = w[kCGWindowNumber as String] as? Int, let pid = w[kCGWindowOwnerPID as String] as? pid_t {
                bars.append(BarWindow(id: id, pid: pid, layer: layer, alpha: alpha, width: width, height: height, x: x, y: y))
            }
            tags.append(Tag(
                owner: w[kCGWindowOwnerName as String] as? String ?? "",
                name: w[kCGWindowName as String] as? String ?? "",
                layer: layer,
                onScreen: w[kCGWindowIsOnscreen as String] as? Bool ?? true,
                frame: CGRect(x: x, y: y, width: width, height: height),
                alpha: alpha,
                id: w[kCGWindowNumber as String] as? Int ?? 0
            ))
        }
        return (bars, tags)
    }
    /// 这块屏幕上正开着全屏的 App
    static func isFullScreen(in windows: [Tag], on display: CGRect) -> Bool {
        windows.contains { w in
            guard w.onScreen, w.owner == "WindowManager", w.name == "Fullscreen Backdrop" else { return false }
            let hit = w.frame.intersection(display)
            return hit.width > display.width * 0.5 && hit.height > display.height * 0.5
        }
    }
    /// 菜单栏离它原来的位置多远：0 是好好露着，负数是正往上滑，nil 是看不见了
    static func offset(in windows: [Tag], on display: CGRect) -> CGFloat? { shown(in: windows, on: display).map { min(0, $0.frame.minY - display.minY) } }
    /// 菜单栏那个窗口，看得见才有
    static func shown(in windows: [Tag], on display: CGRect) -> Tag? {
        windows.first { w in
            w.onScreen && w.alpha > 0.05 && w.owner == "Window Server" && w.name == "Menubar" && w.layer >= 24
                && w.frame.width > 100 && w.frame.height > 10 && (display.minX...display.maxX).contains(w.frame.midX)
                && w.frame.maxY > display.minY + 1 && w.frame.minY < display.minY + 40
        }
    }
    /// 只问这一个窗口在不在屏幕上，比列出全部窗口快得多，可以盯得很紧
    static func isOnScreen(_ id: Int) -> Bool {
        var one = [UnsafeRawPointer(bitPattern: UInt(id))]
        let found = CFArrayCreate(nil, &one, 1, nil).flatMap { CGWindowListCreateDescriptionFromArray($0) } as? [[String: Any]]
        return found?.first?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }
    /// 菜单栏那个窗口有多高，收着的也算
    static func height(in windows: [Tag], on display: CGRect) -> CGFloat? {
        windows.filter { $0.owner == "Window Server" && $0.name == "Menubar" && $0.layer >= 24 && $0.frame.width > 100 && (display.minX...display.maxX).contains($0.frame.midX) }
            .map(\.frame.height).max()
    }
    /// 系统设置里让菜单栏平时也自动隐藏
    static var hidesOnDesktop: Bool { CFPreferencesGetAppBooleanValue("_HIHideMenuBar" as CFString, kCFPreferencesAnyApplication, nil) }
    /// 菜单栏自己收走了：要么全屏，要么设了自动隐藏，而且屏幕上没有它的窗口
    static func isAway(in windows: [Tag], on display: CGRect, hidesOnDesktop: Bool = hidesOnDesktop) -> Bool {
        (hidesOnDesktop || isFullScreen(in: windows, on: display)) && offset(in: windows, on: display) == nil
    }
    static func isAway(on display: CGRect) -> Bool { isAway(in: windows().tags, on: display) }
    /// 菜单栏好好地待在原位：没收走，也没在滑
    static func isResting(in windows: [Tag], on display: CGRect, hidesOnDesktop: Bool = hidesOnDesktop) -> Bool {
        !(hidesOnDesktop || isFullScreen(in: windows, on: display)) || offset(in: windows, on: display) == 0
    }
    /// 看这一点所在的那块屏幕
    static func isAway(at point: CGPoint) -> Bool {
        var id: CGDirectDisplayID = 0, count: UInt32 = 0
        return CGGetDisplaysWithPoint(point, 1, &id, &count) == .success && count > 0 && isAway(on: CGDisplayBounds(id))
    }
}
