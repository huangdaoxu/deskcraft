// 图标在菜单栏上真实的样子，由后台拍下来（Stage.swift），下方那一条和排列页都用它。
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// 上次见到的存在本机，下次一打开就有。比像素、拷小图和写盘都在后台做，不堵主线程。
@MainActor final class LookBook: ObservableObject {
    static let shared = LookBook()
    @Published private(set) var looks: [String: NSImage] = [:]
    /// 最近 5 次打开里见过的最大宽度（点）。图标改窄了，再开几次就会自己缩回来
    @Published private(set) var widths: [String: Double] = [:]
    /// 菜单栏上的字是深色还是浅色，由桌面背景决定。底色要跟着配，不然看不清。两种各存一套，换桌面时不用重拍
    @Published private(set) var darkInk = UserDefaults.standard.object(forKey: "darkInk") as? Bool ?? true
    /// 放出来也没多出东西的：在运行，但现在没有菜单栏图标。记下是什么时候看的
    @Published private(set) var blank: [String: Date] = [:]
    /// 这种颜色的字还没拍过，先拿另一种反过色顶着的
    private(set) var borrowed: Set<String> = []
    /// 每个样子的缩略图，用来在菜单栏的截图里认出它
    private(set) var faces: [String: Runs.Run] = [:]
    /// 上一次存下来的独立小图，用来在后台比新旧是不是几乎一样
    private var raw: [String: CGImage] = [:]
    /// 最近 5 次打开各自见过的最大宽度
    private var history: [String: [Double]] = [:]
    private var sessionMax: [String: Double] = [:]
    private var inSession = false
    /// 每个图标的后台更新序号，旧任务回来时不能盖掉新任务
    private var seq: [String: Int] = [:]
    /// 上次去看它是什么时候。未读数这类会变，隔一阵就重看
    private var seen: [String: Double] = [:]
    private var home: URL?
    private let io = DispatchQueue(label: "bardrawer.lookbook", qos: .utility)
    private var folder: URL? { folder(dark: darkInk) }
    private func folder(dark: Bool) -> URL? { home?.appendingPathComponent(dark ? "looks/dark" : "looks/light") }
    private var blankFile: URL? { home?.appendingPathComponent("looks/none.json") }
    private var widthsFile: URL? { home?.appendingPathComponent("looks/widths.json") }

    private struct BlankStore: Codable { var v = 2; var items: [String: Date] }

    func load(_ home: URL) {
        self.home = home
        inSession = false
        sessionMax = [:]
        history = [:]
        widths = [:]
        blank = [:]
        // 0.1.0 以前的格式不认：那时菜单栏有底色就看不懂画面，会把好好的图标记成没有图标
        if let blankFile,
           let data = try? Data(contentsOf: blankFile),
           let saved = try? JSONDecoder().decode(BlankStore.self, from: data),
           saved.v == 2 {
            blank = saved.items
        }
        if let widthsFile,
           let data = try? Data(contentsOf: widthsFile),
           let saved = try? JSONDecoder().decode([String: [Double]].self, from: data) {
            history = saved
            widths = saved.compactMapValues { $0.max() }
        }
        reload()
    }

    private func reload() {
        var found: [String: NSImage] = [:]
        var dirty = false
        faces = [:]
        raw = [:]
        seen = [:]
        seq = [:]
        for (id, image, picture) in Self.pictures(in: folder) {
            found[id] = image
            raw[id] = picture
            faces[id] = Runs(picture, scale: CGFloat(picture.width) / image.size.width).whole
            let w = Double(image.size.width)
            if history[id] == nil {
                history[id] = [w]
                widths[id] = w
                dirty = true
            }
        }
        borrowed = []
        for (id, image, picture) in Self.pictures(in: folder(dark: !darkInk)) where found[id] == nil {
            guard let flipped = Self.flipped(picture) else { continue }
            found[id] = NSImage(cgImage: flipped, size: image.size)
            borrowed.insert(id)
        }
        looks = found
        if dirty { saveWidths() }
    }
    private static func pictures(in folder: URL?) -> [(id: String, image: NSImage, picture: CGImage)] {
        let files = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        return files.filter { $0.pathExtension == "png" }.compactMap { file in
            guard let image = NSImage(contentsOf: file), image.size.width > 0,
                  let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            return (file.deletingPathExtension().lastPathComponent, image, picture)
        }
    }
    /// 黑白的笔画黑变白、白变黑，彩色的不动。菜单栏从浅变深时，系统对图标做的就是这个，所以和真拍的几乎一样。
    /// 自带底板的彩色图标系统是不碰的（白底上一只黑猫、黑框里几根彩色的柱子），照着反就成了底片，所以整块不动
    nonisolated static func flipped(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        /// 一列里有没有东西
        func isInked(_ x: Int) -> Bool { (0..<h).contains { p[($0 * w + x) * 4 + 3] > 40 } }
        var x = 0
        while x < w {
            guard isInked(x) else { x += 1; continue }
            let from = x
            while x < w, isInked(x) { x += 1 } // 一块一块地看，空一列就是另一块
            if isPlate(p, w, h, from..<x) { continue }
            for y in 0..<h { for i in stride(from: (y * w + from) * 4, to: (y * w + x) * 4, by: 4) {
                let a = p[i + 3], high = max(p[i], p[i + 1], p[i + 2]), low = min(p[i], p[i + 1], p[i + 2])
                guard a > 0, high <= a, Int(high - low) * 10 <= Int(a) else { continue }
                for k in 0..<3 { p[i + k] = a - p[i + k] }
            } }
        }
        return ctx.makeImage()
    }

