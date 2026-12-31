// 盖在菜单栏上的一层画面：图标停在拉上的那一刻，背后的桌面一直是活的，所以看不出接缝。
// 折栏图标这一格从截图里擦掉并单独画在最上面：既不冻住系统按下高亮，关掉时也能立刻换图案。
import AppKit

@MainActor final class Curtain {
    private static var active: [Curtain] = []
    private static var handleState = (folded: true, problem: false, disabled: false)

    private let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let view = NSImageView(), camera: Camera, fill: CGImage?, icons: CGImage, area: CGRect
    private let isOpaqueFill: Bool, handleLocalPx: CGRect?
    private let clicked: (NSPoint, Bool) -> Void
    private var handleView: NSImageView?, handleInk: NSColor?, usesView = false
    private var monitor: Any?, keeper: Task<Void, Never>?
    /// 让鼠标穿过去，点到下面真的图标
    var letsThrough: Bool { get { window.ignoresMouseEvents } set { window.ignoresMouseEvents = newValue } }

    /// 折栏图标状态变了：如果正盖着幕布，马上在幕布上换图案，不等揭幕。
    static func setHandle(folded: Bool, problem: Bool, disabled: Bool) {
        let same = handleState.folded == folded && handleState.problem == problem && handleState.disabled == disabled
        handleState = (folded, problem, disabled)
        guard !same else { return }
        active.forEach { $0.drawHandle() }
    }

    /// icons：拉上那一刻的图标，底是透明的。clicked：点在画面上的哪里（屏幕坐标），是不是右键。
    init(_ camera: Camera, _ icons: CGImage, _ runs: Runs, on screen: NSScreen, clicked: @escaping (NSPoint, Bool) -> Void) {
        self.camera = camera; fill = camera.fill; isOpaqueFill = Self.isOpaque(camera.fill)
        let span = runs.changing(notch: screen.auxiliaryTopRightArea.map { $0.minX - screen.frame.minX }), height = screen.menuBarHeight, s = camera.scale
        // 窗口只能放在整点上，刘海的边却在半点。不先取整，图标会偏半个点，拉上、撤掉时就抖一下
        let left = span.lowerBound.rounded(.down), wide = span.upperBound.rounded(.down) - left
        area = CGRect(x: left * s, y: 0, width: wide * s, height: height * s)
        window.setFrame(NSRect(x: screen.frame.minX + left, y: screen.frame.maxY - height, width: wide, height: height), display: false)
        view.imageScaling = .scaleAxesIndependently; window.contentView = view
        window.level = .statusBar; window.hasShadow = false; window.hidesOnDeactivate = false; window.isReleasedWhenClosed = false
        window.isOpaque = false; window.backgroundColor = .clear
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        self.clicked = clicked

        // 折栏图标落在幕布里：从截图里擦掉这一格（同时擦掉可能的按下高亮），按系统真实颜色和像素位置单独画
        if let anchor = Shelf.anchor(), screen.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)),
           anchor.minX >= window.frame.minX - 1, anchor.maxX <= window.frame.maxX + 1 {
            let localX = anchor.minX - window.frame.minX
            let cropPx = CGRect(x: ((anchor.minX - screen.frame.minX) * s).rounded(), y: 0, width: (anchor.width * s).rounded(), height: CGFloat(icons.height))
            let cal = Self.calibrateHandle(icons: icons, cropPx: cropPx, scale: s, widthPt: anchor.width, heightPt: height, folded: Self.handleState.folded)
            self.icons = Self.erase(icons, rect: cropPx) ?? icons
            handleLocalPx = CGRect(x: cropPx.minX - area.minX, y: 0, width: cropPx.width, height: area.height)
            handleInk = cal.ink
            let overlay = NSImageView(frame: NSRect(x: localX + cal.dx, y: height - cal.topY - 16, width: 18, height: 16))
            overlay.imageScaling = .scaleNone
            view.addSubview(overlay)
            handleView = overlay
            drawHandle()
        } else {
            self.icons = icons
            handleLocalPx = nil
        }
    }

    private func drawHandle() {
        guard let handleView, let ink = handleInk else { return }
        let st = Self.handleState
        let color = st.disabled ? ink.withAlphaComponent(ink.alphaComponent * 0.45) : ink
        handleView.image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            Handle.drawGlyph(folded: st.folded, problem: st.problem, color: color)
            return true
        }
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

    /// 背后的桌面重拍一次：窗口换了前后，投在菜单栏上的阴影就变了。返回拍没拍到。
    @discardableResult func refresh() async -> Bool {
        // 已经改用整屏截图，或者底色不透明（挡死了背后桌面）：首帧画好后不再重拍，也不忽然换回合成图
        if view.image != nil, usesView || isOpaqueFill { return true }
        guard let ground = await camera.ground() else { return false }
        let live = fill != nil && view.image == nil ? await camera.view() : nil
        let fill = fill, icons = icons, area = area, handleLocal = handleLocalPx
        guard let chosen = await inBackground({ Self.pick(ground: ground, fill: fill, icons: icons, view: live, area: area, handleLocal: handleLocal) }) else { return false }
        if chosen.usesView, !usesView { usesView = true; Trace.add("幕布合成图和眼前有色差，改用整屏截图") }
        view.image = NSImage(cgImage: chosen.image, size: window.frame.size); return true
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
    func show() {
        drawHandle()
        window.orderFrontRegardless()
        if !Self.active.contains(where: { $0 === self }) { Self.active.append(self) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak window, clicked] event in
            guard event.window === window else { return event }
            if IconPresser.isMine(event) { return nil } // 自己替用户点的，不算用户点了这里
            clicked(NSEvent.mouseLocation, event.type == .rightMouseDown); return nil
        }
        keeper = Task { await keep() }
    }
    /// 从拉上到撤掉，每秒重拍一次背后的桌面：窗口开了、关了、挪了，投在菜单栏上的阴影会变
    private func keep() async {
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { await refresh() } }
    }
    func drop() {
        Self.active.removeAll { $0 === self }
        keeper?.cancel(); keeper = nil; if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; window.orderOut(nil)
    }
}
