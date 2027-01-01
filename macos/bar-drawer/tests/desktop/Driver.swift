// 真桌面测试的主程序：移动真鼠标去点折栏，逐帧录下屏幕最上面一截，从外面判断对不对，不问折栏自己。
// 由 run.sh 启动，只在 GitHub 的云主机上跑。
import AppKit
import ApplicationServices
import ScreenCaptureKit

// MARK: 录屏
/// 一帧：什么时候显示在屏幕上、每个像素（BGRA）
struct Frame: Sendable { let time: Double, pixels: [UInt8] }
/// 系统给的显示时刻换算成秒，和 now() 是同一个钟。送到这里要晚好几十毫秒，不能拿收到的时刻算
private let tick: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e9 }()

final class Film: NSObject, SCStreamOutput, @unchecked Sendable {
    let width: Int, height: Int
    private var stream: SCStream?, display: SCDisplay?, frames: [Frame] = []
    private let lock = NSLock()

    init(width: Int, height: Int) { self.width = width; self.height = height }
    /// 屏幕最上面 height 点。画面没变就没有新的一帧
    func start() async throws {
        let target: SCDisplay
        if let display {
            target = display
        } else {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            target = content.displays[0]
            display = target
        }
        let c = SCStreamConfiguration()
        c.sourceRect = CGRect(x: 0, y: 0, width: width, height: height); c.width = width; c.height = height
        c.minimumFrameInterval = CMTime(value: 1, timescale: 60); c.showsCursor = false; c.pixelFormat = kCVPixelFormatType_32BGRA; c.queueDepth = 8
        let s = SCStream(filter: SCContentFilter(display: target, excludingWindows: []), configuration: c, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "film"))
        try await s.startCapture(); stream = s
    }
    func stop() async { try? await stream?.stopCapture(); stream = nil }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue, let shown = info[.displayTime] as? UInt64, let buffer = sample.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly); defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let row = CVPixelBufferGetBytesPerRow(buffer), base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        var pixels = [UInt8](); pixels.reserveCapacity(width * height * 4)
        for y in 0..<height { pixels.append(contentsOf: UnsafeBufferPointer(start: base + y * row, count: width * 4)) }
        lock.withLock { frames.append(Frame(time: Double(shown) * tick, pixels: pixels)) }
    }
    var last: Frame? { lock.withLock { frames.last } }
    func since(_ time: Double) -> [Frame] { lock.withLock { frames.filter { $0.time >= time } } }
    func forget() { lock.withLock { frames = frames.suffix(1) } }
}

/// 这块地方里，differs 说不一样的那几列，连成一段一段
private func columns(_ x: Range<Int>, _ y: Range<Int>, _ differs: (_ column: Int, _ row: Int) -> Bool) -> [ClosedRange<Int>] {
    var found: [ClosedRange<Int>] = []
    for column in x where y.contains(where: { differs(column, $0) }) {
        if let last = found.last, column - last.upperBound <= 4 { found[found.count - 1] = last.lowerBound...column } else { found.append(column...column) }
    }
    return found
}
extension Frame {
    func save(_ width: Int, to url: URL) {
        let c = pixels.withUnsafeBytes { CGDataProvider(data: Data($0) as CFData) }
        let image = CGImage(width: width, height: pixels.count / width / 4, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: c!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        if let image { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url) }
    }
    private func far(_ a: Int, _ other: Frame, _ b: Int) -> Bool { (0..<3).contains { abs(Int(pixels[a * 4 + $0]) - Int(other.pixels[b * 4 + $0])) > 40 } }
    /// 和另一帧比，哪几列变了
    func changes(from other: Frame, _ width: Int, x: Range<Int>, y: Range<Int>) -> [ClosedRange<Int>] { columns(x, y) { far($1 * width + $0, other, $1 * width + $0) } }
    /// 这块地方本来是空的，左右底色一样。哪几列和最左边不一样，就是有东西
    func marks(_ width: Int, x: Range<Int>, y: Range<Int>) -> [ClosedRange<Int>] { columns(x, y) { far($1 * width + $0, self, $1 * width + x.lowerBound) } }
}

