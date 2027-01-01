// 去掉菜单栏截图里的纯色或半透明底色，还原透明底的图标，并记下每行底色给幕布拼回去。
import CoreGraphics

enum Backdrop {
    struct Result: @unchecked Sendable {
        /// 透明底的图标图；原图本来就没有底色，或底色不是纯色时，原样返回
        let image: CGImage
        /// 1 像素宽、和原图一样高的底色条；没有底色或底色不均匀时是 nil
        let fill: CGImage?
        /// 某一行找不到占三成以上的主色：说明底不是纯色，不强行去底
        let isNonUniform: Bool
    }

    /// 透明底快速直判：先抽查代表性的 5 行，全为透明再纯字节扫完其余行，免去整图绘制与建表。
    private static func isClearlyTransparent(_ image: CGImage, w: Int, h: Int) -> Bool {
        guard image.bitsPerComponent == 8, image.bitsPerPixel == 32 else { return false }
        let order = image.byteOrderInfo
        guard order == .orderDefault || order == .order32Big || order == .order32Little else { return false }
        let little = order == .order32Little
        let alphaOff: Int
        switch image.alphaInfo {
        case .premultipliedLast, .last: alphaOff = little ? 0 : 3
        case .premultipliedFirst, .first: alphaOff = little ? 3 : 0
        default: return false
        }
        guard let cfData = image.dataProvider?.data, let ptr = CFDataGetBytePtr(cfData) else { return false }
        let bpr = image.bytesPerRow
        guard CFDataGetLength(cfData) >= bpr * h else { return false }
        let step = max(1, w / 256)
        func rowIsClear(_ y: Int) -> Bool {
            let base = y * bpr + alphaOff
            var clear = 0, samples = 0
            for x in stride(from: 0, to: w, by: step) {
                if ptr[base + x * 4] <= 40 { clear += 1 }
                samples += 1
            }
            // 一半以上像素透明：该行众数必为透明，绝不可能有纯色/半透明底色
            return clear * 2 > samples
        }
        let probe = h <= 5 ? Array(0..<h) : [0, h / 4, h / 2, h * 3 / 4, h - 1]
        for y in probe where !rowIsClear(y) { return false }
        for y in 0..<h where !rowIsClear(y) { return false }
        return true
    }

