// 点开图标以后内容放在哪、照着弹的菜单像不像。和 Snapshots.swift 一起编译。
import SwiftUI
@testable import BarDrawer

private typealias Layout = BarDrawer.Layout // SwiftUI 里也有一个

extension Snapshots {
    static func menuShots() {
        placing(); finding(); copying(); cutting(); cells()
    }

    /// 弹出来的东西该放哪。坐标以主屏左上角为原点
    private static func placing() {
        let icon = CGRect(x: 940, y: 4, width: 205, height: 24), panel = CGRect(x: 931, y: 35, width: 301, height: 853)
        func layout(cell x: CGFloat) -> Layout { Layout(icon: icon, cell: CGRect(x: x, y: 44, width: 218, height: 34), row: CGRect(x: 846, y: 38, width: 460, height: 46), screen: CGRect(x: 0, y: 0, width: 1512, height: 982), barHeight: 33) }
        let l = layout(cell: 1021)
        check("面板放到那一条下面，对着点的那一格", l.spot(panel) == CGPoint(x: 1018.5, y: 89))
        check("靠近右边时往里挪，不出屏幕", layout(cell: 1290).spot(panel).x == 1205)
        check("太高放不下：贴着菜单栏放", l.spot(CGRect(x: 931, y: 35, width: 301, height: 900)).y == 35 && !l.fits(CGRect(x: 0, y: 0, width: 301, height: 900)))
        check("挂在菜单栏下面的才是面板，App 自己的大窗口不是", l.hangs(panel) && !l.hangs(CGRect(x: 300, y: 180, width: 860, height: 600)) && !l.hangs(CGRect(x: 100, y: 35, width: 300, height: 400)))
        // 图标还收着，直接按的：有的 App 会把面板开在屏幕顶上两个菜单栏高的地方
        var above = l; above.isResting = true; let high = CGRect(x: panel.minX, y: l.screen.minY - 41, width: panel.width, height: panel.height)
        check("收着直接按：开在屏幕顶上的也认得，知道露不全；平时不认", above.hangs(high) && above.isCut(high) && above.hangs(panel) && !above.isCut(panel) && !l.hangs(high) && !l.isCut(high))
        check("遮挡只挡菜单栏下面，不出屏幕", l.reach() == CGRect(x: 562, y: 33, width: 950, height: 949) && l.reach(100, 200) == CGRect(x: 942, y: 33, width: 201, height: 200))
        let three = [0.0, 40, 80].map { x in IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: CGRect(x: 900 + x, y: 4, width: 30, height: 24)) }
        check("一个 App 有三个图标：点在哪一段就是哪个", [0.1, 0.5, 0.95].map { IconPresser.choose(three, $0).frame.minX } == [900, 940, 980])

        // 气泡（NSPopover）：hangs、摆法 A 藏小三角 13 点、太高或那一条盖不住小三角时退回原放法、isCovered 只看身子、沿父链找 AXPopover
        let popIcon = CGRect(x: 722, y: 3, width: 36, height: 24), pop = CGRect(x: 607, y: 26, width: 266, height: 206)
        let popL = Layout(icon: popIcon, cell: CGRect(x: 624, y: 42, width: 34, height: 34), row: CGRect(x: 556, y: 36, width: 316, height: 46), screen: CGRect(x: 0, y: 0, width: 1024, height: 768), barHeight: 31)
        check("气泡顶在菜单栏下边（含刘海略偏上）：算 hangs", popL.hangs(pop) && Layout(icon: popIcon, cell: popL.cell, row: popL.row, screen: popL.screen, barHeight: 38).hangs(pop))
        let dummy = AXItem(element: AXUIElementCreateSystemWide())
        let spotA = popL.spot(pop, popover: true)
        let panelA = PanelOpener.Panel(id: 1, natural: pop, placed: CGRect(origin: spotA, size: pop.size), window: dummy, isPopover: true, isTucked: popL.canTuck(pop, at: spotA.x))
        check("气泡正常高度且那一条盖住小三角：藏进下边 13 点、身子紧贴且不隐去那一条", spotA == CGPoint(x: 508, y: 69) && panelA.isTucked && !panelA.body.intersects(popL.row))

