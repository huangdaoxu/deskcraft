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
        let real = shelf(8); shot(real, "shelf-real", activeLook: false, contentOnly: true)
        check("很宽的图标按真实宽度显示", real.model!.widths["monitor"].map { abs($0 - 214) < 1 } == true)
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
    }
}