    /// 按行找出现最多的像素当底色，再用最小 alpha 把底色剥掉。纯函数，适合放后台线程算。
    static func peel(_ image: CGImage) -> Result {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return Result(image: image, fill: nil, isNonUniform: false) }
        // 27.3 普通桌面本来就是透明底：先直接读原图 alpha 快速返回，不拷整张位图
        if isClearlyTransparent(image, w: w, h: h) { return Result(image: image, fill: nil, isNonUniform: false) }
        let space = (image.colorSpace?.model == .rgb ? image.colorSpace : nil) ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info) else {
            return Result(image: image, fill: nil, isNonUniform: false)
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        let step = max(1, w / 512)
        var bgs = [(r: UInt8, g: UInt8, b: UInt8, a: UInt8)](repeating: (0, 0, 0, 0), count: h)
        var hasFill = false
        let nonUniform = px.withUnsafeBufferPointer { buf -> Bool in
            for y in 0..<h {
                let row = y * w * 4
                // 先用 Boyer-Moore 零分配找绝对多数（纯色/半透明底每行几乎全同色），省掉 66 次建字典
                var cand: UInt32 = 0, votes = 0, samples = 0
                for x in stride(from: 0, to: w, by: step) {
                    let i = row + x * 4
                    let key = (UInt32(buf[i]) << 24) | (UInt32(buf[i + 1]) << 16) | (UInt32(buf[i + 2]) << 8) | UInt32(buf[i + 3])
                    if votes == 0 { cand = key; votes = 1 } else if key == cand { votes += 1 } else { votes -= 1 }
                    samples += 1
                }
                var bestKey = cand, bestN = 0
                for x in stride(from: 0, to: w, by: step) {
                    let i = row + x * 4
                    let key = (UInt32(buf[i]) << 24) | (UInt32(buf[i + 1]) << 16) | (UInt32(buf[i + 2]) << 8) | UInt32(buf[i + 3])
                    if key == cand { bestN += 1 }
                }
                if bestN * 10 < samples * 3 {
                    var counts: [UInt32: Int] = [:]
                    bestN = 0
                    for x in stride(from: 0, to: w, by: step) {
                        let i = row + x * 4
                        let key = (UInt32(buf[i]) << 24) | (UInt32(buf[i + 1]) << 16) | (UInt32(buf[i + 2]) << 8) | UInt32(buf[i + 3])
                        let n = (counts[key] ?? 0) + 1; counts[key] = n
                        if n > bestN { bestN = n; bestKey = key }
                    }
                }
                let bg = (r: UInt8(bestKey >> 24), g: UInt8((bestKey >> 16) & 255), b: UInt8((bestKey >> 8) & 255), a: UInt8(bestKey & 255))
                // 允许 ±1 抖动：精确众数不够三成时，看看紧挨着主色的像素加起来够不够三成
                if bestN * 10 < samples * 3 {
                    var close = 0
                    for x in stride(from: 0, to: w, by: step) {
                        let i = row + x * 4
                        if abs(Int(buf[i]) - Int(bg.r)) <= 1, abs(Int(buf[i + 1]) - Int(bg.g)) <= 1, abs(Int(buf[i + 2]) - Int(bg.b)) <= 1, abs(Int(buf[i + 3]) - Int(bg.a)) <= 1 {
                            close += 1
                        }
                    }
                    if close * 10 < samples * 3 { return true }
                }
                bgs[y] = bg
                if bg.a > 40 { hasFill = true }
            }
            return false
        }
        if nonUniform { return Result(image: image, fill: nil, isNonUniform: true) }
        // 本来就是透明底（比如 27.3 普通桌面）：原样返回，不改一个像素
        guard hasFill else { return Result(image: image, fill: nil, isNonUniform: false) }

        var fillPx = [UInt8](repeating: 0, count: h * 4)
        px.withUnsafeMutableBufferPointer { buf in
            for y in 0..<h {
                let bg = bgs[y]
                if bg.a <= 40 { continue }
                let fi = y * 4
                fillPx[fi] = bg.r; fillPx[fi + 1] = bg.g; fillPx[fi + 2] = bg.b; fillPx[fi + 3] = bg.a
                let br = Int(bg.r), bgi = Int(bg.g), bb = Int(bg.b), ba = Int(bg.a)
                let fR = Double(br) / 255, fG = Double(bgi) / 255, fB = Double(bb) / 255, fA = Double(ba) / 255
                let row = y * w * 4
                for x in 0..<w {
                    let i = row + x * 4
                    let r = Int(buf[i]), g = Int(buf[i + 1]), b = Int(buf[i + 2]), a = Int(buf[i + 3])
                    // 和底色最多差 1：清成全透明，叠回底色后误差不超过 1
                    if abs(r - br) <= 1, abs(g - bgi) <= 1, abs(b - bb) <= 1, abs(a - ba) <= 1 {
                        buf[i] = 0; buf[i + 1] = 0; buf[i + 2] = 0; buf[i + 3] = 0; continue
                    }
                    let pR = Double(r) / 255, pG = Double(g) / 255, pB = Double(b) / 255, pA = Double(a) / 255
                    // 底色半透明时 a = (Pa - f) / (1 - f) 是精确解；再取使 0 <= 图标色 <= a 成立的最小 alpha（不透明时即 color to alpha）
                    var fa = ba < 255 ? max(0, (pA - fA) / (1 - fA)) : 0
                    if pR > fR { fa = max(fa, fR < 1 ? (pR - fR) / (1 - fR) : 1) } else if pR < fR { fa = max(fa, fR > 0 ? (fR - pR) / fR : 0) }
                    if pG > fG { fa = max(fa, fG < 1 ? (pG - fG) / (1 - fG) : 1) } else if pG < fG { fa = max(fa, fG > 0 ? (fG - pG) / fG : 0) }
                    if pB > fB { fa = max(fa, fB < 1 ? (pB - fB) / (1 - fB) : 1) } else if pB < fB { fa = max(fa, fB > 0 ? (fB - pB) / fB : 0) }
                    fa = min(1, max(0, fa))
                    let keep = 1 - fa
                    let cR = min(fa, max(0, pR - fR * keep))
                    let cG = min(fa, max(0, pG - fG * keep))
                    let cB = min(fa, max(0, pB - fB * keep))
                    buf[i] = UInt8((cR * 255).rounded())
                    buf[i + 1] = UInt8((cG * 255).rounded())
                    buf[i + 2] = UInt8((cB * 255).rounded())
                    buf[i + 3] = UInt8((fa * 255).rounded())
                }
            }
        }
        guard let peeled = ctx.makeImage(),
              let fillCtx = CGContext(data: &fillPx, width: 1, height: h, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: info),
              let fill = fillCtx.makeImage() else {
            return Result(image: image, fill: nil, isNonUniform: false)
        }
        return Result(image: peeled, fill: fill, isNonUniform: false)
    }
}