        let tallPop = CGRect(x: 607, y: 26, width: 266, height: 720)
        let tallSpot = popL.spot(tallPop, popover: true)
        let tallPanel = PanelOpener.Panel(id: 2, natural: tallPop, placed: CGRect(origin: tallSpot, size: tallPop.size), window: dummy, isPopover: true, isTucked: popL.canTuck(tallPop, at: tallSpot.x))
        check("气泡太高放不下：退回贴菜单栏放，且隐去那一条", tallSpot.y == 33 && !tallPanel.isTucked && tallPanel.body.intersects(popL.row))

        let narrowRow = Layout(icon: popIcon, cell: CGRect(x: 624, y: 42, width: 34, height: 34), row: CGRect(x: 618, y: 36, width: 46, height: 46), screen: popL.screen, barHeight: 31)
        let narrowSpot = narrowRow.spot(pop, popover: true)
        check("那一条太窄盖不住小三角：退回放在那一条下面 5 点", narrowSpot == CGPoint(x: 508, y: 87) && !narrowRow.canTuck(pop, at: narrowSpot.x))

        let cornerRow = Layout(icon: popIcon, cell: popL.cell, row: CGRect(x: 730, y: 36, width: 120, height: 46), screen: popL.screen, barHeight: 31)
        check("小三角落在那一条圆角边缘盖不住：退回放在那一条下面 5 点", cornerRow.spot(pop, popover: true).y == 87 && !cornerRow.canTuck(pop, at: 508))

        let highRow = Layout(icon: popIcon, cell: popL.cell, row: CGRect(x: 556, y: 10, width: 316, height: 24), screen: popL.screen, barHeight: 31)
        check("那一条不在菜单栏下方时：不往上挤进菜单栏，退回原放法", !highRow.canTuck(pop, at: 508) && highRow.spot(pop, popover: true).y == 39)

        let fracRow = Layout(icon: popIcon, cell: popL.cell, row: CGRect(x: 556, y: 36.33333333333334, width: 316, height: 46), screen: popL.screen, barHeight: 31)
        let fracSpot = fracRow.spot(pop, popover: true)
        let fracPanel = PanelOpener.Panel(id: 4, natural: pop, placed: CGRect(origin: fracSpot, size: pop.size), window: dummy, isPopover: true, isTucked: true)
        check("小数坐标下气泡身子去掉四周 13 点空白后不误判压住那一条", fracPanel.body.width == 240 && !fracPanel.body.intersects(fracRow.row))

        let unmoved = PanelOpener.Panel(id: 3, natural: pop, placed: pop, window: nil, isPopover: true, isTucked: false)
        check("气泡挪不了留在原处：正常隐去那一条", unmoved.body.intersects(popL.row))

