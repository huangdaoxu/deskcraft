// 幕布选图核对测试：纯色底走合成图，毛玻璃底改用整屏截图并无缝盖掉折栏那一格，不透明底色免重拍。
import AppKit

extension StageTests {
    @MainActor static func curtainPickTests() {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
        let w = 1512 * 2, h = 33 * 2
        let area = CGRect(x: 848 * 2, y: 0, width: 520 * 2, height: h)
        let handleSpec = Spec(width: 18, seed: 0b110110110), keptSpec = Spec(width: 20, seed: 0b011101001)
        let fg = draw([handleSpec, keptSpec])
        // 折栏图标在图里的大致位置，换算到 area 局部坐标
        let runs = Runs(fg, scale: 2)
        let mine = runs.icons[runs.icons.count - 4]
        let handleGlobal = CGRect(x: ((mine.start - 6) * 2).rounded(), y: 0, width: ((mine.width + 12) * 2).rounded(), height: CGFloat(h))
        let handleLocal = CGRect(x: handleGlobal.minX - area.minX, y: 0, width: handleGlobal.width, height: area.height)
        let erased = Curtain.erase(fg, rect: handleGlobal)!

        func bytes(_ img: CGImage) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: img.width * img.height * 4)
            CGContext(data: &px, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4, space: srgb, bitmapInfo: info)!.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
            return px
        }
        func makeSolid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat, width: Int = w, height: Int = h) -> CGImage {
            let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: srgb, bitmapInfo: info)!
            c.setFillColor(CGColor(colorSpace: srgb, components: [r, g, b, a])!)
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return c.makeImage()!
        }

        let ground = makeSolid(0.2, 0.35, 0.65, 1, height: h + 40)

        // 1. 纯色底（不透明灰底 + 底部两行透明）：合成图和眼前整屏图一致 -> 走第一条路（usesView == false），且 isOpaque == true
        do {
            let rawCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            rawCtx.setFillColor(CGColor(colorSpace: srgb, components: [0.855, 0.855, 0.855, 1])!)
            rawCtx.fill(CGRect(x: 0, y: 2, width: w, height: h - 2)) // 最底两行留透明
            rawCtx.draw(fg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let raw = rawCtx.makeImage()!
            let peeled = Backdrop.peel(raw)
            // 眼前整屏截图 = ground + raw（和系统真正画出来的纯色底一致）
            let viewCtx = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            viewCtx.draw(ground, in: CGRect(x: 0, y: 0, width: w, height: h + 40))
            viewCtx.draw(raw, in: CGRect(x: 0, y: 40, width: w, height: h))
            let liveView = viewCtx.makeImage()!

            let picked = Curtain.pick(ground: ground, fill: peeled.fill, icons: Curtain.erase(peeled.image, rect: handleGlobal)!, view: liveView, area: area, handleLocal: handleLocal)!
            check("纯色底：合成图和眼前一致，走第一条路（不改用整屏截图）", !picked.usesView)
            check("纯色不透明底（底部留 2px 透明）：isOpaque 为 true，免重复拍桌面", Curtain.isOpaque(peeled.fill))
        }

        // 2. 半透明纯色底：走第一条路，且 isOpaque == false（仍需跟桌面阴影同步）
        do {
            let rawCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            rawCtx.setFillColor(CGColor(colorSpace: srgb, components: [0.85, 0.85, 0.85, 0.55])!)
            rawCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            rawCtx.draw(fg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let raw = rawCtx.makeImage()!
            let peeled = Backdrop.peel(raw)
            let viewCtx = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            viewCtx.draw(ground, in: CGRect(x: 0, y: 0, width: w, height: h + 40))
            viewCtx.draw(raw, in: CGRect(x: 0, y: 40, width: w, height: h))
            let picked = Curtain.pick(ground: ground, fill: peeled.fill, icons: Curtain.erase(peeled.image, rect: handleGlobal)!, view: viewCtx.makeImage()!, area: area, handleLocal: handleLocal)!
            check("半透明纯色底：走第一条路且 isOpaque 为 false", !picked.usesView && !Curtain.isOpaque(peeled.fill))
        }

        // 3. 毛玻璃底（view 沿横向缓慢变化，和单一 fill 叠出来的图不同）：走第二条路，且折栏那一格用左边一列无缝盖掉
        do {
            let uniformFill = makeSolid(0.8, 0.8, 0.8, 0.55, width: 1, height: h)
            // 造一张毛玻璃底的整屏 view：沿横向从 0.55 缓慢过渡到 0.85，再叠上包含折栏图标在内的图标
            let frostedBg = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            for x in 0..<w {
                let t = 0.55 + 0.30 * CGFloat(x) / CGFloat(w)
                frostedBg.setFillColor(CGColor(colorSpace: srgb, components: [t, t * 0.96, t * 0.92, 1])!)
                frostedBg.fill(CGRect(x: x, y: 0, width: 1, height: h + 40))
            }
            let pureFrosted = frostedBg.makeImage()!
            let viewCtx = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            viewCtx.draw(pureFrosted, in: CGRect(x: 0, y: 0, width: w, height: h + 40))
            viewCtx.draw(fg, in: CGRect(x: 0, y: 40, width: w, height: h))
            let frostedView = viewCtx.makeImage()!

            let picked = Curtain.pick(ground: ground, fill: uniformFill, icons: erased, view: frostedView, area: area, handleLocal: handleLocal)!
            // 核对折栏那一格：应该已经盖成毛玻璃底色，看不出原来的折栏图标，也和纯毛玻璃底几乎一致
            let cellOut = picked.image.cropping(to: handleLocal)!
            let cellRef = pureFrosted.cropping(to: area)!.cropping(to: handleLocal)!
            let diff = zip(bytes(cellOut), bytes(cellRef)).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
            // 38pt 宽在 1512pt 上渐变约 0.30 * 38 / 1512 * 255 ≈ 2 个灰阶，完全看不出来；绝不会残留黑色图标（差 > 150）
            check("毛玻璃底：检出色差走第二条路（usesView == true）", picked.usesView)
            check("毛玻璃底：折栏那一格用左边一列拉开盖掉，无残留图标且几乎无色差（最大差 \(diff)）", diff <= 4)
        }

        // 4. 透明底（fill == nil）：直接走第一条路，不看 view
        do {
            let dummyView = makeSolid(1, 0, 0, 1, height: h + 40) // 就算传入完全不同的 view 也不应走第二条路
            let picked = Curtain.pick(ground: ground, fill: nil, icons: erased, view: dummyView, area: area, handleLocal: handleLocal)!
            check("透明底（fill == nil）：直接走第一条路，不触发整屏核对", !picked.usesView && !Curtain.isOpaque(nil))
        }
    }
}
