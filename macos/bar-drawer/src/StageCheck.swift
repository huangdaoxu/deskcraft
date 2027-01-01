// 幕布盖没盖住：放出图标、或者请别人让位以后，亲眼核对一遍。没盖住就马上停手。
// 看错了的代价很大：幕布一停，放不下的图标（比如 iStat Menus）就没法请别人让位，根本打不开。所以画面对不上时，还要问系统的窗口列表。
import AppKit

extension StageRig {
    /// 菜单栏上这几段刚变过。眼前看到的和幕布上画的不一样，就是没盖住。nil：菜单栏正在滑或者收走了，看不准。
    /// 各种菜单栏长什么样没法全料到，所以每次都亲眼核对一遍，不靠推断
    func isLeaking(_ places: [ClosedRange<Double>]) async -> Bool? {
        guard !places.isEmpty, covering() != nil else { return false }
        // 隔一会儿再看一次，两次都对不上才算：菜单栏刚滑回来的一两帧里，幕布还没跟上。
        // 两次都对不上，再问系统：幕布就在菜单栏上面，盖着的也是这一段，那就是我们看错了。看错过两回，每回都害得 iStat 打不开。
        // 真没盖住，先把幕布重新放到最上面，再看两次。放回去就好了的，不用停手
        for look in 0..<4 {
            if look == 2 {
                if isInside(places), await isOnTop() { Trace.add("画面对不上，但幕布好好地盖着，接着用"); return false } // 日志
                raise()
            }
            guard await isResting() else { return nil }
            guard await differs(places) else { return false }
            guard await isResting() else { return nil }
            // 被取消了就等不满这一会儿，第二次看到的还是刚才那一帧，不作数
            do { try await Task.sleep(for: .milliseconds(Int(max(5, 60 * pace)))) } catch { return nil }
        }
        Trace.add("放回最上面也没盖住")
        return true
    }
    /// 两个窗口必须真的接在一起。只拿左右端点画一个大框，缝里的漏光就查不出来了。
    private func isInside(_ places: [ClosedRange<Double>]) -> Bool {
        guard let area = covering()?.area else { return false }
        let left = leftCovering()?.area
        let start = left?.maxX == area.minX ? left?.minX ?? area.minX : area.minX
        return places.allSatisfy { $0.lowerBound >= start / scale - 4 && $0.upperBound <= area.maxX / scale + 4 }
    }
    private func differs(_ places: [ClosedRange<Double>]) async -> Bool {
        guard isInside(places) else { return true }
        let pieces = [leftCovering(), covering()].compactMap { $0 }
        guard let now = await view() else { return false }
        let scale = scale, height = barHeight, places = places.flatMap { Curtain.cut(ownCell, from: $0) }
        return await inBackground {
            pieces.contains { image, area in
                guard let live = now.cropping(to: area) else { return false }
                return places.contains { place in
                    let left = max(place.lowerBound, area.minX / scale), right = min(place.upperBound, area.maxX / scale)
                    return left < right && Curtain.changed(from: image, to: live, at: (left - area.minX / scale)...(right - area.minX / scale), scale: scale, height: height)
                }
            }
        }
    }
}

extension Backstage {
    /// 哪块屏幕上刚发现盖不住。换桌面、换屏幕以前不在后台拍，最多记一分钟：万一是看错了，不能一直不好用。用户点了的照样盖着开
    private static var leaky: [CGDirectDisplayID: (generation: Int, until: Double)] = [:]
    static func isLeaky(_ id: CGDirectDisplayID) -> Bool { leaky[id].map { $0.generation == Camera.generation && awakeTime() < $0.until } ?? false }
    /// 要在 Camera 忘掉旧相机以后调用
    static func blame(_ id: CGDirectDisplayID) { leaky[id] = (Camera.generation, awakeTime() + 60) }

