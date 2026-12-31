// 菜单栏自己收走以后（全屏，或者开了自动隐藏）：拍不到，也没人看得见，照样能替用户点开。
import AppKit

extension Backstage {
    /// 拍到一半菜单栏自己收走了，就等它回来接着拍
    func showWhenBack(_ id: String) async -> Bool {
        while await !show(id) {
            guard !isClosed, !Task.isCancelled, await isAway() else { return false }
            try? await Task.sleep(for: .milliseconds(Int(300 * rig.pace)))
        }
        return true
    }
    /// 菜单栏自己收走了：它的窗口不在屏幕上，拍也拍不到，或者拍到的是空的
    func isAway() async -> Bool {
        guard await rig.isAway() else { return false }
        let bar = await rig.bar(), scale = rig.scale
        return await inBackground { bar.map { Runs($0, scale: scale).icons.isEmpty } ?? true }
    }
    /// 这几段刚变过，眼前却也跟着变了：幕布没盖住，马上停手。nil：菜单栏自己收走了，看不出来，或者被打断
    func leaks(_ places: [ClosedRange<Double>]) async -> Bool? {
        let end = awakeTime() + rig.pace
        while !isClosed, !Task.isCancelled, awakeTime() < end {
            if let isLeaking = await rig.isLeaking(places) {
                if !isLeaking { return false }
                if isClosed || Task.isCancelled { break } // 用户点了别的，轮不到我来停手
                giveUp("幕布没盖住 \(places.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" }.joined(separator: " "))") // 日志
                Self.blame(rig.displayID)
                return true
            }
            if await isAway() { break }
            try? await Task.sleep(for: .milliseconds(Int(max(5, 40 * rig.pace)))) // 正在滑，等它停下来
        }
        return nil
    }
    /// 菜单栏收着的时候让它上台。没有画面可看，也没人看得见，所以别人都让位，等它报的位置不变了就能按。
    func exposeUnseen(_ id: String) async -> [IconPresser.Icon]? {
        guard isMine, !Task.isCancelled else { return nil }
        turn += 1
        let mine = turn, start = awakeTime()
        clearSlot()
        (onStage, shownAt, cleanAt) = (id, start, max(cleanAt, start + 0.30 * rig.pace))
        guard pose(.solo(id)) else { return nil }
        wentUnseen = true
        var last: [IconPresser.Icon] = []
        while awakeTime() < start + rig.pace {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 30 * rig.pace))))
            guard let now = await icons(id), mine == turn else { return nil }
            if !now.isEmpty, now == last, awakeTime() > start + 0.1 * rig.pace { break }
            last = now
        }
        Trace.add("菜单栏收着，\(id) 直接按，\(Trace.ms(start))，\(last.count) 个图标")
        return last.isEmpty ? nil : last
    }
}
