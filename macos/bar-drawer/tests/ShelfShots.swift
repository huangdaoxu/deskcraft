// 下方那一条的截图和检查。和 Snapshots.swift 一起编译。
import SwiftUI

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
        check("很宽的图标按真实宽度显示", real.model!.widths["monitor"].map { abs($0 - 214) < 1 } == true)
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
        barCtx.setFillColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.85); barCtx.fill(CGRect(x: 24, y: 20, width: 28, height: 22))
        barCtx.setFillColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.90); barCtx.fill(CGRect(x: 80, y: 20, width: 10, height: 22)) // 旁边的其他图标不应被擦掉
        let sampleBar = barCtx.makeImage()!
        let cal = Curtain.calibrateHandle(icons: sampleBar, cropPx: CGRect(x: 0, y: 0, width: 76, height: 66), scale: 2, widthPt: 38, heightPt: 33, folded: false)
        let erased = Curtain.erase(sampleBar, rect: CGRect(x: 0, y: 0, width: 76, height: 66))!
        var ePx = [UInt8](repeating: 0, count: 96 * 66 * 4)
        CGContext(data: &ePx, width: 96, height: 66, bitsPerComponent: 8, bytesPerRow: 96 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(erased, in: CGRect(x: 0, y: 0, width: 96, height: 66))
        var maxIn = 0, maxOut = 0
        for y in 0..<66 { for x in 0..<96 { let a = Int(ePx[(y * 96 + x) * 4 + 3]); if x < 76 { maxIn = max(maxIn, a) } else { maxOut = max(maxOut, a) } } }
        check("幕布擦除折栏高亮胶囊、保留旁边图标并还原真实墨色", maxIn == 0 && maxOut > 200 && cal.ink.alphaComponent > 0.75 && cal.ink.redComponent < 0.1)

        // 验证 P0-1：复用同一个 ShelfPanel 窗口，反复切换内容与尺寸、取消淡出都不建新窗
        let eReuse = FoldEngine.preview(folded: true), idsR = eReuse.apps.filter(\.isRunning).map(\.id)
        for id in idsR { eReuse.move(id, to: .keep) }
        for id in idsR.prefix(2) { eReuse.move(id, to: .fold) }
        let mSmall = ShelfModel(eReuse, all: false, numbers: false)
        let p1 = ShelfPanel.reuse(ShelfView(model: mSmall) { _ in }, model: mSmall, stay: { 5 })
        let wSmall = p1.frame.width
        p1.dismiss()
        for id in idsR.prefix(6) { eReuse.move(id, to: .fold) }
        let mBig = ShelfModel(eReuse, all: false, numbers: false)
        let p2 = ShelfPanel.reuse(ShelfView(model: mBig) { _ in }, model: mBig, stay: { 5 })
        let wBig = p2.frame.width
        let p3 = ShelfPanel.reuse(Text("短提示").font(.callout).padding(.horizontal, 8).padding(.vertical, 5), model: nil, stay: { 3 })
        check("ShelfPanel 复用同一个窗口并随内容调整宽度", p1 === p2 && p2 === p3 && wBig > wSmall + 40 && p3.model == nil && p2.alphaValue == 1)
        p3.dismiss()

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
}
