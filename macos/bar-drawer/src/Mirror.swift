// 排列页照着画的样子：菜单栏现在什么样，「留在菜单栏」那一栏就什么样。
// 只在排列页开着时工作，每秒看一眼菜单栏；没见过的图标，到后台单独拍一次。
import AppKit

/// 排列页要的真实样子。没有「录屏」权限时没有它，退回 App 图标加名字。
struct BarLook {
    /// 菜单栏上的一格。app 是 nil 的收不了：系统图标、时钟和折栏自己
    struct Cell: Equatable { let app: String?; let image: NSImage }
    /// 从左到右
    var cells: [Cell] = []
    var faces: [String: NSImage] = [:]
    /// 在运行，但菜单栏上没有图标
    var blank: Set<String> = []
    /// 该在菜单栏上，却放不下、被系统藏起来的
    var crowded: Set<String> = []
    /// 菜单栏的底色，从左到右
    var ground: [NSColor]?
    var darkInk = true
    /// 还要拍几个
    var left = 0
}

@MainActor final class Mirror: ObservableObject {
    @Published private(set) var cells: [BarLook.Cell] = []
    @Published private(set) var crowded: Set<String> = []
    @Published private(set) var ground: [NSColor]?
    /// 拍底色时在哪个桌面空间、字是不是深色、什么时候拍的
    private var groundPlace = -1, groundInk: Bool?, groundAt = -10.0
    @Published private(set) var left = 0
    private let engine: FoldEngine
    private var loop: Task<Void, Never>?, camera: Camera?, screen: NSScreen?, stage: Backstage?
    /// 上次看到的画面，和那时该在菜单栏上的 App
    private var last: [Runs.Run] = [], shown: Set<String> = []
    private var tried: Set<String> = [], failures = 0, writes = -1

    init(_ engine: FoldEngine) { self.engine = engine }

    var look: BarLook? {
        guard !engine.isPreview, Camera.allowed else { return nil }
        let book = LookBook.shared
        return BarLook(cells: cells, faces: book.looks, blank: Set(book.blank.keys), crowded: crowded, ground: groundInk == book.darkInk ? ground : nil, darkInk: book.darkInk, left: left)
    }

    func start() {
        guard loop == nil, !engine.isPreview else { return }
        tried = []; last = []; failures = 0; groundAt = -10
        loop = Task { [weak self] in
            var waited = 1.0
            while !Task.isCancelled, let self {
                // 平时每秒看一眼。刚拨过开关的，图标 0.2 秒左右就动完了，马上看
                if waited >= 1 || self.writes != self.engine.writes, Camera.allowed, self.isIdle { waited = 0; self.writes = self.engine.writes; await self.watch(); await self.shoot() }
                try? await Task.sleep(for: .milliseconds(250)); waited += 0.25
            }
        }
    }
    func stop() { loop?.cancel(); loop = nil; stage?.close(); stage = nil; left = 0 }
    private var isIdle: Bool { engine.phase == .ready && !engine.staged && engine.trying == nil && !Shelf.isOpen }

