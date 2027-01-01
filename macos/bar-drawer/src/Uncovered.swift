// 没有幕布的时候怎么打开图标：没有「录屏」权限，或者拍不到、盖不住菜单栏。
// 这时菜单栏上看得见变化，不好看，但一定要打得开。
import AppKit

extension Serving {
    /// 延迟合上「»」的序号：半秒内又翻开别的图标时，旧的延迟清理作废，避免把新图标的「»」关掉
    private static var unspillToken = 0
    /// 找它真的露出来的图标，最多等一秒。测试时换成假的
    static var find: @Sendable ([pid_t], CGDirectDisplayID?) -> [IconPresser.Icon]? = { pids, display in
        func isSpilled() -> Bool { Overflow.arrow(on: display) != nil }
        if let icons = IconPresser.find(pids, within: 1, unseen: display.map { SystemBar.isAway(on: CGDisplayBounds($0)) } ?? false, unless: isSpilled) { return icons }
        // 问不出是不是真露着时，它报了图标就试着按
        let icons = IconPresser.icons(pids)
        return icons.isEmpty || isSpilled() ? nil : icons
    }
    /// 系统把它收进了「«」：替用户按一下再找。返回按没按到、找没找到。测试时换成假的
    static var unfold: @Sendable ([pid_t], CGDirectDisplayID?, Flag) -> (isOpened: Bool, icons: [IconPresser.Icon]?) = { pids, display, movedOn in
        Overflow.open(on: display, unless: movedOn) ? (true, IconPresser.find(pids, within: 1, unseen: true)) : (false, nil)
    }
    /// 直接只放回这一个。还露不出来，就请别人都让位。isTight：知道放不下，直接让位
    func exposeBare(on display: CGDirectDisplayID?, isTight: Bool = false) async -> [IconPresser.Icon]? {
        isOut = true
        let key = "\(display ?? 0)/\(id)", find = Self.find, unfold = Self.unfold
        /// 它可能刚重启过，每次都重新问
        var list: [pid_t] { Array(pids.union((engine.processes[id] ?? []).map(\.pid))) }
        if !isTight, !Backstage.needsRoom.contains(key) {
            engine.reveal(id)
            if let icons = await inBackground({ [list] in find(list, display) }) { return icons }
        }
        // 刘海右边放不下，系统就把它藏着，连位置都不报。宁可别的图标先消失一会儿，也要让它打得开
        guard !isOver else { return nil }
        engine.solo(id)
        guard engine.mode == .solo(id) else { return nil }
        madeRoom = true; engine.staged = true; Shelf.stepAside(true) // 归自己管，面板开着时引擎别到点就收
        Trace.add("\(id) 没有幕布，又放不下，先请别人让位") // 日志
        var icons = await inBackground { [list] in find(list, display) }
        if icons != nil { Backstage.needsRoom.insert(key); return icons }
        guard !isOver else { return nil }
        Trace.add("\(id) 还是放不下，替用户按系统的「«」") // 日志
        let done = await inBackground { [list, mind] in unfold(list, display, mind) }
        if done.isOpened { Self.unspillToken += 1; opened = display } // 没找到也要记得合上
        icons = done.icons
        if icons != nil { Backstage.needsRoom.insert(key) }
        return icons
    }
    /// 收回去，让了位的也请回来
    func putBack() {
        if madeRoom { engine.staged = false } // 先放手再收：占着的时候放回的开关不销账，用户之后自己关掉的会被当成折栏关的
        if isOut, engine.mode == .one(id) || engine.mode == .solo(id) { engine.fold() }
        if let display = opened {
            opened = nil; Self.unspillToken += 1; let token = Self.unspillToken
            Task { try? await Task.sleep(for: .milliseconds(500)); if Self.unspillToken == token { await inBackground { Overflow.close(on: display) } } }
        }
        if madeRoom { madeRoom = false; Shelf.stepAside(false) }
        isOut = false
    }
    /// 面板没关（用户钉住了）：别人先回来，它交给引擎守着，面板关掉后马上收回
    func leaveOpen() {
        if madeRoom { madeRoom = false; engine.staged = false; Shelf.stepAside(false); engine.reveal(id) }
        engine.baseline.subtract(Set(open.map(\.id))); engine.used = !open.isEmpty
    }
    /// 再点一下图标，把开着的关掉
    func shut() async {
        guard let icon, await !gone(within: 0) else { return }
        func press(_ item: AXItem) async { _ = await inBackground { AXUIElementSetMessagingTimeout(item.element, 0.5); return AXUIElementPerformAction(item.element, kAXPressAction as CFString) } }
        await press(icon.item)
        if await gone(within: 0.4) { return }
        // 刘海屏全屏，菜单栏已经收走，手里这个图标叫不动了：叫它出来，重新找到再点
        let spot = CGPoint(x: icon.frame.midX, y: icon.frame.midY), pids = Array(pids)
        guard let nudge = await Nudge.wake(NSScreen.screens.first { $0.frame.flipped.contains(spot) }, x: spot.x) else { return }
        if let now = await inBackground({ IconPresser.find(pids, within: 0.6, unseen: true) }), await !gone(within: 0) { await press(IconPresser.choose(now, 0.5).item); _ = await gone(within: 0.4) }
        nudge.finish()
    }
}
