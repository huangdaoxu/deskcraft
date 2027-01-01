// 菜单栏自己收走以后（全屏，或者开了自动隐藏）：拍不到，也没人看得见，照样能替用户点开。
import AppKit

extension Backstage {
    /// 有 App 打开或退出了，空地就变了：谁要别人让位、谁要按「«」，重新试过再记
    static func forgetRoom() { needsRoom = []; needsArrow = [] }
    /// 拍到一半菜单栏自己收走了，就等它回来接着拍
    func showWhenBack(_ id: String) async -> Bool {
        while await !show(id) {
            guard !isClosed, !Task.isCancelled, await isAway() else { return false }
            try? await Task.sleep(for: .milliseconds(Int(300 * rig.pace)))
        }
        return true
    }
    /// 放不下、被系统收进了「«」吗？别人都已经让了位的话，顺手替用户按一下「«」，它就露出来了。一直在幕布后面，看不见。
    /// 正常的 0.15 秒就露面了，所以稍等一会儿再问；上回就要按的，早点问
    func isStuck(_ id: String) async -> Bool {
        let key = "\(rig.displayID)/\(id)", now = awakeTime(), wait = Self.needsArrow.contains(key) ? 0.15 : 0.35
        guard !isSpilled, now - shownAt > wait * rig.pace, now - askedAt > 0.1 * rig.pace else { return false }
        askedAt = now
        let stale = stale
        guard await rig.spill(isSolo ? stale : nil), !stale.isSet else { return false }
        if isSolo { (isSpilled, didSpill) = (true, true); Self.needsArrow.insert(key); Trace.add("\(id) 放不下，替用户按了系统的「«」") } // 日志
        return true
    }
    /// 菜单栏自己收走了：它的窗口不在屏幕上，拍也拍不到，或者拍到的是空的
    func isAway() async -> Bool {
        guard await rig.isAway() else { return false }
        let bar = await rig.bar(), scale = rig.scale
        return await inBackground { bar.map { Runs($0, scale: scale).icons.isEmpty } ?? true }
    }
    /// 不看画面，让它上台：别人都让位，等它报的位置不变了就能按。菜单栏收着时没有画面可看；画面上没认出它来时，也靠这个兜底
    func exposeUnseen(_ id: String) async -> [IconPresser.Icon]? {
        guard isMine, !Task.isCancelled else { return nil }
        turn += 1
        let mine = turn, start = awakeTime(), key = "\(rig.displayID)/\(id)"
        isSpilled = false; clearSlot()
        (onStage, shownAt, cleanAt) = (id, start, max(cleanAt, start + 0.30 * rig.pace))
        guard pose(.solo(id)) else { return nil }
        wentUnseen = true
        var last: [IconPresser.Icon] = [], from = start, presses = 0
        while awakeTime() < from + rig.pace {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 30 * rig.pace))))
            guard let now = await icons(id), mine == turn else { return nil }
            // 放不下，就替用户按「«」。它又合上了，就再按一次
            if now.isEmpty, presses < 2, awakeTime() > from + (presses == 0 ? 0.2 : 0.5) * rig.pace, await rig.spill(stale) {
                guard mine == turn else { return nil }
                (presses, from, last, didSpill) = (presses + 1, awakeTime(), [], true)
                continue
            }
            if !now.isEmpty, now == last, awakeTime() > from + (presses > 0 ? 0.25 : 0.1) * rig.pace { break }
            last = now
        }
        Trace.add("不看画面，\(id) 直接按，\(presses > 0 ? "按了 \(presses) 次系统的「«」，" : "")\(Trace.ms(start))，\(last.count) 个图标")
        if presses > 0, !last.isEmpty { Self.needsArrow.insert(key) }
        return last.isEmpty ? nil : last
    }
}
