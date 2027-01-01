// 刘海屏、菜单栏又很满：iStat Menus 这样的宽图标要别人让位才露得出来。用户真机上出过的毛病都在这里。
import AppKit
@testable import BarDrawer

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

    /// 真机的两个越界范围，2 倍屏。左边有笔画时，最大的空隙仍可落在刘海中间。
    private static func acrossNotch(_ check: (String, Bool) -> Void) async {
        let front = StageTests.draw([]), base = Runs(front, scale: 2)
        func ink(_ image: CGImage, _ x: Int, _ width: Int) -> CGImage {
            draw(on: image) { c in
                c.setFillColor(CGColor(gray: 0, alpha: 1))
                c.fill(CGRect(x: 2 * x, y: 12, width: 2 * width, height: 40))
            }
        }
        let left = ink(front, 432, 202), both = ink(left, 918, 210)
        let a = CGRect(x: 0, y: 0, width: 848 * 2, height: 66), b = CGRect(x: 848 * 2, y: 0, width: 518 * 2, height: 66)
        let places = [447.0...1134.0, 477.0...1133.0]
        var eye = front, raised = 0
        var rig = StageRig(scale: 2, displayID: 163, notch: 848.5, corner: CGPoint(x: -1512, y: 0), barHeight: 33,
                           bar: { both }, view: { eye }, covering: { (front.cropping(to: b)!, b) },
                           isOnTop: { true }, raise: { raised += 1 }, pace: 0.1)
        let missed = await rig.isLeaking(places)
        rig.leftCovering = { (front.cropping(to: a)!, a) }
        let fixed = await rig.isLeaking(places)
        check("447–1134、477–1133：只盖右边即使在最上层也漏，两截接好才不漏", missed == true && fixed == false && raised == 1)
        rig.isOnTop = { false }
        eye = left
        let leftLeak = await rig.isLeaking(places)
        eye = ink(front, 918, 210)
        let rightLeak = await rig.isLeaking(places)
        check("补了左边仍要比对两端的真实画面", leftLeak == true && rightLeak == true)
        eye = front
        let short = CGRect(x: 0, y: 0, width: a.width - 1, height: 66)
        rig.leftCovering = { (front.cropping(to: short)!, short) }
        check("两截之间少一个像素也不能拼成一整段", await rig.isLeaking(places) == true)

        let frames = [428.0...638.0, 914.0...1132.0]
        let first = Backstage.findAdded(both, scale: 2, before: base, icons: frames, prior: [], spillEdge: 848.5)
        let next = Backstage.checkSteady(both, scale: 2, before: base, icons: frames, lastBar: Runs(both, scale: 2), sameIcons: true, spillEdge: 848.5)
        check("两边都有 AX 框，首张和实时更新都不把刘海和两份数字剪进一格", first == nil && next.place == nil && !next.isSteady)
        let onlyLeft = Backstage.findAdded(both, scale: 2, before: base, icons: [frames[0]], prior: [], spillEdge: 848.5)
        let onlyRight = Backstage.findAdded(both, scale: 2, before: base, icons: [frames[1]], prior: [], spillEdge: 848.5)
        check("只报一侧就只剪它报的那侧，哪边都行", onlyLeft?.place == 428...638 && onlyRight?.place == 914...1132)
        check("右侧已复原，左边多出来的图标不能漏算", !Runs(left, scale: 2).leftRestored(before: base, edge: 848.5))
        let start = awakeTime()
        await Backstage.restored({ awakeTime() - start < 0.35 ? left : front }, scale: 2, base, spillEdge: 848.5, isRushed: { true })
        check("催揭也等到左边的残影退完再站稳", awakeTime() - start >= 0.48)
    }

    private static func protectedArrow(_ check: (String, Bool) -> Void, _ soon: (Int, @MainActor () -> Bool) async -> Bool) async {
        for unseen in [false, true] {
            let s = Scene("protected-\(unseen)", fold: [stats]), front = CrowdTests.bar([mail, vpn, chat]).image
            var armed = false, opened = false, calls: [String] = [], checks = 0
            let left = CGRect(x: 0, y: 0, width: 560, height: 33)
            let after = draw(on: CrowdTests.bar([], handle: false).image) { c in
                c.setFillColor(CGColor(gray: 0, alpha: 1))
                c.fill([CGRect(x: 298, y: 6, width: 120, height: 21), CGRect(x: 665, y: 6, width: 120, height: 21)])
            }
            s.draw = { s in
                if opened && s.out.contains(stats) { return (after, [stats: CGRect(x: 296, y: 3, width: 124, height: 24)]) }
                return (CrowdTests.bar(s.out.filter { $0 != stats }, handle: !s.stepped).image, [:])
            }
            s.cover = front; s.coverSpan = 560...925
            s.view = { if opened { checks += 1 }; return front }
            s.spill = { press in
                guard !opened, s.out.contains(stats) else { return false }
                if press != nil { calls.append(armed && s.stepped ? "按" : "漏"); opened = true }
                return true
            }
            let display: CGDirectDisplayID = unseen ? 165 : 164
            let stage = s.stage(display, notch: 560)
            stage.isProven = true // 之前核对过右边不能代替左边的核对
            stage.rig.protectOverflow = { _ in calls.append("盖"); armed = true; return true }
            stage.rig.leftCovering = { armed ? (front.cropping(to: left)!, left) : nil }
            stage.rig.unspill = { calls.append(s.engine.mode == .folded && !s.stepped ? "合" : "早"); opened = false }
            stage.rig.dropCurtains = { calls.append("揭"); armed = false }
            let got = unseen ? await stage.exposeUnseen(stats) : await stage.serve(stats)
            check("先盖后按，左右都出现时按 AX，保持幕布，重新核对（不看图 \(unseen)）", got?.first?.frame.minX == 296 && calls == ["盖", "按"] && armed && checks > 0 && stage.isActive && !Backstage.isLeaky(display))
            stage.close()
            let done = await soon(160) { !armed }
            check("先复原、合上箭头，最后才一起揭幕（不看图 \(unseen)）", done && calls == ["盖", "按", "合", "揭"])
            s.engine.stop()
        }
        for cancel in [false, true] {
            let s = Scene("shield-\(cancel)", fold: [stats])
            var presses = 0, prepared = 0
            s.spill = { press in if press != nil { presses += 1 }; return true }
            s.draw = { s in (CrowdTests.bar(s.out.filter { $0 != stats }, handle: !s.stepped).image, [:]) }
            let stage = s.stage(166, notch: 560)
            stage.rig.protectOverflow = { _ in prepared += 1; if cancel { stage.interrupt() }; return cancel }
            let got = await stage.exposeUnseen(stats)
            check("补幕布失败或期间换人都不翻（取消 \(cancel)）", prepared > 0 && presses == 0 && got == nil && !stage.didSpill && stage.isActive && !Backstage.isLeaky(166))
            stage.close(immediately: true); s.engine.stop()
        }
    }

    static func run(_ check: (String, Bool) -> Void, _ soon: (Int, @MainActor () -> Bool) async -> Bool) async {
        // 用户点的那个，没盖住也接着开，不当着用户的面把菜单栏重来一遍。之后一分钟不在后台拍，点了的照样盖着开
        do {
            let s = Scene("keep", fold: [chat, mail]); s.cover = CrowdTests.bar(s.out).image; s.view = { CrowdTests.bar(s.out).image }
            let stage = s.stage(108, pace: 0.15), icons = await stage.serve(chat)
            check("用户点的那个没盖住：幕布留着，接着打开，记下别在后台拍", icons?.count == 1 && stage.isActive && !stage.isBlind && Backstage.isLeaky(108))
            stage.play([chat, mail]); let isBack = await soon(200) { s.engine.mode == .folded }
            check("关掉内容、那一条还留着：刚放出来的收回去，不再放别的", isBack && s.world.hidden == [chat, mail] && stage.isActive)
            stage.close(immediately: true)
            var shown: Set<String> = []
            s.draw = { s in shown.formUnion([chat, mail].filter { !s.world.hidden.contains($0) }); let b = CrowdTests.bar(s.out, handle: !s.stepped); return (b.image, b.frames) }
            let later = s.stage(108, pace: 0.15); await later.run([chat, mail]); let isQuiet = shown.isEmpty
            let again = await later.serve(chat)
            check("一分钟内：后台不拍，图标不会一个个冒出来；点了照样盖着开", isQuiet && again?.count == 1 && later.isActive)
            later.close(immediately: true); Camera.invalidate(); s.engine.stop()
        }

        await acrossNotch(check)
        await protectedArrow(check, soon)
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
            stage.play([stats]); let tried = await soon(300) { stage.sawArrow }; try? await Task.sleep(for: .milliseconds(300))
            check("只为拍照时放不下：不去按「«」，那一格照旧，不当成没有图标", tried && presses == 0 && s.book.looks[stats] == nil && s.book.blank[stats] == nil && stage.isActive)
            let clicked = await stage.serve(stats)
            check("用户点了它才按「«」，在幕布后面", clicked?.count == 1 && presses == 1 && s.stepped)
            let start = awakeTime(), icons = await stage.serve(stats)
            check("已经露着的，点了马上就开（\(Int((awakeTime() - start) * 1000)) 毫秒）", icons?.count == 1 && presses == 1 && awakeTime() - start < 0.4)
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
            let lost = t.stage(100, notch: 560), nothing = await lost.serve(stats)
            check("按了也露不出来：不当成没有图标，那一格照样在", nothing == nil && presses > 0 && t.book.blank[stats] == nil)
            lost.close(immediately: true); t.engine.stop()
        }

        // 宽的收着就能直接按：它好好露过一次面，系统就一直记得它在哪
        do {
            let s = Scene("resting", fold: [stats, chat]), place = CGRect(x: 700, y: 4, width: 124, height: 24); var known = [stats: place, chat: place]
            s.draw = { s in let b = CrowdTests.bar(s.out, handle: !s.stepped); return (b.image, known.merging(b.frames) { $1 }) }
            let stage = s.stage(104, notch: 560), wide = Serving(stats, s.engine)
            let icons = await wide.resting(stage), narrow = await Serving(chat, s.engine).resting(stage)
            check("宽的、收着、系统还记得它：直接按，开关不拨，谁都不用让位", icons?.first?.frame == place && icons?.first?.isResting == true && s.engine.mode == .folded && !s.stepped && s.world.hidden == [stats, chat])
            check("窄的照老办法，放出来再按", narrow == nil)
            _ = await stage.serve(stats); let out = await Serving(stats, s.engine).resting(stage)
            check("已经在台上露着的：照旧，不当成收着的", stage.isOut(stats) && out == nil)
            stage.close(immediately: true); s.engine.stop()
            known = [:]; let t = Scene("unknown", fold: [stats]), other = t.stage(105, notch: 560), none = await Serving(stats, t.engine).resting(other)
            check("系统不记得它了（上次被藏进「«」）：放出来再按", none == nil)
            other.close(immediately: true); t.engine.stop()
            // 别人都让开了，空地还是不够：只为拍照就别放它，一放系统就把它藏起来，连直接按都按不到了
            let edge = Runs(CrowdTests.bar([], handle: false).image, scale: 1).icons.first!.start - 100 // 都让开也只空着 100 点
            let u = Scene("cramped", fold: [stats, chat]), tight = u.stage(106, notch: edge); var wasOut = false
            let watch = u.engine.objectWillChange.sink { _ in DispatchQueue.main.async { if u.out.contains(stats) { wasOut = true } } }
            tight.play([stats, chat]); let shot = await soon(600) { u.book.looks[chat] != nil && !u.book.isOld(chat) }
            check("空地明摆着不够：不放宽的出来拍，别的照拍", shot && !wasOut && u.book.blank[stats] == nil && tight.isActive)
            watch.cancel(); tight.close(immediately: true); u.engine.stop()
        }

        // 5. 没有幕布（没有权限、盖不住）：放得下就直接放回；放不下就请别人让位，一定要打得开
        do {
            let s = Scene("bare", fold: [stats, chat]), e = s.engine, icon = IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: CGRect(x: 800, y: 4, width: 120, height: 24))
            let (oldFind, oldUnfold, oldStep) = (Serving.find, Serving.unfold, Shelf.stepAside), asked = Flag()
            var aside: [Bool] = []; Shelf.stepAside = { aside.append($0) }
            defer { (Serving.find, Serving.unfold, Shelf.stepAside) = (oldFind, oldUnfold, oldStep) }
            Serving.unfold = { _, _, _ in (false, nil) }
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
            Serving.unfold = { _, _, _ in (true, nil) }
            let missed = Serving(chat, e), nowhere = await missed.exposeBare(on: 97)
            check("翻开了「«」却还是没找到：记着要合上", nowhere == nil && missed.opened == 97); missed.putBack()
            Serving.unfold = { _, _, _ in (true, [icon]) }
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
