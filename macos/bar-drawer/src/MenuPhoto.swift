// 系统菜单里每一项前面的小图标，「辅助功能」读不到，只能从真菜单的照片里抠。
import AppKit

struct MenuPhoto: Sendable {
    /// 抠出来的原始图和模板标记，适合在后台线程算好再交给主线程包成 NSImage。
    struct Cut: @unchecked Sendable {
        let image: CGImage
        let size: NSSize
        let isTemplate: Bool
    }

    private let pixels: [UInt8], wide: Int, high: Int
    private let scale: CGFloat, corner: CGPoint

    /// corner：照片左上角在屏幕上的位置
    init(_ image: CGImage, corner: CGPoint, scale: CGFloat) {
        wide = image.width; high = image.height; self.scale = scale; self.corner = corner
        var data = [UInt8](repeating: 0, count: wide * high * 4)
        CGContext(data: &data, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
        pixels = data
    }
    private func color(_ x: Int, _ y: Int) -> SIMD3<Float> {
        guard x >= 0, y >= 0, x < wide, y < high else { return .zero }
        let p = (y * wide + x) * 4
        return SIMD3(Float(pixels[p]), Float(pixels[p + 1]), Float(pixels[p + 2]))
    }

    /// 这一行前面的小图标，没有就是 nil。可在后台线程安全调用。
    /// 系统的排法：离菜单左边 16 点放图标，有打勾的再让出 14 点；标题接在后面，隔 6 点。标题多宽算得出来，所以倒着就能算出图标多宽。
    func cut(_ title: String, in row: CGRect, marks: Bool, tail: Bool) -> Cut? {
        func px(_ v: CGFloat) -> Int { Int((v * scale).rounded()) }
        let left = px(row.minX - corner.x + 10), right = px(row.maxX - corner.x - 10), top = px(row.minY - corner.y), bottom = px(row.maxY - corner.y)
        guard left >= 0, top >= 0, right <= wide, bottom <= high, right > left, bottom > top else { return nil }
        // 菜单底色是匀的，行首十来点的地方一定是空的
        let paper = color(left, (top + bottom) / 2)
        func ink(_ x: Int, _ y: Int) -> SIMD3<Float> { color(x, y) - paper }
        func isInk(_ v: SIMD3<Float>) -> Bool { max(abs(v.x), abs(v.y), abs(v.z)) > 14 }
        let filled = (left..<right).map { x in (top..<bottom).contains { isInk(ink(x, $0)) } }
        func has(_ x: Int) -> Bool { filled.indices.contains(x - left) && filled[x - left] }
        var runs: [(from: Int, to: Int)] = []
        for x in left..<right where has(x) {
            if let last = runs.last, x - last.to < px(10) { runs[runs.count - 1].to = x + 1 } else { runs.append((x, x + 1)) }
        }
        if tail { _ = runs.popLast() }
        guard let end = runs.last?.to else { return nil }
        guard let font = CTFontCreateUIFontForLanguage(.menuItem, 0, nil) else { return nil }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds), guess = Int((CGFloat(end) - glyphs.width * scale).rounded())
        // 标题的第一笔应该就在那附近；不在，说明这一行不是普通的字，不猜。两头各量一次取平均，字边缘发虚的误差正好抵消
        guard let first = ((guess - px(3))...(guess + px(3))).filter({ has($0) && !has($0 - 1) }).min(by: { abs($0 - guess) < abs($1 - guess) }) else { return nil }
        let start = px(row.minX - corner.x + (marks ? 30 : 16)), titleAt = (CGFloat(first + end) - (glyphs.minX + glyphs.maxX) * scale) / 2
        let width = Int(((titleAt - CGFloat(start)) / scale - 6).rounded())
        guard width >= 6, width <= 64 else { return nil }

        // 字的颜色：标题里离底色最远的
        var text = SIMD3<Float>.zero, far: Float = 0
        for y in top..<bottom { for x in max(Int(titleAt), left)..<end { let v = ink(x, y), d = (v * v).sum(); if d > far { far = d; text = v } } }
        guard far > 0 else { return nil }
        let w = px(CGFloat(width)), h = px(max(18, row.height - 6)), y0 = (top + bottom - h) / 2
        var cells: [SIMD3<Float>] = [], isPlain = true
        for y in 0..<h { for x in 0..<w {
            let v = ink(start + x, y0 + y); cells.append(v)
            // 和字一个颜色，深浅不同而已，就是跟着系统变色的那种
            let off = v - text * ((v * text).sum() / far)
            if max(abs(off.x), abs(off.y), abs(off.z)) > 20 { isPlain = false }
        } }
        guard cells.contains(where: isInk) else { return nil }
        var data = [UInt8](repeating: 0, count: w * h * 4)
        for (i, v) in cells.enumerated() {
            let alpha = isPlain ? (v * text).sum() / far : max(abs(v.x), abs(v.y), abs(v.z)) / 60, a = min(max(alpha, 0), 1)
            guard a > 0.03 else { continue }
            let c = isPlain ? .zero : (paper * a + v).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255 * a))
            data[i * 4] = UInt8(c.x); data[i * 4 + 1] = UInt8(c.y); data[i * 4 + 2] = UInt8(c.z); data[i * 4 + 3] = UInt8(a * 255)
        }
        guard let image = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() else { return nil }
        return Cut(image: image, size: NSSize(width: CGFloat(w) / scale, height: CGFloat(h) / scale), isTemplate: isPlain)
    }

    /// 一次性在后台把整份菜单的小图标全抠出来。
    func cutAll(_ entries: [MenuEntry]) -> [String: Cut] {
        let marks = entries.contains { !$0.mark.isEmpty }
        var found: [String: Cut] = [:]
        for e in entries where !e.isSeparator && e.frame.height > 0 {
            if let c = cut(e.title, in: e.frame, marks: marks, tail: !e.key.isEmpty || e.hasSubmenu) { found[e.title] = c }
        }
        return found
    }

    /// 包成 NSImage（单测和主线程直接用）。
    func picture(_ title: String, in row: CGRect, marks: Bool, tail: Bool) -> NSImage? {
        guard let c = cut(title, in: row, marks: marks, tail: tail) else { return nil }
        let picture = NSImage(cgImage: c.image, size: c.size)
        picture.isTemplate = c.isTemplate
        return picture
    }
}
