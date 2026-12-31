// 后台拍照与底线停手测试：假菜单栏画面 + 假开关，不碰真实屏幕。
import AppKit

@main struct StageTests {
    nonisolated(unsafe) static var failed = 0
    static func check(_ name: String, _ ok: Bool) { print(ok ? "通过" : "失败", name); if !ok { failed += 1 } }
    /// 存盘在后台做，等它成立，最多两秒
    @MainActor static func soon(_ ok: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<200 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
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
        defer { try? FileManager.default.removeItem(at: FakeBar.folder) }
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
            check("折栏图标不在这块屏幕上：不拦", Backstage.knows(clear, handle.offsetBy(dx: 1600, dy: 0), on: screen) && Backstage.knows(clear, nil, on: screen))
        }

        curtainPickTests()

        print(failed == 0 ? "全部通过" : "\(failed) 项失败")
        exit(failed == 0 ? 0 : 1)
    }
}
