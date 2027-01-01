// 比较两张菜单栏截图，找出多出来的那个图标占了哪一段。只看画面，不需要知道图标是谁的。
import CoreGraphics
import Foundation

/// 透明底的菜单栏截图拆成一段一段有内容的地方，单位是点。
struct Runs: Sendable {
    struct Run: Equatable, Sendable {
        let start: Double, end: Double
        /// 缩小后的模样，用来认是不是同一个图标
        let print: [UInt8]
        /// 按透明度加权的水平重心（点），用来识别整像素边界没变、但亚像素还在回弹的微动
        let center: Double
        init(start: Double, end: Double, print: [UInt8], center: Double? = nil) {
            self.start = start; self.end = end; self.print = print; self.center = center ?? (start + end) / 2
        }
        var width: Double { end - start }
        /// 差多少：0 是一模一样，1 是毫无重合。只跟笔画的多少比，空白的地方再多也不会显得像。
        func difference(_ other: Run) -> Double {
            let apart = zip(print, other.print).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            return Double(apart) / Double(max(print.reduce(0) { $0 + Int($1) } + other.print.reduce(0) { $0 + Int($1) }, 1))
        }
        func looksLike(_ other: Run) -> Bool { abs(width - other.width) <= 1.5 && difference(other) < 0.15 }
    }
    let list: [Run]
    let scale: Double
    private let pixels: [UInt8], wide: Int, high: Int

    /// gap：隔开多少点算两段
    init(_ image: CGImage, scale: CGFloat, gap: Double = 5) {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        if w > 0, h > 0, let c = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        func filled(_ x: Int) -> Bool { stride(from: 0, to: h, by: 1).contains { pixels[($0 * w + x) * 4 + 3] > 40 } }
        var spans: [(Int, Int)] = []
        for x in 0..<w where filled(x) {
            if let last = spans.last, Double(x - last.1) <= gap * scale { spans[spans.count - 1].1 = x + 1 } else { spans.append((x, x + 1)) }
        }
        self.scale = scale; self.pixels = pixels; wide = w; high = h
        list = spans.map { Run(start: Double($0) / scale, end: Double($1) / scale, print: Self.thumb(pixels, w, h, $0, $1), center: Self.centroid(pixels, w, h, $0, $1, scale: Double(scale))) }
    }
    /// 这一段有墨像素的水平重心（点）
    private static func centroid(_ pixels: [UInt8], _ w: Int, _ h: Int, _ a: Int, _ b: Int, scale: Double) -> Double {
        var wx = 0.0, sum = 0.0
        pixels.withUnsafeBufferPointer { pixels in
            for y in 0..<h {
                let row = y * w * 4
                for x in a..<b {
                    let alpha = Double(pixels[row + x * 4 + 3])
                    wx += alpha * (Double(x) + 0.5); sum += alpha
                }
            }
        }
        return sum > 0 ? (wx / sum) / scale : Double(a + b) / (2 * scale)
    }
    /// 16×16 的缩略图，每格取平均的透明度和亮度
    static let side = 16
    private static func thumb(_ pixels: [UInt8], _ w: Int, _ h: Int, _ a: Int, _ b: Int) -> [UInt8] {
        var print: [UInt8] = []; print.reserveCapacity(side * side * 2)
        pixels.withUnsafeBufferPointer { pixels in
            for row in 0..<side { for column in 0..<side {
                let x0 = a + (b - a) * column / side, x1 = min(max(x0 + 1, a + (b - a) * (column + 1) / side), b), y0 = h * row / side, y1 = min(max(y0 + 1, h * (row + 1) / side), h)
                var alpha = 0, light = 0, n = 0
                for y in y0..<y1 { for x in x0..<x1 { let p = (y * w + x) * 4; alpha += Int(pixels[p + 3]); light += Int(pixels[p]) + Int(pixels[p + 1]) + Int(pixels[p + 2]); n += 1 } }
                print.append(UInt8(alpha / max(n, 1))); print.append(UInt8(light / max(n * 3, 1)))
            } }
        }
        return print
    }
    /// 从第 i 段到第 j 段当成一个图标
    func joined(_ i: Int, _ j: Int) -> Run {
        let a = Int((list[i].start * scale).rounded()), b = Int((list[j].end * scale).rounded())
        return Run(start: list[i].start, end: list[j].end, print: Self.thumb(pixels, wide, high, a, b), center: Self.centroid(pixels, wide, high, a, b, scale: scale))
    }
    /// 这一段里的笔画当成一个图标
    func run(in range: ClosedRange<Double>) -> Run? {
        let mine = list.indices.filter { range.contains((list[$0].start + list[$0].end) / 2) }
        return mine.first.map { joined($0, mine.last!) }
    }
    /// 落在这几段位置里的笔画，左右各留四点，不碰到旁边的
    func span(of frames: [ClosedRange<Double>]) -> ClosedRange<Double>? {
        let mine = list.indices.filter { i in frames.contains { $0.contains((list[i].start + list[i].end) / 2) } }
        guard let a = mine.first, let b = mine.last else { return nil }
        return max(list[a].start - 4, a > 0 ? list[a - 1].end + 1 : 0)...min(list[b].end + 4, b + 1 < list.count ? list[b + 1].start - 1 : width)
    }
    /// 翻开后，最大的空隙不再能分出 App 菜单和状态图标。按 AX 框找新笔画，左右都有时
    /// 保留上次的图，不把两份和中间的刘海剪进一格，也不靠左右猜哪一份在更新。
    func spillPlace(_ frames: [ClosedRange<Double>], before: Runs, edge: Double) -> ClosedRange<Double>? {
        guard let place = span(of: frames), let run = run(in: place),
              run.end <= edge || run.start >= edge else { return nil }
        for ink in list where place.contains((ink.start + ink.end) / 2) {
            guard !ink.isChevron, frames.contains(where: { $0.contains((ink.start + ink.end) / 2) }),
                  !before.list.contains(where: { abs($0.start - ink.start) < 2 && ink.looksLike($0) }) else { return nil }
        }
        return place
    }
    /// 翻开前后，刘海左边的菜单是否已经回到原位。不能只比 icons，它不一定包含左边。
    func leftRestored(before: Runs, edge: Double) -> Bool {
        let old = before.list.prefix { $0.end <= edge }, now = list.prefix { $0.end <= edge }
        return old.count == now.count && zip(old, now).allSatisfy { $0.start == $1.start && $0.end == $1.end }
    }
    /// 整张图当成一个图标，空的就是 nil
    var whole: Run? { list.isEmpty ? nil : joined(0, list.count - 1) }
    var width: Double { Double(wide) / scale }

