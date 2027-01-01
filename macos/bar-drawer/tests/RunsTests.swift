// 比对菜单栏截图的测试：自己画假的菜单栏，不截屏。和 src/Runs.swift 一起编译。
import AppKit
@testable import BarDrawer

@main struct RunsTests {
    nonisolated(unsafe) static var failed = 0
    static func check(_ name: String, _ ok: Bool) { print(ok ? "通过" : "失败", name); if !ok { failed += 1 } }

    /// 一个假图标：宽度，和一个决定花纹的数字。chevron 是系统的「«」，opened 是按过以后的「»」。symbol 是系统自带的图标，很多 App 直接拿来用
    enum Icon { case plain(Double, Int), text(Double, Int), chevron, opened, symbol(String) }
    static func width(_ i: Icon) -> Double { switch i { case .plain(let w, _), .text(let w, _): w; case .chevron, .opened: 12.5; case .symbol(let name): Double(symbol(name)?.size.width ?? 0) } }
    static func symbol(_ name: String, _ size: Double = 13, _ weight: NSFont.Weight = .regular) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight)) }
    /// 单独画一个系统自带的图标，看会不会被当成「«」。画不出来是 nil
    static func isArrow(_ name: String, _ size: Double, _ weight: NSFont.Weight, scale: Int, high: Int) -> Bool? {
        guard let image = symbol(name, size, weight), let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60 * scale, pixelsHigh: high * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: 60, height: high)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 30 - image.size.width / 2, y: (Double(high) - image.size.height) / 2, width: image.size.width, height: image.size.height))
        NSGraphicsContext.restoreGraphicsState()
        return Runs(rep.cgImage!, scale: CGFloat(scale)).whole?.isChevron
    }
    /// 从右往左排，每个之间隔 20 点；左边画几个 App 菜单
    /// over：在这个位置再叠一个系统的提示标志，49 点宽
    static func bar(_ icons: [Icon], ink: NSColor = .black, nudge: Double = 0, over: Double? = nil, menus: [Double] = [20, 54, 125, 170]) -> CGImage {
        let w = 1512, h = 33, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * 2, pixelsHigh: h * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        ink.set(); for x in menus { NSRect(x: x, y: 10, width: 24, height: 13).fill() }
        var x = 1490.0
        for (n, icon) in icons.reversed().enumerated() {
            let wide = width(icon); x -= wide
            let at = x - (n == 0 ? nudge : 0)
            switch icon {
            case .plain(_, let seed): // 不同的数字，格子摆法不同
                for k in 0..<9 where (seed >> k) & 1 == 1 { NSRect(x: at + wide * Double(k % 3) / 3, y: 8 + Double(k / 3) * 6, width: wide / 3, height: 6).fill() }
                NSRect(x: at, y: 7, width: wide, height: 1).fill()
            case .text(_, let seed): // 分成好几段，每段花纹不同，后面几段是会变的数字，像 iStat
                let looks = [0b000111010, 0b010010111, 0b111101000, 0b001001111, 0b100100111, 0b010111000, 0b111000101, 0b000101111, 0b110000110, 0b011110000]
                for k in 0..<Int((wide + 12) / 30) {
                    let look = looks[k > 3 ? 4 + (k * 3 + seed * 5) % 6 : k], left = at + Double(k) * 30
                    for n in 0..<9 where (look >> n) & 1 == 1 { NSRect(x: left + Double(n % 3) * 6, y: 8 + Double(n / 3) * 6, width: 6, height: 6).fill() }
                    NSRect(x: left, y: 7, width: 18, height: 1).fill()
                }
            case .symbol(let name): symbol(name).map { $0.draw(in: NSRect(x: at, y: 16.5 - $0.size.height / 2, width: $0.size.width, height: $0.size.height)) }
            case .chevron:
                for d in [0.0, 6.0] {
                    let p = NSBezierPath(); p.move(to: NSPoint(x: at + d + 6, y: 11)); p.line(to: NSPoint(x: at + d + 0.8, y: 16.5)); p.line(to: NSPoint(x: at + d + 6, y: 22)); p.lineWidth = 1.5; p.stroke()
                }
            case .opened:
                for d in [0.0, 6.0] {
                    let p = NSBezierPath(); p.move(to: NSPoint(x: at + d + 0.8, y: 11)); p.line(to: NSPoint(x: at + d + 6, y: 16.5)); p.line(to: NSPoint(x: at + d + 0.8, y: 22)); p.lineWidth = 1.5; p.stroke()
                }
            }
            x -= 20
        }
        if let over { NSColor.black.withAlphaComponent(0.7).setFill(); NSBezierPath(roundedRect: NSRect(x: over, y: 4.5, width: 49, height: 24), xRadius: 12, yRadius: 12).fill() }
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }
    static func added(_ a: [Icon], _ b: [Icon], nudge: Double = 0) -> ClosedRange<Double>? { Runs.added(before: Runs(bar(a), scale: 2), after: Runs(bar(b, nudge: nudge), scale: 2)) }
    /// 找到的那段正好包住这么宽的图标，左右各留四点
    static func fits(_ r: ClosedRange<Double>?, _ w: Double, right: Double) -> Bool {
        guard let r else { return false }
        let left = r.lowerBound + 4, end = r.upperBound - 4
        return abs(end - right) < 1.5 && abs(left - (right - w)) < 1.5
    }

    static func main() {
        let a = Icon.plain(17, 0b101010101), b = Icon.plain(16, 0b110011010), c = Icon.plain(20, 0b011101001), wifi = Icon.plain(17, 0b111010010), center = Icon.plain(14, 0b101101101), clock = Icon.text(108, 1)
        let meter = Icon.text(198, 2), pill = Icon.plain(49, 0b111111111)
        let base = [pill, a, b, c, wifi, center, clock]
        // 全屏里有的 App 没有菜单，左边整个是空的；或者菜单很长，和图标几乎连着，最大的空隙反而在图标中间
        let bare = Runs(bar([a, b, c, wifi, center, clock], menus: []), scale: 2)
        check("左边没有菜单：右边的图标一个都不漏，整段都盖得住", bare.iconsStart == 0 && bare.icons.count >= 6 && bare.changing(notch: nil).lowerBound == 0 && bare.room(notch: nil) > 800)
        var tight = Runs(bar([a, b, c, wifi, center, clock], menus: Array(stride(from: 20.0, to: 1180, by: 36))), scale: 2)
        let mine = tight.list.lastIndex { $0.start < 1490 - 108 - 20 - 14 - 20 - 17 - 20 - 20 }!
        tight.handle = tight.list[mine].start + 3
        check("最大的空隙在折栏图标右边：不算数，折栏自己一定在图标那一半", tight.iconsStart <= mine)
        let taken: [Double] = [108, 20, 14, 20, 17, 20], slot = 1490 - taken.reduce(0, +) // wifi 左边那个图标的右边界
        check("没有变化", added(base, base) == nil && added(base, base, nudge: 3) == nil)
        check("多出一个窄的，左边的整体往左挪", fits(added(base, [pill, a, b, c, .plain(18, 0b100111100), wifi, center, clock]), 18, right: slot))
        check("多出一个宽的，里面有好几段空白", fits(added(base, [pill, a, b, c, meter, wifi, center, clock]), 198, right: slot))
        check("放不下，左边几个被系统收进「«」", fits(added(base, [pill, .chevron, meter, wifi, center, clock], nudge: 3), 198, right: slot))
        check("左边全被收走，只剩「«」", fits(added([a, b, c, wifi, center, clock], [.chevron, meter, wifi, center, clock]), 198, right: slot))
        // 真机上按下「«」以后：系统的「3」让开，被藏的两个露出来，箭头掉头变成「»」
        check("按了「«」，它和别的图标一起露出来：找的是它，不把「»」算进去", fits(added([pill, a, b, wifi, center, clock], [a, meter, .opened, b, wifi, center, clock], nudge: 3), 198, right: 1490 - 108 - 20 - 14 - 20 - 17 - 20 - 16 - 20 - 12.5 - 20))
        check("排在最左边的也找得到", added(base, [.plain(18, 0b100111100)] + base) != nil)
        // 上一个图标还没退场就拍了「收起前」那张
        check("收起前那张里混进别的图标，也不会把旁边的一起剪进来", fits(added([pill, a, b, c, .plain(22, 0b110101011), wifi, center, clock], [pill, .plain(18, 0b100111100), a, b, c, wifi, center, clock]), 18, right: slot - 17 - 20 - 16 - 20 - 20 - 20))
        check("常驻的那个数字变了，不算多出来的", added([pill, a, .text(198, 1), wifi, center, clock], [pill, a, .text(198, 2), wifi, center, clock]) == nil)
        check("常驻的数字在变，同时多出一个，找对那一个", fits(added([pill, a, .text(108, 1), c, wifi, center, clock], [pill, a, .text(108, 2), c, .plain(18, 0b100111100), wifi, center, clock]), 18, right: slot))
        check("被系统收走了几个、什么都没多：没有", added(base, [pill, .chevron, wifi, center, clock]) == nil)
        // 1 倍屏上，常驻的文字图标停在半个像素上，细字就糊了。它还在老地方，不是新来的。云主机上真出过错的那次差 1.5 点
        func words(_ shift: Double, arrow: Bool) -> CGImage {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 31, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.black.set(); for x in [20.0, 54, 125, 170] { NSRect(x: x, y: 9, width: 24, height: 13).fill() }
            func write(_ t: String, _ x: Double) { t.draw(at: NSPoint(x: x, y: 8), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]) }
            write("FIXED", 710 + shift); write("BAR", 751 + shift); write("Fri 1 Jan", 892)
            NSRect(x: 822, y: 9, width: 13, height: 13).fill(); NSRect(x: 858, y: 11, width: 13, height: 9).fill()
            if arrow { symbol("chevron.left.2")!.draw(at: NSPoint(x: 649, y: 10), from: .zero, operation: .sourceOver, fraction: 1) }
            NSGraphicsContext.restoreGraphicsState()
            return rep.cgImage!
        }
        let sharp = Runs(words(0, arrow: true), scale: 1), off = [0.5, 1, 1.5].map { Runs(words($0, arrow: false), scale: 1) }
        check("常驻的文字图标挪了一点点：还是它，不是新来的", sharp.icons.contains(where: \.isChevron) && off.allSatisfy { Runs.added(before: $0, after: sharp) == nil && Runs.fresh(before: $0, after: sharp).isEmpty })
        // 原来的被挤到左边，新来的正好站在它的老位置、宽度也差不多：新来的是谁得分得清
        let alone = Runs(bar([.symbol("bell.fill"), wifi, center, clock]), scale: 2), joined = Runs(bar([.symbol("bell.fill"), .symbol("lock.fill"), wifi, center, clock]), scale: 2)
        check("新图标站到了别人的老位置：认得出谁是新来的", Runs.fresh(before: alone, after: joined) == [joined.iconsStart + 1])

        // 普通图标不能当成「«」：当成了，折栏就一直以为它没露出来，反复等，别的图标也跟着停住
        let common = ["cloud", "cloud.fill", "moon", "moon.fill", "calendar", "bell", "bell.fill", "clock", "bolt.fill", "drop", "drop.fill", "flame", "heart", "star", "mic", "speaker.wave.2", "headphones", "airpods", "battery.75", "keyboard", "lock", "key", "eye", "paperplane", "tray", "folder", "doc.on.clipboard", "link", "globe", "network", "wifi", "play.fill", "forward.fill", "backward.fill", "arrow.clockwise", "arrow.right", "arrow.up.right", "at", "bubble.left", "message.fill", "cup.and.saucer", "display", "cpu", "gauge", "sun.max", "scissors", "camera", "phone", "map", "location.fill", "person", "cart", "tag", "pin", "1.square", "2.square", "1.calendar", "31.calendar", "ear", "chevron.left", "chevron.right"]
        var mistaken: [String] = [], missed: [String] = [], drawn = 0
        for (scale, high) in [(2, 33), (2, 24), (1, 24)] {
            for size in [13.0, 15] { for name in common { if let arrow = isArrow(name, size, .medium, scale: scale, high: high) { drawn += 1; if arrow { mistaken.append(name) } } } }
            for name in ["chevron.left.2", "chevron.right.2"] { for size in [12.0, 13, 14, 15] { for weight in [NSFont.Weight.medium, .semibold, .bold] where isArrow(name, size, weight, scale: scale, high: high) != true { missed.append("\(name) \(size) \(scale)x") } } }
        }
        check("月亮、云朵、日历这些普通图标，不会被当成「«」 画了 \(drawn) 个 \(Set(mistaken).sorted())", drawn > 300 && mistaken.isEmpty)
        check("系统画的「«」和「»」，粗细大小不同都认得出 \(missed)", missed.isEmpty)
        // 系统真画的，从折栏拍到的画面里原样抄下来：真机 27.3.1 刘海屏（2 倍），云主机 27.0.1（1 倍）
        func real(_ width: Double, _ rows: [[UInt8]]) -> Runs.Run {
            var print = [UInt8](repeating: 0, count: Runs.side * Runs.side * 2)
            for (i, row) in rows.enumerated() { for (j, ink) in row.enumerated() { print[((i + 5) * Runs.side + j) * 2] = ink } }
            return Runs.Run(start: 0, end: width, print: print)
        }
        let arrows = [
            real(13, [[0, 0, 0, 0, 0, 6, 63, 122, 44, 0, 0, 0, 1, 46, 114, 66], [0, 0, 0, 42, 121, 189, 158, 79, 3, 0, 28, 104, 180, 176, 97, 9], [56, 123, 178, 143, 80, 20, 0, 15, 108, 171, 155, 94, 32, 0, 0, 0],
                      [43, 127, 203, 153, 74, 10, 0, 10, 109, 188, 170, 92, 20, 0, 0, 0], [0, 0, 2, 69, 147, 192, 131, 52, 0, 0, 51, 131, 191, 149, 70, 1], [0, 0, 0, 0, 0, 19, 90, 150, 47, 0, 0, 0, 10, 72, 141, 74]]),
            real(12.5, [[100, 121, 59, 5, 0, 0, 0, 28, 130, 100, 24, 0, 0, 0, 0, 0], [9, 84, 163, 187, 116, 39, 0, 0, 40, 119, 197, 161, 82, 14, 0, 0], [0, 0, 0, 23, 83, 146, 177, 119, 49, 0, 0, 48, 111, 167, 155, 91],
                        [0, 0, 0, 12, 78, 157, 200, 122, 37, 0, 0, 36, 113, 186, 167, 87], [0, 57, 136, 192, 143, 65, 1, 0, 14, 92, 171, 183, 109, 32, 0, 0], [109, 148, 86, 17, 0, 0, 0, 29, 156, 126, 51, 3, 0, 0, 0, 0]]),
            real(12, [[0, 0, 0, 0, 0, 0, 44, 142, 51, 51, 0, 0, 2, 2, 83, 144], [0, 0, 0, 49, 171, 171, 210, 92, 4, 4, 2, 89, 209, 209, 174, 52], [54, 54, 177, 205, 85, 85, 2, 4, 95, 95, 213, 167, 46, 46, 0, 0], [229, 229, 237, 23, 0, 0, 0, 62, 250, 250, 177, 0, 0, 0, 0, 0],
                      [29, 29, 146, 222, 117, 117, 12, 0, 64, 64, 186, 198, 77, 77, 0, 0], [0, 0, 0, 25, 140, 140, 223, 123, 14, 14, 0, 58, 180, 180, 204, 82], [0, 0, 0, 0, 0, 0, 22, 111, 41, 41, 0, 0, 0, 0, 52, 114]]),
            real(12, [[134, 134, 98, 6, 0, 0, 0, 33, 146, 146, 59, 0, 0, 0, 0, 0], [39, 39, 158, 218, 104, 104, 8, 0, 77, 77, 198, 186, 65, 65, 0, 0], [0, 0, 0, 34, 152, 152, 220, 110, 8, 8, 0, 70, 192, 192, 192, 69], [0, 0, 0, 0, 0, 0, 147, 250, 93, 93, 0, 0, 9, 9, 219, 245],
                      [0, 0, 0, 61, 184, 184, 200, 79, 0, 0, 6, 102, 216, 216, 161, 40], [66, 66, 190, 195, 73, 73, 0, 7, 108, 108, 219, 156, 36, 36, 0, 0], [107, 107, 66, 0, 0, 0, 0, 27, 115, 115, 31, 0, 0, 0, 0, 0]]),
        ]
        check("系统真画的「«」和「»」，两个版本、两种屏幕都认得出 \(arrows.map(\.isChevron))", arrows.allSatisfy(\.isChevron))
        check("多出来的是云朵、月亮：找得到，位置也对", ["cloud.fill", "moon.fill"].allSatisfy { name in
            let found = added([a, wifi, center, clock], [.symbol(name), a, wifi, center, clock]), middle = 1490 - 108 - 20 - 14 - 20 - 17 - 20 - 17 - 20 - width(.symbol(name)) / 2
            return found.map { abs(($0.lowerBound + $0.upperBound) / 2 - middle) < 2 && $0.upperBound - $0.lowerBound > 16 } ?? false
        })
        // 认图标：拿单独拍的样子去对整条菜单栏
        func face(_ i: Icon) -> Runs.Run { Runs(bar([i, clock]), scale: 2).icons.first! }
        let whole = Runs(bar([pill, a, meter, b, wifi, center, clock]), scale: 2)
        let long = { let r = Runs(bar([meter, clock]), scale: 2); return r.joined(r.iconsStart, r.list.count - r.clockCount - 1) }()
        let map = BarMap(whole, faces: ["pill": face(pill), "a": face(a), "b": face(b), "meter": long, "missing": face(c)])
        check("每一段认出是谁的，从左到右（\(map.slots.map { $0.app ?? "系统" })）", map.slots.map(\.app) == ["pill", "a", "meter", "b", nil, nil, nil])
        check("认不出的不硬认", !map.apps.contains("missing"))
        check("相邻两格紧挨着，拼起来不缺不重", zip(map.slots, map.slots.dropFirst()).allSatisfy { abs($0.end - $1.start) < 0.01 })
        let changed = { let r = Runs(bar([.text(198, 0), clock]), scale: 2); return r.joined(r.iconsStart, r.list.count - r.clockCount - 1) }()
        check("数字变过的也认得出（差 \(String(format: "%.2f", changed.difference(long)))）", BarMap(whole, faces: ["meter": changed]).apps == ["meter"])
        // 能读到位置时按位置认；放不下的那个，系统报的位置压在别人上面
        let ink = map.slots.map(\.ink), around = { (r: ClosedRange<Double>) in (r.lowerBound - 9)...(r.upperBound + 9) }
        let placed = BarMap(whole, faces: [:], frames: ["x": [around(ink[0])], "y": [around(ink[1])], "wide": [around(ink[2])], "hidden": [(ink[1].lowerBound - 30)...(ink[1].upperBound + 9)]])
        check("按读到的位置认，不用拍过（\(placed.slots.map { $0.app ?? "系统" })）", placed.slots.map(\.app) == ["x", "y", "wide", nil, nil, nil, nil])
        let icons = whole.icons, near = { (r: Runs.Run) in (r.start - 9)...(r.end + 9) }
        check("按读到的位置剪：左右各留四点", whole.span(of: [near(icons[1])]) == (icons[1].start - 4)...(icons[1].end + 4))
        check("放了两个图标的一起剪，那里没东西就没有", whole.span(of: [near(icons[0]), near(icons[1])]) == (icons[0].start - 4)...(icons[1].end + 4) && whole.span(of: [300...330]) == nil)
        let span = Runs(bar(base), scale: 2).changing(notch: 848.5)
        check("幕布从刘海右边盖到日期左边", span.lowerBound == 848.5 && span.upperBound > 1362 && span.upperBound < 1382)
        // 换了人以后，系统的提示标志从右边滑到左边，中途压在 meter 身上
        func slide(_ x: Double) -> Runs { Runs(bar([meter, wifi, center, clock], over: x), scale: 2) }
        let settled = slide(900)
        check("系统的标志正从图标上滑过：不算静止，不拍", !slide(1160).isStill(since: slide(1200)) && !slide(1100).isStill(since: slide(1160)) && !settled.isStill(since: slide(930)))
        check("滑到位、不动了：可以拍", slide(900).isStill(since: settled))
        let free = Runs(bar(base), scale: 2), first = free.icons.first!.start
        check("刘海右边还空着多少，算得出放不放得下", abs(free.room(notch: 848.5) - (first - 848.5)) < 1 && free.room(notch: first + 5) == 0)
        check("没有刘海时，从 App 菜单右边开始盖", Runs(bar(base), scale: 2).changing(notch: nil).lowerBound < 210)
        func dark(_ ink: NSColor) -> Bool { let i = bar(base, ink: ink), r = Runs(i, scale: 2); return Runs.isDark(i, r.icons.last!, scale: 2) }
        check("分得清深色字和浅色字", dark(.black) && !dark(.white))
        backdropTests(base: base, addedIcon: .plain(18, 0b100111100), slot: slot)
        print(failed == 0 ? "全部通过" : "\(failed) 项失败"); exit(failed == 0 ? 0 : 1)
    }

    /// 造带底色的菜单栏：透明底、不透明灰底（带底部透明行）、半透明底、不透明黑底，以及彩色图标和渐变非纯色底
    static func backdropTests(base: [Icon], addedIcon: Icon, slot: Double) {
        let w = 1512 * 2, h = 33 * 2
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        func pixels(_ img: CGImage) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: img.width * img.height * 4)
            CGContext(data: &px, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4, space: srgb, bitmapInfo: info)!.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
            return px
        }
        /// 把透明底图标图叠到指定每行底色上（bottomClear：最底两行留透明，模拟 30pt 菜单栏配 31pt 条）
        func over(_ fg: CGImage, rowColor: (Int) -> (CGFloat, CGFloat, CGFloat, CGFloat)) -> CGImage {
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            for y in 0..<h {
                let (r, g, b, a) = rowColor(y)
                ctx.setFillColor(CGColor(colorSpace: srgb, components: [r, g, b, a])!)
                // CGContext 原点在左下，行号 y=0 是顶部
                ctx.fill(CGRect(x: 0, y: h - 1 - y, width: w, height: 1))
            }
            ctx.draw(fg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return ctx.makeImage()!
        }
        /// 把 peel 出来的图标叠回 fill，和原图逐像素比，返回最大通道差
        func maxRoundTripDiff(_ raw: CGImage, _ res: Backdrop.Result) -> Int {
            guard let fill = res.fill else { return 999 }
            let ctx = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8, bytesPerRow: raw.width * 4, space: srgb, bitmapInfo: info)!
            ctx.interpolationQuality = .none
            ctx.draw(fill, in: CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
            ctx.draw(res.image, in: CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
            let a = pixels(raw), b = pixels(ctx.makeImage()!)
            return zip(a, b).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
        }
        /// 在透明底菜单栏上再画两个彩色半透明抗锯齿图标，验证彩色保真
        func withColors(_ fg: CGImage) -> CGImage {
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            ctx.draw(fg, in: CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(CGColor(colorSpace: srgb, components: [0.15, 0.78, 0.35, 1])!)
            ctx.fillEllipse(in: CGRect(x: 920 * 2, y: 8 * 2, width: 16 * 2, height: 16 * 2))
            ctx.setFillColor(CGColor(colorSpace: srgb, components: [0.95, 0.3, 0.1, 0.65])!)
            ctx.fillEllipse(in: CGRect(x: 950 * 2, y: 8 * 2, width: 16 * 2, height: 16 * 2))
            return ctx.makeImage()!
        }

        let clearBefore = bar(base, ink: .black), clearAfter = bar([base[0], base[1], base[2], base[3], addedIcon, base[4], base[5], base[6]], ink: .black)
        let refBefore = Runs(clearBefore, scale: 2), refAfter = Runs(clearAfter, scale: 2)

        // 1. 透明底原样返回
        let rClear = Backdrop.peel(clearBefore)
        check("去底色：透明底原样返回，fill 为 nil", rClear.fill == nil && !rClear.isNonUniform && rClear.image === clearBefore)

        // 2. 不透明灰底（顶部有微弱竖向渐变、最底两行透明）与半透明底：切出一样的段、一样的样子、叠回去最多差 1
        let opaqueGrey: (Int) -> (CGFloat, CGFloat, CGFloat, CGFloat) = { y in y >= h - 2 ? (0, 0, 0, 0) : (0.855 - CGFloat(y) * 0.0005, 0.855 - CGFloat(y) * 0.0005, 0.855 - CGFloat(y) * 0.0005, 1) }
        let semiGrey: (Int) -> (CGFloat, CGFloat, CGFloat, CGFloat) = { _ in (0.92, 0.92, 0.92, 0.55) }
        for (name, bg) in [("不透明灰底", opaqueGrey), ("半透明底", semiGrey)] {
            let rawB = over(clearBefore, rowColor: bg), rawA = over(clearAfter, rowColor: bg)
            let pB = Backdrop.peel(rawB), pA = Backdrop.peel(rawA)
            let runsB = Runs(pB.image, scale: 2), runsA = Runs(pA.image, scale: 2)
            let sameCount = runsB.icons.count == refBefore.icons.count && runsA.icons.count == refAfter.icons.count
            let sameLooks = zip(runsB.icons, refBefore.icons).allSatisfy { abs($0.start - $1.start) <= 1 && abs($0.end - $1.end) <= 1 && $0.difference($1) < 0.08 }
            let found = Runs.added(before: runsB, after: runsA)
            let darkOK = Runs.isDark(pB.image, runsB.icons.last!, scale: 2)
            let colorRaw = over(withColors(clearBefore), rowColor: bg)
            let colorDiff = maxRoundTripDiff(colorRaw, Backdrop.peel(colorRaw))
            check("去底色（\(name)）：切出同样的段与样子、找对新增图标、深色字判断对", pB.fill != nil && !pB.isNonUniform && sameCount && sameLooks && fits(found, 18, right: slot) && darkOK)
            check("去底色（\(name)）：彩色和抗锯齿图标叠回底色最多差 1（实测 \(colorDiff)）", colorDiff <= 1)
        }

        // 3. 不透明黑底 + 浅色字（全屏深色菜单栏）
        let whiteBefore = bar(base, ink: .white), whiteAfter = bar([base[0], base[1], base[2], base[3], addedIcon, base[4], base[5], base[6]], ink: .white)
        let darkBg: (Int) -> (CGFloat, CGFloat, CGFloat, CGFloat) = { _ in (0.08, 0.08, 0.08, 1) }
        let pDarkB = Backdrop.peel(over(whiteBefore, rowColor: darkBg)), pDarkA = Backdrop.peel(over(whiteAfter, rowColor: darkBg))
        let rDarkB = Runs(pDarkB.image, scale: 2), rDarkA = Runs(pDarkA.image, scale: 2)
        let darkColorRaw = over(withColors(whiteBefore), rowColor: darkBg)
        let darkColorDiff = maxRoundTripDiff(darkColorRaw, Backdrop.peel(darkColorRaw))
        check("去底色（不透明黑底浅色字）：认出全部图标且识别为浅色字", pDarkB.fill != nil && rDarkB.icons.count == refBefore.icons.count && fits(Runs.added(before: rDarkB, after: rDarkA), 18, right: slot) && !Runs.isDark(pDarkB.image, rDarkB.icons.last!, scale: 2))
        check("去底色（不透明黑底浅色字）：叠回底色最多差 1（实测 \(darkColorDiff)）", darkColorDiff <= 1)

        // 4. 横向彩色渐变（非纯色底，没有任何像素占到三成）：标记 isNonUniform、不强行去底
        let gradCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
        for x in 0..<w {
            let t = CGFloat(x) / CGFloat(w)
            gradCtx.setFillColor(CGColor(colorSpace: srgb, components: [t, 1 - t, 0.5, 1])!)
            gradCtx.fill(CGRect(x: x, y: 0, width: 1, height: h))
        }
        let gradImg = gradCtx.makeImage()!
        let rGrad = Backdrop.peel(gradImg)
        check("去底色（非纯色横向渐变）：标 isNonUniform 且原样返回", rGrad.isNonUniform && rGrad.fill == nil && rGrad.image === gradImg)

        // 5. ScreenCaptureKit 原生 BGRA（byteOrder32Little | premultipliedFirst）透明底与不透明底
        let bgraInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let bgraClearCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: bgraInfo)!
        bgraClearCtx.draw(clearBefore, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bgraClear = bgraClearCtx.makeImage()!
        let rBgraClear = Backdrop.peel(bgraClear)
        let bgraOpaqueCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: bgraInfo)!
        bgraOpaqueCtx.draw(over(clearBefore, rowColor: opaqueGrey), in: CGRect(x: 0, y: 0, width: w, height: h))
        let bgraOpaque = bgraOpaqueCtx.makeImage()!
        let rBgraOpaque = Backdrop.peel(bgraOpaque)
        check("去底色（BGRA 格式）：透明底原样快速返回、不透明底正常剥离", rBgraClear.fill == nil && !rBgraClear.isNonUniform && rBgraClear.image === bgraClear && rBgraOpaque.fill != nil && maxRoundTripDiff(bgraOpaque, rBgraOpaque) <= 1)
    }
}