        let roles = [0: kAXStaticTextRole, 1: kAXGroupRole, 2: kAXPopoverRole, 3: kAXMenuBarRole, 10: kAXWindowRole, 20: kAXMenuItemRole, 21: kAXMenuRole]
        let parents = [0: 1, 1: 2, 2: 3, 10: 3, 20: 21, 21: 3], wanted = [kAXPopoverRole, kAXMenuRole]
        func climb(_ from: Int) -> Int? { PanelOpener.climb(from, to: wanted, role: { roles[$0] }, parent: { parents[$0] })?.0 }
        check("沿父元素链往上找：气泡、菜单都找得到，普通窗口两样都不是", climb(0) == 2 && climb(20) == 21 && climb(10) == nil)
        check("沿父元素链往上找：超过上限不死循环", PanelOpener.climb(0, to: wanted, role: { _ in kAXGroupRole }, parent: { $0 + 1 }) == nil)
        check("问不到时，分得清没回话和明确没有", [.cannotComplete, .noValue, .failure, .invalidUIElement].allSatisfy { PanelOpener.kind($0) == .busy } && [.apiDisabled, .attributeUnsupported, .notImplemented].allSatisfy { PanelOpener.kind($0) == .none })
        func verdict(_ k: PanelOpener.Kind, high: Bool = false, hangs: Bool = true, _ waited: Double = 0) -> PanelOpener.Verdict? { PanelOpener.verdict(k, isHigh: high, hangs: hangs, waited: waited) }
        check("面板的层级和菜单一样高、又刚冒出来还没登记：再看一眼，不当成菜单", verdict(.none, high: true, 0.02) == nil && verdict(.window(dummy), high: true, 0.03) == .move(dummy, isPopover: false))
        check("真是菜单的，马上就认", verdict(.menu, high: true) == .menu && verdict(.none, high: true, 0.4) == .menu)
        check("气泡能挪；App 自己的大窗口不管它", verdict(.popover(dummy)) == .move(dummy, isPopover: true) && verdict(.none, hangs: false) == .plain && verdict(.window(dummy), hangs: false) == .plain)
        check("一直没有把手：没回话的多等一会儿，再留在原处", verdict(.none, 0.4) == .stay && verdict(.busy, 0.4) == nil && verdict(.busy, 0.9) == .stay)
        check("点了以后等多久：回了话的照常，改了主意的少等；没回话的（头一次弹气泡很慢）一定多等", PanelOpener.patience(answered: true, changedMind: false) == 1.5 && PanelOpener.patience(answered: true, changedMind: true) == 0.6 && [true, false].allSatisfy { PanelOpener.patience(answered: false, changedMind: $0) >= 2 })
        check("关气泡只等 0.15 秒，普通面板等 0.45 秒，强关不等", Serving.dismissWait(clicked: true, isPopover: true) == 0.15 && Serving.dismissWait(clicked: true, isPopover: false) == 0.45 && Serving.dismissWait(clicked: false, isPopover: true) == 0 && Serving.dismissWait(clicked: false, isPopover: false) == 0)
    }

    private static let sample: [MenuEntry] = [
        MenuEntry(title: "正在运行", isEnabled: false), MenuEntry(title: "打开面板"), MenuEntry(isEnabled: false),
        MenuEntry(title: "设置…", key: ","), MenuEntry(title: "全部设置…", key: ",", flags: 2, isAlternate: true), MenuEntry(title: "自动更新", mark: "✓"),
        MenuEntry(title: "更多", children: [MenuEntry(title: "浏览"), MenuEntry(title: "管理", children: [MenuEntry(title: "清理")])]),
        MenuEntry(title: "强制退出", key: "Q", flags: 1),
    ]
    private static func finding() {
        func Step(_ i: Int, in level: [MenuEntry]) -> MenuEntry.Step { MenuEntry.Step.all(level)[i] }
        let more = sample[6].children!, deep = more[1].children!
        check("找到子菜单里的一项", MenuEntry.find([Step(6, in: sample), Step(1, in: more), Step(0, in: deep)], in: sample)?.title == "清理")
        let quit = Step(7, in: sample), rebuilt = [MenuEntry(title: "新来的")] + sample.dropFirst(3)
        check("菜单重做过、位置变了：按名字找", MenuEntry.find([quit], in: rebuilt)?.key == "Q")
        check("已经没有了：不乱按别的", MenuEntry.find([quit], in: sample.dropLast()) == nil)
        let twins = [MenuEntry(title: "文件", key: "1"), MenuEntry(title: "文件", key: "2"), MenuEntry(title: "关于")], second = Step(1, in: twins)
        check("两个同名的，选第二个就是第二个", MenuEntry.find([second], in: twins)?.key == "2" && MenuEntry.find([second], in: [MenuEntry(title: "上面多了一行")] + twins)?.key == "2")
        let live = [MenuEntry(title: "温度 45°"), MenuEntry(title: "风扇 1200 转")], fan = Step(1, in: live)
        check("名字里的数字跳了：还是它", MenuEntry.find([fan], in: [MenuEntry(title: "新来的"), MenuEntry(title: "温度 46°"), MenuEntry(title: "风扇 1350 转")])?.title == "风扇 1350 转")
        check("换成了别的项：不按", MenuEntry.find([fan], in: [MenuEntry(title: "温度 46°"), MenuEntry(title: "退出")]) == nil)
        let windows = ["窗口 1", "窗口 2", "窗口 3"].map { MenuEntry(title: $0) }
        check("只差数字的有好几项，选的那个没了：不按旁边的", MenuEntry.find([Step(1, in: windows)], in: ["窗口 1", "窗口 3", "窗口 4"].map { MenuEntry(title: $0) }) == nil)
        let many = (0..<2000).map { MenuEntry(title: "第 \($0) 条 剪贴的内容") }, start = awakeTime(); _ = MenuPopup(many).build()
        check("两千项的菜单也不卡", awakeTime() - start < 0.5)
        check("只有数字的项变了：分不清，不按", MenuEntry.find([Step(0, in: [MenuEntry(title: "123")])], in: [MenuEntry(title: "456")]) == nil)
        check("同名的又多了一个，分不清：不按", MenuEntry.find([second], in: [MenuEntry(title: "文件", key: "0")] + twins) == nil)
    }
    private static func copying() {
        let dot = NSImage(size: NSSize(width: 14, height: 18), flipped: false) { _ in true }
        let menu = MenuPopup(sample, pictures: ["打开面板": dot, "浏览": dot]).build(), i = menu.items
        check("一项不少，顺序一样", i.map(\.title) == sample.map(\.title) && i[2].isSeparatorItem && !i[2].isEnabled)
        check("灰的还是灰的，打勾的还打着勾", !i[0].isEnabled && i[1].isEnabled && i[5].state == .on && i[1].state == .off)
        check("快捷键一样", i[3].keyEquivalentModifierMask == .command && i[4].keyEquivalentModifierMask == [.command, .option] && i[4].isAlternate && i[7].keyEquivalent == "q" && i[7].keyEquivalentModifierMask == [.command, .shift])
        check("小图标带上，而且一定显示", i[1].image === dot && i[1].preferredImageVisibility == .visible && i[0].image == nil && i[6].submenu?.items[0].image == nil)
        check("系统的图标压在上面：这张不能用", Backstage.isCovered(929...1149, by: [CGRect(x: 979, y: 4.5, width: 49, height: 24)]))
        check("挨着、或者在别的屏幕上：不算压着", !Backstage.isCovered(929...1149, by: [CGRect(x: 869, y: 4.5, width: 64.5, height: 24), CGRect(x: 1145, y: 0, width: 30, height: 33), CGRect(x: 979, y: 982, width: 49, height: 24)]))
        let early = MenuPopup(sample); early.cancel()
        var end: MenuPopup.End?; Task { end = await early.pop(at: .zero) }; for _ in 0..<20 where end == nil { pump() }
        check("还没弹出来就收掉了：不弹，也不会一直等着", end != nil && end?.entry == nil)
        check("子菜单也在", i[6].submenu?.items.map(\.title) == ["浏览", "管理"] && i[6].submenu?.items[1].submenu?.items.map(\.title) == ["清理"])
    }

    /// 画一张假的菜单照片，再从里面把小图标抠出来
    private static func cutting() {
        let font = NSFont.menuFont(ofSize: 0), size = NSSize(width: 260, height: 24 * 6)
        func photo(paper: CGFloat, ink: CGFloat, marks: Bool) -> MenuPhoto {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor(white: paper, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
            func row(_ n: Int, _ title: String, image: NSColor? = nil, width: CGFloat = 0, tail: String = "", level: CGFloat? = nil) {
                let y = size.height - CGFloat(n + 1) * 24, start: CGFloat = marks ? 30 : 16, color = NSColor(white: level ?? ink, alpha: 1)
                if let image { image.setFill(); NSBezierPath(ovalIn: NSRect(x: start + 1, y: y + 6, width: width - 2, height: 12)).fill() }
                (title as NSString).draw(at: NSPoint(x: start + (image == nil ? 0 : width + 6), y: y + 4), withAttributes: [.font: font, .foregroundColor: color])
                (tail as NSString).draw(at: NSPoint(x: 225, y: y + 4), withAttributes: [.font: font, .foregroundColor: NSColor(white: (paper + ink) / 2, alpha: 1)])
            }
            row(0, "Go to the Dashboard", image: NSColor(white: ink, alpha: 1), width: 14); row(1, "Sign in / Sign up", image: .systemGreen, width: 14)
            row(2, "设置…", tail: "⌘,"); row(3, "退出 App", image: NSColor(white: ink, alpha: 1), width: 20, tail: "⌘Q")
            row(4, "停用的", image: NSColor(white: (paper + ink) / 2, alpha: 1), width: 14, level: (paper + ink) / 2); row(5, "Go up")
            NSGraphicsContext.restoreGraphicsState()
            return MenuPhoto(rep.cgImage!, corner: CGPoint(x: 500, y: 34), scale: 2)
        }
        for (name, paper, ink, marks) in [("浅色", 0.95, 0.1, false), ("深色，有打勾的", 0.2, 0.95, true)] {
            let p = photo(paper: paper, ink: ink, marks: marks)
            func cut(_ n: Int, _ title: String, tail: Bool = false) -> NSImage? { p.picture(title, in: CGRect(x: 500, y: 34 + CGFloat(n) * 24, width: 260, height: 24), marks: marks, tail: tail) }
            let plain = cut(0, "Go to the Dashboard"), color = cut(1, "Sign in / Sign up"), quit = cut(3, "退出 App", tail: true), off = cut(4, "停用的")
            check("\(name)：和字一个颜色的，跟着系统变色", plain?.size == NSSize(width: 14, height: 18) && plain?.isTemplate == true)
            check("\(name)：彩色的保留颜色", color?.size == NSSize(width: 14, height: 18) && color?.isTemplate == false)
            check("\(name)：右边有快捷键，图标宽一点，也量得准", quit?.size.width == 20 && quit?.isTemplate == true)
            check("\(name)：灰的那一项，图标不会变得更灰", off?.isTemplate == true && (off.flatMap(middle) ?? 0) > 240)
            check("\(name)：没有图标的不硬造", cut(2, "设置…", tail: true) == nil && cut(5, "Go up") == nil)
            check("\(name)：字对不上的不猜", cut(0, "Something much longer than that") == nil && cut(3, "退出这个 App", tail: true) == nil)
        }
    }
    /// 正中间那一点有多不透明
    private static func middle(_ image: NSImage) -> Int? {
        guard let c = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: c).colorAt(x: c.width / 2, y: c.height / 2).map { Int($0.alphaComponent * 255) }
    }

    /// 每一格在屏幕上的位置：面板和菜单都靠它对准
    private static func cells() {
        let model = ShelfModel(FoldEngine.preview(folded: true), all: false, numbers: false), row = ShelfPanel(ShelfView(model: model) { _ in }, model: model, stay: { 0 })
        row.setFrameOrigin(NSPoint(x: 700, y: 890)); for _ in 0..<3 { row.layoutIfNeeded(); row.displayIfNeeded(); pump() }
        let ids = model.apps.map(\.id), rects = ids.compactMap { row.rect(of: $0) }
        check("每一格都知道自己在哪，从左到右，都在那一条里面", rects.count == ids.count && zip(rects, rects.dropFirst()).allSatisfy { $0.maxX <= $1.minX + 0.5 } && rects.allSatisfy { row.frame.insetBy(dx: -1, dy: -1).contains($0) })
        check("点在哪一格就是哪个", ids.allSatisfy { row.app(at: NSPoint(x: row.rect(of: $0)!.midX, y: row.rect(of: $0)!.midY)) == $0 } && row.app(at: NSPoint(x: 10, y: 10)) == nil)
        check("那一条比遮挡高，遮挡比系统菜单高", row.level > Cover.level && Cover.level > .popUpMenu)
        row.isCovered = true; let gone = row.alphaValue == 0; row.isCovered = false
        check("要让地方时隐去，之后再出来", gone && row.alphaValue == 1)
    }
}
