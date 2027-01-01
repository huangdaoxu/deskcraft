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
    /// 这几段都在幕布盖着的范围里
    private func isInside(_ places: [ClosedRange<Double>]) -> Bool {
        guard let area = covering()?.area else { return false }
        return places.allSatisfy { $0.lowerBound >= area.minX / scale - 4 && $0.upperBound <= area.maxX / scale + 4 }
    }
    private func differs(_ places: [ClosedRange<Double>]) async -> Bool {
        guard let (image, area) = covering(), let now = await view() else { return false }
        let scale = scale, height = barHeight, places = places.flatMap { Curtain.cut(ownCell, from: $0) }
        return await inBackground {
            guard let live = now.cropping(to: area) else { return false }
            return places.contains { place in
                let left = place.lowerBound - area.minX / scale, right = place.upperBound - area.minX / scale
                return left < -4 || right > area.width / scale + 4 || Curtain.changed(from: image, to: live, at: max(left, 0)...max(right, 0), scale: scale, height: height)
            }
        }
    }
}

extension Backstage {
    /// 哪块屏幕上刚发现盖不住。换桌面、换屏幕以前不再试，最多记一分钟：万一是看错了，不能一直不好用
    private static var leaky: [CGDirectDisplayID: (generation: Int, until: Double)] = [:]
    static func isLeaky(_ id: CGDirectDisplayID) -> Bool { leaky[id].map { $0.generation == Camera.generation && awakeTime() < $0.until } ?? false }
    /// 要在 Camera 忘掉旧相机以后调用
    static func blame(_ id: CGDirectDisplayID) { leaky[id] = (Camera.generation, awakeTime() + 60) }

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
