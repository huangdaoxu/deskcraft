// 盖在菜单栏上的那张画面怎么拼出来：桌面、菜单栏的底色、图标三层。全是纯函数，在后台线程算。
import AppKit

extension Curtain {
    /// 桌面、菜单栏底色、图标三层叠在一起，只取 area 这一块。颜色空间跟着截图走，不然会有色差。
    nonisolated static func compose(_ ground: CGImage, _ fill: CGImage?, _ icons: CGImage, _ area: CGRect) -> CGImage? {
        guard let a = ground.cropping(to: area), let b = icons.cropping(to: area),
              let c = CGContext(data: nil, width: a.width, height: a.height, bitsPerComponent: 8, bytesPerRow: 0, space: a.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: a.width, height: a.height)
        c.draw(a, in: all)
        if let fill, let strip = fill.cropping(to: CGRect(x: 0, y: area.minY, width: CGFloat(fill.width), height: area.height)) {
            c.interpolationQuality = .none
            c.draw(strip, in: all)
        }
        c.draw(b, in: all)
        return c.makeImage()
    }
    /// 决定幕布用合成图还是眼前整屏截图：透明底直接用合成图；带底色时拿合成图和 view 比，
    /// 肉眼看得出接缝（如毛玻璃）就改用 view，并用折栏左边紧挨着的一列像素横向拉开盖掉折栏那一格。
    nonisolated static func pick(ground: CGImage, fill: CGImage?, icons: CGImage, view: CGImage?, area: CGRect, handleLocal: CGRect?) -> (image: CGImage, usesView: Bool)? {
        guard let composed = compose(ground, fill, icons, area) else { return nil }
        guard fill != nil, let view, let live = view.cropping(to: area) else { return (composed, false) }
        guard differs(composed, from: live, ignoring: handleLocal) else { return (composed, false) }
        let patched = handleLocal.flatMap { patchHandle(live, rect: $0) } ?? live
        return (patched, true)
    }
    /// 底色条是否不透明：所有带底色的行都几乎不透明，且占满九成以上高度（底部可能有一像素留白）
    nonisolated static func isOpaque(_ fill: CGImage?) -> Bool {
        guard let fill, fill.width > 0, fill.height > 0 else { return false }
        let h = fill.height
        var px = [UInt8](repeating: 0, count: h * 4)
        guard let c = CGContext(data: &px, width: 1, height: h, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        c.draw(fill, in: CGRect(x: 0, y: 0, width: 1, height: h))
        var opaque = 0
        for y in 0..<h {
            let a = px[y * 4 + 3]
            if a >= 254 { opaque += 1 } else if a > 40 { return false }
        }
        return opaque * 10 >= h * 9
    }
    /// 合成图和眼前整屏截图有没有肉眼看得出的差别（忽略折栏图标那一格）。
    /// 依据：无接缝实测平均差 0.06、最大差 1；8 位 sRGB 直边接缝人眼可辨约 2–4，抗锯齿偶发单点可差 4–6，
    /// 因此平均通道差 > 1.5 或超过 2% 像素最大通道差 > 6 即判为有接缝。
    nonisolated static func differs(_ a: CGImage, from b: CGImage, ignoring skip: CGRect?) -> Bool {
        guard a.width == b.width, a.height == b.height, a.width > 0, a.height > 0 else { return true }
        let w = a.width, h = a.height
        let space = (a.colorSpace?.model == .rgb ? a.colorSpace : nil) ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        func read(_ img: CGImage) -> [UInt8]? {
            var px = [UInt8](repeating: 0, count: w * h * 4)
            guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info) else { return nil }
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return px
        }
        guard let pa = read(a), let pb = read(b) else { return false }
        let skipMin = skip.map { Int($0.minX.rounded(.down)) - 2 } ?? Int.max
        let skipMax = skip.map { Int($0.maxX.rounded(.up)) + 2 } ?? Int.min
        var sum = 0, big = 0, total = 0
        for y in 0..<h {
            let row = y * w * 4
            for x in 0..<w {
                if x >= skipMin && x < skipMax { continue }
                let i = row + x * 4
                let dr = abs(Int(pa[i]) - Int(pb[i])), dg = abs(Int(pa[i + 1]) - Int(pb[i + 1])), db = abs(Int(pa[i + 2]) - Int(pb[i + 2]))
                sum += dr + dg + db
                if max(dr, max(dg, db)) > 6 { big += 1 }
                total += 1
            }
        }
        guard total > 0 else { return false }
        return Double(sum) / Double(total * 3) > 1.5 || Double(big) / Double(total) >= 0.02
    }
    /// 把整屏截图里的折栏那一格用紧挨着左边的一列像素横向拉开盖掉（贴左边缘时改取右边一列）。
    nonisolated static func patchHandle(_ image: CGImage, rect: CGRect) -> CGImage? {
        let w = image.width, h = image.height
        let box = rect.intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        guard w > 0, h > 0, !box.isEmpty else { return image }
        let sampleX = box.minX >= 1 ? box.minX - 1 : min(CGFloat(w - 1), box.maxX)
        guard let strip = image.cropping(to: CGRect(x: sampleX, y: 0, width: 1, height: CGFloat(h))),
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .none
        c.draw(strip, in: CGRect(x: box.minX, y: 0, width: box.width, height: CGFloat(h)))
        return c.makeImage()
    }
    /// 把截图里的折栏图标那一格擦成全透明，避免按下时的高亮胶囊冻在幕布里。
    static func erase(_ image: CGImage, rect: CGRect) -> CGImage? {
        let w = image.width, h = image.height
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.clear(CGRect(x: rect.minX, y: 0, width: rect.width, height: CGFloat(h)))
        return c.makeImage()
    }