    /// 折栏自己的图标的横坐标，知道的话就填上。它一定在右半边，拿来防止分错
    var handle: Double?
    /// 菜单栏右半边从哪里开始：最大的那段空白之后（刘海也在空白里）。左边是当前 App 的菜单。
    /// 屏幕左边到第一段内容也算一段空白：有的 App 没有菜单，全屏时左边整个是空的
    var iconsStart: Int {
        guard !list.isEmpty else { return 0 }
        func gap(_ i: Int) -> Double { list[i].start - (i > 0 ? list[i - 1].end : 0) }
        let last = handle.flatMap { x in list.lastIndex { $0.start - 2 <= x } } ?? list.count - 1
        return (0...last).max { gap($0) < gap($1) } ?? 0
    }
    var icons: [Run] { Array(list[iconsStart...]) }
    /// 最右边的日期和时钟占了几段：彼此挨得近，和左边的图标隔得远
    var clockCount: Int {
        let all = icons; var n = 1
        while n < all.count, all[all.count - n].start - all[all.count - n - 1].end < 14 { n += 1 }
        return min(n, all.count)
    }

    /// 图标进出时会动的那一段：从左右两边内容之间最大的空白（刘海在里面）开始，到日期左边为止。
    func changing(notch: Double?) -> ClosedRange<Double> {
        guard !list.isEmpty else { return (notch ?? 0)...(notch ?? 0) + 1 } // 菜单栏收走了，拍到的是空的
        let start = max(iconsStart > 0 ? list[iconsStart - 1].end + 8 : 0, notch ?? 0)
        let date = list.count - clockCount
        return start...max(start + 1, (date > iconsStart ? (list[date].start + list[date - 1].end) / 2 : list[date].start) - 1)
    }
    /// 收起来的图标放出来时能用的空地有多宽。放不下的会被系统藏起来
    func room(notch: Double?) -> Double { max((icons.first?.start ?? 0) - changing(notch: notch).lowerBound, 0) }
    /// 这一段的笔画是深色吗
    static func isDark(_ image: CGImage, _ run: Run, scale: CGFloat) -> Bool {
        guard let part = image.cropping(to: CGRect(x: run.start * scale, y: 0, width: run.width * scale, height: CGFloat(image.height))) else { return true }
        let only = Runs(part, scale: scale).whole?.print ?? []
        let alpha = stride(from: 0, to: only.count, by: 2).reduce(0) { $0 + Int(only[$1]) }, light = stride(from: 1, to: only.count, by: 2).reduce(0) { $0 + Int(only[$1]) }
        return light * 2 < alpha // 预乘过透明度，白字的亮度和透明度一样高，黑字接近 0
    }

