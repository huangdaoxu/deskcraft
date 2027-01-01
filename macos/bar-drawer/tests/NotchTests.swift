// 刘海屏、菜单栏又很满：iStat Menus 这样的宽图标要别人让位才露得出来。用户真机上出过的毛病都在这里。
import AppKit

@MainActor enum NotchTests {
    typealias Scene = CrowdTests.Scene
    /// 眼前的样子：幕布那一截是拉上时拍的，别处是现在的
    static func covered(_ live: CGImage, by front: CGImage, _ span: ClosedRange<Double>) -> CGImage {
        let c = CGContext(data: nil, width: live.width, height: live.height, bitsPerComponent: 8, bytesPerRow: live.width * 4, space: CrowdTests.space, bitmapInfo: CrowdTests.info)!
        c.draw(live, in: CGRect(x: 0, y: 0, width: live.width, height: live.height))
        let area = CGRect(x: span.lowerBound, y: 0, width: span.upperBound - span.lowerBound, height: Double(live.height))
        c.clear(area); c.draw(front.cropping(to: area)!, in: area)
        return c.makeImage()!
    }

    private static func draw(on image: CGImage, _ paint: (CGContext) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CrowdTests.space, bitmapInfo: CrowdTests.info)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)); paint(c)
        return c.makeImage()!
    }
    /// 画上系统的「«」
    static func withArrow(_ image: CGImage, at x: Double) -> CGImage {
        draw(on: image) { c in
            c.setStrokeColor(CGColor(gray: 0, alpha: 1)); c.setLineWidth(1.5)
            for d in [0.0, 6] { c.move(to: CGPoint(x: x + d + 6, y: 11)); c.addLine(to: CGPoint(x: x + d + 0.8, y: 16.5)); c.addLine(to: CGPoint(x: x + d + 6, y: 22)); c.strokePath() }
        }
    }

    static func run(_ check: (String, Bool) -> Void, _ soon: (Int, @MainActor () -> Bool) async -> Bool) async {
        // 1. 一截屏系统就亮紫点，时钟和所有图标都往左挪 3 点。时钟在幕布外面，挪了也不是没盖住
        do {
            let s = Scene("dot", fold: [stats, chat]), front = CrowdTests.bar([mail, vpn]).image
            let span = Runs(front, scale: 1).changing(notch: 700), whole = span.lowerBound.rounded(.down)...span.upperBound.rounded(.down)
            // 和真的系统一样：放不下的藏着，不画，也不报位置
            func now() -> (image: CGImage, frames: [String: CGRect]) { CrowdTests.bar(s.out.filter { s.stepped || $0 != stats }, handle: !s.stepped, shift: s.stepped ? 3 : 0) }
            s.draw = { _ in let b = now(); return (b.image, b.frames) }
            (s.cover, s.coverSpan) = (front, whole); s.view = { covered(now().image, by: front, whole) }
            let stage = s.stage(95, notch: 700)
            let icons = await stage.serve(stats)
            check("刘海屏放不下，时钟又被紫点挤开 3 点：不当成没盖住，照样让位、打得开", icons?.isEmpty == false && s.stepped && s.engine.mode == .solo(stats) && !stage.isBlind && !Backstage.isLeaky(95) && s.raised == 0)
            stage.close(immediately: true); s.engine.stop()
            check("收掉以后，让了位的都回来", s.engine.mode == .folded && !s.stepped)
        }

        // 2. 画面对不上，但系统说幕布就在最上面：以系统为准。落在幕布外面的，照样算没盖住
        do {
            let s = Scene("on-top", fold: [chat]), place = CrowdTests.span(CrowdTests.bar([chat]).frames[chat]!)
            (s.cover, s.coverSpan) = (CrowdTests.bar([]).image, 700...900); s.view = { CrowdTests.bar([chat]).image }
            let stage = s.stage(96), wrong = await stage.rig.isLeaking([place]), first = s.raised
            s.isOnTop = true; let right = await stage.rig.isLeaking([place]), outside = await stage.rig.isLeaking([600...640])
            check("画面对不上：系统说幕布没在最上面，就是没盖住；说就在最上面，就是看错了，接着用", wrong == true && first == 1 && right == false)
            check("图标落在幕布外面：在不在最上面都是没盖住", outside == true)
            stage.close(immediately: true); s.engine.stop()
        }

        // 3. 它报了位置，画面上却一直认不出来：不看画面，按它报的位置点，幕布不用揭
        do {
            let s = Scene("unseen", fold: [stats, chat])
            s.draw = { s in (CrowdTests.bar(s.out.filter { $0 != stats }, handle: !s.stepped).image, CrowdTests.bar(s.out, handle: !s.stepped).frames) }
            let stage = s.stage(98, notch: 560), missed = await stage.serve(stats), isUp = stage.isActive
            let icons = await stage.exposeUnseen(stats)
            check("画面上认不出它：按它自己报的位置点，幕布还盖着", missed == nil && isUp && icons?.count == 1 && stage.isActive && s.engine.mode == .solo(stats))
            stage.close(immediately: true); s.engine.stop()
        }

        // 4. 别人都让了位还是放不下：系统把它藏进「«」，连位置都不报。替用户按一下「«」
        do {
            let s = Scene("spill", fold: [stats, chat]); var presses = 0, isOpen = false
            s.draw = { s in let b = CrowdTests.bar(s.out.filter { $0 != stats || isOpen }, handle: !s.stepped); return (b.image, b.frames) }
            // 它走了，「«」也就没了；下回又是合着的
            s.spill = { press in guard s.out.contains(stats) else { isOpen = false; return false }; if press != nil { presses += 1; isOpen.toggle() }; return true }
            let stage = s.stage(99, notch: 560)
            stage.play([stats]); let seen = await soon(400) { s.book.looks[stats] != nil && stage.onStage == stats && stage.look != nil }
            check("后台拍它时放不下：在幕布后面替用户按一下「«」，照样拍得到", seen && presses == 1 && s.stepped && s.book.blank[stats] == nil)
            let start = awakeTime(), icons = await stage.serve(stats)
            check("已经露着的，点了马上就开（\(Int((awakeTime() - start) * 1000)) 毫秒）", icons?.count == 1 && presses == 1 && awakeTime() - start < 0.05)
            _ = await stage.serve(chat); _ = s.spill(nil); let back = await stage.serve(stats)
            check("换成别的再换回来：再按一下「«」", back?.count == 1 && presses == 2 && stage.isActive && s.engine.mode == .solo(stats))
            stage.close(); let tidied = await soon(300) { s.unspilled == 1 }
            check("收尾时看一眼「«」要不要合上，图标都收好", tidied && s.engine.mode == .folded && !s.stepped); s.engine.stop()

            let t = Scene("spill-none", fold: [stats]); presses = 0 // 按了「«」也没用：不能把它记成没有图标
            t.draw = { s in let b = CrowdTests.bar(s.out.filter { $0 != stats }, handle: !s.stepped); return (b.image, b.frames) }
            t.spill = { press in if press != nil { presses += 1 }; return true }
            let other = Scene("spill-late", fold: [stats, chat]); var late = 0 // 正找「«」的工夫，用户点了别的：不能再按下去
            other.draw = { s in let b = CrowdTests.bar(s.out.filter { $0 != stats }, handle: !s.stepped); return (b.image, b.frames) }
            let quick = other.stage(103, notch: 560)
            other.spill = { press in guard let press, other.out.contains(stats) else { return false }; quick.interrupt(); if !press.isSet { late += 1 }; return !press.isSet }
            _ = await quick.serve(stats); check("找「«」的工夫用户改了主意：不按", late == 0 && !quick.isSpilled)
            quick.close(immediately: true); other.engine.stop()
            let lost = t.stage(100, notch: 560); lost.play([stats]); let tried = await soon(300) { presses > 0 }; try? await Task.sleep(for: .milliseconds(500))
            check("按了也露不出来：不当成没有图标，那一格照样在", tried && t.book.blank[stats] == nil)
            lost.close(immediately: true); t.engine.stop()
        }

        // 5. 没有幕布（没有权限、盖不住）：放得下就直接放回；放不下就请别人让位，一定要打得开
        do {
            let s = Scene("bare", fold: [stats, chat]), e = s.engine, icon = IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: CGRect(x: 800, y: 4, width: 120, height: 24))
            let (oldFind, oldUnfold, oldStep) = (Serving.find, Serving.unfold, Shelf.stepAside), asked = Flag()
            var aside: [Bool] = []; Shelf.stepAside = { aside.append($0) }
            defer { (Serving.find, Serving.unfold, Shelf.stepAside) = (oldFind, oldUnfold, oldStep) }
            Serving.unfold = { _, _, _ in nil }
            Serving.find = { _, _ in [icon] }
            let easy = Serving(chat, e), got = await easy.exposeBare(on: 97)
            check("没有幕布、放得下：只放回这一个，别人不动", got == [icon] && e.mode == .one(chat) && aside.isEmpty); easy.putBack()
            Serving.find = { _, _ in if asked.isSet { return [icon] }; asked.set(); return nil } // 头一次找不到，让了位才有
            let wide = Serving(stats, e), opened = await wide.exposeBare(on: 97)
            check("没有幕布、又放不下：请别人让位，照样打得开", opened == [icon] && e.mode == .solo(stats) && aside == [true] && s.world.hidden == [chat, mail, vpn])
            wide.putBack()
            check("关掉以后全收回原样", e.mode == .folded && aside == [true, false] && s.world.hidden == [stats, chat])
            let again = Serving(stats, e); _ = await again.exposeBare(on: 97)
            check("记住它放不下，下次直接让位；钉住的面板不收，别人先回来", e.mode == .solo(stats)); again.leaveOpen()
            check("钉住了：别人回来，它留着", e.mode == .one(stats) && aside == [true, false, true, false] && s.world.hidden == [chat])
            e.fold()
            // 面板开着的时候，引擎不能到点就自动收
            do {
                s.world.clock = Date(); let held = Serving(stats, e); _ = await held.exposeBare(on: 97)
                s.world.clock = Date().addingTimeInterval(60); e.tick(); let stays = e.mode == .solo(stats)
                held.putBack(); check("没有幕布、别人让着位：看着面板时不会到点就收", stays && e.mode == .folded && !e.staged); s.world.clock = nil
                let settled = await soon(1500) { Set(s.world.ledger) == e.closed }
                check("关掉以后，让过位的从账上销掉：用户之后自己关的，不会被当成折栏关的", settled && !e.closed.isEmpty)
            }
            Serving.find = { _, _ in nil }
            let lost = Serving(chat, e), none = await lost.exposeBare(on: 97); lost.putBack()
            check("让了位也找不到：原样收好", none == nil && e.mode == .folded && aside.last == false && s.world.hidden == [stats, chat])
            Serving.unfold = { _, _, _ in [icon] }
            let hidden = Serving(chat, e), pulled = await hidden.exposeBare(on: 97); hidden.putBack()
            check("没有幕布、让了位也放不下：替用户按系统的「«」，照样打得开", pulled == [icon] && e.mode == .folded && aside.last == false)
            e.stop()
        }

        // 6. 它被系统藏进「«」，只报着老地方，老地方正好站着赶不走的常驻图标；常驻的又正好换了内容（比如百分比变了），看着像新来的：不能把它认成要放的那个
        do {
            let s = Scene("stale", fold: [stats]), always = [chat, vpn] // 没有开关，赶不走
            var other = CrowdTests.looks; other[vpn]!.seed = 0b011000011 // 拍底图时的样子
            s.draw = { s in
                let isBase = s.engine.mode == .solo(nil), b = CrowdTests.bar(always, handle: !s.stepped, looks: isBase ? other : CrowdTests.looks)
                guard s.out.contains(stats) else { return (b.image, b.frames) }
                let left = b.frames[chat]!.minX
                return (withArrow(b.image, at: left - 40), b.frames.merging([stats: CGRect(x: left, y: 3, width: 124, height: 24)]) { a, _ in a })
            }
            let stage = s.stage(105, notch: 560), icons = await stage.serve(stats)
            check("它被系统藏着，报的老地方站着常驻的：不当成它露出来了", icons == nil && stage.look == nil)
            stage.close(immediately: true); s.engine.stop()

            // 左边的菜单一直在那儿：报在菜单上的是老地方。图标离菜单很近、中间又有大空当时，会分错哪边是菜单，那是它自己，不算
            let bare = CrowdTests.bar([chat], menus: 660), old = Runs(bare.image, scale: 1), edge = old.list.last { $0.end < 700 }!.end + 14
            let split = Runs(draw(on: bare.image) { c in c.setFillColor(CGColor(gray: 0, alpha: 1)); for x in [edge, edge + 62] { c.fill(CGRect(x: x, y: 9, width: 22, height: 14)) } }, scale: 1)
            let isSplit = split.list[split.iconsStart].start > edge + 50
            check("报在左边菜单上的是老地方；离菜单很近的新图标不算", isSplit && Runs.isTaken([(edge - 60)...(edge - 10)], before: old, after: split) && !Runs.isTaken([(edge - 3)...(edge + 87)], before: old, after: split))
        }

        // 开关对它不管用，外面还有一个：那一条里不能再画一个。长得一样的另一个 App 不算
        do {
            let s = Scene("outside", fold: [stats, chat]); var stuck: Set<String> = [chat]
            s.draw = { s in let b = CrowdTests.bar([mail, vpn, chat, stats].filter { s.out.contains($0) || stuck.contains($0) }, handle: !s.stepped); return (b.image, b.frames) }
            let b = s.draw(s), f = b.frames[chat]!; s.book.set(chat, b.image!.cropping(to: CGRect(x: f.minX, y: 0, width: f.width, height: 33))!, scale: 1, save: true)
            let known = await soon(200) { s.book.faces[chat] != nil }
            let early = s.stage(104), unsure = await early.outsiders([stats, chat]); early.close(immediately: true)
            check("刚收起来，图标可能还没淡完：先不下结论", unsure == nil)
            let row = ShelfModel(s.engine, all: false, numbers: false), all = row.apps.map(\.id)
            try? await Task.sleep(for: .milliseconds(1100))
            let stage = s.stage(104); stage.play(row.all)
            let gone = await soon(400) { row.outside == [chat] }, next = ShelfModel(s.engine, all: false, numbers: false)
            check("收了还看得见它：那一条里不再画一个，排列页标成失灵", known && gone && all == [stats, chat] && row.apps.map(\.id) == [stats] && s.engine.apps.first { $0.id == chat }?.health == .stale)
            check("再打开一次：一出来就没有它，但还会再看一眼", next.apps.map(\.id) == [stats] && next.all == [stats, chat])
            s.world.rewrite(entry(chat, true, [id(chat), id("fixed")]) + entry(mail) + entry(vpn) + entry(stats)); s.engine.refresh()
            check("修好了：马上又列出来", next.apps.map(\.id) == [stats, chat])
            stage.close(immediately: true); s.engine.stop()

            let t = Scene("twin", fold: [stats, chat]); stuck = [] // 留在外面的 mail 和收着的 chat 长得一样，chat 还报着旧位置
            t.draw = { s in let b = CrowdTests.bar(s.out, handle: !s.stepped, looks: CrowdTests.looks.merging([mail: CrowdTests.looks[chat]!]) { $1 }); return (b.image, b.frames.merging([chat: b.frames[chat] ?? b.frames[mail]!]) { $1 }) }
            let c = t.draw(t), g = c.frames[mail]!; t.book.set(chat, c.image!.cropping(to: CGRect(x: g.minX, y: 0, width: g.width, height: 33))!, scale: 1, save: true)
            let seen = await soon(200) { t.book.faces[chat] != nil }
            try? await Task.sleep(for: .milliseconds(1100))
            let other = t.stage(105), none = await other.outsiders([stats, chat])
            check("长得一样的是留在外面的另一个 App：不算", seen && none == []); other.close(immediately: true); t.engine.stop()
        }
    }
}