    /// 是不是自带底板的一整块：占满自己外框的四分之三以上，里面又有彩色，或者有和底板相反的颜色
    nonisolated private static func isPlate(_ p: UnsafePointer<UInt8>, _ w: Int, _ h: Int, _ xs: Range<Int>) -> Bool {
        var top = h, bottom = -1, solid = 0, colour = 0, light = 0, dark = 0
        for y in 0..<h { for x in xs {
            let i = (y * w + x) * 4, a = Int(p[i + 3])
            guard a > 128 else { continue }
            (top, bottom, solid) = (min(top, y), max(bottom, y), solid + 1)
            let high = Int(max(p[i], p[i + 1], p[i + 2])), low = Int(min(p[i], p[i + 1], p[i + 2]))
            if (high - low) * 4 > a { colour += 1 } else if low * 4 > a * 3 { light += 1 } else if high * 4 < a { dark += 1 }
        } }
        guard bottom - top >= 8, xs.count >= 8, solid * 4 > (bottom - top + 1) * xs.count * 3 else { return false }
        return colour * 33 > solid || min(light, dark) * 10 > solid
    }

    /// 那一条打开了，开始记这次每个图标见过的最大宽度
    func beginSession() {
        inSession = true
        sessionMax = [:]
    }

    /// 那一条关掉了，把这次见过的最大宽度记进最近 5 次
    func endSession() {
        guard inSession else { return }
        inSession = false
        let snap = sessionMax
        sessionMax = [:]
        guard !snap.isEmpty else { return }
        for (id, maxW) in snap {
            let next = Array(((history[id] ?? []) + [maxW]).suffix(5))
            history[id] = next
            if let m = next.max(), abs((widths[id] ?? 0) - m) > 0.1 {
                widths[id] = m
            }
        }
        saveWidths()
    }

    /// 记住的宽度（最近 5 次打开里的最大宽度）；没记过的用当前样子
    func width(of id: String) -> Double? {
        if let w = widths[id], w > 0 { return w }
        let current = Double(looks[id]?.size.width ?? 0)
        return current > 0 ? current : nil
    }

    /// 该给它留多宽。很宽的多半是数字，会变长；只见过几次时还不知道它最宽到多少，先多留一点，免得那一条开着时忽然变宽
    func room(for id: String) -> Double? {
        width(of: id).map { $0 > 60 && (history[id]?.count ?? 0) < 5 ? $0 + 12 : $0 }
    }

    /// 还没拍到过的，先照它自己报的宽度留位置，第一次打开时那一条才不会忽然变宽。拍到以后以拍到的为准
    func expect(_ id: String, width: Double) {
        if self.width(of: id) == nil { widths[id] = width }
    }

