// 下方那一条的截图和检查。和 Snapshots.swift 一起编译。
import SwiftUI
@testable import BarDrawer

extension Snapshots {
    private static func shelf(_ fold: Int, never: Int = 0, all: Bool = false, numbers: Bool = false, selected: Int? = nil) -> ShelfPanel {
        let engine = FoldEngine.preview(folded: true), ids = engine.apps.filter(\.isRunning).map(\.id)
        for id in ids { engine.move(id, to: .keep) }
        for id in ids.prefix(fold) { engine.move(id, to: .fold) }
        for id in ids.dropFirst(fold).prefix(never) { engine.move(id, to: .never) }
        let model = ShelfModel(engine, all: all, numbers: numbers); model.selected = selected
        return ShelfPanel(ShelfView(model: model) { _ in }, model: model, stay: { 10 })
    }
    static func shelfShots() {
        for (name, panel) in [("shelf-few", shelf(5)), ("shelf-hover", shelf(7, selected: 2)), ("shelf-numbers", shelf(9, numbers: true)), ("shelf-with-never", shelf(6, never: 3, all: true)), ("shelf-empty", shelf(0)),
                              ("shelf-hint", ShelfPanel(Text("「系统监控」回到菜单栏了，点它就能用").font(.callout).padding(.horizontal, 8).padding(.vertical, 5), model: nil, stay: { 3 }))] {
            shot(panel, name, activeLook: false, contentOnly: true)
        }
        // 真实的样子：有一个很宽，里面是数字
        let wide = NSImage(size: NSSize(width: 214, height: 33), flipped: false) { _ in
            NSColor.black.setFill(); NSBezierPath(roundedRect: NSRect(x: 4, y: 7, width: 34, height: 19), xRadius: 4, yRadius: 4).fill()
            ("FPS 79   MEM 39%   16 KB/s" as NSString).draw(at: NSPoint(x: 46, y: 9), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)]); return true
        }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        LookBook.shared.set("monitor", wide, scale: CGFloat(wide.width) / 214, save: false)
        let real = shelf(8)
        let initW = real.frame.width
        shot(real, "shelf-real", activeLook: false, contentOnly: true)
        check("很宽的图标按真实宽度留位置；只见过一两次，先多留 12 点", real.model!.widths["monitor"].map { abs($0 - 226) < 1 } == true)
        check("那一条一出来就是最终宽度，不再二次撑宽", abs(real.frame.width - initW) < 0.5)
        // 验证手改 settings.json 造成两栏重复 App 时 ShelfModel.init 不崩溃
        let dupEng = FoldEngine.preview(folded: true)
        dupEng.update { $0.arrangement.fold = ["monitor"]; $0.arrangement.never = ["monitor"] }
        let dupModel = ShelfModel(dupEng, all: true, numbers: false)
        check("重复键出现在两栏时 ShelfModel 不崩溃", dupModel.widths["monitor"] != nil)
        // 验证最近 5 次打开的最大宽度窗口：改窄后开 4 次仍保持原宽，第 5 次自然缩回
        let narrow = NSImage(size: NSSize(width: 90, height: 33), flipped: false) { _ in NSColor.black.setFill(); NSRect(x: 4, y: 8, width: 82, height: 16).fill(); return true }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let lbDir = FileManager.default.temporaryDirectory.appendingPathComponent("bardrawer-lb-\(getpid())")
        defer { try? FileManager.default.removeItem(at: lbDir) }
        LookBook.shared.load(lbDir)
        for _ in 0..<5 { LookBook.shared.beginSession(); LookBook.shared.set("meter", wide, scale: CGFloat(wide.width) / 214, save: false); LookBook.shared.endSession() }
        let w5 = LookBook.shared.width(of: "meter") ?? 0
        check("见过五次以后，就按见过最宽的留，不再多留", LookBook.shared.room(for: "meter") == w5)
        for _ in 0..<4 { LookBook.shared.beginSession(); LookBook.shared.set("meter", narrow, scale: CGFloat(narrow.width) / 90, save: false); LookBook.shared.endSession() }
        let wAfter4 = LookBook.shared.width(of: "meter") ?? 0
        LookBook.shared.beginSession(); LookBook.shared.set("meter", narrow, scale: CGFloat(narrow.width) / 90, save: false); LookBook.shared.endSession()
        let wAfter5 = LookBook.shared.width(of: "meter") ?? 0
        check("最近 5 次打开最大宽度：前 4 次不乱缩，第 5 次自然恢复窄宽", abs(w5 - 214) < 1 && abs(wAfter4 - 214) < 1 && abs(wAfter5 - 90) < 1)
        LookBook.shared.set("monitor", wide, scale: CGFloat(wide.width) / 214, save: false)
        LookBook.shared.expect("new", width: 180); LookBook.shared.expect("monitor", width: 20)
        check("没拍到过的先照它报的宽度留位置，拍到过的不改", LookBook.shared.width(of: "new") == 180 && LookBook.shared.width(of: "monitor").map { $0 > 200 } == true)
        LookBook.shared.missing("chat")
        check("没有图标的记下来，不列出", Set(LookBook.shared.blank.keys) == ["chat"])

        let plain = shelf(6, never: 3), full = shelf(6, never: 3, all: true)
        check("平时只列收起来的，⌥ 时把始终隐藏的排在前面", plain.model!.apps.count == 6 && full.model!.apps.count == 9 && full.model!.extra.count == 3)
        var picked: [String] = []
        full.model!.choose = { picked.append($0.id) }; full.model!.pick(0); full.model!.pick(8)
        var righted: [String] = []
        full.model!.chooseRight = { righted.append($0.id) }; full.model!.hovered = full.model!.apps[1].id
        full.sendEvent(NSEvent.mouseEvent(with: .rightMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: full.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!)
        check("右键点哪个，就把右键交给哪个", righted == [full.model!.apps[1].id])
        check("选第几个就是第几个", picked == [full.model!.apps[0].id, full.model!.apps[8].id])

        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982), size = NSSize(width: 300, height: 46)
        func place(_ handle: NSRect?, mouse: CGFloat = 1100) -> NSPoint { ShelfPanel.place(size, under: handle, mouse: NSPoint(x: mouse, y: 970), screen: screen, barHeight: 33) }
        func handle(_ x: CGFloat) -> NSRect { NSRect(x: x, y: 949, width: 38, height: 33) }
        check("贴在菜单栏下面，对准折栏图标", place(handle(1000)) == NSPoint(x: 869, y: 898))
        check("靠近右边时往里挪，不出屏幕", place(handle(1480)).x == 1204)
        check("读不到折栏图标的位置：放在鼠标下面", place(nil).x == 950 && place(NSRect(x: 0, y: -33, width: 17, height: 33), mouse: 700).x == 550)
        let pinOrigin = ShelfPanel.placeResized(NSSize(width: 480, height: 46), under: handle(1000), mouse: NSPoint(x: 1000, y: 900), screen: screen, barHeight: 33, pin: (oldMidX: 980, newLocalMidX: 160))
        check("非变宽不可时，鼠标底下的那一格原地不动", abs((pinOrigin.x + 160) - 980) < 0.5)
        let barCtx = CGContext(data: nil, width: 96, height: 66, bitsPerComponent: 8, bytesPerRow: 96 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        barCtx.setFillColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 0.18); barCtx.fill(CGRect(x: 4, y: 8, width: 68, height: 50))
        barCtx.saveGState(); barCtx.translateBy(x: 20, y: 66 - 17); barCtx.scaleBy(x: 2, y: -2)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: barCtx, flipped: true)
        Handle.drawGlyph(folded: false, problem: false, color: NSColor(white: 0, alpha: 0.85)); NSGraphicsContext.restoreGraphicsState(); barCtx.restoreGState()
        barCtx.setFillColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.90); barCtx.fill(CGRect(x: 80, y: 20, width: 10, height: 22)) // 旁边的其他图标不应被擦掉
        let sampleBar = barCtx.makeImage()!
        let cal = Curtain.calibrateHandle(icons: sampleBar, cropPx: CGRect(x: 0, y: 0, width: 76, height: 66), scale: 2, widthPt: 38, heightPt: 33)
        let erased = Curtain.erase(sampleBar, rect: CGRect(x: 0, y: 0, width: 76, height: 66))!
        var ePx = [UInt8](repeating: 0, count: 96 * 66 * 4)
        CGContext(data: &ePx, width: 96, height: 66, bitsPerComponent: 8, bytesPerRow: 96 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(erased, in: CGRect(x: 0, y: 0, width: 96, height: 66))
        var maxIn = 0, maxOut = 0
        for y in 0..<66 { for x in 0..<96 { let a = Int(ePx[(y * 96 + x) * 4 + 3]); if x < 76 { maxIn = max(maxIn, a) } else { maxOut = max(maxOut, a) } } }
        check("幕布擦除折栏高亮胶囊、保留旁边图标并还原真实墨色", maxIn == 0 && maxOut > 200 && cal.ink.alphaComponent > 0.75 && cal.ink.redComponent < 0.1)

        // 换成真的图案：收起、展开，深色、浅色，按着时后面垫着高亮，1 倍和 2 倍屏，都得一点不差：差半个点，幕布盖上时图标就跳一下
        var off: [String] = []
        for folded in [true, false] { for white in [false, true] { for isPressed in [false, true] { for scale in [1.0, 2] { for (dx, top) in [(10.0, 8.0), (10.5, 8.5), (9.5, 9)] {
            let c = CGContext(data: nil, width: Int(38 * scale), height: Int(33 * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.translateBy(x: 0, y: 33 * scale); c.scaleBy(x: scale, y: -scale)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
            if isPressed { NSColor(white: white ? 1 : 0, alpha: 0.2).setFill(); NSBezierPath(roundedRect: NSRect(x: 2, y: 4, width: 34, height: 25), xRadius: 12, yRadius: 12).fill() }
            c.translateBy(x: dx, y: top); Handle.drawGlyph(folded: folded, problem: false, color: NSColor(white: white ? 1 : 0, alpha: 0.85))
            NSGraphicsContext.restoreGraphicsState()
            let found = Curtain.calibrateHandle(icons: c.makeImage()!, cropPx: CGRect(x: 0, y: 0, width: 38 * scale, height: 33 * scale), scale: scale, widthPt: 38, heightPt: 33)
            let isInk = abs(found.ink.redComponent - (white ? 1 : 0)) < 0.05 && found.ink.alphaComponent > 0.8
            if abs(found.dx - dx) > 0.01 || abs(found.topY - top) > 0.01 || !isInk { off.append("\(folded ? "收起" : "展开")\(white ? "白" : "黑")\(isPressed ? "按着" : "") \(Int(scale))x 该在 \(dx),\(top) 量成 \(found.dx),\(found.topY)") }
        } } } } }
        check("幕布量得准折栏图标画在哪、什么颜色 \(off.prefix(3))", off.isEmpty)

        reuseChecks()

        // 验证 P1-2：幕布顶部窗口指纹对静态桌面稳定，挪动/切换/开关窗口时立刻变化
        let band = CGRect(x: 0, y: 0, width: 1512, height: 153)
        let topWin = BarWindow(id: 10, pid: 500, layer: 0, alpha: 1, width: 800, height: 600, x: 100, y: 33)
        let lowWin = BarWindow(id: 11, pid: 501, layer: 0, alpha: 1, width: 400, height: 300, x: 100, y: 400)
        let ownWin = BarWindow(id: 12, pid: 999, layer: 25, alpha: 1, width: 200, height: 33, x: 800, y: 0)
        let movedTop = BarWindow(id: 10, pid: 500, layer: 0, alpha: 1, width: 800, height: 600, x: 104, y: 33)
        let s1 = Curtain.layout(of: [topWin, lowWin, ownWin], in: band, except: [999])
        let s2 = Curtain.layout(of: [topWin, ownWin], in: band, except: [999])
        let s3 = Curtain.layout(of: [movedTop, lowWin, ownWin], in: band, except: [999])
        check("幕布窗口指纹：忽略自身与远离菜单栏的窗口，顶部窗口一挪就变", s1 == s2 && s1 != s3)
    }

    /// 复用同一个 ShelfPanel 连开多次：换图标组合、提示文字、始终隐藏、同尺寸连开，核对布局、点击与状态无残留。
    private static func reuseChecks() {
        LookBook.shared.unblank(["chat"])
        ShelfPanel.warmUp()
        let e = FoldEngine.preview(folded: true), allIDs = e.apps.filter(\.isRunning).map(\.id)
        func arrange(fold: [String], never: [String]) {
            for id in allIDs { e.move(id, to: .keep) }
            for id in fold { e.move(id, to: .fold) }
            for id in never { e.move(id, to: .never) }
        }
        func settle(_ p: ShelfPanel) {
            p.setFrameOrigin(NSPoint(x: 700, y: 890))
            for _ in 0..<4 { p.layoutIfNeeded(); p.displayIfNeeded(); pump(0.05) }
        }
        func verify(_ tag: String, _ p: ShelfPanel, _ m: ShelfModel, picked: () -> [String]) {
            let ids = m.apps.map(\.id)
            let rects = ids.compactMap { p.rect(of: $0) }
            let framesOK = m.frames.count == ids.count && Set(m.frames.keys) == Set(ids)
            let geomOK = rects.count == ids.count && rects.allSatisfy { $0.width > 20 && $0.height > 20 && p.frame.insetBy(dx: -1, dy: -1).contains($0) }
                && zip(rects, rects.dropFirst()).allSatisfy { $0.maxX <= $1.minX + 0.5 }
            let hitOK = ids.allSatisfy { p.rect(of: $0).flatMap { p.app(at: NSPoint(x: $0.midX, y: $0.midY)) } == $0 } && p.app(at: NSPoint(x: 10, y: 10)) == nil
            m.pick(0); m.pick(ids.count - 1)
            let clickOK = picked() == [ids.first!, ids.last!]
            let cleanOK = p.canBecomeKey && !p.isCovered && p.alphaValue == 1 && !p.ignoresMouseEvents && !p.onKey()
                && m.hovered == nil && m.selected == nil && m.opened == nil && p.anchor == nil
            check("复用 \(tag)：frames 齐、rect/app(at:) 准、点得到且无状态残留", framesOK && geomOK && hitOK && clickOK && cleanOK)
        }

        // 第 1 次：4 个折叠图标；验证后故意污染状态再 dismiss（不 pump，模拟淡出中立刻复用）
        arrange(fold: Array(allIDs.prefix(4)), never: Array(allIDs.dropFirst(4).prefix(3)))
        let m1 = ShelfModel(e, all: false, numbers: false)
        var picked1: [String] = []
        let p1 = ShelfPanel.reuse(ShelfView(model: m1) { picked1.append($0.id) }, model: m1, stay: { 10 })
        settle(p1)
        verify("第 1 次（4 个折叠）", p1, m1) { picked1 }
        p1.onKey = { true }; p1.isCovered = true; p1.appearance = NSAppearance(named: .darkAqua)
        m1.hovered = m1.apps[0].id; m1.selected = 1; m1.opened = m1.apps[2].id
        let oldCount1 = picked1.count
        p1.dismiss()

        // 第 2 次：同尺寸、同 4 个图标，紧接 dismiss 复用（最容易漏掉 onGeometryChange 和 onAppear）
        let m2 = ShelfModel(e, all: false, numbers: false)
        var picked2: [String] = []
        let p2 = ShelfPanel.reuse(ShelfView(model: m2) { picked2.append($0.id) }, model: m2, stay: { 10 })
        settle(p2)
        verify("第 2 次（同尺寸立刻复用）", p2, m2) { picked2 }
        let w2 = p2.frame.width
        m1.widths[m1.apps[0].id] = 360; pump(0.1) // 上一条的 watches 应已解绑，不惊动新窗口
        check("复用第 2 次：仍是同一窗口、不误触旧回调、旧 model.widths 不再驱动新窗口", p2 === p1 && picked1.count == oldCount1 && abs(p2.frame.width - w2) < 0.5)

        // 第 3 次：纯文字提示（hint，model == nil），直接替换当前窗口
        let p3 = ShelfPanel.reuse(Text("「系统监控」回到菜单栏了，请直接点它").font(.callout).padding(.horizontal, 8).padding(.vertical, 5), model: nil, stay: { 3 })
        settle(p3)
        check("复用第 3 次（hint）：同一窗口、不可抢焦点、清外观且无残留状态", p3 === p1 && p3.model == nil && !p3.canBecomeKey && p3.appearance == nil && !p3.isCovered && p3.alphaValue == 1 && !p3.ignoresMouseEvents)

        // 第 4 次：带「始终隐藏」的（all: true，7 个图标 + 数字标号），再测右键
        let m4 = ShelfModel(e, all: true, numbers: true)
        var picked4: [String] = [], righted4: [String] = []
        let p4 = ShelfPanel.reuse(ShelfView(model: m4) { picked4.append($0.id) }, model: m4, stay: { 10 })
        m4.chooseRight = { righted4.append($0.id) }
        settle(p4)
        verify("第 4 次（带始终隐藏 7 个）", p4, m4) { picked4 }
        m4.hovered = m4.apps[0].id
        p4.sendEvent(NSEvent.mouseEvent(with: .rightMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: p4.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!)
        let w4 = p4.frame.width
        check("复用第 4 次：同一窗口、宽度随内容撑开且右键交给新模型", p4 === p1 && m4.extra.count == 3 && w4 > w2 + 40 && righted4 == [m4.apps[0].id])

        // 第 5 次：换成另一组 3 个折叠图标（不经过 dismiss），再验证 dismiss 后屏蔽键鼠
        arrange(fold: Array(allIDs.dropFirst(2).prefix(3)), never: [])
        let m5 = ShelfModel(e, all: false, numbers: false)
        var picked5: [String] = []
        let p5 = ShelfPanel.reuse(ShelfView(model: m5) { picked5.append($0.id) }, model: m5, stay: { 10 })
        settle(p5)
        verify("第 5 次（换 3 个图标，无 dismiss）", p5, m5) { picked5 }
        check("复用第 5 次：同一窗口、宽度缩回且不串旧模型回调", p5 === p1 && p5.frame.width < w4 - 40 && picked4.count == 2)
        // 验证同尺寸不经过 dismiss 连续复用（第 6 次）
        let m6 = ShelfModel(e, all: false, numbers: false)
        var picked6: [String] = []
        let p6 = ShelfPanel.reuse(ShelfView(model: m6) { picked6.append($0.id) }, model: m6, stay: { 10 })
        settle(p6)
        verify("第 6 次（同 3 个图标无 dismiss 连开）", p6, m6) { picked6 }
        // 验证 dismiss 后不再响应旧键盘/右键回调，且外观可随深浅切换并在 hint 时清空
        let oldDark = LookBook.shared.darkInk
        LookBook.shared.ink(dark: false)
        let dot = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in NSColor.white.setFill(); NSRect(x: 4, y: 4, width: 12, height: 12).fill(); return true }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        LookBook.shared.set(m6.apps[0].id, dot, scale: 1, save: false)
        let m7 = ShelfModel(e, all: false, numbers: false)
        let p7 = ShelfPanel.reuse(ShelfView(model: m7) { _ in }, model: m7, stay: { 10 })
        let darkOK = p7.appearance?.name == .darkAqua
        LookBook.shared.ink(dark: true)
        let lightOK = p7.appearance?.name == .aqua
        var staleKey = 0, staleRight = 0
        p7.onKey = { staleKey += 1; return true }
        m7.hovered = m7.apps[0].id; m7.chooseRight = { _ in staleRight += 1 }
        p7.dismiss()
        p7.keyDown(with: key(p7, "\r", code: 36))
        p7.sendEvent(NSEvent.mouseEvent(with: .rightMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: p7.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!)
        let pHint = ShelfPanel.reuse(Text("完毕").font(.callout).padding(.horizontal, 8).padding(.vertical, 5), model: nil, stay: { 3 })
        check("外观随深浅切换、hint 时清外观，dismiss 后不响应旧键鼠", p7 === p1 && pHint === p1 && darkOK && lightOK && pHint.appearance == nil && staleKey == 0 && staleRight == 0)
        pHint.dismiss()
        LookBook.shared.ink(dark: oldDark)
    }
}
