// 刘海屏上开着全屏、菜单栏收着时，系统谁的图标都不报，连一直露着的也不报，想点也找不到（27.3.1 真机量的）。
// 鼠标一碰屏幕顶边，0.1 秒后就全报了，菜单栏也露出来。用鼠标点开折叠栏的，本来就碰过；用快捷键打开的没有，就替他碰一下，点开后再把鼠标放回原处。
import AppKit

@MainActor final class Nudge {
    private let home: CGPoint, top: CGPoint
    private var isDone = false
    private init(_ home: CGPoint, _ top: CGPoint) { (self.home, self.top) = (home, top) }

    /// 菜单栏收着才碰。用不着、碰了也没出来，都是 nil。用完要 finish()。
    /// x：碰在顶边的哪里。row：弹出来的那一条，鼠标本来就在上面的，碰完马上回去
    static func wake(_ screen: NSScreen?, x: CGFloat, row: CGRect = .null) async -> Nudge? {
        guard let screen, screen.hasNotch, let home = CGEvent(source: nil)?.location else { return nil }
        let bounds = CGDisplayBounds(screen.displayID)
        guard await inBackground({ SystemBar.isAway(on: bounds) }) else { return nil }
        // 直着上去，回来就还在原来那一格
        let isOver = row.contains(home), nudge = Nudge(home, CGPoint(x: isOver ? home.x : x, y: bounds.minY))
        nudge.move(nudge.top)
        guard await nudge.waits(for: bounds) else { nudge.finish(); return nil }
        // 菜单栏露出来以后，鼠标停在那一条上，它就不收。收了就再碰一次，这回等点开了才回去
        if isOver {
            nudge.move(home); try? await Task.sleep(for: .milliseconds(150))
            if await inBackground({ SystemBar.isAway(on: bounds) }) { nudge.move(nudge.top); _ = await nudge.waits(for: bounds) }
        }
        Trace.add("菜单栏收着，替用户碰了一下屏幕顶边")
        return nudge
    }
    /// 放回原处。用户自己动过鼠标了，就不管
    func finish() {
        guard !isDone else { return }
        isDone = true
        if let now = CGEvent(source: nil)?.location, hypot(now.x - top.x, now.y - top.y) < 3 { move(home) }
    }
    private func waits(for bounds: CGRect) async -> Bool {
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(20))
            if await inBackground({ !SystemBar.isAway(on: bounds) }) { return true }
        }
        return false
    }
    private func move(_ p: CGPoint) {
        CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
}
