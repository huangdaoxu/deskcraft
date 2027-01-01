// 后台拍照与底线停手测试：假菜单栏画面 + 假开关，不碰真实屏幕。
import SwiftUI
import Combine
@testable import BarDrawer

@main struct StageTests {
    nonisolated(unsafe) static var failed = 0
    static func check(_ name: String, _ ok: Bool) { print(ok ? "通过" : "失败", name); if !ok { failed += 1 } }
    /// 存盘在后台做，等它成立，默认最多两秒
    @MainActor static func soon(_ limit: Int = 200, _ ok: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<limit { if ok() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
        return false
    }

    /// 画一张假菜单栏（透明底，2x）：右边放时钟、控制中心，再放指定的图标。
    struct Spec { let width: Double; let seed: Int }
    static func draw(_ specs: [Spec]) -> CGImage {
        let w = 1512, h = 33
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * 2, pixelsHigh: h * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.black.set()
        // 左边是当前 App 菜单
        for x in [20, 54, 125, 170] { NSRect(x: x, y: 10, width: 24, height: 13).fill() }
        // 右边是时钟、控制中心、图标（从右往左排）
        var x = 1490.0
        func paint(_ wide: Double, _ seed: Int) {
            x -= wide
            for k in 0..<9 where (seed >> k) & 1 == 1 {
                NSRect(x: x + wide * Double(k % 3) / 3, y: 8 + Double(k / 3) * 6, width: max(wide / 3, 2), height: 6).fill()
            }
            NSRect(x: x, y: 7, width: wide, height: 1).fill()
            x -= 20
        }
        // 时钟（挨得近的两段）+ 两个系统图标
        x -= 64; NSRect(x: x, y: 9, width: 64, height: 14).fill()
        x -= 6 + 38; NSRect(x: x, y: 9, width: 38, height: 14).fill()
        x -= 22
        paint(15, 0b101101101)
        paint(17, 0b111010010)
        for s in specs.reversed() { paint(s.width, s.seed) }
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }

    static func iconImage(_ spec: Spec) -> CGImage {
        let w = Int(spec.width + 8), h = 33
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * 2, pixelsHigh: h * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.black.set()
        for k in 0..<9 where (spec.seed >> k) & 1 == 1 {
            NSRect(x: 4 + spec.width * Double(k % 3) / 3, y: 8 + Double(k / 3) * 6, width: max(spec.width / 3, 2), height: 6).fill()
        }
        NSRect(x: 4, y: 7, width: spec.width, height: 1).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }

    @MainActor static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0) // 一行一行写出来，卡住时看得出卡在哪
        // --part 1、2、3：分三份同时跑，不带就全跑
        let part = CommandLine.arguments.firstIndex(of: "--part").flatMap { Int(CommandLine.arguments[$0 + 1]) }
        if part != 1 {
            if part != 3 { await CrowdTests.run({ check($0, $1) }, { await soon($0, $1) }) }
            if part != 2 { await NotchTests.run({ check($0, $1) }, { await soon($0, $1) }) }
        }
        if part == nil || part == 1 { await basics() }
        try? FileManager.default.removeItem(at: FakeBar.folder)
        print(failed == 0 ? "全部通过" : "\(failed) 项失败")
        exit(failed == 0 ? 0 : 1)
    }
    @MainActor static func basics() async {
        let handleSpec = Spec(width: 18, seed: 0b110110110)
        let keptSpec = Spec(width: 20, seed: 0b011101001)
        let specs: [String: Spec] = [
            chat: Spec(width: 22, seed: 0b101010101),
            mail: Spec(width: 18, seed: 0b110011010),
            vpn: Spec(width: 26, seed: 0b100111100),
            stats: Spec(width: 120, seed: 0b111100111),
        ]
        let list = entry(chat) + entry(mail) + entry(vpn) + entry(stats) + entry(own, false)
        let procs = [app(chat, 101), app(mail, 102), app(vpn, 103), app(stats, 104), app(own, 105)]

        func setup(_ name: String, fold: [String], canPress: Bool = false) -> (FakeBar, FoldEngine) {
            let bar = FakeBar("stage-\(name)", list)
            bar.running = procs; bar.canPress = canPress
            let e = bar.engine(fold: fold)
            return (bar, e)
        }

        // 1. 相机瞎了（画面一直不动）+ 有缓存样子：只试最宽的第一个，马上停手、放回、不试第二个、保留缓存
        do {
            let (bar, e) = setup("blind-cached", fold: [chat, mail, vpn, stats])
            let book = LookBook()
            book.set(stats, iconImage(specs[stats]!), scale: 2, save: false) // 宽图标，无 seen，会排在最前
            book.set(chat, iconImage(specs[chat]!), scale: 2, save: false)
            let frozen = draw([handleSpec])
            var exposed: Set<String> = [], dropped = 0, stepped = false
            let rig = StageRig(
                scale: 2, displayID: 1, notch: 848.5, corner: .zero, barHeight: 33,
                bar: {
                    for id in [chat, mail, vpn, stats] where !bar.hidden.contains(id) { exposed.insert(id) }
                    return frozen
                },
                icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frozen, scale: 2), old: .folded)
            await stage.run([chat, mail, vpn, stats])
            check("相机拍不到变化（有缓存）：只放了第一个，不接着试下一个（放出过 \(exposed.sorted())）", exposed == [stats])
            check("相机拍不到变化（有缓存）：立刻停手并关后台", stage.isBlind && stage.isClosed && !stage.isActive && !e.staged)
            check("相机拍不到变化（有缓存）：全部放回折栏、折栏图标归位、幕布撤掉", e.mode == .folded && bar.hidden == [chat, mail, vpn, stats, own] && !stepped && dropped == 1)
            check("相机拍不到变化（有缓存）：保留上次存的样子，不误标空白", book.looks[stats] != nil && book.blank.isEmpty)
            e.stop()
        }

        // 2. 相机瞎了 + 没有任何缓存样子、也没辅助功能权限：同样只试第一个就停
        do {
            let (bar, e) = setup("blind-fresh", fold: [chat, mail, vpn], canPress: false)
            let book = LookBook()
            let frozen = draw([handleSpec, specs[stats]!])
            var exposed: Set<String> = [], dropped = 0, stepped = false
            let rig = StageRig(
                scale: 2, displayID: 2, notch: nil, corner: .zero, barHeight: 33,
                bar: {
                    for id in [chat, mail, vpn] where !bar.hidden.contains(id) { exposed.insert(id) }
                    return frozen
                },
                icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frozen, scale: 2), old: .folded)
            await stage.run([chat, mail, vpn])
            check("相机拍不到变化（无缓存无权限）：只放了第一个就停（放出过 \(exposed.sorted())）", exposed.count == 1)
            check("相机拍不到变化（无缓存无权限）：恢复原状且不标空白", stage.isBlind && stage.isClosed && e.mode == .folded && bar.hidden == [chat, mail, vpn, own] && !stepped && dropped == 1 && book.blank.isEmpty)
            e.stop()
        }

        // 3. 所有图标刚看过（isOld 全是 false），只剩 star 要上台，相机瞎了：不能留在 solo 空转
        do {
            let (bar, e) = setup("blind-star", fold: [chat, stats])
            let book = LookBook()
            book.set(stats, iconImage(specs[stats]!), scale: 2, save: true)
            book.set(chat, iconImage(specs[chat]!), scale: 2, save: true)
            let frozen = draw([handleSpec])
            var dropped = 0, stepped = false
            let rig = StageRig(
                scale: 2, displayID: 3, notch: 848.5, corner: .zero, barHeight: 33,
                bar: { frozen }, icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frozen, scale: 2), old: .folded)
            await stage.run([chat, stats])
            check("只上台最宽图标时相机瞎了：同样立刻停手、恢复原状", stage.isBlind && stage.isClosed && e.mode == .folded && bar.hidden == [chat, stats, own] && !stepped && dropped == 1)
            e.stop()
        }

        // 4. 排列页 portraits 遇到相机瞎了：只试第一个就停
        do {
            let (bar, e) = setup("blind-portraits", fold: [chat, mail, vpn])
            let book = LookBook()
            let frozen = draw([handleSpec])
            var exposed: Set<String> = [], dropped = 0
            let rig = StageRig(
                scale: 2, displayID: 4, notch: nil, corner: .zero, barHeight: 33,
                bar: {
                    for id in [chat, mail, vpn] where !bar.hidden.contains(id) { exposed.insert(id) }
                    return frozen
                },
                icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { _ in }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frozen, scale: 2), old: .folded)
            let done = await stage.portraits([chat, mail, vpn]) { _ in }
            check("排列页拍照遇相机瞎了：只试第一个即停，不接着拍", done.isEmpty && exposed.count == 1 && stage.isBlind && stage.isClosed && e.mode == .folded && dropped == 1)
            e.stop()
        }

        // 5. 截不到图（bar() 返回 nil）：立刻停手恢复
        do {
            let (_, e) = setup("blind-nil", fold: [chat, mail])
            let book = LookBook()
            let frozen = draw([handleSpec])
            var dropped = 0, stepped = false
            let rig = StageRig(
                scale: 2, displayID: 5, notch: nil, corner: .zero, barHeight: 33,
                bar: { nil }, icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frozen, scale: 2), old: .folded)
            await stage.run([chat, mail])
            check("截不到图（返回 nil）：立刻停手并撤幕布", stage.isBlind && stage.isClosed && e.mode == .folded && !stepped && dropped == 1)
            e.stop()
        }

        // 6. 点开图标 serve() 遇到相机瞎了：停手并标 isBlind，让 Serving 走直接放出兜底
        do {
            let (_, e) = setup("blind-serve", fold: [chat, mail])
            let book = LookBook()
            let frozen = draw([handleSpec])
            var dropped = 0
            let rig = StageRig(
                scale: 2, displayID: 6, notch: nil, corner: .zero, barHeight: 33,
                bar: { frozen }, icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { _ in }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frozen, scale: 2), old: .folded)
            let icons = await stage.serve(chat)
            check("点击图标时相机瞎了：停手、标盲、撤幕布，留给兜底逻辑", icons == nil && stage.isBlind && stage.isClosed && e.mode == .folded && dropped == 1)
            e.stop()
        }

        // 7. 正常相机（普通桌面）：每个收起的图标都拍得到、全部存进 LookBook，不停手
        do {
            let (bar, e) = setup("live-normal", fold: [chat, mail, vpn], canPress: false)
            let book = LookBook()
            var stepped = false, dropped = 0
            func liveBar() -> CGImage {
                var shown: [Spec] = []
                if !stepped { shown.append(handleSpec) }
                if !bar.hidden.contains(stats) { shown.append(keptSpec) }
                for id in [chat, mail, vpn] where !bar.hidden.contains(id) { shown.append(specs[id]!) }
                return draw(shown)
            }
            let frontImg = liveBar()
            let rig = StageRig(
                scale: 2, displayID: 7, notch: nil, corner: .zero, barHeight: 33,
                bar: { liveBar() }, icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 2), old: .folded)
            await stage.run([chat, mail, vpn])
            check("正常菜单栏：三个图标全部拍到，不误停手", !stage.isBlind && !stage.isClosed && book.looks[chat] != nil && book.looks[mail] != nil && book.looks[vpn] != nil)
            stage.close(immediately: true)
            check("正常收工：图标全收好、幕布撤掉", stage.isClosed && e.mode == .folded && bar.hidden == [chat, mail, vpn, own] && dropped == 1)
            e.stop()
        }

        // 8. 正常相机 + 第一个 App 真的没有菜单栏图标（AX 确认空、且 clear 看到常驻图标消失）：不误判相机瞎，继续拍第二个
        do {
            let (bar, e) = setup("live-iconless", fold: [chat, mail], canPress: true)
            let book = LookBook()
            var stepped = false
            func liveBar() -> CGImage {
                var shown: [Spec] = []
                if !stepped { shown.append(handleSpec) }
                if !bar.hidden.contains(stats) { shown.append(keptSpec) }
                // chat 故意不画（假装它真的没图标），mail 正常画出来
                if !bar.hidden.contains(mail) { shown.append(specs[mail]!) }
                return draw(shown)
            }
            let frontImg = liveBar()
            let rig = StageRig(
                scale: 2, displayID: 8, notch: nil, corner: .zero, barHeight: 33,
                bar: { liveBar() },
                icons: { _ in [] }, // chat 报空，mail 即使没报也会靠画面站稳认出
                systemIcons: { [] },
                dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 2), old: .folded)
            await stage.run([chat, mail])
            check("正常菜单栏里首个 App 真无图标：标空白并继续拍第二个", !stage.isBlind && book.blank[chat] != nil && book.looks[mail] != nil)
            stage.close(immediately: true)
            e.stop()
        }

        // 9. 没动过图标就关掉（快速开关）：幕布同步立刻撤掉
        do {
            let (_, e) = setup("fast-close", fold: [chat])
            let book = LookBook()
            let frozen = draw([handleSpec])
            var dropped = 0
            let rig = StageRig(
                scale: 2, displayID: 9, notch: nil, corner: .zero, barHeight: 33,
                bar: { frozen }, icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: { dropped += 1 }, stepAside: { _ in }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frozen, scale: 2), old: .folded)
            stage.close()
            check("没动过图标直接关：同步立刻撤掉幕布", dropped == 1 && stage.isClosed && !e.staged)
            e.stop()
        }

        // 10. 旧版被污染的 looks/none.json 能自动恢复；新版 verified blank 可持久；AX 报出图标时不误标空白
        do {
            let dir = FakeBar.folder.appendingPathComponent("lookbook-recover")
            let noneURL = dir.appendingPathComponent("looks/none.json")
            try! FileManager.default.createDirectory(at: noneURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            // 模拟旧版写入的无版本号字典 [String: Date]
            try! JSONEncoder().encode([chat: Date(), mail: Date()]).write(to: noneURL)
            let book1 = LookBook(); book1.load(dir)
            check("旧版误记的「没有图标」不认，重新去看", book1.blank.isEmpty)
            book1.missing(chat, sure: true)
            let book2 = LookBook()
            check("新版确认没有图标的，存下来，下次还记得", await soon { book2.load(dir); return book2.blank[chat] != nil })
            book2.unblank([chat])
            let book3 = LookBook()
            check("发现其实有图标，马上从名单里去掉并存下来", await soon { book3.load(dir); return book3.blank.isEmpty })

            // 相机正常，但 App 报得出 AX 图标却暂时没拍到：绝不能记进 blank
            let (bar, e) = setup("ax-not-blank", fold: [chat, mail], canPress: true)
            let book4 = LookBook()
            var stepped = false
            func liveBar() -> CGImage {
                var shown: [Spec] = []
                if !stepped { shown.append(handleSpec) }
                if !bar.hidden.contains(stats) { shown.append(keptSpec) }
                if !bar.hidden.contains(mail) { shown.append(specs[mail]!) }
                return draw(shown)
            }
            let fakeIcon = IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: CGRect(x: 900, y: 4, width: 24, height: 24))
            let frontImg = liveBar()
            let rig = StageRig(
                scale: 2, displayID: 10, notch: nil, corner: .zero, barHeight: 33,
                bar: { liveBar() },
                icons: { pids in pids.contains(101) ? [fakeIcon] : [] }, // chat 报得出 AX 图标
                systemIcons: { [] },
                dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.12
            )
            let stage = Backstage.start(e, rig: rig, book: book4, front: Runs(frontImg, scale: 2), old: .folded)
            await stage.run([chat, mail])
            check("App 自己报得出 AX 图标时没拍到：绝不误标成 blank", book4.blank[chat] == nil && book4.looks[mail] != nil)
            stage.close(immediately: true)
            e.stop()
        }

        // 11. Curtain.compose 三层合成（ground + fill + icons）：把去底色后的图标叠回底色，与原图最多差 1
        do {
            let srgb = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
            let w = 1512 * 2, h = 33 * 2
            let fg = draw([handleSpec, keptSpec])
            let rawCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            rawCtx.setFillColor(CGColor(colorSpace: srgb, components: [0.85, 0.85, 0.85, 0.6])!)
            rawCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            rawCtx.draw(fg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let raw = rawCtx.makeImage()!
            let groundCtx = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            groundCtx.setFillColor(CGColor(colorSpace: srgb, components: [0.2, 0.4, 0.7, 1])!)
            groundCtx.fill(CGRect(x: 0, y: 0, width: w, height: h + 40))
            let ground = groundCtx.makeImage()!
            // 期望：ground + raw
            let area = CGRect(x: 800 * 2, y: 0, width: 500 * 2, height: h)
            let expCtx = CGContext(data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: Int(area.width) * 4, space: srgb, bitmapInfo: info)!
            expCtx.draw(ground.cropping(to: area)!, in: CGRect(x: 0, y: 0, width: area.width, height: area.height))
            expCtx.draw(raw.cropping(to: area)!, in: CGRect(x: 0, y: 0, width: area.width, height: area.height))
            let expected = expCtx.makeImage()!
            let peeled = Backdrop.peel(raw)
            let composed = Curtain.compose(ground, peeled.fill, peeled.image, area)!
            func bytes(_ img: CGImage) -> [UInt8] {
                var px = [UInt8](repeating: 0, count: img.width * img.height * 4)
                CGContext(data: &px, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4, space: srgb, bitmapInfo: info)!.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
                return px
            }
            let diff = zip(bytes(expected), bytes(composed)).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
            check("Curtain 三层合成（桌面 + 底色条 + 去底图标）与直接叠原图最多差 1（实测 \(diff)）", peeled.fill != nil && diff <= 1)
        }

        // 12. 拉幕布之前先认一认自己：底色没去掉、整条菜单栏成了一段，就一个图标都不能动
        do {
            let screen = NSRect(x: 0, y: 0, width: 1512, height: 982), clear = Runs(draw([handleSpec, keptSpec]), scale: 2)
            let mine = clear.icons[clear.icons.count - 4] // 从右往左：时钟、两个系统图标、常驻的，然后是折栏
            let handle = NSRect(x: (mine.start + mine.end) / 2 - 19, y: 949, width: 38, height: 33)
            let whole = CGContext(data: nil, width: 3024, height: 66, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            whole.setFillColor(gray: 0.85, alpha: 1); whole.fill(CGRect(x: 0, y: 0, width: 3024, height: 66))
            check("认得出折栏自己的图标才拉幕布", Backstage.knows(clear, handle, on: screen))
            check("整条菜单栏被当成一个图标：不动", !Backstage.knows(Runs(whole.makeImage()!, scale: 2), handle, on: screen))
            check("该有折栏图标的地方是空的（拍到的不是眼前这条）：不动", !Backstage.knows(clear, handle.offsetBy(dx: -300, dy: 0), on: screen))
            check("别的屏幕上整条被当成一个图标：盖不住，也不动", Backstage.isReadable(clear, width: 1512) && !Backstage.isReadable(Runs(whole.makeImage()!, scale: 2), width: 1512))
            check("折栏图标不在这块屏幕上：不拦", Backstage.knows(clear, handle.offsetBy(dx: 1600, dy: 0), on: screen) && Backstage.knows(clear, nil, on: screen))
        }

        // 全屏：幕布拉好以后，鼠标一离开，菜单栏就自己收走了。这时点那一条里的图标，照样要能打开
        for isBlank in [false, true] { // 收走以后，可能拍不到，也可能拍到一张空的
            let (bar, e) = setup("away-\(isBlank)", fold: [chat, mail, stats], canPress: true)
            var isAway = false, stepped = false, dropped = 0
            let empty = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3024, pixelsHigh: 66, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.cgImage!
            func liveBar() -> CGImage {
                draw((stepped ? [] : [handleSpec]) + (bar.hidden.contains(vpn) ? [] : [keptSpec]) + [chat, mail, stats].filter { !bar.hidden.contains($0) }.map { specs[$0]! })
            }
            // 别人都让位以后，它紧挨着系统图标
            func spot(_ id: String) -> CGRect { CGRect(x: 1292 - specs[id]!.width, y: 0, width: specs[id]!.width, height: 33) }
            let names: [pid_t: String] = [101: chat, 102: mail, 104: stats]
            let rig = StageRig(scale: 2, displayID: 31, notch: nil, corner: .zero, barHeight: 33,
                               bar: { isAway ? isBlank ? empty : nil : liveBar() },
                               icons: { pids in pids.compactMap { names[$0] }.map { .init(item: AXItem(element: AXUIElementCreateSystemWide()), frame: spot($0)) } },
                               systemIcons: { [] }, isAway: { isAway }, dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.2)
            let book = LookBook(), stage = Backstage.start(e, rig: rig, book: book, front: Runs(liveBar(), scale: 2), old: .folded)
            isAway = true
            stage.play([chat, mail, stats])
            try? await Task.sleep(for: .milliseconds(300))
            check("菜单栏收着：不去拍，也不当成拍不到而停手，更不记成没有图标", stage.isActive && !stage.isBlind && e.mode == .folded && book.blank.isEmpty && dropped == 0)
            let start = awakeTime(), icons = await stage.serve(mail)
            check("菜单栏收着时点一个：别人让位，按它报的位置打开（\(Int((awakeTime() - start) * 1000)) 毫秒）", icons?.map(\.frame) == [spot(mail)] && e.mode == .solo(mail) && stepped && !stage.isBlind && awakeTime() - start < 0.4)
            isAway = false
            stage.play([chat, mail, stats])
            check("菜单栏回来了：接着拍完剩下的", await soon(600) { [chat, mail, stats].allSatisfy { book.looks[$0] != nil } } && stage.isActive)
            stage.close()
            check("关掉：全都收好，折栏图标归位", await soon { dropped == 1 } && e.mode == .folded && !stepped && bar.hidden == [chat, mail, stats, own])
            e.stop()
        }

        // 菜单栏从浅变深（比如进了全屏）：没拍过深色的，先把浅色的反过来用，不退回 App 图标；拍到了再换
        do {
            let dir = FakeBar.folder.appendingPathComponent("lookbook-flip"), book = LookBook()
            func ink(_ image: NSImage?) -> (light: Bool, alpha: Int)? {
                guard let picture = image?.cgImage(forProposedRect: nil, context: nil, hints: nil), let whole = Runs(picture, scale: 2).whole else { return nil }
                return (!Runs.isDark(picture, whole, scale: 2), stride(from: 0, to: whole.print.count, by: 2).reduce(0) { $0 + Int(whole.print[$1]) })
            }
            book.load(dir); book.ink(dark: true); book.set(chat, iconImage(specs[chat]!), scale: 2, save: true); _ = await soon(1000) { book.faces[chat] != nil }
            let before = ink(book.looks[chat])
            book.ink(dark: false)
            let borrowed = ink(book.looks[chat])
            check("字变成浅色、还没拍过：把深色的反过来先用着", book.borrowed == [chat] && before?.light == false && borrowed?.light == true && abs((borrowed?.alpha ?? 0) - (before?.alpha ?? -999)) < 60)
            check("借来的还是要重新拍", book.isOld(chat) && book.faces[chat] == nil)
            book.set(chat, book.looks[chat]!.cgImage(forProposedRect: nil, context: nil, hints: nil)!, scale: 2, save: true); _ = await soon { book.faces[chat] != nil }
            let again = LookBook(); again.load(dir); again.ink(dark: true); again.ink(dark: false)
            check("拍到以后就是自己的了，两种都存着", book.borrowed.isEmpty && again.borrowed.isEmpty && ink(again.looks[chat])?.light == true)
            again.ink(dark: true); check("变回深色：用回原来拍的", ink(again.looks[chat])?.light == false && again.borrowed.isEmpty)
            let colour = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: colour); NSColor.red.set(); NSRect(x: 0, y: 0, width: 4, height: 4).fill(); NSGraphicsContext.restoreGraphicsState()
            let after = LookBook.flipped(colour.cgImage!).map { NSBitmapImageRep(cgImage: $0) }?.colorAt(x: 1, y: 1)
            check("彩色的不反", (after?.redComponent ?? 0) > 0.8 && (after?.greenComponent ?? 1) < 0.35)
            /// 画一张图，反过来以后这一点有多亮（0 黑，1 白，nil 透明）
            func flip(_ wide: Int, _ paint: (CGContext) -> Void, at spots: [(Int, Int)]) -> [Double?] {
                let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
                let c = CGContext(data: nil, width: wide, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!; paint(c)
                let out = CGContext(data: nil, width: wide, height: 40, bitsPerComponent: 8, bytesPerRow: wide * 4, space: space, bitmapInfo: info)!
                out.draw(LookBook.flipped(c.makeImage()!)!, in: CGRect(x: 0, y: 0, width: wide, height: 40)); let p = out.data!.bindMemory(to: UInt8.self, capacity: wide * 160)
                return spots.map { x, y in let i = ((39 - y) * wide + x) * 4; return p[i + 3] < 30 ? nil : Double(p[i]) / Double(p[i + 3]) }
            }
            func fill(_ c: CGContext, _ gray: CGFloat, _ r: CGRect) { c.setFillColor(gray: gray, alpha: 1); c.fill(r) }
            let cat = flip(60, { c in fill(c, 1, CGRect(x: 4, y: 4, width: 32, height: 32)); fill(c, 0, CGRect(x: 12, y: 8, width: 16, height: 20)) }, at: [(6, 6), (20, 18)])
            let chart = flip(160, { c in
                fill(c, 0.1, CGRect(x: 4, y: 4, width: 70, height: 32)); c.setFillColor(red: 0.2, green: 0.5, blue: 1, alpha: 1); c.fill(CGRect(x: 8, y: 6, width: 30, height: 12))
                fill(c, 0, CGRect(x: 90, y: 8, width: 4, height: 24)); fill(c, 0, CGRect(x: 90, y: 28, width: 20, height: 4)) // 旁边的黑字
            }, at: [(60, 30), (92, 20)])
            let disc = flip(40, { c in c.setFillColor(gray: 0, alpha: 1); c.fillEllipse(in: CGRect(x: 4, y: 4, width: 32, height: 32)); c.setBlendMode(.clear); c.fill(CGRect(x: 14, y: 16, width: 12, height: 6)) }, at: [(20, 8), (20, 18)])
            check("自带底板的彩色图标不反成底片（白底黑猫、黑框柱状图），旁边的黑字照样变白", cat[0] ?? 0 > 0.9 && cat[1] ?? 1 < 0.1 && chart[0] ?? 1 < 0.2 && chart[1] ?? 0 > 0.9)
            check("镂空的单色圆照样变白，镂空的地方还是透明", disc[0] ?? 0 > 0.9 && disc[1] == nil)
        }

        // 打开之前先问折栏自己的图标，菜单栏上的字是深是浅
        do {
            let book = LookBook.shared
            var says = false
            Shelf.darkInk = { says }
            book.ink(dark: true); Shelf.guessInk()
            check("不等截图，先按折栏图标说的配颜色", !book.darkInk)
            Shelf.sawInk(dark: false); says = true; Shelf.guessInk()
            check("猜对了，下次接着猜", book.darkInk)
            Shelf.sawInk(dark: false); Shelf.sawInk(dark: false); Shelf.guessInk()
            check("连着猜错两次，以后只信截图", !book.darkInk)
            Shelf.darkInk = { nil }
        }

        // 幕布没盖住：头一个图标刚冒出来就发现，马上停手；换桌面以前不再试。盖住了的话照常往下拍
        for isCovered in [false, true] {
            let (bar, e) = setup("leak-\(isCovered)", fold: [chat, mail], canPress: false)
            var dropped = 0, exposed: Set<String> = []
            func liveBar() -> CGImage {
                for id in [chat, mail] where !bar.hidden.contains(id) { exposed.insert(id) }
                return draw([handleSpec, keptSpec].filter { $0.seed != keptSpec.seed || !bar.hidden.contains(stats) } + [chat, mail].filter { !bar.hidden.contains($0) }.map { specs[$0]! })
            }
            let before = liveBar(), all = CGRect(x: 0, y: 0, width: before.width, height: before.height)
            let rig = StageRig(scale: 2, displayID: isCovered ? 51 : 52, notch: nil, corner: .zero, barHeight: 33, bar: { liveBar() }, view: { isCovered ? before : liveBar() }, covering: { (before, all) },
                               icons: { _ in [] }, systemIcons: { [] }, dropCurtains: { dropped += 1 }, stepAside: { _ in }, changed: {}, pace: 0.2)
            let stage = Backstage.start(e, rig: rig, book: LookBook(), front: Runs(before, scale: 2), old: .folded)
            await stage.run([chat, mail])
            if isCovered {
                check("眼前没变，说明盖住了：接着拍完", exposed == [chat, mail] && !stage.isBlind && !Backstage.isLeaky(51)); stage.close(); _ = await soon { dropped == 1 }
            } else {
                check("眼前跟着变了，说明没盖住：放出一个就停手，全放回去", exposed.count == 1 && stage.isBlind && stage.isClosed && dropped == 1 && e.mode == .folded)
                let isLeaky = Backstage.isLeaky(52); Camera.invalidate()
                check("换桌面以前不再试，换了再试", isLeaky && !Backstage.isLeaky(52))
            }
            e.stop()
        }

        // 幕布只盖了一小条（分界分错时就是这样）：图标落在外面，就算没盖住
        do {
            let bar = draw([handleSpec, keptSpec]), narrow = CGRect(x: 1650, y: 0, width: 74, height: 66)
            let rig = StageRig(scale: 2, displayID: 53, notch: nil, corner: .zero, barHeight: 33, bar: { bar }, view: { bar }, covering: { (bar.cropping(to: narrow)!, narrow) })
            let outside = await rig.isLeaking([600...620]), inside = await rig.isLeaking([830...850]), none = await rig.isLeaking([])
            check("图标落在幕布外面：没盖住；落在里面、画面一样：盖住了", outside == true && inside == false && none == false)
        }

        // 没有幕布时点了一个，还没弹出来就改了主意：谁放出来的谁收回去，别人放的不动
        do {
            let (bar, e) = setup("lend", fold: [chat, mail], canPress: true)
            let row = ShelfPanel(EmptyView(), model: nil, stay: { 10 }), first = Serving(chat, e), second = Serving(mail, e)
            let opening = Task { await first.run(nil, right: false, ratio: 0.5, row) }
            let isOut = await soon { e.mode == .one(chat) }
            first.stop(); second.putBack()
            check("还没轮到的那个不去收别人放出来的", isOut && e.mode == .one(chat))
            _ = await opening.value; first.putBack()
            check("改了主意：放出来的那个收得回去", e.mode == .folded && bar.hidden == [chat, mail, own])
            e.stop()
        }

        // 刚放出来就关掉：系统会先收掉、再完整地冒出来一下，所以幕布多盖一会儿。用户这时点了菜单栏上别的，也得等它淡完，只是不再核对
        for impatient in [false, true] {
            let (bar, e) = setup("young-\(impatient)", fold: [chat])
            var dropped = 0
            func liveBar() -> CGImage { draw([handleSpec] + (bar.hidden.contains(stats) ? [] : [keptSpec]) + (bar.hidden.contains(chat) ? [] : [specs[chat]!])) }
            let rig = StageRig(scale: 2, displayID: 41, notch: nil, corner: .zero, barHeight: 33, bar: { liveBar() }, icons: { _ in [] }, systemIcons: { [] },
                               dropCurtains: { dropped += 1 }, stepAside: { _ in }, changed: {}, pace: 0.5)
            let stage = Backstage.start(e, rig: rig, book: LookBook(), front: Runs(liveBar(), scale: 2), old: .folded)
            stage.play([chat]); let isOut = await soon { e.mode == .one(chat) }
            stage.close(); let start = awakeTime()
            if impatient {
                await Backstage.settled(atOnce: true); let waited = awakeTime() - start
                check("盖着时用户点了别的图标：一淡完就揭，不早也不晚（\(Int(waited * 1000)) 毫秒）", isOut && dropped == 1 && waited > 0.25 && waited < 0.8)
            } else {
                try? await Task.sleep(for: .milliseconds(250)); let held = dropped == 0, isLifted = await soon { dropped == 1 }
                check("刚放出来就关：幕布多盖一会儿，再揭开", isOut && held && isLifted && e.mode == .folded)
            }
            e.stop()
        }

        // 实时画面先更新过，正式拍的时候样子没变：也要存下来，下次打开才有
        do {
            let dir = FakeBar.folder.appendingPathComponent("lookbook-live-first"), book = LookBook(), picture = iconImage(specs[chat]!)
            book.load(dir); book.set(chat, picture, scale: 2, save: false); _ = await soon { book.looks[chat] != nil }
            try? await Task.sleep(for: .milliseconds(50))
            book.set(chat, picture, scale: 2, save: true)
            let again = LookBook()
            check("先有实时画面、后来正式拍的那张也存得下来", await soon { again.load(dir); return again.looks[chat] != nil && book.faces[chat] != nil })
        }

        // 正在换人的空当里收工：台上没人，但刚收掉的那个还在淡出，幕布要等它淡完
        do {
            let (bar, e) = setup("close-mid-swap", fold: [chat, mail])
            var dropped = 0, stepped = false
            func liveBar() -> CGImage {
                draw((stepped ? [] : [handleSpec]) + (bar.hidden.contains(stats) ? [] : [keptSpec]) + [chat, mail].filter { !bar.hidden.contains($0) }.map { specs[$0]! })
            }
            let rig = StageRig(scale: 2, displayID: 21, notch: nil, corner: .zero, barHeight: 33, bar: { liveBar() }, icons: { _ in [] }, systemIcons: { [] },
                               dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.4)
            let stage = Backstage.start(e, rig: rig, book: LookBook(), front: Runs(liveBar(), scale: 2), old: .folded)
            stage.play([chat, mail])
            var wasOn = false
            let swapping = await soon { if e.mode != .folded { wasOn = true }; return wasOn && e.mode == .folded }
            stage.close()
            check("换人的空当里收工：旧图标还没淡完，幕布先不撤", swapping && dropped == 0)
            check("淡完就撤，图标都收好", await soon { dropped == 1 } && bar.hidden == [chat, mail, own])
            e.stop()
        }

        curtainPickTests()
        curtainFollowTests(); pageGroundTests()

        // 13-15. macOS 27 过渡动画（55–70ms 开始淡出、200ms 消失；100ms 淡入、250ms 站稳）下换人拍照与点开
        await transitionTests(list: list, procs: procs, handleSpec: handleSpec, keptSpec: keptSpec)

        // 16-22. 成批放出一次拍完：全放得下且只剩最宽的、放不下退老路、重叠双弃、中途点别的/关掉、权限不够、Mode.some
        await crowdTests(list: list, procs: procs, handleSpec: handleSpec, keptSpec: keptSpec)
    }

    /// 模拟 macOS 27 菜单栏图标淡入淡出（按 results-lab/fade/probe.txt 实测曲线，1024×33 @1x 匹配云端测试机，避免 debug 下 Runs.init 拖歪节奏）：
    /// 旧图标 65ms 开始淡出、~195ms 降到 alpha 40 以下、215ms 归零；新图标 90ms 起缓出淡入（100ms 过 40 阈值）、250ms 站稳。
    /// 三个图标用同等暗度的深红/深绿/深蓝（对 Runs 亮度一致，像真机黑字），右侧对齐叠在同一槽位，混进一点尾影就能检出。
    @MainActor static func transitionTests(list: [Any], procs: [RunningApp], handleSpec: Spec, keptSpec: Spec) async {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let tint: CGFloat = 60.0 / 255.0
        struct Shape {
            let width: Double
            let rects: [CGRect] // 相对 (left, 0) 的笔画矩形
            let rgb: (CGFloat, CGFloat, CGFloat)
        }
        func specRects(_ spec: Spec) -> [CGRect] {
            var out = [CGRect(x: 0, y: 7, width: spec.width, height: 1)]
            for k in 0..<9 where (spec.seed >> k) & 1 == 1 {
                out.append(CGRect(x: spec.width * Double(k % 3) / 3, y: 8 + Double(k / 3) * 6, width: max(spec.width / 3, 2), height: 6))
            }
            return out
        }
        let shapes: [String: Shape] = [
            stats: Shape(width: 120, rects: specRects(Spec(width: 120, seed: 0b111111111)), rgb: (tint, 0, 0)),
            mail: Shape(width: 20, rects: specRects(Spec(width: 20, seed: 0b110101110)), rgb: (0, tint, 0)),
            chat: Shape(width: 20, rects: specRects(Spec(width: 20, seed: 0b011110011)), rgb: (0, 0, tint)),
        ]
        // 1024pt 宽，从右 1002 往左排：时钟(64)+6+38+22+系统1(15)+20+系统2(17)+20+常驻(20)+20+折栏(18)+20 = 280 -> 槽位右缘 722
        let slotRight = 722.0

        func drawFading(items: [(Shape, CGFloat)], withHandle: Bool, withKept: Bool) -> CGImage {
            let w = 1024, h = 33
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            func fill(_ rect: CGRect, _ rgb: (CGFloat, CGFloat, CGFloat), _ alpha: CGFloat) {
                ctx.setFillColor(CGColor(colorSpace: srgb, components: [rgb.0, rgb.1, rgb.2, alpha])!)
                ctx.fill(rect)
            }
            for x in [20, 54, 125, 170] { fill(CGRect(x: x, y: 10, width: 24, height: 13), (0, 0, 0), 1) }
            var x = 1002.0
            func paintSpec(_ spec: Spec, right: Double) {
                let left = right - spec.width
                ctx.setFillColor(CGColor(colorSpace: srgb, components: [0, 0, 0, 1])!)
                for r in specRects(spec) { ctx.fill(r.offsetBy(dx: left, dy: 0)) }
            }
            x -= 64; fill(CGRect(x: x, y: 9, width: 64, height: 14), (0, 0, 0), 1)
            x -= 6 + 38; fill(CGRect(x: x, y: 9, width: 38, height: 14), (0, 0, 0), 1)
            x -= 22
            paintSpec(Spec(width: 15, seed: 0b101101101), right: x); x -= 35
            paintSpec(Spec(width: 17, seed: 0b111010010), right: x); x -= 37
            if withKept { paintSpec(keptSpec, right: x) }; x -= keptSpec.width + 20
            if withHandle { paintSpec(handleSpec, right: x) }
            // 所有折叠图标右对齐到同一个 slotRight，精确还原宽图标尾部压住窄图标、以及两个窄图标同槽交叉淡入淡出
            for (shape, alpha) in items where alpha > 0.005 {
                let left = slotRight - shape.width
                ctx.setFillColor(CGColor(colorSpace: srgb, components: [shape.rgb.0, shape.rgb.1, shape.rgb.2, alpha])!)
                for r in shape.rects { ctx.fill(r.offsetBy(dx: left, dy: 0)) }
            }
            return ctx.makeImage()!
        }

        func pixelStats(_ image: NSImage?) -> (maxAlpha: Int, redPx: Int, greenPx: Int, bluePx: Int) {
            guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return (0, 999, 0, 999) }
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)?
                .draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            var maxA = 0, red = 0, green = 0, blue = 0
            for i in stride(from: 0, to: px.count, by: 4) {
                let a = Int(px[i + 3])
                if a > maxA { maxA = a }
                guard a > 0 else { continue }
                if px[i] >= 2 { red += 1 }
                if px[i + 1] >= 2 { green += 1 }
                if px[i + 2] >= 2 { blue += 1 }
            }
            return (maxA, red, green, blue)
        }

        func makeSim(bar: FakeBar, ids: [String], pace: Double) -> (sync: () -> Void, render: (Bool, Bool) -> CGImage) {
            var state: [String: (shown: Bool, since: Double)] = [:]
            for id in ids { state[id] = (!bar.hidden.contains(id), awakeTime() - 10) }
            func sync() {
                let now = awakeTime(), hidden = bar.hidden
                for id in ids {
                    let shown = !hidden.contains(id)
                    if state[id]?.shown != shown { state[id] = (shown, now) }
                }
            }
            func alpha(of id: String, at now: Double) -> CGFloat {
                guard let st = state[id] else { return 0 }
                // 按 30fps（33ms）合成器刷新取整，还原录屏抓到相邻帧落在同一淡入淡出阶段（shots3/en-panel.png 实测场景）
                let dt = floor((now - st.since) / pace / 0.033) * 0.033
                if st.shown {
                    // 贴合 fade/probe.txt 放出Cloud1：75ms 起淡入、~95ms 过 40 阈值、265ms 站稳
                    if dt < 0.075 { return 0 }
                    if dt < 0.265 { let u = (dt - 0.075) / 0.19; return CGFloat(1 - pow(1 - u, 2.2)) }
                    return 1
                } else {
                    // 贴合 fade/probe.txt 收回Boxes1/Stats2：55ms 开始淡出、~175ms 降到 40 以下、210ms 彻底归零
                    if dt < 0.055 { return 1 }
                    if dt < 0.21 { let u = (dt - 0.055) / 0.155; return CGFloat(pow(1 - u, 1.4)) }
                    return 0
                }
            }
            func render(withHandle: Bool, withKept: Bool) -> CGImage {
                sync()
                let now = awakeTime()
                // 先画正在淡出的，再画正在淡入的，和系统合成顺序一致
                let ordered = ids.sorted { !(state[$0]?.shown ?? false) && (state[$1]?.shown ?? false) }
                let items = ordered.compactMap { id -> (Shape, CGFloat)? in
                    guard let s = shapes[id] else { return nil }
                    let a = alpha(of: id, at: now)
                    return a > 0.005 ? (s, a) : nil
                }
                return drawFading(items: items, withHandle: withHandle, withKept: withKept)
            }
            return (sync, render)
        }

        let pace = 1.0 // 按真实 1:1 时间表跑，不压缩倍率，避免 debug 下调度开销拖歪 20ms 采样节奏

        // 13. 后台连拍换人（still: true）：宽 stats -> 窄 mail -> 同槽 chat，存下来的图不能有上一个图标的残影，且满不透明度
        do {
            let bar = FakeBar("stage-fade-still", list); bar.running = procs; bar.canPress = false
            let e = bar.engine(fold: [stats, mail, chat]), book = LookBook()
            let sim = makeSim(bar: bar, ids: [stats, mail, chat], pace: pace)
            let watch = e.objectWillChange.sink { _ in DispatchQueue.main.async { sim.sync() } }
            var stepped = false
            let frontImg = drawFading(items: [], withHandle: true, withKept: true)
            let rig = StageRig(
                scale: 1, displayID: 21, notch: nil, corner: .zero, barHeight: 33,
                bar: { sim.render(!stepped, !bar.hidden.contains(vpn)) },
                icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: pace
            )
            // 给 stats 设个旧的宽图让它排第一先上台，再切到 mail，再切到 chat（play 会进 stay 循环，所以等拍齐后收工）
            book.set(stats, iconImage(Spec(width: 120, seed: 0b111111111)), scale: 2, save: false)
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            stage.play([stats, mail, chat])
            let allDone = await soon(500) { !book.isOld(stats) && book.looks[mail] != nil && book.looks[chat] != nil }
            let mSt = pixelStats(book.looks[mail]), cSt = pixelStats(book.looks[chat])
            check("过渡动画后台换拍（宽红→窄绿）：mail 零红残影且满不透明度（red=\(mSt.redPx) green=\(mSt.greenPx) a=\(mSt.maxAlpha)）", allDone && mSt.redPx == 0 && mSt.bluePx == 0 && mSt.greenPx > 40 && mSt.maxAlpha >= 245)
            check("过渡动画后台换拍（同槽绿→蓝）：chat 零绿红残影且满不透明度（green=\(cSt.greenPx) red=\(cSt.redPx) blue=\(cSt.bluePx) a=\(cSt.maxAlpha)）", allDone && cSt.greenPx == 0 && cSt.redPx == 0 && cSt.bluePx > 40 && cSt.maxAlpha >= 245)
            stage.close(immediately: true); watch.cancel(); e.stop()
        }

        // 14. 用户点开换人（serve / still: false）：不先收旧图标（点开快），但随后 stay->cut 等旧图标淡完再剪，存下的实时图零残影
        do {
            let bar = FakeBar("stage-fade-serve", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, mail, chat]), book = LookBook()
            let sim = makeSim(bar: bar, ids: [stats, mail, chat], pace: pace)
            let watch = e.objectWillChange.sink { _ in DispatchQueue.main.async { sim.sync() } }
            var stepped = false
            let frontImg = drawFading(items: [], withHandle: true, withKept: true)
            let mailFrame = CGRect(x: slotRight - 20, y: 4, width: 20, height: 24)
            let chatFrame = CGRect(x: slotRight - 20, y: 4, width: 20, height: 24)
            let statsFrame = CGRect(x: slotRight - 120, y: 4, width: 120, height: 24)
            let rig = StageRig(
                scale: 1, displayID: 22, notch: nil, corner: .zero, barHeight: 33,
                bar: { sim.render(!stepped, !bar.hidden.contains(vpn)) },
                icons: { pids in
                    if pids.contains(102) { return [IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: mailFrame)] }
                    if pids.contains(101) { return [IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: chatFrame)] }
                    if pids.contains(104) { return [IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: statsFrame)] }
                    return []
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: pace
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            // 先让同槽的蓝 chat 上台并站稳
            _ = await stage.serve(chat)
            try? await Task.sleep(for: .milliseconds(Int(350 * pace)))
            // 用户直接点 mail：serve 不应先等 chat 淡完（应明显快于 vacate+fadeIn 的 480ms*pace）
            let t0 = awakeTime()
            let got1 = await stage.serve(mail)
            let dt1 = (awakeTime() - t0) / pace
            check("用户点开同槽换人（蓝→绿）：serve 不等旧图标先收，响应快（等效 \(Int(dt1 * 1000))ms）", got1?.isEmpty == false && dt1 < 0.6)
            // 等随后的 stay->cut 更新实时图，确认里面零蓝色残影且满不透明度
            let updated1 = await soon { book.looks[mail] != nil }
            let s1 = pixelStats(book.looks[mail])
            check("用户点开同槽换人后 cut()：等旧蓝淡完再剪，零蓝残影（blue=\(s1.bluePx) green=\(s1.greenPx) a=\(s1.maxAlpha)）", updated1 && s1.bluePx == 0 && s1.redPx == 0 && s1.greenPx > 40 && s1.maxAlpha >= 245)

            // 再测宽红 stats 在台上 -> 用户直接点 mail（复现 p6-desk-2-open-1.png 场景）
            let book2 = LookBook()
            stage.close(immediately: true)
            let stage2 = Backstage.start(e, rig: rig, book: book2, front: Runs(frontImg, scale: 1), old: .folded)
            _ = await stage2.serve(stats)
            try? await Task.sleep(for: .milliseconds(Int(350 * pace)))
            let t2 = awakeTime()
            let got2 = await stage2.serve(mail)
            let dt2 = (awakeTime() - t2) / pace
            let updated2 = await soon { book2.looks[mail] != nil }
            let s2 = pixelStats(book2.looks[mail])
            check("用户从宽红 stats 直接点窄绿 mail：响应快且 cut() 零红残影（dt=\(Int(dt2 * 1000))ms red=\(s2.redPx) green=\(s2.greenPx) a=\(s2.maxAlpha)）", got2?.isEmpty == false && dt2 < 0.6 && updated2 && s2.redPx == 0 && s2.bluePx == 0 && s2.greenPx > 40 && s2.maxAlpha >= 245)
            stage2.close(immediately: true); watch.cancel(); e.stop()
        }

        // 15. solo 让位模式下换人拍照（already isEmpty）：同样先收旧图标再放新的，零残影
        do {
            let bar = FakeBar("stage-fade-solo", list); bar.running = procs; bar.canPress = false
            let e = bar.engine(fold: [stats, mail]), book = LookBook()
            let sim = makeSim(bar: bar, ids: [stats, mail], pace: pace)
            let watch = e.objectWillChange.sink { _ in DispatchQueue.main.async { sim.sync() } }
            var stepped = false
            let frontImg = drawFading(items: [], withHandle: true, withKept: true)
            // 别人不让开就放不下宽的，都让开了正好放得下它一个：两个都走 solo 让位的路，也凑不成一批
            let notch = Runs(sim.render(false, false), scale: 1).icons.first!.start - 150
            let rig = StageRig(
                scale: 1, displayID: 23, notch: notch, corner: .zero, barHeight: 33,
                bar: { sim.render(!stepped, !bar.hidden.contains(vpn)) },
                icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: pace
            )
            book.set(stats, iconImage(Spec(width: 120, seed: 0b111111111)), scale: 2, save: false)
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            stage.play([stats, mail])
            let soloDone = await soon(500) { !book.isOld(stats) && book.looks[mail] != nil }
            let mSt = pixelStats(book.looks[mail])
            check("solo 让位模式下换人拍照（宽红→窄绿）：零红残影且满不透明度（red=\(mSt.redPx) green=\(mSt.greenPx) a=\(mSt.maxAlpha)）", soloDone && mSt.redPx == 0 && mSt.bluePx == 0 && mSt.greenPx > 40 && mSt.maxAlpha >= 245)
            stage.close(immediately: true); watch.cancel(); e.stop()
        }
    }

    /// 成批拍照测试：模拟多个图标同时按次序排在菜单栏上，各有不同暗色调（对 Runs 亮度一致），核对串格、提速、回退与中断。
    @MainActor static func crowdTests(list: [Any], procs: [RunningApp], handleSpec: Spec, keptSpec: Spec) async {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let tint: CGFloat = 60.0 / 255.0
        // 四个折叠图标用四种可分辨暗色调，按固定从左到右的相对顺序摆在折栏图标左边
        struct Item { let id: String; let pid: pid_t; let spec: Spec; let rgb: (CGFloat, CGFloat, CGFloat) }
        let items: [Item] = [
            Item(id: stats, pid: 104, spec: Spec(width: 120, seed: 0b111111111), rgb: (tint, 0, 0)),
            Item(id: vpn, pid: 103, spec: Spec(width: 26, seed: 0b100111100), rgb: (tint, tint, 0)),
            Item(id: chat, pid: 101, spec: Spec(width: 22, seed: 0b011110011), rgb: (0, 0, tint)),
            Item(id: mail, pid: 102, spec: Spec(width: 18, seed: 0b110101110), rgb: (0, tint, 0)),
        ]
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let byPID = Dictionary(uniqueKeysWithValues: items.map { ($0.pid, $0) })

        /// 画出当前所有没藏起来的图标，并返回每个已画图标精确的菜单栏坐标。
        func renderCrowd(shown: [String], withHandle: Bool, withKept: Bool) -> (image: CGImage, frames: [String: CGRect]) {
            let w = 1024, h = 33
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            func fill(_ rect: CGRect, _ rgb: (CGFloat, CGFloat, CGFloat)) {
                ctx.setFillColor(CGColor(colorSpace: srgb, components: [rgb.0, rgb.1, rgb.2, 1])!)
                ctx.fill(rect)
            }
            for x in [20, 54, 125, 170] { fill(CGRect(x: x, y: 10, width: 24, height: 13), (0, 0, 0)) }
            var x = 1002.0
            func paint(_ spec: Spec, _ rgb: (CGFloat, CGFloat, CGFloat)) -> CGRect {
                x -= spec.width
                for k in 0..<9 where (spec.seed >> k) & 1 == 1 {
                    fill(CGRect(x: x + spec.width * Double(k % 3) / 3, y: 8 + Double(k / 3) * 6, width: max(spec.width / 3, 2), height: 6), rgb)
                }
                fill(CGRect(x: x, y: 7, width: spec.width, height: 1), rgb)
                let frame = CGRect(x: x - 2, y: 3, width: spec.width + 4, height: 24)
                x -= 20
                return frame
            }
            x -= 64; fill(CGRect(x: x, y: 9, width: 64, height: 14), (0, 0, 0))
            x -= 6 + 38; fill(CGRect(x: x, y: 9, width: 38, height: 14), (0, 0, 0))
            x -= 22
            _ = paint(Spec(width: 15, seed: 0b101101101), (0, 0, 0))
            _ = paint(Spec(width: 17, seed: 0b111010010), (0, 0, 0))
            if withKept { _ = paint(keptSpec, (0, 0, 0)) }
            if withHandle { _ = paint(handleSpec, (0, 0, 0)) }
            var frames: [String: CGRect] = [:]
            for id in shown.reversed() {
                if let item = byID[id] { frames[id] = paint(item.spec, item.rgb) }
            }
            return (ctx.makeImage()!, frames)
        }

        /// 统计红(stats)/绿(mail)/蓝(chat)/黄(vpn) 像素数，确认零串格。
        func colors(_ image: NSImage?) -> (r: Int, g: Int, b: Int, y: Int, maxA: Int) {
            guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return (999, 999, 999, 999, 0) }
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)?
                .draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            var r = 0, g = 0, b = 0, y = 0, maxA = 0
            for i in stride(from: 0, to: px.count, by: 4) {
                let a = Int(px[i + 3]); maxA = max(maxA, a)
                guard a > 0 else { continue }
                let rv = px[i] >= 2, gv = px[i + 1] >= 2, bv = px[i + 2] >= 2
                if rv && gv { y += 1 } else if rv { r += 1 } else if gv { g += 1 } else if bv { b += 1 }
            }
            return (r, g, b, y, maxA)
        }

        func seedWidths(_ book: LookBook, _ ids: [String]) {
            for id in ids { book.expect(id, width: byID[id]!.spec.width) }
        }

        // 16. FoldEngine.Mode.some 语义：normal 照 .one 借出多个，solo 连常驻一起收
        do {
            let listPlus = list + entry(clock)
            let procsPlus = procs + [app(clock, 106)]
            let bar = FakeBar("stage-crowd-mode", listPlus); bar.running = procsPlus
            let e = bar.engine(fold: [chat, mail, vpn])
            e.reveal([chat, mail])
            check("Mode.some（普通）：只放出指定几个，保留常驻且 isBorrowing", e.mode == .some([chat, mail], solo: false) && e.isBorrowing && e.shownPids == [101, 102] && !bar.hidden.contains(chat) && !bar.hidden.contains(mail) && bar.hidden.contains(vpn) && !bar.hidden.contains(clock))
            e.reveal([chat, mail], solo: true)
            check("Mode.some（solo）：连常驻也收起来，shownPids 为空且不算借出", e.mode == .some([chat, mail], solo: true) && !e.isBorrowing && e.shownPids.isEmpty && !bar.hidden.contains(chat) && !bar.hidden.contains(mail) && bar.hidden.contains(vpn) && bar.hidden.contains(clock))
            e.back(to: .folded)
            check("Mode.some 退回 folded：全部收好", e.mode == .folded && bar.hidden.isSuperset(of: [chat, mail, vpn]) && !bar.hidden.contains(clock))
            e.stop()
        }

        // 17. 全放得下：4 个图标一次全放出来拍完，每格零串格、漏光只查一次、最宽的 stats 一直不下台且最后只剩它
        do {
            let bar = FakeBar("stage-crowd-all", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, vpn, chat, mail]), book = LookBook()
            seedWidths(book, [stats, vpn, chat, mail])
            var modes: [FoldEngine.Mode] = [], statsHiddenAfterShown = false, statsEverShown = false, leakChecks = 0, stepped = false
            let watch = e.objectWillChange.sink { _ in
                DispatchQueue.main.async {
                    modes.append(e.mode)
                    let shown = !bar.hidden.contains(stats)
                    if shown { statsEverShown = true }
                    if statsEverShown && !shown { statsHiddenAfterShown = true }
                }
            }
            func current() -> (CGImage, [String: CGRect]) {
                let shown = [stats, vpn, chat, mail].filter { !bar.hidden.contains($0) }
                return renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
            }
            let frontImg = current().0
            let allRect = CGRect(x: 0, y: 0, width: frontImg.width, height: frontImg.height)
            let rig = StageRig(
                scale: 1, displayID: 61, notch: nil, corner: .zero, barHeight: 33,
                bar: { current().0 },
                view: { leakChecks += 1; return frontImg },
                covering: { (frontImg, allRect) },
                icons: { pids in
                    let frames = current().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.4
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            let t0 = awakeTime()
            stage.play([stats, vpn, chat, mail])
            let done = await soon(400) { [stats, vpn, chat, mail].allSatisfy { book.looks[$0] != nil } && e.mode == .one(stats) }
            let elapsed = (awakeTime() - t0) / 0.4
            let cs = colors(book.looks[stats]), cv = colors(book.looks[vpn]), cc = colors(book.looks[chat]), cm = colors(book.looks[mail])
            let pure = cs.r > 40 && cs.g == 0 && cs.b == 0 && cs.y == 0
                && cv.y > 40 && cv.r == 0 && cv.g == 0 && cv.b == 0
                && cc.b > 40 && cc.r == 0 && cc.g == 0 && cc.y == 0
                && cm.g > 40 && cm.r == 0 && cm.b == 0 && cm.y == 0
            let sawCrowd = modes.contains(.some([stats, vpn, chat, mail], solo: false))
            check("成批拍照全放得下：一次全放、只剩最宽的且它一直不下台（等效 \(Int(elapsed * 1000))ms）", done && sawCrowd && !statsHiddenAfterShown && e.mode == .one(stats) && elapsed < 1.4)
            check("成批拍照每格零串格、漏光核对只查头一次（leakChecks=\(leakChecks)）", pure && leakChecks == 1)
            stage.close(immediately: true); watch.cancel(); e.stop()
        }

        // 18. 放不下分批或退老路：a) 刘海屏让位后一次只够 2 个，自动分批且最宽的不下台；b) 空地只够 1 个，全程走老路
        do {
            // 18a: 刘海在 630，front(带 handle 在 782) 空地 152pt，clear 后 before(820) 空地 190pt：stats(136)+一个窄图标<=190，分 3 批拍完
            let bar = FakeBar("stage-crowd-partial", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, vpn, chat, mail]), book = LookBook()
            seedWidths(book, [stats, vpn, chat, mail])
            var modes: [FoldEngine.Mode] = [], stepped = false, statsEver = false, statsHidden = false
            let watch = e.objectWillChange.sink { _ in
                DispatchQueue.main.async {
                    modes.append(e.mode)
                    let on = !bar.hidden.contains(stats)
                    if on { statsEver = true }
                    if statsEver && !on { statsHidden = true }
                }
            }
            func current() -> (CGImage, [String: CGRect]) {
                let shown = [stats, vpn, chat, mail].filter { !bar.hidden.contains($0) }
                return renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
            }
            let frontImg = current().0
            let rig = StageRig(
                scale: 1, displayID: 62, notch: 630, corner: .zero, barHeight: 33,
                bar: { current().0 },
                icons: { pids in
                    let frames = current().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.4
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            stage.play([stats, vpn, chat, mail])
            let done = await soon(1500) { [stats, vpn, chat, mail].allSatisfy { book.looks[$0] != nil } && e.mode == .solo(stats) }
            let soloBatches = Set(modes.compactMap { m -> Set<String>? in if case .some(let s, true) = m { return s }; return nil })
            let cm = colors(book.looks[mail]), cc = colors(book.looks[chat])
            check("刘海屏先让位、自动分批拍完且最宽的一直不下台：全部拍到且零串格", done && stepped && soloBatches.count >= 2 && soloBatches.allSatisfy { $0.count == 2 && $0.contains(stats) } && !statsHidden && cm.g > 40 && cm.r == 0 && cm.b == 0 && cc.b > 40 && cc.r == 0 && cc.g == 0)
            stage.close(immediately: true); watch.cancel(); e.stop()

            // 18b: 刘海逼近 765，让位后空地 55pt 只够 1 个窄图标，完全不进成批
            let bar2 = FakeBar("stage-crowd-tiny", list); bar2.running = procs; bar2.canPress = true
            let e2 = bar2.engine(fold: [chat, mail]), book2 = LookBook()
            seedWidths(book2, [chat, mail])
            var modes2: [FoldEngine.Mode] = [], stepped2 = false
            let watch2 = e2.objectWillChange.sink { _ in DispatchQueue.main.async { modes2.append(e2.mode) } }
            func current2() -> (CGImage, [String: CGRect]) {
                let shown = [chat, mail].filter { !bar2.hidden.contains($0) }
                return renderCrowd(shown: shown, withHandle: !stepped2, withKept: false)
            }
            let front2 = current2().0
            let rig2 = StageRig(
                scale: 1, displayID: 63, notch: 765, corner: .zero, barHeight: 33,
                bar: { current2().0 },
                icons: { pids in
                    let frames = current2().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped2 = $0 }, changed: {}, pace: 0.2
            )
            let stage2 = Backstage.start(e2, rig: rig2, book: book2, front: Runs(front2, scale: 1), old: .folded)
            stage2.play([chat, mail])
            let done2 = await soon(500) { book2.looks[chat] != nil && book2.looks[mail] != nil }
            let neverCrowd = !modes2.contains { if case .some = $0 { true } else { false } }
            check("空地连两个都放不下：完全退回老路，不进成批", done2 && neverCrowd)
            stage2.close(immediately: true); watch2.cancel(); e2.stop()
        }

        // 19. P0：两个 App 报同一个位置（模拟藏着报旧位置），两个都不收，留给老路单独拍，绝不串格；同时测旧位置落在原有图标上也不认
        do {
            let bar = FakeBar("stage-crowd-overlap", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, vpn, chat, mail]), book = LookBook()
            seedWidths(book, [stats, vpn, chat, mail])
            var modes: [FoldEngine.Mode] = [], stepped = false
            let watch = e.objectWillChange.sink { _ in DispatchQueue.main.async { modes.append(e.mode) } }
            func current() -> (CGImage, [String: CGRect]) {
                let inCrowd: Bool = { if case .some = e.mode { true } else { false } }()
                // 成批时故意不画 mail（模拟被系统藏起），且让 mail 报和 chat 一模一样的旧坐标
                let shown = [stats, vpn, chat, mail].filter { !bar.hidden.contains($0) && !(inCrowd && $0 == mail) }
                var res = renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
                if inCrowd, let chatFrame = res.frames[chat] { res.frames[mail] = chatFrame }
                return res
            }
            let frontImg = current().0
            let rig = StageRig(
                scale: 1, displayID: 64, notch: nil, corner: .zero, barHeight: 33,
                bar: { current().0 },
                icons: { pids in
                    let frames = current().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.2
            )
            // 先直接测 matchCrowd：两个报重叠位置双弃 + 报在 before 原有图标上不认
            let sample = renderCrowd(shown: [stats, chat], withHandle: true, withKept: false)
            let beforeRuns = Runs(frontImg, scale: 1)
            let handleX = beforeRuns.icons.first!.start...beforeRuns.icons.first!.end
            let direct = Backstage.matchCrowd(
                sample.image, scale: 1, before: beforeRuns,
                frames: [
                    stats: [sample.frames[stats]!.minX...sample.frames[stats]!.maxX],
                    chat: [sample.frames[chat]!.minX...sample.frames[chat]!.maxX],
                    mail: [sample.frames[chat]!.minX...sample.frames[chat]!.maxX], // 与 chat 完全重叠
                    vpn: [handleX], // 落在折栏原有图标上
                ],
                lastBar: Runs(sample.image, scale: 1), lastLooks: [:]
            )
            check("matchCrowd P0：报同一位置的双方都不要，落在原有图标上的也不要", direct.items[stats] != nil && direct.items[chat] == nil && direct.items[mail] == nil && direct.items[vpn] == nil)

            let stage = Backstage.start(e, rig: rig, book: book, front: beforeRuns, old: .folded)
            stage.play([stats, vpn, chat, mail])
            let done = await soon(2000) { [stats, vpn, chat, mail].allSatisfy { book.looks[$0] != nil } }
            let wentFallback = [stats, vpn, chat, mail].allSatisfy { modes.contains(.one($0)) }
            let cc = colors(book.looks[chat]), cm = colors(book.looks[mail])
            check("成批里两个报同一位置：整批作废全退老路单独拍，绝不把别人剪进来", done && wentFallback && stage.badCrowds.contains([stats, vpn, chat, mail]) && cc.b > 40 && cc.g == 0 && cm.g > 40 && cm.b == 0)
            stage.close(immediately: true); watch.cancel(); e.stop()
        }

        // 20. 中途点别的：a) 点台上的很快就给；b) 点不在批里的立刻打断成批走 expose
        do {
            let bar = FakeBar("stage-crowd-pick", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, vpn, chat, mail]), book = LookBook()
            seedWidths(book, [stats, vpn, chat, mail])
            var stepped = false
            func current() -> (CGImage, [String: CGRect]) {
                let shown = [stats, vpn, chat, mail].filter { !bar.hidden.contains($0) }
                return renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
            }
            let frontImg = current().0
            let rig = StageRig(
                scale: 1, displayID: 65, notch: nil, corner: .zero, barHeight: 33,
                bar: { current().0 },
                icons: { pids in
                    let frames = current().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.5
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            stage.play([stats, chat, mail]) // 故意不带 vpn，留给 20b 点不在台上的
            let ready = await soon(300) { stage.crowd.ids.contains(mail) }; try? await Task.sleep(for: .milliseconds(60))
            let t0 = awakeTime(), gotInCrowd = await stage.serve(mail), fastDT = awakeTime() - t0
            check("成批拍到一半，点台上的 mail：很快就给（\(Int(fastDT * 1000))ms）", ready && gotInCrowd?.first?.frame == current().1[mail] && fastDT < 0.3)

            // 20b: 再点不在成批里的 vpn，立刻切去 expose(.one(vpn))
            let gotOutside = await stage.serve(vpn)
            check("成批中途点不在台上的 vpn：立刻切去单独放出并返回图标", gotOutside?.isEmpty == false && e.mode == .one(vpn) && stage.crowd.ids.isEmpty)
            stage.close(immediately: true); e.stop()
        }

        // 21. 成批刚放出来就关掉：遵守 fade 等淡完再揭幕布，图标全收好
        do {
            let bar = FakeBar("stage-crowd-close", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, chat, mail]), book = LookBook()
            seedWidths(book, [stats, chat, mail])
            var dropped = 0, stepped = false
            func current() -> (CGImage, [String: CGRect]) {
                let shown = [stats, chat, mail].filter { !bar.hidden.contains($0) }
                return renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
            }
            let frontImg = current().0
            let rig = StageRig(
                scale: 1, displayID: 66, notch: nil, corner: .zero, barHeight: 33,
                bar: { current().0 },
                icons: { pids in
                    let frames = current().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: { dropped += 1 }, stepAside: { stepped = $0 }, changed: {}, pace: 0.5
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            stage.play([stats, chat, mail])
            let isCrowd = await soon(300) { if case .some = e.mode { true } else { false } }
            stage.close()
            try? await Task.sleep(for: .milliseconds(220))
            let held = dropped == 0
            let lifted = await soon(300) { dropped == 1 }
            check("成批中途关掉：遵守 fade 多盖一会儿再揭，且所有图标全收好", isCrowd && held && lifted && e.mode == .folded && bar.hidden.isSuperset(of: [stats, chat, mail]))
            e.stop()
        }

        // 22. 权限不够（canPress == false）：完全走老路，不进成批
        do {
            let bar = FakeBar("stage-crowd-noax", list); bar.running = procs; bar.canPress = false
            let e = bar.engine(fold: [stats, chat, mail]), book = LookBook()
            seedWidths(book, [stats, chat, mail])
            var modes: [FoldEngine.Mode] = [], stepped = false
            let watch = e.objectWillChange.sink { _ in DispatchQueue.main.async { modes.append(e.mode) } }
            func current() -> (CGImage, [String: CGRect]) {
                let shown = [stats, chat, mail].filter { !bar.hidden.contains($0) }
                return renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
            }
            let frontImg = current().0
            let rig = StageRig(
                scale: 1, displayID: 67, notch: nil, corner: .zero, barHeight: 33,
                bar: { current().0 },
                icons: { _ in [] }, systemIcons: { [] },
                dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.15
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            stage.play([stats, chat, mail])
            let done = await soon(500) { [stats, chat, mail].allSatisfy { book.looks[$0] != nil } && e.mode == .one(stats) }
            let neverCrowd = !modes.contains { if case .some = $0 { true } else { false } }
            check("没有辅助功能权限：走老路一个个拍，不进成批", done && neverCrowd)
            stage.close(immediately: true); watch.cancel(); e.stop()
        }

        // 23. P0：A(mail) 被系统藏起报旧位置、B(chat) 画在那里但报的位置慢一拍（落空）→ 整批作废不收、不重试；另测 faces 防撞脸
        do {
            let bar = FakeBar("stage-crowd-lag", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, chat, mail]), book = LookBook()
            seedWidths(book, [stats, chat, mail])
            var modes: [FoldEngine.Mode] = [], stepped = false, savedDuringCrowd = false
            let watch = e.objectWillChange.sink { _ in DispatchQueue.main.async { modes.append(e.mode) } }
            func current() -> (CGImage, [String: CGRect]) {
                let inCrowd: Bool = { if case .some = e.mode { true } else { false } }()
                // 成批时 mail 被藏起不画、但报旧位置正好压在 chat 身上；chat 真画在那里、但 AX 慢一拍报在左边空地
                let shown = [stats, chat, mail].filter { !bar.hidden.contains($0) && !(inCrowd && $0 == mail) }
                var res = renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
                if inCrowd, let chatFrame = res.frames[chat] {
                    res.frames[mail] = chatFrame
                    res.frames[chat] = chatFrame.offsetBy(dx: -160, dy: 0)
                }
                return res
            }
            let frontImg = current().0
            let beforeRuns = Runs(frontImg, scale: 1)

            // faces 撞脸防护：A 报在 B 的笔画上、B 没报位置，但书里记着 B 的 face → 拒掉 A
            let sample = renderCrowd(shown: [chat], withHandle: true, withKept: false)
            let chatRun = Runs(sample.image, scale: 1).run(in: sample.frames[chat]!.minX...sample.frames[chat]!.maxX)!
            let faceGuard = Backstage.matchCrowd(
                sample.image, scale: 1, before: beforeRuns,
                frames: [mail: [sample.frames[chat]!.minX...sample.frames[chat]!.maxX]],
                faces: [chat: chatRun],
                lastBar: Runs(sample.image, scale: 1), lastLooks: [:]
            )
            check("matchCrowd P0：剪出来像书里别的 App、不像自己的，直接拒掉", faceGuard.items[mail] == nil)

            let rig = StageRig(
                scale: 1, displayID: 68, notch: nil, corner: .zero, barHeight: 33,
                bar: {
                    if case .some = e.mode, book.looks[mail] != nil || book.looks[stats] != nil { savedDuringCrowd = true }
                    return current().0
                },
                icons: { pids in
                    let frames = current().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.15
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: beforeRuns, old: .folded)
            stage.play([stats, chat, mail])
            let done = await soon(2000) { [stats, chat, mail].allSatisfy { book.looks[$0] != nil } && e.mode == .one(stats) }
            let cm = colors(book.looks[mail]), cc = colors(book.looks[chat]), cs = colors(book.looks[stats])
            let allFallback = [stats, chat, mail].allSatisfy { modes.contains(.one($0)) }
            let remembered = stage.badCrowds.contains([stats, chat, mail])
            // 同一场再 play 一次，不再重试已经拉黑的这一批
            let crowdCountBefore = modes.filter { if case .some = $0 { true } else { false } }.count
            stage.play([stats, chat, mail])
            try? await Task.sleep(for: .milliseconds(80))
            let crowdCountAfter = modes.filter { if case .some = $0 { true } else { false } }.count
            check("A报旧位置+B慢一拍：整批作废零串格、全退老路且不再重试", done && !savedDuringCrowd && allFallback && remembered && crowdCountAfter == crowdCountBefore && cm.g > 40 && cm.b == 0 && cc.b > 40 && cc.g == 0 && cs.r > 40 && cs.g == 0 && cs.b == 0)
            stage.close(immediately: true); watch.cancel(); e.stop()
        }

        // 24. 10 个图标（最宽 214 点 + 9 个窄图标），刘海屏让位后空地 440 点每批只够 5 个：分批拍完、遵守 0.75 秒滞留、最宽的一直不下台
        do {
            struct Slot { let id: String; let pid: pid_t; let spec: Spec; let rgb: (CGFloat, CGFloat, CGFloat) }
            let starID = "com.example.wide"
            let narrowIDs = (1...9).map { "com.example.n\($0)" }
            let all10 = [starID] + narrowIDs
            let narrowSpecs: [Spec] = [
                Spec(width: 34, seed: 0b111100111), Spec(width: 34, seed: 0b101010101), Spec(width: 34, seed: 0b001011111),
                Spec(width: 32, seed: 0b111001001), Spec(width: 32, seed: 0b100111001), Spec(width: 32, seed: 0b010111010),
                Spec(width: 30, seed: 0b111000001), Spec(width: 30, seed: 0b000111001), Spec(width: 30, seed: 0b100100101),
            ]
            var slots: [Slot] = [Slot(id: starID, pid: 200, spec: Spec(width: 214, seed: 0b111111111), rgb: (tint, 0, 0))]
            for i in 1...9 {
                let g: CGFloat = i % 2 == 0 ? tint : 0
                let b: CGFloat = i % 2 == 1 ? tint : tint / 2
                slots.append(Slot(id: "com.example.n\(i)", pid: pid_t(200 + i), spec: narrowSpecs[i - 1], rgb: (0, g, b)))
            }
            let slotByID = Dictionary(uniqueKeysWithValues: slots.map { ($0.id, $0) })
            let slotByPID = Dictionary(uniqueKeysWithValues: slots.map { ($0.pid, $0) })
            let list10 = all10.flatMap { entry($0) }
            let procs10 = slots.map { app($0.id, $0.pid) }
            let bar = FakeBar("stage-crowd-10", list10); bar.running = procs10; bar.canPress = true
            let e = bar.engine(fold: all10), book = LookBook()
            for s in slots { book.expect(s.id, width: s.spec.width) }
            let pace = 0.4
            // 模拟真实 macOS：放出后至少在菜单栏上待满 0.75 秒，提前收也不消失
            var shownAtMap: [String: Double] = [:], hiddenAtMap: [String: Double] = [:]
            var prevHidden = bar.hidden, stepped = false
            var modes: [FoldEngine.Mode] = [], starEver = false, starHidden = false
            func syncHold() {
                let now = awakeTime()
                for id in all10 {
                    let isH = bar.hidden.contains(id), wasH = prevHidden.contains(id)
                    if wasH && !isH { shownAtMap[id] = now; hiddenAtMap[id] = nil }
                    if !wasH && isH { hiddenAtMap[id] = now }
                }
                prevHidden = bar.hidden
            }
            let watch = e.objectWillChange.sink { _ in
                syncHold()
                DispatchQueue.main.async {
                    modes.append(e.mode)
                    let on = !bar.hidden.contains(starID)
                    if on { starEver = true }
                    if starEver && !on { starHidden = true }
                }
            }
            // 屏宽 1200；clear 后最左系统图标在 x=1000；notch=560 → 空地 440pt；star(230)+4*窄(50)=430<=440（每批恰好 5 个）
            let notchX = 560.0
            func render10() -> (CGImage, [String: CGRect]) {
                syncHold()
                let now = awakeTime()
                let visible = all10.filter { id in
                    if !bar.hidden.contains(id) { return true }
                    guard let s = shownAtMap[id], hiddenAtMap[id] != nil else { return false }
                    return now < s + 0.75 * pace
                }
                let w = 1200, h = 33
                let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
                func fill(_ rect: CGRect, _ rgb: (CGFloat, CGFloat, CGFloat)) {
                    ctx.setFillColor(CGColor(colorSpace: srgb, components: [rgb.0, rgb.1, rgb.2, 1])!)
                    ctx.fill(rect)
                }
                for x in [20, 54, 125, 170] { fill(CGRect(x: x, y: 10, width: 24, height: 13), (0, 0, 0)) }
                var x = 1178.0
                func paint(_ spec: Spec, _ rgb: (CGFloat, CGFloat, CGFloat)) -> CGRect {
                    x -= spec.width
                    for k in 0..<9 where (spec.seed >> k) & 1 == 1 {
                        fill(CGRect(x: x + spec.width * Double(k % 3) / 3, y: 8 + Double(k / 3) * 6, width: max(spec.width / 3, 2), height: 6), rgb)
                    }
                    fill(CGRect(x: x, y: 7, width: spec.width, height: 1), rgb)
                    let frame = CGRect(x: x - 2, y: 3, width: spec.width + 4, height: 24)
                    x -= 16
                    return frame
                }
                x -= 64; fill(CGRect(x: x, y: 9, width: 64, height: 14), (0, 0, 0))
                x -= 6 + 38; fill(CGRect(x: x, y: 9, width: 38, height: 14), (0, 0, 0))
                x -= 22
                _ = paint(Spec(width: 16, seed: 0b101101101), (0, 0, 0))
                _ = paint(Spec(width: 16, seed: 0b111010010), (0, 0, 0))
                // 此时 x == 1000（距 notchX=560 恰好 440pt）
                if !stepped { _ = paint(handleSpec, (0, 0, 0)) }
                var frames: [String: CGRect] = [:]
                for id in visible.reversed() {
                    let s = slotByID[id]!
                    // 超过刘海会被系统藏掉，不画也不报新位置
                    guard x - s.spec.width >= notchX else { continue }
                    frames[id] = paint(s.spec, s.rgb)
                }
                return (ctx.makeImage()!, frames)
            }
            let frontImg = render10().0
            let rig = StageRig(
                scale: 1, displayID: 69, notch: notchX, corner: .zero, barHeight: 33,
                bar: { render10().0 },
                icons: { pids in
                    let frames = render10().1
                    return pids.compactMap { slotByPID[$0] }.compactMap { slot in
                        frames[slot.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: pace
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            stage.play(all10)
            let done = await soon(2500) { all10.allSatisfy { book.looks[$0] != nil } && e.mode == .solo(starID) }
            let batches = Set(modes.compactMap { m -> Set<String>? in if case .some(let s, true) = m { return s }; return nil })
            let starColor = colors(book.looks[starID])
            let narrowNoRed = narrowIDs.allSatisfy { let c = colors(book.looks[$0]); return c.r == 0 && (c.g + c.b) > 40 }
            let sizesOK = batches.count == 3 && batches.allSatisfy { $0.count <= 5 && $0.contains(starID) }
            check("10图标刘海屏分批拍完（每批<=5）：全部拍齐、零串格、最宽的一直不下台", done && stepped && sizesOK && !starHidden && starColor.r > 200 && starColor.g == 0 && narrowNoRed)
            stage.close(immediately: true); watch.cancel(); e.stop()
        }

        // 25. 并行问 AX + 单个卡住超时不拖慢整批
        do {
            let bar = FakeBar("stage-crowd-ax-timeout", list); bar.running = procs; bar.canPress = true
            let e = bar.engine(fold: [stats, vpn, chat, mail]), book = LookBook()
            seedWidths(book, [stats, vpn, chat, mail])
            var stepped = false, startTimes: [pid_t: Double] = [:]
            func current() -> (CGImage, [String: CGRect]) {
                let shown = [stats, vpn, chat, mail].filter { !bar.hidden.contains($0) }
                return renderCrowd(shown: shown, withHandle: !stepped, withKept: false)
            }
            let frontImg = current().0
            let rig = StageRig(
                scale: 1, displayID: 70, notch: nil, corner: .zero, barHeight: 33,
                bar: { current().0 },
                icons: { pids in
                    for p in pids { if startTimes[p] == nil { startTimes[p] = awakeTime() } }
                    // 成批时故意让 vpn 卡死 1.5 秒；如果串行或不等超时，整批会被卡住超 1.5 秒
                    if case .some = e.mode, pids.contains(103) {
                        try? await Task.sleep(for: .milliseconds(1500))
                    } else {
                        try? await Task.sleep(for: .milliseconds(20))
                    }
                    let frames = current().1
                    return pids.compactMap { byPID[$0] }.compactMap { item in
                        frames[item.id].map { IconPresser.Icon(item: AXItem(element: AXUIElementCreateSystemWide()), frame: $0) }
                    }
                },
                systemIcons: { [] }, dropCurtains: {}, stepAside: { stepped = $0 }, changed: {}, pace: 0.15
            )
            let stage = Backstage.start(e, rig: rig, book: book, front: Runs(frontImg, scale: 1), old: .folded)
            let t0 = awakeTime()
            stage.play([stats, vpn, chat, mail])
            let fallbackStarted = await soon(600) { stage.badCrowds.contains([stats, vpn, chat, mail]) }
            let elapsed = awakeTime() - t0
            let spread = (startTimes.values.max() ?? 0) - (startTimes.values.min() ?? 0)
            let done = await soon(1500) { [stats, vpn, chat, mail].allSatisfy { book.looks[$0] != nil } }
            check("并行问AX且单个卡死超时不拖慢整批（并发差 \(Int(spread * 1000))ms，退老路 \(Int(elapsed * 1000))ms）", fallbackStarted && done && startTimes.count == 4 && spread < 0.015 && elapsed < 1)
            stage.close(immediately: true); e.stop()
        }
    }
}
