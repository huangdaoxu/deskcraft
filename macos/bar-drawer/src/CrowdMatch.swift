// 一批图标一起露面时，从同一张截图里认出谁是谁。认错了，一格里就会出现别人的图标，所以宁可不认。
import AppKit

extension Backstage {
    /// 一批里认出来的一个：占哪一段，长什么样，和上一张比动没动
    struct CrowdItem: Sendable {
        let place: ClosedRange<Double>
        let run: Runs.Run
        let steady: Bool
    }

    /// 核对一整张截图的结果
    struct CrowdCheck: Sendable {
        let now: Runs
        let changedFromBefore: Bool
        let barStill: Bool
        let items: [String: CrowdItem]
    }

    /// 还是它吗。known 是它以前的样子，others 是别人的：像它，而且没有别人更像。
    /// 很宽的多半是数字，笔画每秒在变，宽度差不多就算像；两个都这么宽、分不出更像谁，就不认
    nonisolated static func isAlike(_ run: Runs.Run, _ known: Runs.Run, not others: [Runs.Run]) -> Bool {
        let off = run.difference(known)
        guard known.width > 60 else { return run.looksLike(known) && !others.contains { run.looksLike($0) && run.difference($0) < off } }
        func isWide(_ r: Runs.Run) -> Bool { r.width > 60 && abs(run.width - r.width) < 15 }
        return isWide(known) && !others.contains { isWide($0) && run.difference($0) <= off }
    }
    /// 同批的别人还在台上时，要剪的这一段真是它的吗。它可能已经被挤没了，报的还是老地方，现在站在那里的是别人
    nonisolated static func isOwn(_ run: Runs.Run, at place: ClosedRange<Double>, _ id: String, in crowd: CrowdState) -> Bool {
        guard let known = crowd.looks[id], isAlike(run, known, not: crowd.looks.filter { $0.key != id }.map(\.value)) else { return false }
        return crowd.places.allSatisfy { $0.key == id || !place.contains(($0.value.lowerBound + $0.value.upperBound) / 2) }
    }
    nonisolated static func overlap(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> Double { min(a.upperBound, b.upperBound) - max(a.lowerBound, b.lowerBound) }

    /// 把这批 App 各自报的位置，和截图里新冒出来的笔画一一配对。只留下没有疑问的。
    /// silent：这批里有人没报位置。冒出来的可能是他的，这时只认长得像自己的
    nonisolated static func matchCrowd(
        _ bar: CGImage,
        scale: CGFloat,
        before: Runs,
        frames: [String: [ClosedRange<Double>]],
        faces: [String: Runs.Run] = [:],
        silent: Bool = false,
        lastBar: Runs?,
        lastLooks: [String: Runs.Run]
    ) -> CrowdCheck {
        let now = Runs(bar, scale: scale), fresh = Runs.fresh(before: before, after: now)
        struct Claim { let place: ClosedRange<Double>, run: Runs.Run, runs: ClosedRange<Int> }
        var claims: [String: Claim] = [:]
        for (id, mine) in frames where !mine.isEmpty {
            // 报的位置和别人的叠着（相邻的本来就会碰到两点）：至少有一个报的是老地方，两个都不认
            if frames.contains(where: { other in other.key != id && mine.contains { a in other.value.contains { overlap(a, $0) > 4 } } }) { continue }
            let runs = now.list.indices.filter { i in mine.contains { $0.contains((now.list[i].start + now.list[i].end) / 2) } }
            // 每一段笔画都得是新冒出来的：常驻的会被挤到左边，正好站到别人报的老地方
            guard let first = runs.first, let last = runs.last, (first...last).allSatisfy(fresh.contains), let place = now.span(of: mine) else { continue }
            let run = now.joined(first, last), others = faces.filter { $0.key != id }.map(\.value)
            let isLikeOwn = faces[id].map { isAlike(run, $0, not: others) } ?? false
            if !isLikeOwn, silent || others.contains(where: run.looksLike) { continue }
            claims[id] = Claim(place: place, run: run, runs: first...last)
        }
        var items: [String: CrowdItem] = [:]
        for (id, c) in claims where !claims.contains(where: { $0.key != id && ($0.value.runs.overlaps(c.runs) || overlap($0.value.place, c.place) > 4) }) {
            let steady = lastLooks[id].map { abs($0.start - c.run.start) < 1 && abs($0.end - c.run.end) < 1 && $0.difference(c.run) < 0.03 } ?? false
            items[id] = CrowdItem(place: c.place, run: c.run, steady: steady)
        }
        return CrowdCheck(now: now, changedFromBefore: !now.isStill(since: before), barStill: lastBar.map { now.isStill(since: $0) } ?? false, items: items)
    }
}
