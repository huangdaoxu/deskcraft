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
    /// 底色不透明时，它下边常有一行是空的，看得见菜单栏后面。幕布在这一行也得空着，让真的背景自己露出来：
    /// 全屏的菜单栏刚滑出来时，后面的 App 还没往下让，把拍到的画上去，菜单栏底边就多出一条网页颜色的细线
    nonisolated static func open(_ image: CGImage, where fill: CGImage?, from top: Int) -> CGImage? {
        guard let fill, let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for (y, alpha) in density(of: fill).enumerated() where alpha < 254 {
            c.clear(CGRect(x: 0, y: image.height - 1 - (y - top), width: image.width, height: 1))
        }
        return c.makeImage()
    }
    /// 决定幕布用合成图还是眼前整屏截图：透明底直接用合成图；带底色时拿合成图和 view 比，
    /// 肉眼看得出接缝（如毛玻璃）就改用 view，并用折栏左边紧挨着的一列像素横向拉开盖掉折栏那一格。
    nonisolated static func pick(ground: CGImage, fill: CGImage?, icons: CGImage, view: CGImage?, area: CGRect, handleLocal: CGRect?) -> (image: CGImage, usesView: Bool)? {
        guard let composed = compose(ground, fill, icons, area),
              let plain = isOpaque(fill) ? open(composed, where: fill, from: Int(area.minY)) : composed else { return nil }
        guard fill != nil, let view, let live = view.cropping(to: area) else { return (plain, false) }
        guard differs(composed, from: live, ignoring: handleLocal) else { return (plain, false) }
        let patched = handleLocal.flatMap { patchHandle(live, rect: $0) } ?? live
        return (patched, true)
    }
    /// 底色条是否不透明：所有带底色的行都几乎不透明，且占满九成以上高度（底部可能有一像素留白）
    nonisolated static func isOpaque(_ fill: CGImage?) -> Bool {
        let rows = fill.map(density) ?? []
        return !rows.isEmpty && !rows.contains { (41..<254).contains($0) } && rows.count(where: { $0 >= 254 }) * 10 >= rows.count * 9
    }
    /// 底色条从上到下每一行有多不透明，0 到 255
    private nonisolated static func density(of fill: CGImage) -> [UInt8] {
        let h = fill.height
        var px = [UInt8](repeating: 0, count: h * 4)
        guard h > 0, let c = CGContext(data: &px, width: 1, height: h, bitsPerComponent: 8, bytesPerRow: 4,
                                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        c.draw(fill, in: CGRect(x: 0, y: 0, width: 1, height: h))
        return (0..<h).map { px[$0 * 4 + 3] }
    }
    /// 这一段去掉折栏自己那一格，剩下的一两截
    nonisolated static func cut(_ cell: ClosedRange<Double>?, from place: ClosedRange<Double>) -> [ClosedRange<Double>] {
        guard let cell, cell.overlaps(place) else { return [place] }
        return [(place.lowerBound, cell.lowerBound), (cell.upperBound, place.upperBound)].filter { $0.1 - $0.0 >= 2 }.map { $0.0...$0.1 }
    }
    /// 这一段（点）里，幕布和眼前是不是明显不一样：多了、少了一个图标都是黑白分明的差别，桌面、阴影的细小差别不算，幕布上空着的那一行也不算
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
            if pa[i + 3] == 0, pa[x * 4 + 3] >= 254 { continue } // 上面是实的，这一行却空着：故意留的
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

    /// 折栏图标被系统画在了哪、什么颜色：把图案半个像素半个像素地挪着和截图比，最像的那个位置就是。收起、展开两种图案都试，
    /// 因为刚按下时，截图里可能还是旧的。量笔画的边不准：边上的点是半透明的，会差半个点，幕布一盖上，图标就跳一下
    static func calibrateHandle(icons: CGImage, cropPx: CGRect, scale: CGFloat, widthPt: CGFloat, heightPt: CGFloat) -> (ink: NSColor, dx: CGFloat, topY: CGFloat) {
        let fallback = (LookBook.shared.darkInk ? NSColor(white: 0, alpha: 0.85) : NSColor(white: 1, alpha: 0.92), (widthPt - 18) / 2, (heightPt - 16) / 2)
        /// 一张图的每个点，RGBA，从上到下
        func points(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: w * h * 4)
            if let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) { draw(c) }
            return px
        }
        guard let crop = icons.cropping(to: cropPx) else { return fallback }
        let w = crop.width, h = crop.height, mw = Int(18 * scale) + 1, mh = Int(16 * scale) + 1, reach = Int(2 * scale)
        let px = points(w, h) { $0.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h)) }
        let x0 = Int(((widthPt - 18) / 2 * scale).rounded()), y0 = Int(((heightPt - 16) / 2 * scale).rounded())
        var best: (score: Double, x: Double, y: Double, ink: NSColor)?
        for folded in [true, false] { for (sx, sy) in [(0.0, 0.0), (0.5, 0), (0, 0.5), (0.5, 0.5)] {
            let glyph = points(mw, mh) { c in
                c.translateBy(x: sx, y: CGFloat(mh) - sy); c.scaleBy(x: scale, y: -scale)
                NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
                NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
                Handle.drawGlyph(folded: folded, problem: false, color: .black)
            }
            let mask = stride(from: 3, to: glyph.count, by: 4).map { Double(glyph[$0]) }, n = Double(mask.count), mean = mask.reduce(0, +) / n
            let spread = mask.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
            for oy in max(0, y0 - reach)...max(0, y0 + reach) where oy + mh <= h { for ox in max(0, x0 - reach)...max(0, x0 + reach) where ox + mw <= w {
                // 按着的时候后面垫着一块高亮，到处都一样浓，所以比的是深浅的起伏，不比绝对的深浅
                var sum = 0.0, squares = 0.0, both = 0.0
                for y in 0..<mh { for x in 0..<mw { let a = Double(px[((oy + y) * w + ox + x) * 4 + 3]); sum += a; squares += a * a; both += a * mask[y * mw + x] } }
                let shared = both - sum * mean, own = squares - sum * sum / n
                guard own > 0 else { continue }
                // 差不多像的，选整个像素的：系统平时就是这么摆的
                let score = shared / (own * spread).squareRoot() - (sx + sy) * 0.004
                guard score > best?.score ?? 0.8 else { continue }
                // 颜色只看涂满的地方，边上半透明的不算
                var (r, g, b, a, count) = (0.0, 0.0, 0.0, 0.0, 0.0)
                for y in 0..<mh { for x in 0..<mw where mask[y * mw + x] > 254 {
                    let i = ((oy + y) * w + ox + x) * 4, alpha = Double(px[i + 3])
                    guard alpha > 0 else { continue }
                    r += Double(px[i]) / alpha; g += Double(px[i + 1]) / alpha; b += Double(px[i + 2]) / alpha; a += alpha / 255; count += 1
                } }
                guard count > 0 else { continue }
                best = (score, Double(ox) + sx, Double(oy) + sy, NSColor(srgbRed: r / count, green: g / count, blue: b / count, alpha: a / count))
            } }
        } }
        return best.map { ($0.ink, CGFloat($0.x) / scale, CGFloat($0.y) / scale) } ?? fallback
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
