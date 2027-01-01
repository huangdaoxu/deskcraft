// 菜单栏收着或者画面认不准时，用目标 App 自己报的 AX 元素点开。
import AppKit

extension Backstage {
    /// 有 App 打开或退出了，空地就变了：谁要别人让位、谁要按「«」，重新试过再记
    static func forgetRoom() { needsRoom = []; needsArrow = []; Serving.deaf = [] }
    /// 拍到一半菜单栏自己收走了，就等它回来接着拍
    func showWhenBack(_ id: String) async -> Bool {
        while await !show(id) {
            guard !isClosed, !Task.isCancelled, await isAway() else { return false }
            try? await Task.sleep(for: .milliseconds(Int(300 * rig.pace)))
        }
        return true
    }
    /// 放不下、被系统收进了「«」吗？正常的 0.15 秒就露面了，所以稍等一会儿再问；上回就要按的，早点问。
    /// 别人都让了位还放不下，就替用户按一下「«」。mayPress：只为拍照的不按，那一下动静太大
    func isStuck(_ id: String, mayPress: Bool) async -> Bool {
        let key = "\(rig.displayID)/\(id)", now = awakeTime(), wait = Self.needsArrow.contains(key) ? 0.15 : 0.35
        guard !isSpilled, now - shownAt > wait * rig.pace, now - askedAt > 0.1 * rig.pace else { return false }
        askedAt = now
        return await tryArrow(id, turn, mayPress: mayPress)
    }

    /// 两条路共用这一处。翻开以后，放不下的会排到刘海左边、App 菜单那一带，所以先把左边也盖上，两块都盖好了才按。
    /// 先找合着的「«」，盖好再找一次：等的工夫，系统可能已经翻开，用户也可能改了主意
    private func tryArrow(_ id: String, _ mine: Int, mayPress: Bool = true) async -> Bool {
        let token = stale
        guard stillOn(id, mine), await rig.spill(nil), stillOn(id, mine) else { return false }
        sawArrow = true
        if !isSolo || !mayPress { return true }
        guard pendingArrow == nil else { return false }
        let ready = await rig.protectOverflow(token)
        guard stillOn(id, mine) else { return false }
        cannotCoverArrow = !ready
        guard ready else { return false }
        let job = Task { [spill = rig.spill] in await spill(token) }
        pendingArrow = job
        let pressed = await job.value
        pendingArrow = nil
        if pressed { didSpill = true }
        guard pressed, stillOn(id, mine) else { return false }
        isSpilled = true
        isProven = false // 以前只核对过右边
        Self.needsArrow.insert("\(rig.displayID)/\(id)")
        Trace.add("\(id) 放不下，两边都盖好，替用户按了系统的「«」") // 日志
        return true
    }

    /// 合上时可能还在等 AX 回话，等到确实按过才合，不碰用户本来就翻开的。
    func arrowCleanup() -> (@MainActor () async -> Void)? {
        guard didSpill || pendingArrow != nil else { return nil }
        return { [pendingArrow, didSpill, close = rig.unspill] in
            let pressed = await pendingArrow?.value
            if didSpill || pressed == true { await close() }
        }
    }

    /// 即使 AX 只报一边，另一边也可能有图标。两边分别比，不能让中间一大段空白稀释差异。
    func checkedPlaces(_ places: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        guard isSpilled, let left = rig.leftCovering()?.area, let right = rig.covering()?.area else { return places }
        return places + [left, right].map { ($0.minX / rig.scale)...($0.maxX / rig.scale) }
    }

    /// 菜单栏自己收走了：它的窗口不在屏幕上，拍也拍不到，或者拍到的是空的
    func isAway() async -> Bool {
        guard await rig.isAway() else { return false }
        let bar = await rig.bar(), scale = rig.scale
        return await inBackground { bar.map { Runs($0, scale: scale).icons.isEmpty } ?? true }
    }
    /// 不看画面，让它上台：别人都让位，等它报的位置不变了就能按。
    func exposeUnseen(_ id: String) async -> [IconPresser.Icon]? {
        guard isMine, !Task.isCancelled else { return nil }
        turn += 1
        let mine = turn, start = awakeTime()
        if onStage != id { isSpilled = false; cannotCoverArrow = false }
        clearSlot()
        (onStage, shownAt, cleanAt) = (id, start, max(cleanAt, start + 0.30 * rig.pace))
        guard pose(.solo(id)) else { return nil }
        wentUnseen = true
        return await waitForIcons(id, mine, opened: isSpilled)
    }

    /// 翻开后 App 可能在刘海左边，甚至两边都有笔画。用稳定的 AX 元素打开，不用截图推算点击坐标。
    func waitForIcons(_ id: String, _ mine: Int, opened: Bool) async -> [IconPresser.Icon]? {
        let start = awakeTime()
        var last: [IconPresser.Icon] = [], from = start, presses = opened ? 1 : 0
        while awakeTime() < from + rig.pace {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 30 * rig.pace))))
            guard stillOn(id, mine), let now = await icons(id), stillOn(id, mine) else { return nil }
            // 它又合上才再按一次。翻开着的「»」不按。
            if now.isEmpty, presses < 2, awakeTime() > from + (presses == 0 ? 0.2 : 0.5) * rig.pace, await tryArrow(id, mine) {
                (presses, from, last) = (presses + 1, awakeTime(), [])
                continue
            }
            guard stillOn(id, mine) else { return nil }
            if !now.isEmpty, now == last, awakeTime() > from + 0.1 * rig.pace {
                if isSpilled, !isProven, await rig.isResting() {
                    guard stillOn(id, mine), await leaks(checkedPlaces(rig.spans(of: now)), for: id) != true, stillOn(id, mine) else { return nil }
                }
                guard stillOn(id, mine) else { return nil }
                Trace.add("\(id) 照它自己报的位置按，\(Trace.ms(start))，在 \(rig.spans(of: now).map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" }.joined(separator: " "))") // 日志
                return now
            }
            last = now
        }
        return nil
    }
}
