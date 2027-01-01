// 探菜单栏：尺子、浮着的面板、鼠标位置，以及靠它们做的事（自动收起、核对、试一次）。
// 引擎看到的外面世界都从 Surroundings 进来，测试整个换成假的。
import AppKit

@MainActor struct Surroundings {
    var running: @MainActor () -> [RunningApp]
    var watch: @MainActor (@escaping @MainActor @Sendable () -> Void) -> AnyObject?
    var lookup: @MainActor (String) -> (name: String, icon: NSImage)?
    var ownID: String
    var ruler: @MainActor () -> any MenuRuler
    var windows: @MainActor () -> [BarWindow]
    var pointerOnBar: @MainActor () -> Bool
    var now: @MainActor () -> Date = { Date() }
    /// 能不能替用户点这几个 App 的图标
    var canPress: @MainActor ([String]) -> Bool = { BarReader.allowed($0) }
    /// 这个程序自己在菜单栏上放了图标没有。没有权限看不了，就当没有。在后台线程调用
    var draws: @Sendable (RunningApp) -> Bool = { BarReader.allowed([$0.id]) && !BarReader.elements($0.pid).isEmpty }
    /// 磁盘上的开关是不是变成了 on，最多等几秒。在后台线程调用。
    var settled: @Sendable (SwitchStore, String, Bool, Double) -> Bool
    var watchdog: @MainActor (SwitchStore, URL) -> Void
    var relaunch: @MainActor ([RunningApp]) async -> Bool
    var restartMenuBar: @MainActor () -> Void
    /// 修复的三步各等系统多少秒
    var patience: [Double] = [4, 6, 12]
    /// 问一个程序画没画图标，每次之前各等多少毫秒
    var waits = [0, 500, 800, 1200]

    static var live: Surroundings {
        Surroundings(running: RunningApp.all, watch: RunningApp.watch, lookup: RunningApp.lookup, ownID: Bundle.main.bundleIdentifier ?? "local.bardrawer",
                     ruler: { StatusItemRuler() }, windows: BarWindow.onScreen, pointerOnBar: BarWindow.pointerOnMenuBar,
                     settled: { $0.settled($1, on: $2, within: $3) }, watchdog: { Watchdog.start(store: $0, home: $1) },
                     relaunch: SystemActions.relaunch, restartMenuBar: SystemActions.restartMenuBar)
    }
}

/// 尺子：新图标总排在最左边，右边有图标消失时它会往右移，移了多少就是那个图标的宽度。
@MainActor protocol MenuRuler: AnyObject {
    /// 现在的横坐标；不在屏幕的菜单栏里（量不了）是 nil。
    var x: Double? { get }
    /// 没动静能不能当成「图标没消失」。刘海屏放不下时，系统会自己藏起一些图标，要量的那个可能本来就没露出来。
    var isConclusive: Bool { get }
    func remove()
}

@MainActor final class StatusItemRuler: MenuRuler {
    private var item: NSStatusItem? = NSStatusBar.system.statusItem(withLength: 1)
    var x: Double? {
        guard let f = item?.button?.window?.frame else { return nil }
        // 刘海左边是系统塞放不下的图标的地方，在那里量不准
        let onBar = NSScreen.screens.contains { s in
            let left = s.notchEdge.map { s.frame.minX + $0 } ?? s.frame.minX
            return f.minX >= left && f.minX < s.frame.maxX && f.minY < s.frame.maxY && f.maxY > s.frame.maxY - 50
        }
        return onBar ? f.minX : nil
    }
    var isConclusive: Bool { item?.button?.window?.screen?.hasNotch == false }
    func remove() { if let item { NSStatusBar.system.removeStatusItem(item) }; item = nil }
}

extension MenuRuler {
    /// 等位置稳定下来（连续几次相同）。放不上菜单栏或一直在动就是 nil。
    func steady() async -> Double? {
        var last: Double?, same = 0, tries = 0
        let end = awakeTime() + 1.5
        // 系统很忙时每次读都慢，光看时间会没读几次就说量不了
        while awakeTime() < end || tries < 10 {
            tries += 1
            let now = x
            if let now, let last, abs(now - last) < 0.5 { same += 1 } else { same = 0 }
            if same == 4 { return now }
            last = now
            try? await Task.sleep(for: .milliseconds(70))
        }
        return nil
    }
    /// 等尺子走到该在的地方，最多 1.5 秒。true 到了；false 没到；nil 量不了。
    func reaches(_ there: (Double) -> Bool) async -> Bool? {
        let end = awakeTime() + 1.5
        var tries = 0
        repeat {
            if let x, there(x) { return true }
            tries += 1
            try? await Task.sleep(for: .milliseconds(20))
        } while awakeTime() < end || tries < 10
        return x == nil || !isConclusive ? nil : false
    }
}

struct BarWindow: Sendable {
    let id: Int, pid: pid_t, layer: Int, alpha: Double, width: Double, height: Double
    /// 左上角，以主屏左上角为原点
    var x = 0.0, y = 0.0
    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    /// 菜单、面板这些浮在普通窗口（层级 0）上面的东西。标准浮动面板是 3，iStat 自己画的面板是 24–26。
    var isPanel: Bool { layer > 0 && alpha > 0.05 && width > 40 && height > 40 }

    var isVisible: Bool { alpha > 0.05 && width > 40 && height > 40 }

