// 系统的菜单栏现在在哪：露着、正在滑，还是自己收走了。全屏时鼠标一离开顶边，它就收走。
// 看窗口列表就知道：菜单栏是 Window Server 的一个窗口，叫 Menubar；全屏时 WindowManager 会多一个窗口，叫 Fullscreen Backdrop。
// 刘海屏上它不滑走，留在原地，由 MenuBarAgent 拿一条一样大的黑窗口压在上面。
// 读窗口名字要「录屏」权限。读不到、或者苹果改了名字，就当菜单栏一直在。
import AppKit

enum SystemBar {
    /// 一个窗口是谁的、叫什么、在哪。以主屏左上角为原点，下同
    struct Tag: Sendable { let owner: String, name: String, layer: Int, onScreen: Bool, frame: CGRect; var alpha = 1.0, id = 0 }

    /// 只问这几个窗口现在怎么样。比列出全部窗口快得多，可以盯得很紧
    static func tags(of ids: [Int]) -> [Tag] {
        var list = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        let found = CFArrayCreate(nil, &list, list.count, nil).flatMap { CGWindowListCreateDescriptionFromArray($0) } as? [[String: Any]]
        return found?.compactMap { Tag($0, unknown: false) } ?? []
    }
    /// 屏幕上现在的窗口，只问系统一次：bars 给幕布看谁投了阴影，tags 用来找菜单栏。all：连看不见的也要
    static func windows(all: Bool = false) -> (bars: [BarWindow], tags: [Tag]) {
        let raw = CGWindowListCopyWindowInfo(all ? .optionAll : .optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        var bars: [BarWindow] = [], tags: [Tag] = []
        bars.reserveCapacity(raw.count)
        tags.reserveCapacity(raw.count)
        for w in raw {
            guard let tag = Tag(w) else { continue }
            if let pid = w[kCGWindowOwnerPID as String] as? pid_t, tag.id != 0 {
                bars.append(BarWindow(id: tag.id, pid: pid, layer: tag.layer, alpha: tag.alpha, width: tag.frame.width, height: tag.frame.height, x: tag.frame.minX, y: tag.frame.minY))
            }
            tags.append(tag)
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
        let bar = windows.first { w in
            w.onScreen && w.alpha > 0.05 && w.owner == "Window Server" && w.name == "Menubar" && w.layer >= 24
                && w.frame.width > 100 && w.frame.height > 10 && (display.minX...display.maxX).contains(w.frame.midX)
                && w.frame.maxY > display.minY + 1 && w.frame.minY < display.minY + 40
        }
        return bar.flatMap { isMasked($0, in: windows) ? nil : $0 }
    }
    /// 被系统拿黑条压住了
    private static func isMasked(_ bar: Tag, in windows: [Tag]) -> Bool { windows.contains { $0.onScreen && $0.alpha > 0.05 && $0.covers(bar) } }
    /// 菜单栏会自己收走：开着全屏，或者正被黑条压着（读不到窗口名字时只能看这个）
    static func hides(in windows: [Tag], on display: CGRect) -> Bool {
        isFullScreen(in: windows, on: display) || all(in: windows, on: display).contains { $0.onScreen && isMasked($0, in: windows) }
    }
    /// 屏幕最上面一截有哪些窗口，从上到下。排查幕布没盖住时用
    static func atTop(of display: CGRect) -> String {
        windows().tags.filter { $0.layer >= 20 && $0.frame.intersects(CGRect(x: display.minX, y: display.minY, width: display.width, height: 20)) && $0.frame.height < 200 }
            .map { "\($0.owner)/\($0.name)#\($0.id) 层\($0.layer) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))×\(Int($0.frame.height)) \(Int($0.alpha * 100))%" }.joined(separator: " | ") // 日志
    }
    /// 这块屏幕上所有叫菜单栏的窗口，收着的也算。每个空间各有一个，同一时刻只有一个露着
    static func all(in windows: [Tag], on display: CGRect) -> [Tag] {
        windows.filter {
            $0.owner == "Window Server" && $0.name == "Menubar" && $0.layer >= 24 && $0.frame.width > 100
                && (display.minX...display.maxX).contains($0.frame.midX) && abs($0.frame.minY - display.minY) < 150 // 上面那块屏幕的不算
        }
    }
    /// 要盯住菜单栏收没收走，得看这些窗口：它自己，和压在它上面的黑条
    static func watched(in windows: [Tag], on display: CGRect) -> [Int] {
        let bars = all(in: windows, on: display)
        return (bars + windows.filter { w in bars.contains { w.covers($0) } }).map(\.id)
    }
    /// 菜单栏那个窗口有多高，收着的也算
    static func height(in windows: [Tag], on display: CGRect) -> CGFloat? { all(in: windows, on: display).map(\.frame.height).max() }
    /// 系统设置里让菜单栏平时也自动隐藏
    static var hidesOnDesktop: Bool { CFPreferencesGetAppBooleanValue("_HIHideMenuBar" as CFString, kCFPreferencesAnyApplication, nil) }
    /// 菜单栏自己收走了：要么全屏，要么设了自动隐藏，而且屏幕上没有它的窗口
    static func isAway(in windows: [Tag], on display: CGRect, hidesOnDesktop: Bool = hidesOnDesktop) -> Bool {
        (hidesOnDesktop || hides(in: windows, on: display)) && offset(in: windows, on: display) == nil
    }
    static func isAway(on display: CGRect) -> Bool { isAway(in: windows().tags, on: display) }
    /// 菜单栏好好地待在原位：没收走，也没在滑
    static func isResting(in windows: [Tag], on display: CGRect, hidesOnDesktop: Bool = hidesOnDesktop) -> Bool {
        !(hidesOnDesktop || hides(in: windows, on: display)) || offset(in: windows, on: display) == 0
    }
    /// 正在换桌面空间：两条菜单栏一起横着滑
    static func isSliding(in windows: [Tag], on display: CGRect) -> Bool {
        windows.contains { $0.onScreen && $0.owner == "Window Server" && $0.name == "Menubar" && abs($0.frame.minY - display.minY) < 2 && abs($0.frame.width - display.width) < 2 && abs($0.frame.minX - display.minX) > 4 && $0.frame.intersects(display) }
    }
    /// 看这一点所在的那块屏幕
    static func isAway(at point: CGPoint) -> Bool {
        var id: CGDirectDisplayID = 0, count: UInt32 = 0
        return CGGetDisplaysWithPoint(point, 1, &id, &count) == .success && count > 0 && isAway(on: CGDisplayBounds(id))
    }
}

private extension SystemBar.Tag {
    /// 是不是系统拿来压住菜单栏的那条黑窗口
    func covers(_ bar: SystemBar.Tag) -> Bool { owner == "MenuBarAgent" && layer > bar.layer && frame.insetBy(dx: -2, dy: -2).contains(bar.frame) }
    /// unknown：系统没说它在不在屏幕上时，当它在不在
    init?(_ w: [String: Any], unknown: Bool = true) {
        guard let b = w[kCGWindowBounds as String] as? [String: Any] else { return nil }
        self.init(
            owner: w[kCGWindowOwnerName as String] as? String ?? "",
            name: w[kCGWindowName as String] as? String ?? "",
            layer: w[kCGWindowLayer as String] as? Int ?? 0,
            onScreen: w[kCGWindowIsOnscreen as String] as? Bool ?? unknown,
            frame: CGRect(x: b["X"] as? Double ?? 0, y: b["Y"] as? Double ?? 0, width: b["Width"] as? Double ?? 0, height: b["Height"] as? Double ?? 0),
            alpha: w[kCGWindowAlpha as String] as? Double ?? 1,
            id: w[kCGWindowNumber as String] as? Int ?? 0
        )
    }
}
