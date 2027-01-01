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
    /// 这一段去掉折栏自己那一格，剩下的一两截
    nonisolated static func cut(_ cell: ClosedRange<Double>?, from place: ClosedRange<Double>) -> [ClosedRange<Double>] {
        guard let cell, cell.overlaps(place) else { return [place] }
        return [(place.lowerBound, cell.lowerBound), (cell.upperBound, place.upperBound)].filter { $0.1 - $0.0 >= 2 }.map { $0.0...$0.1 }
    }
    /// 这一段（点）里，两张图是不是明显不一样：多了、少了一个图标都是黑白分明的差别，桌面、阴影的细小差别不算
    nonisolated static func changed(from a: CGImage, to b: CGImage, at place: ClosedRange<Double>, scale: CGFloat, height: CGFloat) -> Bool {
        let w = min(a.width, b.width), h = min(a.height, b.height, Int(height * scale)), space = CGColorSpaceCreateDeviceRGB()
        guard w > 0, h > 0 else { return false }
        func read(_ image: CGImage) -> [UInt8]? {
            var px = [UInt8](repeating: 0, count: w * h * 4)
            guard let part = image.cropping(to: CGRect(x: 0, y: 0, width: w, height: h)),
                  let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
            return px
        }
        guard let pa = read(a), let pb = read(b) else { return false }
        let x0 = max(0, Int(place.lowerBound * scale)), x1 = min(w, Int(place.upperBound * scale))
        guard x1 > x0 else { return false }
        var far = 0
        for y in 0..<h { for x in x0..<x1 {
            let i = (y * w + x) * 4
            if (0..<4).contains(where: { abs(Int(pa[i + $0]) - Int(pb[i + $0])) > 60 }) { far += 1 }
        } }
        return far * 50 > (x1 - x0) * h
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
        // 只认上面那条实的。下面那条是半透明的，按下时垫在后面的高亮胶囊更淡，都不算
        var peak = 0
        for i in stride(from: 3, to: px.count, by: 4) { peak = max(peak, Int(px[i])) }
        guard peak >= 60 else { return (fallbackInk, defDx, defTopY) }
        let hit = scan(minAlpha: peak * 4 / 5)
        // 取透明度最高的 25% 笔画内部像素求均值，避开抗锯齿半透明边缘
        let sorted = hit.core.sorted { $0.a > $1.a }
        let top = sorted.prefix(max(1, sorted.count / 4))
        let n = Double(top.count)
        let r = top.reduce(0) { $0 + $1.r } / n, g = top.reduce(0) { $0 + $1.g } / n, b = top.reduce(0) { $0 + $1.b } / n
        let a = Double(top.reduce(0) { $0 + $1.a }) / (n * 255.0)
        let ink = NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        // 上面那条的中心：横向在 9 点，纵向看它从哪里开始
        let s = Double(scale)
        let measuredDx = CGFloat((Double(hit.minX + hit.maxX + 1) / 2.0) / s - 9.0)
        let measuredTopY = CGFloat((Double(hit.minY + hit.maxY + 1) / 2.0) / s - (Handle.barTop(folded: folded) + Handle.barHeight / 2))
        let dx = min(max(measuredDx, defDx - 2), defDx + 2)
        let topY = min(max(measuredTopY, defTopY - 2), defTopY + 2)
        return (ink, dx, topY)
    }
    /// 这一段里别的 App 的窗口各在哪、谁前谁后，压成一串数，方便比变没变
    nonisolated static func layout(of windows: [BarWindow], in band: CGRect, except pids: Set<pid_t>) -> [Int] {
        windows.filter { !pids.contains($0.pid) && $0.alpha > 0.01 && $0.width >= 2 && $0.height >= 2 && $0.frame.intersects(band) }
            .flatMap { [$0.id] + [$0.x, $0.y, $0.width, $0.height, $0.alpha * 100].map { Int($0.rounded()) } }
    }

    /// 根据菜单栏偏移算幕布位置；返回 nil 表示幕布应跟着收起来。上方紧挨着另一块屏幕时不跟着挪，不然会画到那块屏上：原地盖到它滑完再收。
    nonisolated static func curtainFrame(rest: NSRect, offset: CGFloat?, hasScreenAbove: Bool) -> NSRect? {
        guard let offset else { return nil }
        if hasScreenAbove { return rest }
        return NSRect(x: rest.minX, y: rest.minY - min(0, offset), width: rest.width, height: rest.height)
    }

    /// 菜单栏往下滑出来时，幕布要领先它一点：问位置、挪窗口都要时间，跟在后面的话，下沿会露出一截底下的图标。
    /// 它一帧走七到十五点，领先 20 点够两帧。往上收时老实跟着，慢了也只是多盖一会儿
    struct Lead {
        private var last: CGFloat?, place: CGFloat?, isComing = false, misses = 0
        /// 它现在离原位多远 → 幕布该离原位多远。都是 nil 就是收走了
        mutating func next(_ offset: CGFloat?) -> CGFloat? {
            guard let offset else {
                misses += 1
                if misses < 2 { return place } // 系统重排图标时，偶尔有一眼看不到它。连着两眼都没有才算收走，不然图标会光着闪一下
                (last, place) = (nil, nil); return nil
            }
            misses = 0
            // 它一帧才动一格，会连着问到同一个数。这时算它方向没变，不然幕布退回去又冲出来，来回抖
            if offset != last { isComing = last.map { offset > $0 } ?? true }
            last = offset; place = isComing ? min(0, offset + 20) : offset
            return place
        }
    }
}
