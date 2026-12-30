import Cocoa
import CoreGraphics

/// 最近一次检测到的滚动来源，仅用于在设置页面打开时展示实时状态
enum LastScrollKind: Equatable {
    case none
    case mouseReversed
    case mousePassedThrough
    case trackpadPassedThrough
}

/// 持久化配置与核心滚轮反转引擎（纯本地、零联网、仅订阅 scrollWheel 事件）
final class ScrollEngine: ObservableObject {
    static let bundleID = "com.local.MouseScroll"
    static let configChangedNotification = Notification.Name("com.local.MouseScroll.configChanged")
    static let showWindowNotification = Notification.Name("com.local.MouseScroll.showWindow")
    static let quitNotification = Notification.Name("com.local.MouseScroll.quit")

    enum Keys {
        static let enabled = "enabled"
        static let reverseVertical = "reverseVertical"
        static let reverseHorizontal = "reverseHorizontal"
        static let showMenuBarIcon = "showMenuBarIcon"
    }

    static func makeDefaults() -> UserDefaults {
        if Bundle.main.bundleIdentifier == bundleID {
            return .standard
        }
        return UserDefaults(suiteName: bundleID) ?? .standard
    }

    private let defaults: UserDefaults

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.enabled)
            syncTapState()
        }
    }

    @Published var reverseVertical: Bool {
        didSet { defaults.set(reverseVertical, forKey: Keys.reverseVertical) }
    }

    @Published var reverseHorizontal: Bool {
        didSet { defaults.set(reverseHorizontal, forKey: Keys.reverseHorizontal) }
    }

    @Published var showMenuBarIcon: Bool {
        didSet {
            defaults.set(showMenuBarIcon, forKey: Keys.showMenuBarIcon)
            onMenuBarVisibilityChanged?(showMenuBarIcon)
        }
    }

    /// 真实运行状态：仅当系统事件拦截器（CGEventTap）真正创建并激活时才为 true
    @Published private(set) var isTapActive: Bool = false
    @Published private(set) var hasPermission: Bool = false
    @Published private(set) var lastScroll: LastScrollKind = .none

    /// 设置窗口打开时才刷新实时检测提示，后台日常使用时零 UI 开销
    var isMonitorVisible: Bool = false
    var onMenuBarVisibilityChanged: ((Bool) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionTimer: Timer?
    private var lastMonitorUpdate: CFAbsoluteTime = 0

    init() {
        let store = Self.makeDefaults()
        store.register(defaults: [
            Keys.enabled: true,
            Keys.reverseVertical: true,
            Keys.reverseHorizontal: false,
            Keys.showMenuBarIcon: true,
        ])
        self.defaults = store
        self.isEnabled = store.bool(forKey: Keys.enabled)
        self.reverseVertical = store.bool(forKey: Keys.reverseVertical)
        self.reverseHorizontal = store.bool(forKey: Keys.reverseHorizontal)
        self.showMenuBarIcon = store.bool(forKey: Keys.showMenuBarIcon)

        refreshStatusAndSync()
        startPermissionWatcher()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshStatusAndSync()
        }
    }

    deinit {
        permissionTimer?.invalidate()
        stopTap()
    }

    /// 从磁盘重新读取配置（用于命令行修改配置后的实时同步）
    func reloadFromDefaults() {
        defaults.synchronize()
        let newEnabled = defaults.bool(forKey: Keys.enabled)
        let newVert = defaults.bool(forKey: Keys.reverseVertical)
        let newHoriz = defaults.bool(forKey: Keys.reverseHorizontal)
        let newMenu = defaults.bool(forKey: Keys.showMenuBarIcon)

        if isEnabled != newEnabled { isEnabled = newEnabled }
        if reverseVertical != newVert { reverseVertical = newVert }
        if reverseHorizontal != newHoriz { reverseHorizontal = newHoriz }
        if showMenuBarIcon != newMenu { showMenuBarIcon = newMenu }
        refreshStatusAndSync()
    }

    func refreshStatusAndSync() {
        hasPermission = AXIsProcessTrusted()
        syncTapState()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func startPermissionWatcher() {
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let trusted = AXIsProcessTrusted()
            if trusted != self.hasPermission {
                self.hasPermission = trusted
            }
            if self.isEnabled && !self.isTapActive && trusted {
                self.startTap()
            } else if let tap = self.eventTap, self.isEnabled && !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
                self.isTapActive = CGEvent.tapIsEnabled(tap: tap)
            }
        }
    }

    private func syncTapState() {
        if isEnabled {
            startTap()
        } else {
            stopTap()
        }
    }

    private func startTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
            isTapActive = CGEvent.tapIsEnabled(tap: tap)
            return
        }

        // 只订阅鼠标滚轮事件（scrollWheel），完全不监听键盘按键、鼠标点击或屏幕内容
        let eventMask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else {
                    return Unmanaged.passUnretained(event)
                }
                let engine = Unmanaged<ScrollEngine>.fromOpaque(userInfo).takeUnretainedValue()
                return engine.handleEvent(type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            isTapActive = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isTapActive = CGEvent.tapIsEnabled(tap: tap)
        self.hasPermission = isTapActive || AXIsProcessTrusted()
    }

    private func stopTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
        }
        eventTap = nil
        runLoopSource = nil
        isTapActive = false
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap, isEnabled {
                CGEvent.tapEnable(tap: tap, enable: true)
                isTapActive = CGEvent.tapIsEnabled(tap: tap)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .scrollWheel, isEnabled else {
            return Unmanaged.passUnretained(event)
        }

        // 区分设备：触控板为连续滚动（isContinuous != 0），直接放行不做任何修改
        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
        guard isContinuous == 0 else {
            recordMonitor(.trackpadPassedThrough)
            return Unmanaged.passUnretained(event)
        }

        var modified = false

        if reverseVertical {
            // 必须先读取全部三个字段，再按 delta -> fixedPt -> pointDelta 顺序回写，防止 CoreGraphics 内部互相覆盖
            let d1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let p1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            let f1 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            if d1 != 0 || p1 != 0 || f1 != 0 {
                event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -d1)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -f1)
                event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -p1)
                modified = true
            }
        }

        if reverseHorizontal {
            let d2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
            let p2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
            let f2 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
            if d2 != 0 || p2 != 0 || f2 != 0 {
                event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -d2)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -f2)
                event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -p2)
                modified = true
            }
        }

        recordMonitor(modified ? .mouseReversed : .mousePassedThrough)
        return Unmanaged.passUnretained(event)
    }

    private func recordMonitor(_ kind: LastScrollKind) {
        guard isMonitorVisible else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if kind == lastScroll && (now - lastMonitorUpdate) < 0.15 {
            return
        }
        lastMonitorUpdate = now
        DispatchQueue.main.async { [weak self] in
            self?.lastScroll = kind
        }
    }
}