    /// 这几段刚变过，眼前却也跟着变了：幕布没盖住，马上停手。nil：菜单栏自己收走了，看不出来，或者被打断。
    /// clicked：用户点的是它。这时停手，等于当着用户的面把菜单栏重来一遍，还不如盖着接着开，只是以后别在后台拍了
    func leaks(_ places: [ClosedRange<Double>], for clicked: String? = nil) async -> Bool? {
        let end = awakeTime() + rig.pace
        while !isClosed, !Task.isCancelled, awakeTime() < end {
            if let isLeaking = await rig.isLeaking(places) {
                if !isLeaking { return false }
                if isClosed || Task.isCancelled { break } // 用户点了别的，轮不到我来停手
                let note = "幕布没盖住 \(places.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" }.joined(separator: " "))" // 日志
                if let clicked { Trace.add("\(note)，先把 \(clicked) 打开") } else { giveUp(note) } // 日志
                Self.blame(rig.displayID)
                return clicked == nil
            }
            if await isAway() { break }
            try? await Task.sleep(for: .milliseconds(Int(max(5, 40 * rig.pace)))) // 正在滑，等它停下来
        }
        return nil
    }
    /// 常驻的和折栏自己都让位，拍一张空的，好认出后来多了谁。false：拍不到。nil：菜单栏自己收走了，或者被打断
    func clear(_ mine: Int, for clicked: String? = nil) async -> Bool? {
        guard mine == turn, isMine, !Task.isCancelled else { return nil }
        if isEmpty { return true }
        clearSlot()
        guard pose(.solo(nil)) else { return nil }
        // 开关拨了，图标要过一会儿才动；刚放出来就收掉的，最长要 0.85 秒才淡完。底图里还有它们，后面就认不出谁是新来的
        try? await Task.sleep(for: .milliseconds(Int(max(10, 200 * rig.pace, (cleanAt - awakeTime()) * 1000))))
        guard stillOn(nil, mine) else { return nil }
        let shot = await Self.still(rig.bar, scale: rig.scale, pace: rig.pace, while: { mine == turn })
        guard stillOn(nil, mine) else { return nil }
        // 拍到空的，不能拿来当底。菜单栏正在滑或者收走了，就不算拍不到
        guard let now = shot?.1, !now.icons.isEmpty else { return await rig.isResting() ? false : nil }
        if !now.isStill(since: front) { verified = true }
        // 少了哪几段。只比幕布管的那一截：一截屏系统就亮紫点，时钟跟着挪三点，它在幕布外面，挪了也不是没盖住。
        // 折栏自己那一格是幕布单独画的，也不比
        let span = front.changing(notch: rig.notch)
        let gone = front.list.filter { old in span.contains((old.start + old.end) / 2) && !now.list.contains { abs($0.start - old.start) < 2 } }.map { $0.start...$0.end }.filter { !(front.handle.map($0.contains) ?? false) }
        guard await leaks(gone, for: clicked) == false, stillOn(nil, mine) else { return nil }
        before = now
        isEmpty = true
        return true
    }
    /// 都收着的时候，菜单栏上却还看得见的：样子和拍过的一样，就在它自己报的地方，别的 App 又没说那是自己的。
    /// 说不准就是 nil：开场以前刚拨过开关，图标可能还没淡完；开场以后又拨过，画面早就变了。
    func outsiders(_ ids: [String]) async -> Set<String>? {
        func isStill() -> Bool { engine.writes == born.writes && born.at - engine.wroteAt > 1 && engine.pending.isDisjoint(with: ids) && engine.trying == nil && engine.fixing == nil }
        guard isStill() else { return nil }
        let seen = BarMap(front, faces: book.faces.filter { ids.contains($0.key) }).slots.compactMap { s in s.app.map { (id: $0, middle: (s.ink.lowerBound + s.ink.upperBound) / 2) } }.filter { canRead($0.id) }
        guard !seen.isEmpty else { return [] }
        let kept = engine.apps.filter { $0.isRunning && !ids.contains($0.id) && !engine.closed.contains($0.id) }.flatMap(\.pids)
        let others = rig.spans(of: await rig.icons(kept))
        var found: Set<String> = []
        for s in seen where !others.contains(where: { $0.contains(s.middle) }) {
            if rig.spans(of: await rig.icons((engine.processes[s.id] ?? []).map(\.pid))).contains(where: { $0.contains(s.middle) }) { found.insert(s.id) }
        }
        return isStill() ? found : nil
    }
}
