// 给菜单栏拍照，要「录屏」权限。平时只截菜单栏这一条；点开图标时，再截一下弹出的位置，拿来临时挡住（Cover.swift），用完就丢。
// 图片只留在本机。
import AppKit
import ScreenCaptureKit

@MainActor final class Camera {
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }
    static func request() {
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture")!)
    }

    private struct Filters {
        let icons: SCContentFilter
        let everything: SCContentFilter
        let behind: SCContentFilter
    }

    private static var pool: [CGDirectDisplayID: Camera] = [:]
    private static var agentPID: pid_t?
    private static var watching = false

    /// 每清一次加一，用来看是不是还是同一个局面
    private(set) static var generation = 0
    /// 屏幕、桌面空间或菜单栏进程变了，清掉留着的相机，下次重新找。
    static func invalidate() { pool.removeAll(); generation += 1 }

    private static func watchChanges() {
        guard !watching else { return }
        watching = true
        let ws = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (.default, NSApplication.didChangeScreenParametersNotification),
            (ws, NSWorkspace.activeSpaceDidChangeNotification),
            (ws, NSWorkspace.didWakeNotification),
        ]
        for (center, name) in events {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Camera.invalidate() }
            }
        }
    }

    private static func menuBarAgentPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first?.processIdentifier
    }

    /// 优先用留着的相机，省得每次打开重列一遍窗口；屏幕、桌面空间或菜单栏进程变了会自动重找。
    static func acquire(_ screen: NSScreen) async -> Camera? {
        guard Self.allowed else { invalidate(); return nil }
        watchChanges()
        let pid = menuBarAgentPID()
        if pid != agentPID {
            invalidate()
            agentPID = pid
        }
        let id = screen.displayID
        let scale = screen.backingScaleFactor
        let want = CGRect(x: 0, y: 0, width: screen.frame.width, height: screen.menuBarHeight)
        if let cached = pool[id], cached.scale == scale, cached.strip == want { return cached }
        guard let made = await Camera(screen) else { return nil }
        pool[id] = made
        agentPID = pid
        return made
    }

    let scale: CGFloat
    /// 最近一次 bar() 剥出来的底色条（1 像素宽、菜单栏高）；本来就是透明底时是 nil
    private(set) var fill: CGImage?
    private var notedNonUniform = false, rebuiltAt = -2.0
    private let displayID: CGDirectDisplayID
    private let strip: CGRect
    private var icons: SCContentFilter
    private var everything: SCContentFilter
    private var behind: SCContentFilter
    /// 下面的窗口会在菜单栏上投一层阴影。只截菜单栏那么高的话，系统会把那些窗口连同阴影一起略掉，所以多截一截
    private var tall: CGRect { CGRect(x: 0, y: 0, width: strip.width, height: strip.height + 60) }

    /// 找到这块屏幕和画菜单栏的系统进程。没有权限时返回 nil。
    init?(_ screen: NSScreen) async {
        let id = screen.displayID
        guard let f = await Self.filters(for: id) else { return nil }
        displayID = id
        scale = screen.backingScaleFactor
        strip = CGRect(x: 0, y: 0, width: screen.frame.width, height: screen.menuBarHeight)
        icons = f.icons
        everything = f.everything
        behind = f.behind
    }

    private static func filters(for id: CGDirectDisplayID) async -> Filters? {
        guard Self.allowed,
              let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
              let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
        let apps = content.applications
        let barApps = apps.filter { $0.bundleIdentifier == "com.apple.MenuBarAgent" }
        guard !barApps.isEmpty else { return nil }
        let icons = SCContentFilter(display: display, including: barApps, exceptingWindows: [])
        let everything = SCContentFilter(display: display, excludingWindows: [])
        let excluded = apps.filter { ["com.apple.MenuBarAgent", Bundle.main.bundleIdentifier].contains($0.bundleIdentifier) }
        let behind = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        icons.includeMenuBar = true
        everything.includeMenuBar = true
        behind.includeMenuBar = false
        return Filters(icons: icons, everything: everything, behind: behind)
    }

    /// 留着的过滤器失效时重新拉一遍列表、换上新的。
    private func rebuild() async -> Bool {
        guard let f = await Self.filters(for: displayID) else {
            Self.pool.removeValue(forKey: displayID)
            return false
        }
        icons = f.icons
        everything = f.everything
        behind = f.behind
        Self.agentPID = Self.menuBarAgentPID()
        return true
    }

    /// 只有图标，底是透明的。菜单栏本身带纯色或半透明底时自动剥掉，底色记在 fill 里。
    func bar() async -> CGImage? {
        guard let raw = await withFilter(\.icons, { await captureImage($0, strip) }) else { return nil }
        let peeled = await inBackground { Backdrop.peel(raw) }
        fill = peeled.fill
        if peeled.isNonUniform, !notedNonUniform {
            notedNonUniform = true
            Trace.add("菜单栏底色不均匀，跳过取底")
        }
        return peeled.image
    }

    /// 连同背后的桌面，和眼睛看到的一样。比菜单栏高一截，上面那部分才是
    func view() async -> CGImage? {
        await withFilter(\.everything) { await captureScreenshot($0, tall) }
    }

    /// 只有图标背后的桌面，没有图标，也没有折栏自己的窗口。同样高一截
    func ground() async -> CGImage? {
        await withFilter(\.behind) { await captureScreenshot($0, tall) }
    }

    /// 屏幕上这一块现在的样子，没有折栏自己的窗口。area 以这块屏幕的左上角为原点，下同
    func patch(_ area: CGRect) async -> CGImage? {
        await withFilter(\.behind) { await captureScreenshot($0, area) }
    }

    /// 只有这一个窗口，连着它的阴影，盖住了也拍得到
    func window(_ id: Int) async -> CGImage? {
        guard let all = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let window = all.windows.first(where: { Int($0.windowID) == id }) else { return nil }
        return await captureImage(SCContentFilter(desktopIndependentWindow: window), nil, window.frame.size)
    }

    /// 拍一次；留着的过滤器失效时换新后再拍一次。
    private func withFilter(_ pick: (Camera) -> SCContentFilter, _ take: (SCContentFilter) async -> CGImage?) async -> CGImage? {
        if let image = await take(pick(self)) { return image }
        // 全屏时菜单栏收着，本来就拍不到，别一遍遍重找
        guard awakeTime() - rebuiltAt > 2 else { return nil }
        rebuiltAt = awakeTime()
        guard await rebuild() else { return nil }
        Trace.add("拍不到，重新找了一遍屏幕和菜单栏")
        return await take(pick(self))
    }

    /// 和眼睛看到的一样，带着窗口的阴影。下面那个老接口不管怎么设置都会丢掉阴影，拿来盖在菜单栏上，会比两头亮一截。
    /// 但它的底不能是透明的，所以只要图标时还得用老的
    private func captureScreenshot(_ filter: SCContentFilter, _ area: CGRect) async -> CGImage? {
        let c = SCScreenshotConfiguration()
        c.sourceRect = area
        c.width = Int(area.width * scale)
        c.height = Int(area.height * scale)
        c.showsCursor = false
        c.ignoreShadows = false
        c.includeChildWindows = true
        return try? await SCScreenshotManager.captureScreenshot(contentFilter: filter, configuration: c).sdrImage
    }

    /// area 是 nil：整个都要，大小是 size。单个窗口只能这样，指定了区域会把阴影那一圈错开
    private func captureImage(_ filter: SCContentFilter, _ area: CGRect?, _ size: CGSize? = nil) async -> CGImage? {
        let c = SCStreamConfiguration()
        let size = size ?? area?.size ?? .zero
        if let area { c.sourceRect = area }
        c.width = Int(size.width * scale)
        c.height = Int(size.height * scale)
        c.showsCursor = false
        c.shouldBeOpaque = false
        c.backgroundColor = .clear
        c.captureResolution = .best
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c)
    }
}