    /// save：存到本机。实时画面每秒刷新，不存；新旧几乎一样时不换图、不写盘。
    func set(_ id: String, _ picture: CGImage, scale: CGFloat, save: Bool) {
        let size = NSSize(width: CGFloat(picture.width) / scale, height: CGFloat(picture.height) / scale)
        recordWidth(id, Double(size.width))
        if save {
            seen[id] = awakeTime()
            if blank.removeValue(forKey: id) != nil { saveBlank() }
        }
        let token = (seq[id] ?? 0) + 1
        seq[id] = token
        borrowed.remove(id)
        let first = looks[id] == nil
        if first { looks[id] = NSImage(cgImage: picture, size: size) }
        let oldRaw = first ? nil : raw[id]
        let oldFace = first ? nil : faces[id]
        let outFolder = save ? folder : nil
        let dark = darkInk
        io.async { [weak self] in
            let newFace = save ? Runs(picture, scale: scale).whole : nil
            // 实时画面更新过、但从没正式存过的，就算样子没变也要存
            let isKept = !save || oldFace != nil
            if !first, isKept, Self.looksSame(oldRaw, picture, oldFace: oldFace, newFace: newFace) { return }
            // 裁出来的图背后还拽着整条菜单栏大图，拷成独立小图放掉内存
            let tight = Self.tightCopy(picture) ?? picture
            if let outFolder {
                Self.writePNG(tight, scale: scale, to: outFolder.appendingPathComponent(id + ".png"))
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.seq[id] == token, self.darkInk == dark else { return }
                    self.looks[id] = NSImage(cgImage: tight, size: size)
                    self.raw[id] = tight
                    if let newFace { self.faces[id] = newFace }
                }
            }
        }
    }

    private func recordWidth(_ id: String, _ width: Double) {
        if inSession {
            if width > (sessionMax[id] ?? 0) { sessionMax[id] = width }
            let cap = max(history[id]?.max() ?? 0, sessionMax[id] ?? width)
            if cap > (widths[id] ?? 0) + 0.5 { widths[id] = cap }
            return
        }
        guard var list = history[id], !list.isEmpty else {
            history[id] = [width]
            widths[id] = width
            saveWidths()
            return
        }
        if width > (widths[id] ?? 0) + 0.5 {
            list[list.count - 1] = max(list[list.count - 1], width)
            history[id] = list
            widths[id] = width
            saveWidths()
        }
    }

    /// 去看了，没看到图标。以前见过的，照旧用以前的样子；sure：它自己也说没有图标，旧的就不要了。
    func missing(_ id: String, sure: Bool = false) {
        seen[id] = awakeTime()
        if sure, looks.removeValue(forKey: id) != nil {
            faces[id] = nil
            raw[id] = nil
            seq[id] = (seq[id] ?? 0) + 1
            borrowed.remove(id)
            let files = [true, false].compactMap { folder(dark: $0)?.appendingPathComponent(id + ".png") }
            io.async { for file in files { try? FileManager.default.removeItem(at: file) } }
        }
        if looks[id] == nil {
            blank[id] = Date()
            saveBlank()
        }
    }

    /// 证实它其实有图标（比如读出了图标位置）：从空白名单里挪掉。
    func unblank(_ ids: [String]) {
        var changed = false
        for id in ids where blank.removeValue(forKey: id) != nil {
            seen.removeValue(forKey: id)
            changed = true
        }
        if changed { saveBlank() }
    }

    private func saveBlank() { write(BlankStore(items: blank), to: blankFile) }
    private func saveWidths() { write(history, to: widthsFile) }

    private func write(_ value: some Encodable & Sendable, to url: URL?) {
        guard let url else { return }
        io.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(value).write(to: url, options: .atomic)
        }
    }

    /// 该重看了：有图标的 20 秒，没图标的 10 分钟
    func isOld(_ id: String) -> Bool {
        blank[id].map { Date().timeIntervalSince($0) > 600 } ?? (awakeTime() - (seen[id] ?? -.infinity) > 20)
    }

    /// 桌面背景换了，字的颜色也变了：换另一套
    func ink(dark: Bool) {
        guard dark != darkInk else { return }
        UserDefaults.standard.set(dark, forKey: "darkInk")
        darkInk = dark
        reload()
    }

    /// 拷成只占自己这点大小的小图，放掉背后整条菜单栏的大图。
    nonisolated static func tightCopy(_ image: CGImage) -> CGImage? {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0,
              let ctx = CGContext(
                  data: nil,
                  width: w,
                  height: h,
                  bitsPerComponent: 8,
                  bytesPerRow: w * 4,
                  space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// 后台看新旧两张是不是几乎一模一样：防静态图标白白闪一下，也不漏掉宽图标里单个数字的变化。
    nonisolated private static func looksSame(_ old: CGImage?, _ now: CGImage, oldFace: Runs.Run?, newFace: Runs.Run?) -> Bool {
        guard let old, abs(old.width - now.width) <= 1, abs(old.height - now.height) <= 1 else { return false }
        if let oldFace, let newFace,
           abs(oldFace.width - newFace.width) > 0.6 || oldFace.difference(newFace) >= 0.03 {
            return false
        }
        let w = min(old.width, now.width)
        let h = min(old.height, now.height)
        guard w > 0, h > 0 else { return true }
        func rgba(_ img: CGImage) -> [UInt8]? {
            var buf = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(
                data: &buf,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return buf
        }
        guard let a = rgba(old), let b = rgba(now) else { return false }
        var diffPx = 0
        for i in stride(from: 0, to: a.count, by: 4) {
            let d = max(
                abs(Int(a[i]) - Int(b[i])),
                abs(Int(a[i + 1]) - Int(b[i + 1])),
                abs(Int(a[i + 2]) - Int(b[i + 2])),
                abs(Int(a[i + 3]) - Int(b[i + 3]))
            )
            if d > 24 {
                diffPx += 1
                if diffPx >= 12 { return false }
            }
        }
        return true
    }

    /// 压成 PNG 存盘，带上倍率，下次读回来尺寸不变。
    nonisolated private static func writePNG(_ image: CGImage, scale: CGFloat, to url: URL) {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return }
        let dpi = 72.0 * Double(scale)
        let props = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary
        CGImageDestinationAddImage(dest, image, props)
        guard CGImageDestinationFinalize(dest) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (data as Data).write(to: url, options: .atomic)
    }
}