    /// 直接从系统刚画出来的菜单栏截图里取折栏图标的真实墨色和亚像素位置，做到和系统画的看不出差别。
    static func calibrateHandle(icons: CGImage, cropPx: CGRect, scale: CGFloat, widthPt: CGFloat, heightPt: CGFloat, folded: Bool) -> (ink: NSColor, dx: CGFloat, topY: CGFloat) {
        let fallbackInk = LookBook.shared.darkInk ? NSColor(white: 0, alpha: 0.85) : NSColor(white: 1, alpha: 0.92)
        let defDx = (widthPt - 18) / 2, defTopY = (heightPt - 16) / 2
        guard let crop = icons.cropping(to: cropPx), crop.width > 0, crop.height > 0 else { return (fallbackInk, defDx, defTopY) }
        let w = crop.width, h = crop.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (fallbackInk, defDx, defTopY) }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        // 按下高亮胶囊透明度低（约 20–60），真实笔画核心像素透明度高；先用高阈值只挑笔画
        func scan(minAlpha: Int) -> (minX: Int, maxX: Int, minY: Int, maxY: Int, core: [(r: Double, g: Double, b: Double, a: Int)]) {
            var x0 = w, x1 = -1, y0 = h, y1 = -1
            var core: [(Double, Double, Double, Int)] = []
            for y in 0..<h { for x in 0..<w {
                let o = (y * w + x) * 4, a = Int(px[o + 3])
                guard a >= minAlpha else { continue }
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                let af = Double(a)
                core.append((Double(px[o]) / af, Double(px[o + 1]) / af, Double(px[o + 2]) / af, a))
            } }
            return (x0, x1, y0, y1, core)
        }
        var hit = scan(minAlpha: 140)
        if hit.core.isEmpty { hit = scan(minAlpha: 80) }
        guard !hit.core.isEmpty else { return (fallbackInk, defDx, defTopY) }
        // 取透明度最高的 25% 笔画内部像素求均值，避开抗锯齿半透明边缘
        let sorted = hit.core.sorted { $0.a > $1.a }
        let top = sorted.prefix(max(1, sorted.count / 4))
        let n = Double(top.count)
        let r = top.reduce(0) { $0 + $1.r } / n, g = top.reduce(0) { $0 + $1.g } / n, b = top.reduce(0) { $0 + $1.b } / n
        let a = Double(top.reduce(0) { $0 + $1.a }) / (n * 255.0)
        let ink = NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        // 矢量路径横向对称中心在 9.0pt；纵向中心收起态 6.775pt、展开态 9.225pt
        let s = Double(scale)
        let measuredDx = CGFloat((Double(hit.minX + hit.maxX + 1) / 2.0) / s - 9.0)
        let measuredTopY = CGFloat((Double(hit.minY + hit.maxY + 1) / 2.0) / s - (folded ? 6.775 : 9.225))
        let dx = min(max(measuredDx, defDx - 2), defDx + 2)
        let topY = min(max(measuredTopY, defTopY - 2), defTopY + 2)
        return (ink, dx, topY)
    }
    /// 这一段里别的 App 的窗口各在哪、谁前谁后，压成一串数，方便比变没变
    nonisolated static func layout(of windows: [BarWindow], in band: CGRect, except pids: Set<pid_t>) -> [Int] {
        windows.filter { !pids.contains($0.pid) && $0.alpha > 0.01 && $0.width >= 2 && $0.height >= 2 && $0.frame.intersects(band) }
            .flatMap { [$0.id] + [$0.x, $0.y, $0.width, $0.height, $0.alpha * 100].map { Int($0.rounded()) } }
    }

    // MARK: 全屏与自动隐藏菜单栏跟随

    /// 用来判断全屏空间和系统菜单栏是否可见的窗口摘要（主屏左上角为原点）
    struct WindowTag: Sendable {
        let owner: String, name: String, layer: Int, onScreen: Bool, frame: CGRect
    }

    /// 后台扫一次在屏窗口，同时拿到阴影指纹用的 BarWindow 和菜单栏跟随用的 WindowTag。
    nonisolated static func snapshotWindows() -> (bars: [BarWindow], tags: [WindowTag]) {
        let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        var bars: [BarWindow] = [], tags: [WindowTag] = []
        bars.reserveCapacity(raw.count); tags.reserveCapacity(raw.count)
        for w in raw {
            guard let b = w[kCGWindowBounds as String] as? [String: Any] else { continue }
            let x = b["X"] as? Double ?? 0, y = b["Y"] as? Double ?? 0, width = b["Width"] as? Double ?? 0, height = b["Height"] as? Double ?? 0
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            if let id = w[kCGWindowNumber as String] as? Int, let pid = w[kCGWindowOwnerPID as String] as? pid_t {
                bars.append(BarWindow(id: id, pid: pid, layer: layer, alpha: w[kCGWindowAlpha as String] as? Double ?? 1, width: width, height: height, x: x, y: y))
            }
            tags.append(WindowTag(owner: w[kCGWindowOwnerName as String] as? String ?? "", name: w[kCGWindowName as String] as? String ?? "", layer: layer,
                                  onScreen: w[kCGWindowIsOnscreen as String] as? Bool ?? true, frame: CGRect(x: x, y: y, width: width, height: height)))
        }
        return (bars, tags)
    }
    /// 这块屏幕上当前是不是全屏空间：WindowManager 的 Fullscreen Backdrop 在屏即算全屏。
    nonisolated static func isFullScreen(in windows: [WindowTag], on display: CGRect) -> Bool {
        windows.contains { w in
            guard w.onScreen, w.owner == "WindowManager", w.name == "Fullscreen Backdrop" else { return false }
            let hit = w.frame.intersection(display)
            return hit.width > display.width * 0.5 && hit.height > display.height * 0.5
        }
    }
    /// 系统菜单栏相对这块屏幕顶部的垂直偏移（0 表示完全露着，负值表示正往上滑，nil 表示已经收起看不见）。
    nonisolated static func menuBarOffset(in windows: [WindowTag], on display: CGRect, barHeight: CGFloat) -> CGFloat? {
        let match = windows.first { w in
            guard w.onScreen, w.owner == "Window Server", w.name == "Menubar", w.layer >= 24 else { return false }
            guard w.frame.width > 100, w.frame.height > 10 else { return false }
            guard w.frame.midX >= display.minX && w.frame.midX <= display.maxX else { return false }
            // 收起来时在 y = display.minY - 62 或 on=false，maxY <= display.minY + 1 即完全看不见
            return w.frame.maxY > display.minY + 1 && w.frame.minY < display.minY + max(barHeight, 40)
        }
        return match.map { min(0, $0.frame.minY - display.minY) }
    }
    /// 系统设置里让菜单栏平时也自动隐藏
    nonisolated static var hidesOnDesktop: Bool { CFPreferencesGetAppBooleanValue("_HIHideMenuBar" as CFString, kCFPreferencesAnyApplication, nil) }
    /// 菜单栏自己收走了：全屏时鼠标一离开顶边就这样。要全屏或者设了自动隐藏，而且屏幕上没有它的窗口
    nonisolated static func isBarAway(in windows: [WindowTag], on display: CGRect, hidesOnDesktop: Bool = hidesOnDesktop) -> Bool {
        (hidesOnDesktop || isFullScreen(in: windows, on: display)) && menuBarOffset(in: windows, on: display, barHeight: 40) == nil
    }
    nonisolated static func isBarAway(on display: CGRect) -> Bool { isBarAway(in: snapshotWindows().tags, on: display) }
    /// 根据菜单栏偏移算幕布位置；返回 nil 表示幕布应跟着收起来。上方另有屏幕时一滑走就立刻收起，不越界到上屏。
    nonisolated static func curtainFrame(rest: NSRect, offset: CGFloat?, hasScreenAbove: Bool) -> NSRect? {
        guard let offset else { return nil }
        if hasScreenAbove, offset < -2 { return nil }
        return NSRect(x: rest.minX, y: rest.minY - min(0, offset), width: rest.width, height: rest.height)
    }
}
