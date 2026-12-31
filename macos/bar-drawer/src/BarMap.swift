// 认出菜单栏上哪一段是谁的图标：能读到位置就按位置，读不到就拿单独拍过的样子去对现在的截图。
import CoreGraphics

struct BarMap: Equatable {
    /// 一格。相邻两格紧挨着，拼起来和菜单栏上一样宽
    struct Slot: Equatable {
        /// 谁的图标。nil 是收不了的：系统图标、时钟和折栏自己
        let app: String?
        let start: Double, end: Double
        /// 真正有笔画的那一段
        let ink: ClosedRange<Double>
    }
    private(set) var slots: [Slot] = []
    var apps: Set<String> { Set(slots.compactMap(\.app)) }

    init() {}
    /// faces：应该在菜单栏上的那些 App，各自拍过的样子。frames：读到的位置，没有权限时是空的
    init(_ bar: Runs, faces: [String: Runs.Run], frames: [String: [ClosedRange<Double>]] = [:]) {
        let all = bar.list, first = bar.iconsStart, end = all.count - bar.clockCount
        guard first < all.count else { return }
        var owner = [String?](repeating: nil, count: all.count)
        for i in first..<max(first, end) {
            let middle = (all[i].start + all[i].end) / 2
            // 放不下的图标，系统报的位置都停在同一个地方，会压在别人上面：几个都说是自己的，谁的正中间最近就是谁的
            let claims = frames.flatMap { id, spans in spans.filter { $0.contains(middle) }.map { (id: id, off: abs(($0.lowerBound + $0.upperBound) / 2 - middle)) } }
            owner[i] = claims.min { ($0.off, $0.id) < ($1.off, $1.id) }?.id
        }
        // 先找一模一样的。剩下的可能换了数字、多了红点，再放宽一点找
        for loose in [false, true] {
            var found: [(cost: Double, id: String, from: Int, to: Int)] = []
            for (id, face) in faces where !owner.contains(id) {
                let slack = loose ? max(3, face.width * 0.12) : 1.5
                for i in first..<max(first, end) {
                    var j = i
                    while j < end, owner[j] == nil, all[j].end - all[i].start <= face.width + slack {
                        if all[j].end - all[i].start >= face.width - slack {
                            let cost = bar.joined(i, j).difference(face)
                            if cost < (loose ? 0.22 : 0.12) { found.append((cost, id, i, j)) }
                        }
                        j += 1
                    }
                }
            }
            // 最像的先认，认过的不再给别人
            for m in found.sorted(by: { ($0.cost, $0.id) < ($1.cost, $1.id) }) where !owner.contains(m.id) && owner[m.from...m.to].allSatisfy({ $0 == nil }) {
                for k in m.from...m.to { owner[k] = m.id }
            }
        }
        var spans: [(app: String?, from: Int, to: Int)] = []
        for i in first..<all.count {
            // 日期和时钟挨得近，算一格
            if let last = spans.last, owner[i] == last.app, owner[i] != nil || all[i].start - all[last.to].end < 14 { spans[spans.count - 1].to = i } else { spans.append((owner[i], i, i)) }
        }
        for (n, s) in spans.enumerated() {
            let left = n > 0 ? (all[spans[n - 1].to].end + all[s.from].start) / 2 : max(all[s.from].start - 8, first > 0 ? all[first - 1].end : 0)
            let right = n + 1 < spans.count ? (all[s.to].end + all[spans[n + 1].from].start) / 2 : min(all[s.to].end + 8, bar.width)
            slots.append(Slot(app: s.app, start: left, end: right, ink: all[s.from].start...all[s.to].end))
        }
    }
}