    static func onScreen() -> [BarWindow] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard let id = w[kCGWindowNumber as String] as? Int, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let b = w[kCGWindowBounds as String] as? [String: Any] else { return nil }
            return BarWindow(id: id, pid: pid, layer: w[kCGWindowLayer as String] as? Int ?? 0, alpha: w[kCGWindowAlpha as String] as? Double ?? 1,
                             width: b["Width"] as? Double ?? 0, height: b["Height"] as? Double ?? 0, x: b["X"] as? Double ?? 0, y: b["Y"] as? Double ?? 0)
        }
    }
    @MainActor static func pointerOnMenuBar() -> Bool {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.contains { s in
            let bar = max(s.frame.maxY - s.visibleFrame.maxY, NSStatusBar.system.thickness) // 菜单栏自动隐藏时差值是 0
            return p.x >= s.frame.minX && p.x < s.frame.maxX && p.y >= s.frame.maxY - bar && p.y <= s.frame.maxY
        }
    }
}

extension FoldEngine {
    // MARK: 自动收起
    /// 展开出来的那些 App 的进程
    var shownPids: Set<pid_t> {
        let a = settings.arrangement
        let ids: Set<String> = switch mode {
        case .folded, .solo: []
        case .open: Set(a.fold)
        case .all: Set(a.fold + a.never)
        case .one(let id): [id]
        case .some(let set, let solo): solo ? [] : set
        }
        return apps.filter { ids.contains($0.id) }.reduce(into: []) { $0.formUnion($1.pids) }
    }
    func floating(_ pids: Set<pid_t>) -> Set<Int> {
        pids.isEmpty ? [] : Set(world.windows().filter { $0.isPanel && pids.contains($0.pid) }.map(\.id))
    }
    /// 只有展开着、开了自动收起、确实有要收的，才有计时器；收起时没有任何轮询。
    func arm() {
        let need = !stopped && phase == .ready && mode != .folded && settings.enabled && (settings.autoFold > 0 || isBorrowing) && canFold
        if !need { disarm() }
        else if timer == nil {
            quietSince = world.now()
            // 没有窗口的 App 会被系统放慢定时器（App Nap），那样到点了也不收
            vigil = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "等着自动收起") // 日志
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        }
    }
    func disarm() {
        timer?.invalidate(); timer = nil
        if let vigil { ProcessInfo.processInfo.endActivity(vigil) }
        vigil = nil
    }
    /// 从下方那一条里借出来一个或几个
    var isBorrowing: Bool { switch mode { case .one, .some(_, false): true; default: false } }
    func tick() {
        let now = world.now()
        if holdOpen || staged || trying != nil { quietSince = now; return }
        if !floating(shownPids).isSubset(of: baseline) { quietSince = now; used = true; return }
        // 借出来的那个，面板关掉就马上还回去，不用等满时间
        if isBorrowing, used { if now.timeIntervalSince(quietSince) >= 1 { fold() }; return }
        if world.pointerOnBar() { quietSince = now; return }
        if now.timeIntervalSince(quietSince) >= Double(settings.autoFold > 0 ? settings.autoFold : 30) { fold() }
    }

    // MARK: 用尺子核对
    private func placeRuler() -> any MenuRuler { let r = world.ruler(); ruler = r; return r }

    /// 这次收起有没有真的写进磁盘。被系统拒绝时图标也不会动，不能怪到这个 App 头上。
    private func written(_ id: String) async -> Bool {
        let store = store, settled = world.settled
        return await withCheckedContinuation { done in
            DispatchQueue.global().async { done.resume(returning: settled(store, id, false, 12) || !settled(store, id, true, 0)) }
        }
    }

    /// 刚移进收起的栏：单独收这一个，看它是不是真的消失了。
    func check(_ id: String) async {
        guard pending.contains(id), !stopped else { return }
        await mendFirst(id) // 登记错了的先补上，不然拨了也白拨
        let ruler = placeRuler(); defer { ruler.remove() }
        let base = await ruler.steady()
        guard !stopped, pending.remove(id) != nil else { return }
        reconcile()
        guard let base, closed.contains(id) else { return }
        let mark = writes
        guard await ruler.reaches({ $0 - base >= 15 }) == false else { return } // 消失了，或者量不了
        let arrived = await written(id)
        guard !stopped, writes == mark, closed.contains(id) else { return } // 期间又动过开关，这次不算
        if let x = ruler.x, x - base >= 15 { return } // 只是慢了点
        if arrived { noEffect.insert(id); reconcile() } else { refuse([id]) } // 照样收着，只做记号
    }

    func trial(_ id: String, hold: Double) async -> TryResult {
        reconcile()
        guard !stopped, phase == .ready, let app = apps.first(where: { $0.id == id }), app.isRunning, app.health != .stale,
              store.load()?.entry(id)?.on == true else { return .refused }
        let ruler = placeRuler(); defer { ruler.remove() }
        let base = await ruler.steady()
        guard !stopped else { return .refused }
        trying = id; reconcile()
        guard closed.contains(id) else { trying = nil; reconcile(); return .refused }
        var mark = writes, gone: Bool?, width = 0.0
        async let arrived = written(id)
        if let base {
            gone = await ruler.reaches { $0 - base >= 15 }
            if gone == true, let at = await ruler.steady() { width = at - base }
        }
        if gone != false { try? await Task.sleep(for: .seconds(hold)) }
        let ok = await arrived, undisturbed = writes == mark
        trying = nil
        guard !stopped else { return .refused }
        guard ok else { refuse([id]); return .refused }
        if gone == false, undisturbed { noEffect.insert(id); reconcile(); return .notGone }
        reconcile()
        mark = writes
        guard let base, undisturbed, width > 0, !closed.contains(id) else { return .unsure }
        let back = await ruler.reaches { abs($0 - base) < 15 }
        guard writes == mark, let back else { return .unsure }
        if back { noEffect.remove(id); reconcile() }
        return back ? .ok(width: width) : .notBack
    }
}