    /// 放出一个图标前后各一张，返回它占的那一段；没有多出东西就是 nil。
    /// 两张里的图标按先后一个个配对，配不上的就是变化的地方。不看横坐标，所以别的图标挪了位置也不要紧。
    static func added(before: Runs, after: Runs) -> ClosedRange<Double>? {
        guard !before.icons.isEmpty, !after.icons.isEmpty else { return nil }
        let old = Array(before.icons.dropLast(before.clockCount)), new = after.icons, m = new.count - after.clockCount, n = old.count
        // 有「«」就是放不下了，系统收走了几个
        let crowded = new[..<m].contains(where: \.isChevron)
        var found: ClosedRange<Int>?, i0 = 0, j0 = 0
        func size(_ r: ClosedRange<Int>) -> Double { new[r.upperBound].end - new[r.lowerBound].start }
        for (i, j) in pairs(old, Array(new[..<m])) + [(n, m)] { // 上一对和这一对之间，两边各剩下的
            defer { i0 = i + 1; j0 = j + 1 }
            let fresh = (j0..<j).filter { !new[$0].isChevron }
            guard let a = fresh.first, let b = fresh.last else { continue }
            // 中间的空当没变宽：是同一个图标换了数字，不是多出来的
            let was = before.icons[i].start - (i0 > 0 ? old[i0 - 1].end : i > i0 ? old[i0].start : before.icons[i].start)
            let now = new[j].start - (j0 > 0 ? new[j0 - 1].end : new[a].start)
            if !crowded, now - was < 14 { continue }
            if found.map({ size($0) < size(a...b) }) ?? true { found = a...b }
        }
        guard let found else { return nil }
        let a = found.lowerBound, b = found.upperBound
        return max(new[a].start - 4, a > 0 ? new[a - 1].end + 1 : 0)...min(new[b].end + 4, b + 1 < new.count ? new[b + 1].start - 1 : after.width)
    }
    /// after 里哪几段是新冒出来的（在 list 里排第几）。原来就在的，被挤到旁边去了也认得出
    static func fresh(before: Runs, after: Runs) -> Set<Int> {
        let new = Array(after.icons.dropLast(after.clockCount)), kept = Set(pairs(Array(before.icons.dropLast(before.clockCount)), new).map(\.1))
        return Set(new.indices.filter { !kept.contains($0) && !new[$0].isChevron }.map { $0 + after.iconsStart })
    }
    /// 它说的那几段里，站着原来就在的图标（或者「«」、左边的菜单）：它说的是老地方，它自己并没露出来
    static func isTaken(_ frames: [ClosedRange<Double>], before: Runs, after: Runs) -> Bool {
        let fresh = fresh(before: before, after: after), start = after.iconsStart
        return after.list.indices.contains { i in
            let run = after.list[i]
            guard !fresh.contains(i), frames.contains(where: { $0.contains((run.start + run.end) / 2) }) else { return false }
            // 左边是菜单。菜单离得近时会分错，把新来的图标切走一截，所以要真的原来就在那儿
            return i >= start || before.list.contains { abs($0.start - run.start) < 2.5 && run.looksLike($0) }
        }
    }
    /// 按先后给两张图里的图标配对，返回（旧的第几个，新的第几个）
    private static func pairs(_ old: [Run], _ new: [Run]) -> [(Int, Int)] {
        let n = old.count, m = new.count
        // 配得上的记 2 分，位置也没动的记 3 分：好几个长得像时，不会错开一格去配。
        // 位置没动、样子略有出入的记 1 分，没有更像的才用它：1 倍屏上停在半个像素上，细字就糊了，和自己能差到 0.3
        let like = old.map { a in new.map { b in
            let isHere = abs(a.start - b.start) < 2.5
            return a.looksLike(b) ? isHere ? 3 : 2 : isHere && abs(a.width - b.width) <= 1.5 && a.difference(b) < 0.3 ? 1 : 0
        } }
        var most = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1) // 从这里往后最多能得几分
        for i in stride(from: n - 1, through: 0, by: -1) { for j in stride(from: m - 1, through: 0, by: -1) {
            most[i][j] = max(most[i + 1][j], most[i][j + 1], like[i][j] > 0 ? most[i + 1][j + 1] + like[i][j] : 0)
        } }
        var found: [(Int, Int)] = [], i = 0, j = 0
        while i < n, j < m {
            if like[i][j] > 0, most[i][j] == most[i + 1][j + 1] + like[i][j] { found.append((i, j)); i += 1; j += 1 } else if most[i + 1][j] >= most[i][j + 1] { i += 1 } else { j += 1 }
        }
        return found
    }
    /// 两次拍下来位置一样，就是不动了。时钟不算，它自己会跳。within：差多少点以内算一样
    func isStill(since last: Runs, within slack: Double = 1) -> Bool {
        let a = icons.dropLast(clockCount), b = last.icons.dropLast(last.clockCount)
        return a.count == b.count && zip(a, b).allSatisfy {
            abs($0.start - $1.start) < slack && abs($0.end - $1.end) < slack && (slack >= 1 || abs($0.center - $1.center) < slack * 0.2)
        }
    }
}

