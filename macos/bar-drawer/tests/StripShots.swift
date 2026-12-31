// 排列页画成菜单栏的样子时的截图和检查。和 Snapshots.swift 一起编译。
import SwiftUI

extension Snapshots {
    /// 假的菜单栏图标：一个系统符号，或者一串数字
    private static func face(_ symbol: String, _ width: CGFloat = 25, dark: Bool = true, text: String? = nil) -> NSImage {
        NSImage(size: NSSize(width: width, height: 33), flipped: false) { rect in
            let ink = NSColor(white: dark ? 0 : 1, alpha: 0.9)
            if let text { (text as NSString).draw(at: NSPoint(x: 6, y: 9), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular), .foregroundColor: ink]); return true }
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 14, weight: .regular).applying(.init(paletteColors: [ink])))!
            image.draw(in: NSRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height)); return true
        }
    }
    private static func ground(_ colors: [NSColor]) -> NSImage { NSImage(size: NSSize(width: 16, height: 2), flipped: false) { NSGradient(colors: colors)!.draw(in: $0, angle: 0); return true } }

    static func stripShots() {
        func look(dark: Bool) -> BarLook {
            var bar = BarLook(darkInk: dark)
            bar.ground = ground(dark ? [NSColor(red: 0.62, green: 0.72, blue: 0.88, alpha: 1), NSColor(red: 0.8, green: 0.85, blue: 0.93, alpha: 1)] : [NSColor(red: 0.1, green: 0.12, blue: 0.3, alpha: 1), NSColor(red: 0.25, green: 0.14, blue: 0.35, alpha: 1)])
            for (id, symbol) in [("chat", "message.fill"), ("vpn", "network"), ("mouse", "computermouse.fill"), ("cloud", "cloud.fill"), ("clip", "doc.on.clipboard"), ("shot", "camera.viewfinder"), ("music", "music.note"), ("timer", "timer")] { bar.faces[id] = face(symbol, dark: dark) }
            bar.faces["monitor"] = face("", 214, dark: dark, text: "FPS 79   MEM 39%   16 KB/s ↓27")
            // 菜单栏上的先后和排列里的不一样，中间还夹着系统图标
            bar.cells = [("vpn", "network", 36), (nil, "square.stack.3d.up", 38), ("chat", "message.fill", 38), (nil, "character.square", 40), ("mouse", "computermouse.fill", 32), (nil, "wifi", 38), (nil, "switch.2", 36)].map { .init(app: $0.0, image: face($0.1, $0.2, dark: dark)) }
            bar.cells.append(.init(app: nil, image: face("", 150, dark: dark, text: String(localized: "折栏") == "折栏" ? "12月31日 周四 17:35" : "Thu Dec 31  5:35 PM")))
            bar.blank = ["pass"]
            return bar
        }
        let engine = FoldEngine.preview(), a = engine.settings.arrangement
        func page(_ bar: BarLook, canUndo: Bool = false) -> ArrangeContent { ArrangeContent(phase: .ready, apps: engine.apps, arrangement: a, canUndo: canUndo, bar: bar) }
        func window(_ content: ArrangeContent) -> SettingsController { settingsWindow(FoldEngine.preview(), .arrange, replace: AnyView(content)) }
        let light = page(look(dark: true)), controller = window(light)
        shot(controller.window, "strip-dark-ink")
        shot(window(page(look(dark: false))).window, "strip-light-ink")
        var full = look(dark: true); full.cells.removeAll { $0.app == "mouse" }; full.crowded = ["mouse"]
        let crowded = page(full, canUndo: true); shot(window(crowded).window, "strip-crowded")
        var busy = look(dark: true); busy.left = 7; busy.faces["timer"] = nil; shot(window(page(busy)).window, "strip-shooting")

        // 介绍里用的那张：每个都正常
        var neat = look(dark: true); neat.blank = []
        for (id, symbol) in [("pass", "key.fill"), ("box", "shippingbox.fill"), ("color", "eyedropper")] { neat.faces[id] = face(symbol) }
        let well = engine.apps.map { BarApp(id: $0.id, name: $0.name, icon: $0.icon, pids: [1]) }
        shot(window(ArrangeContent(phase: .ready, apps: well, arrangement: a, canUndo: true, bar: neat)).window, "strip-readme")

        let zones = all(ZoneView.self, in: controller.view), keep = zones.first { $0.zone == .keep }!, fold = zones.first { $0.zone == .fold }!
        check("常驻的照菜单栏的顺序排，不照排列里的", keep.tiles.map(\.app.id) == ["vpn", "chat", "mouse"] && a.keep == ["chat", "vpn", "mouse"])
        check("系统图标夹在原来的位置，拖不动", light.items(in: .keep).map { $0.app?.id ?? "系统" } == ["vpn", "系统", "chat", "系统", "mouse", "系统", "系统", "系统"])
        check("没有菜单栏图标的不占格子，在下面写明", !fold.tiles.contains { $0.app.id == "pass" } && light.notes.contains("密码库"))
        check("图标按真实宽度，互不重叠，靠右排（一行 \(Int(fold.bounds.width)) 点）", fold.tiles.first { $0.app.id == "monitor" }!.frame.width == 222 && zip(fold.tiles, fold.tiles.dropFirst()).allSatisfy { $0.frame.maxX <= $1.frame.minX || $0.frame.maxY <= $1.frame.minY })
        check("装得下刘海屏右边一整条（663 点）", keep.bounds.width >= 673)
        var named: [String?] = []
        let tile = fold.tiles.first!
        fold.update(.fold, [ZoneItem(app: tile.app, face: nil)], fold.style, move: { _, _ in }, repair: { _ in }, point: { named.append($0) })
        let event = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        tile.mouseEntered(with: event); tile.mouseExited(with: event)
        check("鼠标指着时报出名字，移开就撤（\(named.map { $0 ?? "无" })）", named == [tile.app.name, nil])
        let hidden = crowded.items(in: .keep).first!
        check("放不下的排在最左边，画淡，下面有说明", hidden.app?.id == "mouse" && hidden.isCrowdedOut && hidden.isFaint && crowded.notes.contains("放不下"))
        check("没有「录屏」权限：照旧画 App 图标加名字", ArrangeContent(phase: .ready, apps: engine.apps, arrangement: a).items(in: .fold).count == a.fold.count)
    }
}
