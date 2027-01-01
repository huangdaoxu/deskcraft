// 面板挪到那一条下面以后，App 会因为菜单栏上的图标动了，又把它摆回图标底下：系统亮起或灭掉紫点时就会这样。
// 每隔一会儿看一次的话，要在错的地方停上一阵，看着就是抖一下。这里让系统在它的窗口一动的时候马上说一声。
import ApplicationServices
import Foundation

@MainActor final class PanelWatch {
    private var observers: [AXObserver] = [], followed: Set<pid_t> = [], round = 0
    private var waiting: CheckedContinuation<Void, Never>?, timer: Task<Void, Never>?
    /// 上次等完以后它又动过
    private var didMove = false

    /// 盯住这几个进程的窗口。面板弹出来之前就要开始盯：它多半在刚弹出来的一两百毫秒里就被摆回去。
    /// App 不支持、正忙着不回话的话，就只按时间看
    func follow(_ pids: Set<pid_t>) {
        let new = pids.subtracting(followed)
        guard !new.isEmpty else { return }
        followed.formUnion(new)
        let mine = round, me = UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        for pid in new {
            Task { [weak self] in
                // 注册要等 App 答应，它忙的时候会卡住，不能在主线程等
                let made = await inBackground { Self.observe(pid, me) }
                guard let self, mine == self.round, let made else { return }
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made.observer), .commonModes)
                self.observers.append(made.observer)
            }
        }
    }
    private struct Made: @unchecked Sendable { let observer: AXObserver }
    nonisolated private static func observe(_ pid: pid_t, _ me: UInt) -> Made? {
        var made: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, me in
            guard let me else { return }
            let watch = Unmanaged<PanelWatch>.fromOpaque(me).takeUnretainedValue()
            MainActor.assumeIsolated { watch.didMove = true; watch.wake() }
        }, &made) == .success, let made else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        for name in [kAXWindowMovedNotification, kAXMovedNotification, kAXWindowResizedNotification] { AXObserverAddNotification(made, app, name as CFString, UnsafeMutableRawPointer(bitPattern: me)) }
        return Made(observer: made)
    }
    /// 最多等这么久。它一动就提前回来，返回 true
    func wait(_ milliseconds: Int) async -> Bool {
        if !didMove {
            await withCheckedContinuation { c in
                waiting = c
                timer = Task { [weak self] in try? await Task.sleep(for: .milliseconds(milliseconds)); if !Task.isCancelled { self?.wake() } }
            }
        }
        defer { didMove = false }
        return didMove
    }
    private func wake() { timer?.cancel(); timer = nil; let c = waiting; waiting = nil; c?.resume() }
    func stop() {
        for o in observers { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes) }
        (observers, followed) = ([], []); round += 1; wake()
    }
    isolated deinit { stop() }
}