    /// 看一眼菜单栏，认出每一格是谁的
    private func watch() async {
        guard let now = NSScreen.main else { return }
        if camera == nil || screen != now { camera = await Camera.acquire(now); screen = now; (ground, groundInk) = (nil, nil); last = [] }
        guard let camera, let bar = await camera.bar(), isIdle else { return }
        let s = camera.scale
        let (runs, dark) = await inBackground { () -> (Runs, Bool?) in
            let r = Runs(bar, scale: s)
            return (r, r.icons.last.map { Runs.isDark(bar, $0, scale: s) })
        }
        let book = LookBook.shared
        guard let dark, isIdle else { return }
        book.ink(dark: dark)
        // 换了桌面空间、字的深浅变了，马上重拍；平时五秒一次，壁纸变了也跟得上
        if groundPlace != Camera.generation || groundInk != dark || awakeTime() - groundAt > 5, let view = await camera.view() {
            let high = bar.height, new = await inBackground { Self.ground(view, runs, high: high, darkInk: dark) }
            if new != nil { (groundAt, groundPlace) = (awakeTime(), Camera.generation) }
            if new != ground || groundInk != dark { (groundInk, ground) = (dark, new) }
        }
        let here = Set(engine.apps.filter { $0.isRunning && !engine.closed.contains($0.id) }.map(\.id))
        guard runs.list != last || here != shown else { return }
        let places = await Self.places(engine.processes.filter { here.contains($0.key) }, CGDisplayBounds(now.displayID))
        guard isIdle else { return }
        func picture(_ a: Double, _ b: Double) -> CGImage? { bar.cropping(to: CGRect(x: (a * s).rounded(), y: 0, width: ((b - a) * s).rounded(), height: CGFloat(bar.height))) }
        let map = BarMap(runs, faces: book.faces.filter { here.contains($0.key) }, frames: places ?? [:])
        last = runs.list; shown = here
        cells = map.slots.compactMap { slot in
            picture(slot.start, slot.end).map { BarLook.Cell(app: slot.app, image: NSImage(cgImage: $0, size: NSSize(width: CGFloat($0.width) / s, height: CGFloat($0.height) / s))) }
        }
        // 看得见的顺手记下样子，收进折栏后还用得上
        for slot in map.slots {
            guard let id = slot.app, let image = picture(max(slot.ink.lowerBound - 4, slot.start), min(slot.ink.upperBound + 4, slot.end)), let face = Runs(image, scale: s).whole else { continue }
            if book.faces[id].map({ abs($0.width - face.width) > 1.5 || $0.difference(face) > 0.05 }) ?? true { book.set(id, image, scale: s, save: true) }
        }
        // 读得到位置时，一个图标都没有的就是没有；有却没露出来的，是放不下
        let absent = here.subtracting(map.apps)
        if let places { for id in absent where places[id] == nil && book.blank[id] == nil { book.missing(id) } }
        crowded = absent.filter { id in places.map { $0[id] != nil } ?? (book.looks[id] != nil) }
    }
    /// 读这些 App 的图标在菜单栏上的位置，相对这块屏幕的左边。没有权限是 nil。
    private static func places(_ apps: [String: [RunningApp]], _ screen: CGRect) async -> [String: [ClosedRange<Double>]]? {
        let list = apps.flatMap { id, mine in mine.map { (id: id, pid: $0.pid) } }
        guard BarReader.allowed else { return nil }
        // App 弹着菜单时不回话，不能在主线程等
        let icons = await Task.detached(priority: .userInitiated) { BarReader.icons(list) }.value
        return Dictionary(grouping: icons.filter { $0.width > 0 }, by: \.app).mapValues { $0.map { ($0.x - screen.minX)...($0.x + $0.width - screen.minX) } }
    }
    /// 没见过样子的单独拍一次。每次打开排列页，同一个最多拍一次。
    private func shoot() async {
        let book = LookBook.shared
        let need = engine.apps.filter { a in
            guard a.isRunning, a.health != .stale, !tried.contains(a.id), book.looks[a.id] == nil || book.borrowed.contains(a.id) else { return false }
            return crowded.contains(a.id) || !shown.contains(a.id) && book.blank[a.id].map { Date().timeIntervalSince($0) > 86400 } ?? true || !BarReader.allowed && book.blank[a.id] == nil
        }.map(\.id)
        guard !need.isEmpty, engine.settings.enabled, failures < 5, loop != nil else { return }
        left = need.count
        await engine.inTurn { [weak self] in
            guard let self, self.loop != nil, let stage = await Backstage.open(self.engine, on: .main, clicked: { [weak self] _, _ in self?.stage?.close() }) else { self?.failures += 1; return }
            self.stage = stage
            self.tried.formUnion(await stage.portraits(need) { self.left = need.count - $0 })
            stage.close(); self.stage = nil
        }
        left = 0; last = []
        try? await Task.sleep(for: .milliseconds(600)) // 等图标都回到菜单栏
        if isIdle { await watch() }
    }
    /// 菜单栏的底：取左右两边内容之间最空的一段，抹匀成 16 个颜色。view 比菜单栏高一截，high 是菜单栏的高。
    /// 只要最上面三分之一：再往下有别的窗口投上来的阴影，菜单栏下面更是别人的窗口。
    /// 和字配不上就不要：多半拍在进出全屏的半路上。一两格配不上（壁纸上一小块深色），用平均的颜色顶替
    nonisolated static func ground(_ view: CGImage, _ runs: Runs, high: Int, darkInk: Bool) -> [NSColor]? {
        let i = runs.iconsStart
        guard i > 0, runs.list[i].start - runs.list[i - 1].end > 60 else { return nil }
        let a = runs.list[i - 1].end + 10, b = runs.list[i].start - 10, s = runs.scale
        let space = view.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let part = view.cropping(to: CGRect(x: a * s, y: 0, width: (b - a) * s, height: CGFloat(max(1, min(high, view.height) / 3)))),
              let small = CGContext(data: nil, width: 16, height: 1, bitsPerComponent: 8, bytesPerRow: 64, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = small.data else { return nil }
        small.interpolationQuality = .high
        small.draw(part, in: CGRect(x: 0, y: 0, width: 16, height: 1))
        let p = data.bindMemory(to: UInt8.self, capacity: 64)
        let cells = (0..<16).map { k in (0..<3).map { Double(p[k * 4 + $0]) / 255 } }, mean = (0..<3).map { c in cells.reduce(0) { $0 + $1[c] } / 16 }
        func fits(_ c: [Double]) -> Bool { let light = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]; return darkInk ? light > 0.4 : light < 0.6 }
        guard fits(mean), let real = NSColorSpace(cgColorSpace: space) else { return nil }
        return cells.map { c in NSColor(colorSpace: real, components: ((fits(c) ? c : mean) + [1]).map { CGFloat($0) }, count: 4) }
    }
}