// MARK: 鼠标和窗口
func now() -> Double { ProcessInfo.processInfo.systemUptime }
func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
func post(_ type: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
func move(_ p: CGPoint) { let a = CGEvent(source: nil)!.location; for i in 1...12 { post(.mouseMoved, CGPoint(x: a.x + (p.x - a.x) * Double(i) / 12, y: a.y + (p.y - a.y) * Double(i) / 12)); usleep(8000) } }
/// 返回按下鼠标的时刻，50 毫秒后松开
@discardableResult func click(_ p: CGPoint) -> Double { move(p); usleep(60_000); let t = now(); post(.leftMouseDown, p); usleep(50_000); post(.leftMouseUp, p); return t }

struct Window: Equatable { let id: Int, pid: pid_t, layer: Int, frame: CGRect, alpha: Double }
func windows() -> [Window] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
        guard let b = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: b) else { return nil }
        return Window(id: w[kCGWindowNumber as String] as! Int, pid: w[kCGWindowOwnerPID as String] as! pid_t, layer: w[kCGWindowLayer as String] as! Int, frame: frame, alpha: w[kCGWindowAlpha as String] as? Double ?? 1)
    }
}
func process(_ id: String) -> pid_t { NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier ?? 0 }
func value(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var r: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &r) == .success ? r : nil }
func frame(_ e: AXUIElement) -> CGRect? {
    guard let a = value(e, kAXPositionAttribute), let b = value(e, kAXSizeAttribute) else { return nil }
    var p = CGPoint.zero, s = CGSize.zero; AXValueGetValue(a as! AXValue, .cgPoint, &p); AXValueGetValue(b as! AXValue, .cgSize, &s); return CGRect(origin: p, size: s)
}

/// 正在测的那份折栏
struct Drawer {
    static let id = "com.local.BarDrawer"
    let pid = process(Drawer.id)
    /// 菜单栏上的折栏图标，屏幕左上角是原点
    var handle: CGRect? { icon(pid) }
    /// 某个程序在菜单栏上的图标
    func icon(_ pid: pid_t) -> CGRect? {
        guard let bar = value(AXUIElementCreateApplication(pid), "AXExtrasMenuBar") else { return nil }
        let items = value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return items.first.flatMap { frame($0) }
    }
    /// 下方那一条。它比系统菜单高两层
    var row: Window? { windows().first { $0.pid == pid && $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) + 2 && $0.frame.height > 20 } }
    /// 那一条里名字是这个的那一格
    func cell(_ name: String) -> CGPoint? {
        func text(_ e: AXUIElement, _ attribute: String) -> String? { value(e, attribute) as? String }
        func find(_ e: AXUIElement, _ deep: Int) -> CGRect? {
            if text(e, kAXRoleAttribute) == kAXButtonRole, [text(e, kAXDescriptionAttribute), text(e, kAXTitleAttribute)].contains(name) { return frame(e) }
            guard deep < 10 else { return nil }
            for c in value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let hit = find(c, deep + 1) { return hit } }
            return nil
        }
        for w in value(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? [] { if let r = find(w, 0) { return CGPoint(x: r.midX, y: r.midY) } }
        return nil
    }
    /// 收着几个
    var closed: Int { closedApps.count }
    /// 收着的 App 列表
    var closedApps: [String] { status["closed"] as? [String] ?? [] }
    /// 当前模式（folded / unfolded / one(...)）
    var mode: String { status["mode"] as? String ?? "" }
    /// 它自己记的日志，每行开头是时刻
    var trace: [String] { status["trace"] as? [String] ?? [] }
    /// 各块屏幕和刘海信息
    var screens: [String] { status["screens"] as? [String] ?? [] }
    /// 诊断信息，问命令行
    private var status: [String: Any] {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/Applications/BarDrawer.app/Contents/MacOS/BarDrawer"); p.arguments = ["status"]; p.standardOutput = out
        guard (try? p.run()) != nil else { return [:] }
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
