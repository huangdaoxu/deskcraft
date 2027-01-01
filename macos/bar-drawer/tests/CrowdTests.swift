// 一批图标一起拍的测试，专测「认错人」和「中途变卦」。每一条都是审查时真的复现过的毛病。
import AppKit
@testable import BarDrawer

@MainActor enum CrowdTests {
    /// 假图标：多宽、什么图案、什么颜色。颜色用来认出格子里剪进了谁
    struct Look { var width: Double, seed: Int, rgb: (CGFloat, CGFloat, CGFloat) }
    nonisolated static let looks: [String: Look] = [
        chat: Look(width: 22, seed: 0b101010101, rgb: (0, 0, 1)), mail: Look(width: 18, seed: 0b110011010, rgb: (0, 1, 0)),
        vpn: Look(width: 26, seed: 0b100111100, rgb: (1, 1, 0)), stats: Look(width: 120, seed: 0b111100111, rgb: (1, 0, 0)),
    ]
    static let ids = [101: chat, 102: mail, 103: vpn, 104: stats] as [pid_t: String]
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue

    /// 从右往左画：时钟、一个系统图标、折栏自己、再是 shown（按从左到右给）。返回画面和每个图标报的位置
    /// menus：左边 App 菜单画到哪，画宽了空地就窄。shift：紫点亮了，时钟和它左边的全往左挪这么多
    static func bar(_ shown: [String], handle: Bool = true, looks: [String: Look] = looks, menus: Double = 194, shift: Double = 0) -> (image: CGImage, frames: [String: CGRect]) {
        let ctx = CGContext(data: nil, width: 1024, height: 33, bitsPerComponent: 8, bytesPerRow: 4096, space: space, bitmapInfo: info)!
        func fill(_ r: CGRect, _ c: (CGFloat, CGFloat, CGFloat)) { ctx.setFillColor(CGColor(colorSpace: space, components: [c.0, c.1, c.2, 1])!); ctx.fill(r) }
        for x in stride(from: 20.0, to: menus, by: 34) { fill(CGRect(x: x, y: 10, width: 24, height: 13), (0, 0, 0)) }
        var x = 1002.0 - shift
        func paint(_ l: Look) -> CGRect {
            x -= l.width
            for k in 0..<9 where (l.seed >> k) & 1 == 1 { fill(CGRect(x: x + l.width * Double(k % 3) / 3, y: 8 + Double(k / 3) * 6, width: l.width / 3, height: 6), l.rgb) }
            fill(CGRect(x: x, y: 7, width: l.width, height: 1), l.rgb)
            defer { x -= 20 }
            return CGRect(x: x - 2, y: 3, width: l.width + 4, height: 24)
        }
        x -= 64; fill(CGRect(x: x, y: 9, width: 64, height: 14), (0, 0, 0)); x -= 28
        _ = paint(Look(width: 17, seed: 0b111010010, rgb: (0, 0, 0)))
        if handle { _ = paint(Look(width: 18, seed: 0b110110110, rgb: (0, 0, 0))) }
        var frames: [String: CGRect] = [:]
        for id in shown.reversed() { frames[id] = paint(looks[id]!) }
        return (ctx.makeImage()!, frames)
    }
    static let empty = CGContext(data: nil, width: 1024, height: 33, bitsPerComponent: 8, bytesPerRow: 4096, space: space, bitmapInfo: info)!.makeImage()!
    static func span(_ r: CGRect) -> ClosedRange<Double> { r.minX...r.maxX }
    /// 这张图里有谁的颜色
    static func who(_ image: NSImage?) -> Set<String> {
        guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        var px = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: space, bitmapInfo: info)!.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        var found: Set<String> = []
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 200 {
            let (r, g, b) = (px[i] > 128, px[i + 1] > 128, px[i + 2] > 128)
            if r, g { found.insert(vpn) } else if r { found.insert(stats) } else if g { found.insert(mail) } else if b { found.insert(chat) }
        }
        return found
    }

    /// 一套假的：引擎、相机、AX。draw 说现在画面上有谁、各报什么位置
    @MainActor final class Scene {
        let world: FakeBar, engine: FoldEngine, book = LookBook()
        var stepped = false, away: @MainActor () async -> Bool = { false }
        /// 这几个进程一直不答话
        var slow: Set<pid_t> = [], raised = 0
        /// 眼前的样子、幕布上画的、菜单栏在不在原位。只有查「盖没盖住」的测试要填
        var view: @MainActor () -> CGImage? = { nil }, cover: CGImage?, ownCell: ClosedRange<Double>?, isOnTop = false, isResting: @MainActor () -> Bool = { true }
        var draw: @MainActor (Scene) -> (image: CGImage?, frames: [String: CGRect]) = { s in let b = bar(s.out, handle: !s.stepped); return (b.image, b.frames) }
        /// 幕布盖着哪一截（点）。不填就是整条
        var coverSpan: ClosedRange<Double>?
        /// 系统的「«」：有没有，按一下会怎样
        var spill: @MainActor (Flag?) -> Bool = { _ in false }, unspilled = 0
        /// 现在放出来的，从左到右
        var out: [String] { [mail, vpn, chat, stats].filter { !world.hidden.contains($0) } }
        var isCrowd: Bool { if case .some = engine.mode { true } else { false } }
        init(_ name: String, fold: [String], seen: [String]? = nil) {
            world = FakeBar("crowd-\(name)", entry(chat) + entry(mail) + entry(vpn) + entry(stats))
            world.running = [app(chat, 101), app(mail, 102), app(vpn, 103), app(stats, 104)]; world.canPress = true
            engine = world.engine(fold: fold)
            for id in seen ?? fold { book.expect(id, width: looks[id]!.width + 8) }
        }
        func stage(_ display: CGDirectDisplayID, notch: Double? = nil, pace: Double = 0.2) -> Backstage {
            let rig = StageRig(
                scale: 1, displayID: display, notch: notch, corner: .zero, barHeight: 33,
                bar: { [self] in draw(self).image },
                view: { [self] in view() }, covering: { [self] in cover.map { image in
                    let area = coverSpan.map { CGRect(x: $0.lowerBound, y: 0, width: $0.upperBound - $0.lowerBound, height: 33) } ?? CGRect(x: 0, y: 0, width: image.width, height: image.height)
                    return (image.cropping(to: area)!, area)
                } }, ownCell: ownCell,
                icons: { [self] pids in if !slow.isDisjoint(with: pids) { try? await Task.sleep(for: .milliseconds(200)) }; let f = draw(self).frames; return pids.compactMap { ids[$0] }.compactMap { f[$0] }.map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) } },
                systemIcons: { [] }, spill: { [self] press in spill(press) }, unspill: { [self] in unspilled += 1 }, isAway: { [self] in await away() }, isResting: { [self] in isResting() }, isOnTop: { [self] in isOnTop }, raise: { [self] in raised += 1 }, dropCurtains: {}, stepAside: { [self] in stepped = $0 }, changed: {}, pace: pace
            )
            return Backstage.start(engine, rig: rig, book: book, front: Runs(draw(self).image!, scale: 1), old: .folded)
        }
    }

    static func run(_ check: (String, Bool) -> Void, _ soon: (Int, @MainActor () -> Bool) async -> Bool) async {
        // 1. 全屏时菜单栏正好收走，拍到的是空的
        let none = Runs(empty, scale: 1)
        check("拍到空的菜单栏：算空地不崩", none.room(notch: 500) == 0 && none.room(notch: nil) == 0 && none.changing(notch: 500) == 500...501)
        do {
            let s = Scene("away", fold: [stats, chat, mail]); var isGone = false
            s.draw = { s in
                if s.stepped { isGone = true } // 一请常驻的让位，菜单栏就收走了
                let b = bar(s.out, handle: !s.stepped); return (isGone ? empty : b.image, b.frames)
            }
            s.away = { false }; s.isResting = { !isGone } // 正滑到一半：不在原位，也还没收走
            let stage = s.stage(80, notch: 700) // 700 到折栏之间放不下三个，要让位
            stage.play([stats, chat, mail])
            let went = await soon(300) { isGone }
            try? await Task.sleep(for: .milliseconds(500))
            let nothing = s.book.looks.isEmpty && !stage.before.icons.isEmpty && !stage.isBlind
            stage.close(immediately: true)
            check("让位的时候菜单栏收走了：不崩、不拿空的当底、关掉后全收着", went && nothing && s.engine.mode == .folded && s.world.hidden == [stats, chat, mail] && !s.stepped)
            s.engine.stop()
        }

        // 2. 两批之间，用户把下一批里的一个改成常驻
        do {
            let s = Scene("changed", fold: [stats, chat, mail]); var didChange = false
            s.draw = { s in let b = bar(s.out, handle: !s.stepped, menus: 580); return (b.image, b.frames) } // 一次只放得下最宽的和另一个
            let stage = s.stage(81, pace: 0.5)
            let watch = Task { @MainActor in
                while !didChange, !Task.isCancelled {
                    // 第一批拍完了，只剩最宽的在台上，正等别人淡掉
                    if s.book.looks[stats] != nil, s.engine.mode == .one(stats) {
                        didChange = [chat, mail].contains { s.book.looks[$0] == nil } // 第二批还没拍
                        for id in [chat, mail] { s.engine.move(id, to: .keep) } // 和在排列页里拖过去一样
                    }
                    try? await Task.sleep(for: .milliseconds(1))
                }
            }
            stage.play([stats, chat, mail])
            _ = await soon(500) { didChange }; try? await Task.sleep(for: .milliseconds(400))
            stage.close(immediately: true); watch.cancel()
            check("两批之间改了排列：关掉以后照样收干净，改成常驻的留在外面", didChange && s.engine.mode == .folded && s.world.hidden == [stats] && !s.stepped)
            s.engine.stop()
        }

        // 3. 常驻的被新放出来的挤到左边，正好站到被藏起来的那个报的老地方
        let alone = bar([vpn]), pushed = bar([vpn, chat]), old = Runs(alone.image, scale: 1)
        func match(_ now: (image: CGImage, frames: [String: CGRect]), _ frames: [String: CGRect], faces: [String: Runs.Run] = [:], silent: Bool = false, before: Runs = old) -> Set<String> {
            Set(Backstage.matchCrowd(now.image, scale: 1, before: before, frames: frames.mapValues { [span($0)] }, faces: faces, silent: silent, lastBar: nil, lastLooks: [:]).items.keys)
        }
        check("常驻的被挤到别人报的老地方：不会存进别人那一格", match(pushed, [chat: pushed.frames[chat]!, mail: pushed.frames[vpn]!]) == [chat])
        check("被挤走的常驻图标认得出是原来就在的", Runs.fresh(before: old, after: Runs(pushed.image, scale: 1)).count == 1)

        // 4. 冒出来的那个没报位置，藏着的那个报的老地方正好在它身上
        func face(_ id: String) -> Runs.Run { let b = bar([id]); return Runs(b.image, scale: 1).run(in: span(b.frames[id]!))! }
        let nobody = Runs(bar([]).image, scale: 1), one = bar([chat])
        check("有人没报位置：不让别人冒领，没见过样子的一律不认", match(one, [mail: one.frames[chat]!], silent: true, before: nobody).isEmpty && match(one, [mail: one.frames[chat]!], faces: [mail: face(mail)], silent: true, before: nobody).isEmpty)
        check("有人没报位置：长得像自己的照样认", match(one, [chat: one.frames[chat]!], faces: [chat: face(chat)], silent: true, before: nobody) == [chat])

        // 两个都很宽，宽度也差不多：不能只看宽度
        var twins = looks; twins[vpn] = Look(width: 118, seed: 0b000111000, rgb: (1, 1, 0))
        let wide = bar([vpn], looks: twins), wideRun = Runs(wide.image, scale: 1).run(in: span(wide.frames[vpn]!))!
        check("两个都很宽：更像没报位置的那个，就不让别人冒领", match(wide, [stats: wide.frames[vpn]!], faces: [stats: face(stats), vpn: wideRun], silent: true, before: nobody).isEmpty)
        twins[vpn] = Look(width: 119, seed: looks[stats]!.seed, rgb: (1, 1, 0)) // 花纹一样，只窄一点，大致也像 stats
        let near = bar([vpn], looks: twins), nearRun = Runs(near.image, scale: 1).run(in: span(near.frames[vpn]!))!
        check("两个很宽的几乎一模一样：谁最像算谁（和 stats 差 \(String(format: "%.3f", nearRun.difference(face(stats))))）", nearRun.looksLike(face(stats)) && match(near, [stats: near.frames[vpn]!], faces: [stats: face(stats), vpn: nearRun], silent: true, before: nobody).isEmpty)
        check("很宽的数字变了：没有别人这么宽，照样认", match(bar([stats], looks: { var l = looks; l[stats]!.seed = 0b101110111; return l }()), [stats: bar([stats]).frames[stats]!], faces: [stats: face(stats), chat: face(chat)], silent: true, before: nobody) == [stats])

        // 5. 点了批里的一个，它右边的刚走，它已经挪了
        do {
            let s = Scene("moved", fold: [mail, vpn, chat]); var isGone = false // 没有很宽的，拍完以后这一批一直留在台上
            s.draw = { s in let b = bar(s.out.filter { !(isGone && $0 == chat) }, handle: !s.stepped); return (b.image, b.frames) }
            let stage = s.stage(82, pace: 0.5)
            stage.play([mail, vpn, chat])
            let ready = await soon(300) { [mail, vpn, chat].allSatisfy { s.book.looks[$0] != nil && stage.crowd.icons[$0]?.isEmpty == false } }
            let writes = s.engine.writes, atOnce = await stage.serve(vpn)?.first?.frame, stayed = s.engine.writes == writes
            check("拍完留在台上的，点了马上给，不用再拨开关", ready && stayed && atOnce == s.draw(s).frames[vpn])
            let before = stage.crowd.icons[mail]?.first?.frame; isGone = true
            let start = awakeTime(), got = await stage.serve(mail)?.first?.frame, waited = awakeTime() - start
            check("点的时候它已经挪了：给的是现在的位置，不是拍照时的，也不用等很久（\(Int(waited * 1000)) 毫秒）", got != nil && got != before && got == s.draw(s).frames[mail] && waited < 0.35)
            stage.close(immediately: true); s.engine.stop()
        }

        // 6. 面板开着时实时刷新：它被挤没了，站在那里的是同批的别人
        var crowd = Backstage.CrowdState()
        let both = bar([mail, chat, stats]), seen = Runs(both.image, scale: 1)
        for id in [mail, chat, stats] { crowd.places[id] = span(both.frames[id]!); crowd.looks[id] = seen.run(in: span(both.frames[id]!))! }
        crowd.ids = [mail, chat, stats]
        check("实时刷新：站在它位置上的是别人，不剪", Backstage.isOwn(crowd.looks[chat]!, at: crowd.places[chat]!, chat, in: crowd) && !Backstage.isOwn(crowd.looks[mail]!, at: crowd.places[chat]!, chat, in: crowd))
        var wider = looks; wider[stats]!.width = 127; wider[stats]!.seed = 0b101110111
        let grown = bar([mail, chat, stats], looks: wider), bigger = Runs(grown.image, scale: 1).run(in: span(grown.frames[stats]!))!
        check("实时刷新：很宽的数字变了、宽了几点，照样认", Backstage.isOwn(bigger, at: span(grown.frames[stats]!), stats, in: crowd))
        check("实时刷新：把旁边的也框进来了，不剪", !Backstage.isOwn(crowd.looks[stats]!, at: crowd.places[chat]!.lowerBound...crowd.places[stats]!.upperBound, stats, in: crowd))
        let steady = Backstage.checkSteady(pushed.image, scale: 1, before: old, icons: [span(pushed.frames[vpn]!)], lastBar: Runs(pushed.image, scale: 1), sameIcons: true)
        check("实时刷新：站在它位置上的是常驻的，不剪", steady.place == nil)

        // 7. 常驻的正好在这时变了样子，藏着的那个报的老地方就在它身上。常驻的答得慢，也不能当没事
        for isSlow in [false, true] {
            let s = Scene("meter-\(isSlow)", fold: [chat, mail]); var stage: Backstage!, isOffered = false
            if isSlow { s.slow = [103] }
            s.draw = { s in
                if stage?.crowd.icons[mail] != nil { isOffered = true }
                var l = looks; if s.isCrowd { l[vpn]!.seed = 0b011010111 }
                var b = bar(s.out.filter { !(s.isCrowd && $0 == mail) }, handle: !s.stepped, looks: l) // 一批放出来时，mail 放不下
                if s.isCrowd { b.frames[mail] = b.frames[vpn] }
                return (b.image, b.frames)
            }
            stage = s.stage(isSlow ? 93 : 83)
            stage.play([chat, mail])
            let done = await soon(1000) { s.book.looks[chat] != nil && s.book.looks[mail] != nil }
            check("常驻的正好变了样子：不会被当成别人存下来（mail 那格里有 \(who(s.book.looks[mail]).sorted())）", done && who(s.book.looks[mail]) == [mail] && who(s.book.looks[chat]) == [chat])
            check("常驻的站在它报的老地方：那个位置不拿出来给人点", done && !isOffered)
            stage.close(immediately: true); s.engine.stop()
        }

        // 8. 一批没拍成、正要停手时，用户点了另一个
        do {
            let s = Scene("late", fold: [vpn, chat, mail]); var isAsking = false
            s.draw = { s in let b = bar(s.isCrowd ? [stats] : s.out, handle: !s.stepped); return (b.image, s.isCrowd ? [:] : b.frames) } // 一批放出来时画面一点没变
            s.away = { [unowned s] in
                if s.isCrowd { isAsking = true; try? await Task.sleep(for: .milliseconds(150)) }
                return false
            }
            let stage = s.stage(84)
            stage.play([chat, mail])
            let asked = await soon(500) { isAsking }
            let got = await stage.serve(vpn); try? await Task.sleep(for: .milliseconds(250))
            check("一批没拍成正要停手，用户点了另一个：不撤他点的那个", asked && got?.isEmpty == false && s.engine.mode == .one(vpn) && !stage.isBlind && stage.isActive)
            stage.close(immediately: true); s.engine.stop()
        }

        // 9. 让位的时候全屏的菜单栏正好滑走：眼前和幕布当然对不上，但不是没盖住。拉黑了这块屏幕，后面点开的图标就全露着
        do {
            let s = Scene("slid", fold: [stats, chat]); var isGone = false
            s.draw = { s in if s.stepped { isGone = true }; let b = bar(s.out, handle: !s.stepped); return (isGone ? empty : b.image, b.frames) }
            s.cover = bar([vpn]).image; s.view = { isGone ? empty : bar([vpn]).image }
            s.away = { isGone }; s.isResting = { !isGone }
            let stage = s.stage(85, notch: 760)
            stage.play([stats, chat])
            let went = await soon(300) { isGone }; try? await Task.sleep(for: .milliseconds(400))
            let icons = await stage.serve(chat)
            check("菜单栏正好滑走：不当成没盖住，不拉黑这块屏幕，点了照样打开", went && !stage.isBlind && stage.isActive && !Backstage.isLeaky(85) && icons?.isEmpty == false)
            stage.close(immediately: true); s.engine.stop()
        }
        // 真没盖住：看两次都对不上才算；只有一两帧对不上的（幕布还没跟上）不算
        do {
            let s = Scene("late-cover", fold: [chat]); s.cover = bar([]).image; var looks = 0
            s.view = { looks += 1; return looks == 1 ? bar([chat]).image : bar([]).image }
            let stage = s.stage(86), place = span(bar([chat]).frames[chat]!)
            let once = await stage.rig.isLeaking([place])
            s.view = { bar([chat]).image }; let always = await stage.rig.isLeaking([place]), tried = s.raised
            s.view = { bar(s.raised > tried ? [] : [chat]).image }; let healed = await stage.rig.isLeaking([place])
            s.view = { bar([chat]).image }; s.isResting = { false }; let sliding = await stage.rig.isLeaking([place])
            check("盖没盖住：晃一下的不算，一直对不上的才算，正在滑的看不准", once == false && always == true && tried == 1 && sliding == nil)
            check("幕布不见了：先放回最上面，好了就接着用，不停手", healed == false && s.raised == 2)
            stage.close(immediately: true); s.engine.stop()
        }
        // 折栏自己那一格（这里是 853 到 875）单独画在幕布上，比对的图里是空的。让位时宽图标正好落在那儿，不能当成没盖住：
        // 乱点测试里出过三次，每次后面五分钟都没有幕布
        do {
            let s = Scene("own-cell", fold: [chat]); s.cover = bar([], handle: false).image; s.view = { bar([]).image }; s.ownCell = 853...875
            let stage = s.stage(95), across = await stage.rig.isLeaking([780...890]), under = await stage.rig.isLeaking([856...872])
            check("宽图标正好落在折栏自己那一格：不当成没盖住", across == false && under == false && s.raised == 0)
            s.view = { bar([chat]).image }; let beside = await stage.rig.isLeaking([780...890])
            check("落在那儿的图标真露出来了：照样看得出", beside == true)
            stage.close(immediately: true); s.engine.stop()
        }

        // 10. 揭幕布：刚拨完开关时画面会先「恢复」一下，那张不作数；到点还有尾巴，就等它没了。
        // 用户等着点别的图标时也要看一眼：尾巴很快就没的，等它没了再揭；一直不没的，最多再等 0.15 秒
        for (isRushed, tailEnds, range) in [(false, 0.42, 0.42..<0.9), (true, 0.27, 0.27..<0.36), (true, 9, 0.34..<0.6)] {
            let s = Scene("tail-\(isRushed)-\(tailEnds)", fold: [chat]), stage = s.stage(87), start = awakeTime(); var liftedAt: Double?
            let clean = bar([]).image, tail = bar([chat]).image
            s.draw = { _ in ((0.05..<tailEnds).contains(awakeTime() - start) ? tail : clean, [:]) }
            Backstage.whenRestored(stage.rig, Runs(clean, scale: 1), notBefore: start + 0.2) { _ in liftedAt = awakeTime() - start }
            if isRushed { await Backstage.settled(atOnce: true) }
            _ = await soon(150) { liftedAt != nil }
            let at = liftedAt ?? 9
            check("揭幕布：\(!isRushed ? "到点还有尾巴，等它没了再揭" : tailEnds < 1 ? "用户催了，尾巴一没就揭" : "用户催了，尾巴一直在也最多再等一小会儿")（\(Int(at * 1000)) 毫秒）", range.contains(at))
            stage.close(immediately: true); s.engine.stop()
        }

        // 图标收走时，旁边的会弹一下：往左挪开一点多，再回来。差不到一点也是在动，揭早了用户就看见菜单栏抖
        do {
            let one = bar([]).image, start = awakeTime()
            func shifted(_ px: CGFloat) -> CGImage { // 放大成 2 倍屏，再挪几个像素
                let c = CGContext(data: nil, width: one.width * 2, height: one.height * 2, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
                c.interpolationQuality = .none; c.draw(one, in: CGRect(x: px, y: 0, width: CGFloat(c.width), height: CGFloat(c.height))); return c.makeImage()!
            }
            let rest = shifted(0), way = [-1, -2, -3, -2, -1].map { shifted($0) }
            await Backstage.restored({ let t = awakeTime() - start; return (0.1..<0.5).contains(t) ? way[min(4, Int((t - 0.1) / 0.08))] : rest }, scale: 2, Runs(rest, scale: 2))
            let at = awakeTime() - start
            check("揭幕布：旁边的图标还在弹，差半个点也不揭，等它停稳（\(Int(at * 1000)) 毫秒，停在 500）", (0.62..<0.95).contains(at))
        }

        // 11. 刚放出来就半路清空，再马上关掉：它还得待满时间，幕布不能先揭
        do {
            let s = Scene("cleared", fold: [chat]), stage = s.stage(88, pace: 0.5)
            stage.play([chat]); let isOut = await soon(300) { s.engine.mode == .one(chat) }, shown = stage.shownAt
            stage.retreat(); var liftedAt: Double?
            stage.close { liftedAt = awakeTime() - shown }
            _ = await soon(150) { liftedAt != nil }
            check("刚放出来就清空再关掉：等它淡完才揭（放出后 \(Int((liftedAt ?? 9) * 1000)) 毫秒，至少 425）", isOut && (0.42..<1).contains(liftedAt ?? 9) && s.engine.mode == .folded)
            s.engine.stop()
        }

        // 12. 全屏里菜单栏收着时点开一个，系统把菜单栏滑了出来，用户接着点另一个：不用停下来重拍
        do {
            let s = Scene("back", fold: [chat, mail]); var isGone = true
            s.away = { isGone }; s.isResting = { !isGone }
            s.draw = { s in let b = bar(s.out, handle: !s.stepped); return (isGone && !s.world.hidden.isSuperset(of: [chat, mail]) ? empty : b.image, b.frames) }
            let stage = s.stage(89, pace: 0.5), first = await stage.serve(chat)
            isGone = false
            var modes: [FoldEngine.Mode] = []; let watch = s.engine.objectWillChange.sink { _ in DispatchQueue.main.async { modes.append(s.engine.mode) } }
            let start = awakeTime(), second = await stage.serve(mail), waited = awakeTime() - start
            check("菜单栏滑回来以后接着点另一个：马上打开，不重拍（\(Int(waited * 1000)) 毫秒）", first?.isEmpty == false && second?.first?.frame == s.draw(s).frames[mail] && s.engine.mode == .solo(mail) && !modes.contains(.solo(nil)) && waited < 0.5)
            stage.close(immediately: true); watch.cancel(); s.engine.stop()
        }

        // 13. 关掉以后，还在等的旧任务什么都不能动
        do {
            let s = Scene("closed", fold: [chat]); var isAsking = false
            s.draw = { s in let b = bar([vpn, stats, mail].filter { s.out.contains($0) }, handle: !s.stepped); return (b.image, b.frames) } // chat 怎么放都看不到
            s.away = { if Trace.lines.last?.contains("没露出来") == true { isAsking = true; try? await Task.sleep(for: .milliseconds(120)) }; return false } // 正要请常驻的让位
            let stage = s.stage(90); stage.verified = true
            stage.play([chat])
            let asked = await soon(300) { isAsking }
            stage.close(immediately: true); try? await Task.sleep(for: .milliseconds(350))
            check("关掉以后，还在等的旧任务不能再动：折栏和常驻的都在", asked && s.engine.mode == .folded && s.world.hidden == [chat] && !s.stepped)
            s.engine.stop()
        }
        // 14. 被取消的任务不能下「没盖住」的结论
        do {
            let s = Scene("cancelled", fold: [chat]); s.cover = bar([]).image; s.view = { bar([chat]).image }
            let stage = s.stage(91), place = span(bar([chat]).frames[chat]!)
            let task = Task { @MainActor in await stage.leaks([place]) }; task.cancel()
            let said = await task.value
            check("被取消的任务不下结论，不拉黑屏幕", said == nil && !stage.isBlind && !Backstage.isLeaky(91))
            stage.close(immediately: true); s.engine.stop()
        }

        // 15. 平时正让位、空的还没拍完，用户点了一个：不能当成「菜单栏收着时」那样，不看画面就按
        do {
            let s = Scene("clearing", fold: [stats, chat])
            let stage = s.stage(92, notch: 760, pace: 0.5)
            stage.play([stats, chat])
            let isClearing = await soon(300) { s.engine.mode == .solo(nil) && !stage.isEmpty }
            let got = await stage.serve(chat)
            check("正让位的时候点了一个：照样看清楚画面再给", isClearing && got?.first?.frame == s.draw(s).frames[chat] && stage.look != nil && !stage.wentUnseen)
            stage.close(immediately: true); s.engine.stop()
        }

        // 16. 菜单栏滑回来以后又正常拍过一批，这时再点别的：该看画面了，不能还当它收着
        do {
            let s = Scene("seen", fold: [chat, mail, vpn]); var isGone = true
            s.away = { isGone }; s.isResting = { !isGone }
            s.draw = { s in let b = bar(s.out, handle: !s.stepped); return (isGone ? empty : b.image, b.frames) }
            let stage = s.stage(94, pace: 0.5), first = await stage.serve(chat), unseen = stage.wentUnseen
            isGone = false; stage.play([chat, mail, vpn])
            let isShot = await soon(400) { s.book.looks[mail] != nil && s.isCrowd }
            check("菜单栏回来、又正常拍过一批：不再当它收着", first?.isEmpty == false && unseen && isShot && !stage.wentUnseen)
            stage.close(immediately: true); s.engine.stop()
        }

        // 回弹的尾巴很慢：笔画的边界一个像素都没动，只有边上半透明的在归位。也不能提前揭
        do {
            func tail(_ shift: CGFloat) -> CGImage { // 0 到 0.45，边界不变，只有左右两边的深浅在变
                let c = CGContext(data: nil, width: 2048, height: 66, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                func fill(_ x: CGFloat, _ width: CGFloat, _ alpha: CGFloat) { c.setFillColor(CGColor(gray: 0, alpha: alpha)); c.fill(CGRect(x: x, y: 16, width: width, height: 32)) }
                fill(1876, 128, 1); fill(1600, 6, 0.35 + shift * 1.2); fill(1606, 28, 1); fill(1634, 6, 0.95 - shift * 1.2)
                return c.makeImage()!
            }
            let start = awakeTime(), rest = tail(0), frames = [0.45, 0.36, 0.27, 0.18, 0.09].map { tail($0) }
            await Backstage.restored({ let t = awakeTime() - start; return t < 0.4 ? frames[min(4, Int(t / 0.08))] : rest }, scale: 2, Runs(rest, scale: 2))
            let at = awakeTime() - start
            check("揭幕布：只剩最后一点回弹，边界看不出来，也等它停（\(Int(at * 1000)) 毫秒，停在 400）", (0.52..<0.9).contains(at))
        }

        // 刚请别人让位、还没放新的，就关掉：系统至少让它们藏满 0.75 秒，太早揭开，正好看见它们冒出来
        do {
            let s = Scene("close-early", fold: [stats, chat]), stage = s.stage(96, notch: 760, pace: 0.5)
            stage.play([stats, chat])
            let isClearing = await soon(300) { s.engine.mode == .solo(nil) && stage.isSolo && stage.onStage == nil }
            let since = stage.soloAt; var lifted: Double?
            stage.close { lifted = awakeTime() - since }
            _ = await soon(300) { lifted != nil }
            check("刚让位就关掉：等满再揭（让位后 \(Int((lifted ?? 9) * 1000)) 毫秒，至少 425）", isClearing && (0.42..<1.3).contains(lifted ?? 9) && s.engine.mode == .folded && !s.stepped)
            s.engine.stop()
        }

        // 关掉又马上打开：旧的幕布留到新的盖好再撤
        do {
            let s = Scene("reopen", fold: [chat]), stage = s.stage(97), clean = Runs(bar([]).image, scale: 1)
            var drops = 0, isBack = false
            func lift(_ isRushed: Bool) { Backstage.whenRestored(stage.rig, clean, notBefore: awakeTime() + 0.1, drop: { drops += 1 }) { _ in isBack = true } }
            lift(false); Backstage.holds += 1
            await Backstage.settled(); let isHeld = isBack && drops == 0 && Backstage.held.count == 1
            Backstage.holds -= 1; let waiting = Backstage.held; Backstage.held = []; waiting.forEach { $0() }
            check("关掉又马上打开：旧的幕布等新的盖好才撤，中间不露馅", isHeld && drops == 1)
            drops = 0; isBack = false; lift(true); Backstage.holds += 1
            await Backstage.settled(atOnce: true); Backstage.holds -= 1
            check("用户要点菜单栏上别的图标：不留，马上撤", isBack && drops == 1 && Backstage.held.isEmpty)
            stage.close(immediately: true); s.engine.stop()
        }
    }
}
