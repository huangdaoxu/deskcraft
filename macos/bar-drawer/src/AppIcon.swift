// 折栏的标志「叠栏」：上面白色的一条是菜单栏，下面半透明的一条是折栏。
// App 图标、欢迎页和设置页里的标志都用它画。build.sh 也单独编译这个文件来生成 AppIcon.icns，所以这里不能用别的文件里的东西。
import SwiftUI

enum AppIcon {
    /// 晴空蓝，从上到下
    private static let sky = (top: (0x6C, 0xC4, 0xFF), bottom: (0x1F, 0x6B, 0xF2))
    /// 按 macOS 的规矩：1024 的画布，四边留白 100，圆角 186，用连续曲线
    static let canvas = 1024.0, tile = CGRect(x: 100, y: 100, width: 824, height: 824)

    private static func color(_ c: (Int, Int, Int), _ alpha: Double = 1) -> CGColor { CGColor(srgbRed: Double(c.0) / 255, green: Double(c.1) / 255, blue: Double(c.2) / 255, alpha: alpha) }
    private static func white(_ alpha: Double) -> CGColor { color((255, 255, 255), alpha) }
    private static func gradient(_ stops: [(Double, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!
    }

    /// 在 1024 的画布上画，y 向下。pixels：画布缩放成多少像素，投影要照着它算。hasShadow：App 图标带投影，窗口里的标志不带
    static func draw(in c: CGContext, pixels: Double, hasShadow: Bool) {
        let unit = pixels / canvas, shape = RoundedRectangle(cornerRadius: 186, style: .continuous).path(in: tile).cgPath
        /// 从上到下的渐变，填在一个形状里
        func fill(_ path: CGPath, _ stops: [(Double, CGColor)]) {
            let box = path.boundingBoxOfPath
            c.saveGState(); c.addPath(path); c.clip()
            c.drawLinearGradient(gradient(stops), start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
            c.restoreGState()
        }
        /// 上亮下暗的一圈细边，像玻璃的反光
        func rim(_ path: CGPath, _ width: Double) {
            let box = path.boundingBoxOfPath
            c.saveGState(); c.addPath(path); c.setLineWidth(width); c.replacePathWithStrokedPath(); c.clip()
            c.drawLinearGradient(gradient([(0, white(0.75)), (0.35, white(0.1)), (1, white(0.22))]), start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        /// 投影的大小不跟着画布缩放，要自己乘
        func shadow(_ path: CGPath, down: Double, blur: Double, _ tint: CGColor, _ base: CGColor) {
            c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -down * unit), blur: blur * unit, color: tint)
            c.addPath(path); c.setFillColor(base); c.fillPath(); c.restoreGState()
        }
        func bar(_ y: Double) -> CGPath { CGPath(roundedRect: CGRect(x: 240, y: y, width: 544, height: 176), cornerWidth: 88, cornerHeight: 88, transform: nil) }

        if hasShadow { shadow(shape, down: 10, blur: 24, CGColor(gray: 0, alpha: 0.28), color(sky.bottom)) }
        fill(shape, [(0, color(sky.top)), (1, color(sky.bottom))])
        // 顶上打下来的一片光
        c.saveGState(); c.addPath(shape); c.clip()
        let light = CGPoint(x: tile.midX, y: tile.minY)
        c.drawRadialGradient(gradient([(0, white(0.38)), (0.6, white(0)), (1, white(0))]), startCenter: light, startRadius: 0, endCenter: light, endRadius: tile.width * 0.9, options: [])
        c.restoreGState()
        // 下面半透明的一条，再是上面白色的一条
        fill(bar(528), [(0, white(0.62)), (1, white(0.3))]); rim(bar(528), 4)
        shadow(bar(320), down: 18, blur: 40, color(sky.bottom, 0.55), white(1))
        fill(bar(320), [(0, white(1)), (1, color((0xE9, 0xF1, 0xFF)))])
        rim(shape, 5)
    }

    /// 只有圆角方块、不留白、不带投影的，放在窗口里用
    static func badge(_ size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let zoom = size / tile.width
            c.scaleBy(x: zoom, y: zoom); c.translateBy(x: -tile.minX, y: -tile.minY)
            draw(in: c, pixels: canvas * zoom * Double(abs(c.userSpaceToDeviceSpaceTransform.a)) / zoom, hasShadow: false)
            return true
        }
    }

    /// 打包时用：把各种大小的 PNG 写进 iconset。只放 128 起的：再小的图，macOS 27 认不出是标准的圆角方块，会在外面套一圈灰底。小尺寸由系统拿大图缩
    static func writeIconset(to folder: URL) throws {
        for (name, px) in [("128x128", 128), ("128x128@2x", 256), ("256x256@2x", 512)] {
            guard let image = picture(px), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: folder.appendingPathComponent("icon_\(name).png"))
        }
    }
    /// 直接画成 8 位的话，系统会在渐变里掺细小的杂点，PNG 大一倍多。所以用浮点画，自己取整
    private static func picture(_ px: Int) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 32, bytesPerRow: px * 16, space: space, bitmapInfo: info), let data = c.data else { return nil }
        // 翻成 y 向下，再缩到要的大小
        c.translateBy(x: 0, y: CGFloat(px)); c.scaleBy(x: CGFloat(px) / canvas, y: -CGFloat(px) / canvas)
        draw(in: c, pixels: Double(px), hasShadow: true)
        let from = data.assumingMemoryBound(to: Float.self)
        var to = [UInt8](repeating: 0, count: px * px * 4)
        func whole(_ v: Float) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded()) }
        for i in stride(from: 0, to: to.count, by: 4) where from[i + 3] > 0 { // 颜色原来乘过透明度，除回去
            for k in 0..<3 { to[i + k] = whole(from[i + k] / from[i + 3]) }
            to[i + 3] = whole(from[i + 3])
        }
        return CGDataProvider(data: Data(to) as CFData).flatMap {
            CGImage(width: px, height: px, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: px * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}