extension Runs.Run {
    /// 系统放不下时显示的「«」。按一下，藏着的露出来，它就掉个头变成「»」，也算。
    /// 每一行都是隔开的两笔，左右两条边一起先往一边走、再一起回来，间距不变。普通图标是一边鼓出去，另一边往回收。
    /// 只看重心往哪边偏不行：月亮、云朵、日历都会被认错，折栏就一直以为它们没露出来
    var isChevron: Bool {
        guard (10...16).contains(width) else { return false }
        let side = Runs.side
        var rows: [(left: Double, right: Double, isSplit: Bool)] = []
        for row in 0..<side {
            let cells = (0..<side).map { Double(print[(row * side + $0) * 2]) }, half = cells.max()! / 2
            guard cells.reduce(0, +) > 100, let first = cells.firstIndex(where: { $0 >= half }), let last = cells.lastIndex(where: { $0 >= half }) else { continue }
            // 边缘的深浅说明它盖住了那一格的多少，算到格子里面去
            let left = first > 0 ? Double(first) - (cells[first] - half) / max(cells[first] - cells[first - 1], 1) : 0
            let right = last < side - 1 ? Double(last) + (cells[last] - half) / max(cells[last] - cells[last + 1], 1) : Double(side - 1)
            rows.append((left, right, last - first > 3 && cells[first...last].min()! < half * 1.5))
        }
        let apart = rows.map { $0.right - $0.left }
        guard (3...12).contains(rows.count), rows.filter(\.isSplit).count * 3 >= rows.count * 2, apart.max()! - apart.min()! < 3.5 else { return false }
        return [1.0, -1].contains { way in
            let tip = rows.indices.min { way * (rows[$0].left + rows[$0].right) < way * (rows[$1].left + rows[$1].right) }!
            return [rows[0], rows[rows.count - 1]].allSatisfy { way * ($0.left - rows[tip].left) > 2 && way * ($0.right - rows[tip].right) > 2 }
        }
    }
}
