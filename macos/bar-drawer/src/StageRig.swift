// 后台拍菜单栏、认图标、搭和揭真机幕布的手段：不带后台状态，测试时可以把 StageRig 换成假的。
import AppKit
import os

/// 后台拍菜单栏和盖幕布的手段。真机上接 Camera 和 Curtain，测试时换成假的。
@MainActor struct StageRig {
    var scale: CGFloat
    var displayID: CGDirectDisplayID
    var notch: Double?
    var corner: CGPoint
    var barHeight: CGFloat
    var bar: @MainActor () async -> CGImage?
    /// 眼前的菜单栏，连盖着的幕布一起。左上角对齐，下面多一截没关系
    var view: @MainActor () async -> CGImage? = { nil }
    /// 幕布上画的是什么，盖着哪一块（像素）
    var covering: @MainActor () -> (image: CGImage, area: CGRect)? = { nil }
    /// 折栏自己那一格（点，从这块屏幕左边算起）。它单独画在幕布上，上面那张图里是空的，比对时要跳过
    var ownCell: ClosedRange<Double>? = nil
    var patch: @MainActor (CGRect) async -> CGImage? = { _ in nil }
    var window: @MainActor (Int) async -> CGImage? = { _ in nil }
    var icons: @MainActor ([pid_t]) async -> [IconPresser.Icon] = { pids in
        await inBackground { IconPresser.icons(pids) }
    }
    var systemIcons: @MainActor () async -> [CGRect] = {
        BarReader.allowed ? await inBackground { BarReader.system() } : []
    }
    /// 菜单栏自己收走了没有（全屏时鼠标一离开就收）
    var isAway: @MainActor () async -> Bool = { false }
    /// 菜单栏好好地待在原位。正在滑的时候，眼前的和幕布画的对不上是当然的
    var isResting: @MainActor () async -> Bool = { true }
    var letThrough: @MainActor (Bool) -> Void = { _ in }
    /// 把幕布重新放到最上面
    var raise: @MainActor () -> Void = {}
    var dropCurtains: @MainActor () -> Void = {}
    var stepAside: @MainActor (Bool) -> Void = { Shelf.stepAside($0) }
    var changed: @MainActor () -> Void = { Shelf.changed() }
    /// 等图标露面和退场时的时间倍率；测试时调小，避免单测拖慢
    var pace: Double = 1

    /// 幕布和初始画面都备好了，等 Backstage 确认状态没变再亮出来
    struct Prepared {
        let rig: StageRig
        let runs: Runs
        let dark: Bool
        let show: @MainActor () -> Void
    }

    /// 拍下当前各块屏幕的菜单栏、备好幕布，但还不亮出来。拍不到或认不出折栏自己就返回 nil。
    static func prepare(on screen: NSScreen, clicked: @escaping (NSPoint, Bool) -> Void) async -> Prepared? {
        guard let camera = await Camera.acquire(screen),
              let (bar, found) = await Backstage.still({ await camera.bar() }, scale: camera.scale),
              let clock = found.icons.last else { return nil }
        var runs = found
        let anchor = Shelf.anchor()
        if let anchor, (screen.frame.minX...screen.frame.maxX).contains(anchor.midX) { runs.handle = anchor.midX - screen.frame.minX }
        guard Backstage.knows(runs, anchor, on: screen.frame) else {
            Trace.add("画面上找不到折栏自己，什么都不动") // 日志
            return nil
        }
        var curtains = [Curtain(camera, bar, runs, on: screen, clicked: clicked)]
        // 每块屏幕都有自己的菜单栏，图标进进出出时都看得见，全盖上
        for other in NSScreen.screens where other != screen {
            guard let otherCam = await Camera.acquire(other), let otherBar = await otherCam.bar() else {
                // 拍不到：那边的菜单栏收着就不用盖；明明露着却盖不住，就一个图标都不能放
                let bounds = CGDisplayBounds(other.displayID)
                if await inBackground({ SystemBar.offset(in: SystemBar.windows().tags, on: bounds) != nil }) { return nil }
                continue
            }
            let otherScale = otherCam.scale
            let otherRuns = await inBackground { Runs(otherBar, scale: otherScale) }
            guard Backstage.isReadable(otherRuns, width: other.frame.width) else { return nil }
            if !otherRuns.list.isEmpty {
                curtains.append(Curtain(otherCam, otherBar, otherRuns, on: other, clicked: clicked))
            }
        }
        for curtain in curtains {
            guard await curtain.refresh() else { return nil }
        }
        let scale = camera.scale
        let dark = await inBackground { Runs.isDark(bar, clock, scale: scale) }
        let active = curtains, front = runs, bounds = CGDisplayBounds(screen.displayID)
        let rig = StageRig(
            scale: camera.scale, displayID: screen.displayID,
            notch: screen.auxiliaryTopRightArea.map { $0.minX - screen.frame.minX },
            corner: bounds.origin, barHeight: screen.menuBarHeight,
            bar: { await camera.bar() },
            view: { await camera.view() },
            covering: { active[0].picture }, ownCell: active[0].ownCell,
            patch: { await camera.patch($0) },
            window: { await camera.window($0) },
            isAway: { await inBackground { SystemBar.isAway(on: bounds) } },
            isResting: { await inBackground { SystemBar.isResting(in: SystemBar.windows().tags, on: bounds) } },
            letThrough: { on in active.forEach { $0.letsThrough = on } },
            raise: { active.forEach { $0.raise() } },
            dropCurtains: { active.forEach { $0.drop() } }
        )
        return Prepared(rig: rig, runs: front, dark: dark) {
            active.forEach { $0.show() }
        }
    }

    /// 把图标在全局屏幕里的位置换算成这块屏幕上的横坐标段
    func spans(of icons: [IconPresser.Icon]) -> [ClosedRange<Double>] {
        icons.map { ($0.frame.minX - corner.x)...($0.frame.maxX - corner.x) }
    }

    /// 系统自己的图标没有压在这一段上。读不到就当没有
    func isClear(_ place: ClosedRange<Double>) async -> Bool {
        let others = await systemIcons()
        return !Backstage.isCovered(place, by: others.map { $0.offsetBy(dx: -corner.x, dy: -corner.y) })
    }

    /// 菜单栏上这几段刚变过。眼前看到的和幕布上画的不一样，就是没盖住。nil：菜单栏正在滑或者收走了，看不准。
    /// 各种菜单栏长什么样没法全料到，所以每次都亲眼核对一遍，不靠推断
    func isLeaking(_ places: [ClosedRange<Double>]) async -> Bool? {
        guard !places.isEmpty, covering() != nil else { return false }
        // 隔一会儿再看一次，两次都对不上才算：菜单栏刚滑回来的一两帧里，幕布还没跟上。
        // 真没盖住，先把幕布重新放到最上面，再看两次。放回去就好了的，不用停手
        for look in 0..<4 {
            if look == 2 { raise() }
            guard await isResting() else { return nil }
            guard await differs(places) else { return false }
            guard await isResting() else { return nil }
            // 被取消了就等不满这一会儿，第二次看到的还是刚才那一帧，不作数
            do { try await Task.sleep(for: .milliseconds(Int(max(5, 60 * pace)))) } catch { return nil }
        }
        Trace.add("放回最上面也没盖住")
        return true
    }
    private func differs(_ places: [ClosedRange<Double>]) async -> Bool {
        guard let (image, area) = covering(), let now = await view() else { return false }
        let scale = scale, height = barHeight, places = places.flatMap { Curtain.cut(ownCell, from: $0) }
        return await inBackground {
            guard let live = now.cropping(to: area) else { return false }
            return places.contains { place in
                let left = place.lowerBound - area.minX / scale, right = place.upperBound - area.minX / scale
                return left < -4 || right > area.width / scale + 4 || Curtain.changed(from: image, to: live, at: max(left, 0)...max(right, 0), scale: scale, height: height)
            }
        }
    }

    /// 把屏幕上这一块现在的样子盖在上面，底下怎么弹都看不见。area 以主屏左上角为原点
    func cover(_ area: CGRect) async -> Cover? {
        let local = area.offsetBy(dx: -corner.x, dy: -corner.y)
        return await patch(local).map { Cover($0, area) { Shelf.close() } }
    }

    /// 拍下单个窗口并扣出菜单照片
    func photo(of window: BarWindow) async -> MenuPhoto? {
        guard let raw = await self.window(window.id) else { return nil }
        let origin = window.frame.origin
        let scale = scale
        return await inBackground { MenuPhoto(raw, corner: origin, scale: scale) }
    }
}

extension Backstage {
    /// 哪块屏幕上刚发现盖不住。换桌面、换屏幕以前不再试，最多记一分钟：万一是看错了，不能一直不好用
    private static var leaky: [CGDirectDisplayID: (generation: Int, until: Double)] = [:]
    static func isLeaky(_ id: CGDirectDisplayID) -> Bool { leaky[id].map { $0.generation == Camera.generation && awakeTime() < $0.until } ?? false }
    /// 要在 Camera 忘掉旧相机以后调用
    static func blame(_ id: CGDirectDisplayID) { leaky[id] = (Camera.generation, awakeTime() + 60) }

    /// 正在收、还没揭开的幕布，和怎么催它
    private static var closing: [Int: () -> Void] = [:]
    private static var closings = 0
    /// 菜单栏还在动，下一场要等前面几场都揭完，最多两秒。
    /// atOnce：用户要点菜单栏上别的图标，图标一淡完就揭。不能更早：系统放出一个图标至少让它待满 0.75 秒，那时揭开就全看见了
    static func settled(atOnce: Bool = false) async {
        if atOnce { for rush in Array(closing.values) { rush() } }
        let end = awakeTime() + 2
        while !closing.isEmpty, awakeTime() < end { try? await Task.sleep(for: .milliseconds(30)) }
    }
    /// 拉上幕布。没有权限、截不到，或者期间收放过，就返回 nil。clicked：点在盖着的画面上的哪里，是不是右键。
    static func open(_ engine: FoldEngine, on screen: NSScreen?, clicked: @escaping (NSPoint, Bool) -> Void) async -> Backstage? {
        let old = engine.mode
        await settled()
        guard let screen, !isLeaky(screen.displayID), let prepared = await StageRig.prepare(on: screen, clicked: clicked) else { return nil }
        guard engine.mode == old, !engine.staged else { return nil }
        Shelf.sawInk(dark: prepared.dark)
        prepared.show()
        return start(engine, rig: prepared.rig, front: prepared.runs, old: old)
    }

    /// 拍到菜单栏上新多出来的一段，和要剪下来的范围
    struct Sighting: Sendable {
        let seen: ClosedRange<Double>
        let run: Runs.Run
        let place: ClosedRange<Double>
    }

    /// 实时剪图前看一眼：菜单栏停没停稳、图标长得变没变
    struct SteadyCheck: Sendable {
        let now: Runs
        let isSteady: Bool
        let place: ClosedRange<Double>?
        let run: Runs.Run?
    }

    /// 这张截图看得懂吗：折栏自己的图标在哪是知道的，那里得真有一个图标。
    /// 看不懂就既认不出谁露了面，也盖不住菜单栏，这时一个图标都不能放出来
    static func knows(_ runs: Runs, _ handle: NSRect?, on screen: NSRect) -> Bool {
        guard let handle, (screen.minX...screen.maxX).contains(handle.midX) else { return true }
        let x = handle.midX - screen.minX
        return isReadable(runs, width: screen.width) && runs.icons.contains { $0.start - 2 <= x && x <= $0.end + 2 }
    }
    /// 没有哪一段宽到占了小半个屏幕。有的话，那是把菜单栏的底色当成了图标
    static func isReadable(_ runs: Runs, width: Double) -> Bool { runs.list.allSatisfy { $0.width < width / 3 } }

    /// 等菜单栏不动了再拍：连着两张位置一样才算，最多一秒。
    static func still(
        _ shoot: @MainActor () async -> CGImage?,
        scale: CGFloat,
        pace: Double = 1,
        while goOn: () -> Bool = { true }
    ) async -> (CGImage, Runs)? {
        var last: (CGImage, Runs)?
        var end = awakeTime() + pace
        while goOn(), let bar = await shoot() {
            let now = await inBackground { Runs(bar, scale: scale) }
            if !goOn() { break }
            if let last, now.isStill(since: last.1), !now.icons.isEmpty { return (bar, now) }
            if last == nil { end = awakeTime() + pace }
            last = (bar, now)
            if awakeTime() > end { break }
            try? await Task.sleep(for: .milliseconds(Int(max(5, 50 * pace))))
        }
        return last
    }

    /// 等收掉的旧图标彻底淡完、画面回到 before（含最后一点淡出尾影，至少等 atLeast 秒）。
    /// 别的图标正好也变了、对不上时，等它连稳四张且过 0.3 秒。
    static func waitCleared(
        _ shoot: @MainActor () async -> CGImage?,
        scale: CGFloat,
        base: Runs,
        pace: Double,
        atLeast: Double,
        while goOn: @MainActor () -> Bool
    ) async -> Bool {
        let start = awakeTime()
        let end = start + 1.2 * pace
        var matched = 0
        var same = 0
        var last: Runs?
        while awakeTime() < end {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 30 * pace))))
            guard goOn() else { return false }
            guard let bar = await shoot() else { continue }
            let now = await inBackground { Runs(bar, scale: scale) }
            guard goOn() else { return false }
            let elapsed = awakeTime() - start
            if now.isStill(since: base) {
                matched += 1
                if matched >= 2, elapsed >= atLeast { return true }
            } else {
                matched = 0
                same = last.map(now.isStill) == true ? same + 1 : 0
                if same >= 4, elapsed >= max(atLeast, 0.30 * pace) { return true }
            }
            last = now
        }
        return goOn()
    }

    /// 等菜单栏变回拉上幕布前的样子，最多一秒。别的图标正好也变了、对不上时，等它连着四分之一秒不动：
    /// 等得太短，会把还没淡完的当成「别的图标变了」，一揭就看见它
    /// isRushed：用户等着点菜单栏上别的图标。也得看一眼再揭，慢的机器上图标会多淡一会儿，但最多再等 0.15 秒
    static func restored(_ shoot: @MainActor () async -> CGImage?, scale: CGFloat, _ front: Runs, isRushed: @MainActor () -> Bool = { false }) async {
        var end = awakeTime() + 1, wasRushed = false
        var last: Runs?
        var same = 0
        while true {
            if isRushed(), !wasRushed { wasRushed = true; end = min(end, awakeTime() + 0.15) }
            guard awakeTime() < end, let bar = await shoot() else { return }
            let now = await inBackground { Runs(bar, scale: scale) }
            if now.isStill(since: front) { return }
            same = last.map(now.isStill) == true ? same + 1 : 0
            last = now
            if same >= 8 { return }
            try? await Task.sleep(for: .milliseconds(wasRushed ? 10 : 30))
        }
    }

    /// 等菜单栏恢复原样再揭开幕布，不早于 soonest，也不会晚过两秒。只揭一次
    static func whenRestored(_ rig: StageRig, _ front: Runs, notBefore soonest: Double, lift: @escaping (String) -> Void) {
        closings += 1
        let number = closings
        var isRushed = false
        func once(_ note: String) { if closing.removeValue(forKey: number) != nil { lift(note) } }
        closing[number] = { isRushed = true }
        // 屏幕睡了之类，截图可能一直没有回音。幕布不能留在那里，到点一定撤
        let latest = Task {
            try? await Task.sleep(for: .seconds(2))
            once("没等到恢复") // 日志
        }
        Task {
            // 先等它该淡完，再看恢复没有。刚拨完开关时，截图里它会先没了，几十毫秒后又冒出来慢慢淡，早看的不作数
            try? await Task.sleep(for: .seconds(max(0, soonest - awakeTime())))
            await restored(rig.bar, scale: rig.scale, front, isRushed: { isRushed })
            once(isRushed ? "用户点了菜单栏" : "菜单栏恢复了") // 日志
            latest.cancel()
        }
    }

    /// place 左右各带了四点空白，挨着的不算。others 以这块屏幕的左上角为原点
    static func isCovered(_ place: ClosedRange<Double>, by others: [CGRect]) -> Bool {
        others.contains {
            abs($0.midY) < 40 && min($0.maxX, place.upperBound - 4) - max($0.minX, place.lowerBound + 4) > 2
        }
    }

    /// 从整条菜单栏截图里剪下图标这一段
    nonisolated static func crop(_ bar: CGImage, _ place: ClosedRange<Double>, scale: CGFloat) -> CGImage? {
        let rect = CGRect(
            x: (place.lowerBound * scale).rounded(),
            y: 0,
            width: ((place.upperBound - place.lowerBound) * scale).rounded(),
            height: CGFloat(bar.height)
        )
        return bar.cropping(to: rect)
    }

    /// 在一张截图里找比 before 多出来的那一段；如果长得还是上一个图标的样子就不算
    nonisolated static func findAdded(
        _ bar: CGImage,
        scale: CGFloat,
        before: Runs,
        icons: [ClosedRange<Double>],
        prior: [Runs.Run]
    ) -> Sighting? {
        let now = Runs(bar, scale: scale)
        guard let seen = Runs.added(before: before, after: now),
              let run = now.run(in: seen),
              !prior.contains(where: run.looksLike) else { return nil }
        return Sighting(seen: seen, run: run, place: now.span(of: icons) ?? seen)
    }

    /// 画面上多出来的这一段，和 App 自己报的位置对不对得上；对不上的等画面站稳再靠重叠兜底
    static func matchesReport(
        seen: ClosedRange<Double>,
        middle: Double,
        reported: [ClosedRange<Double>],
        isStill: Bool,
        still: Bool,
        canRead: Bool
    ) -> Bool {
        let near = reported + (reported.count > 1 ? [reported[0].lowerBound...reported[reported.count - 1].upperBound] : [])
        if near.contains(where: { abs(($0.lowerBound + $0.upperBound) / 2 - middle) < 6 }) { return true }
        guard isStill else { return false }
        return reported.isEmpty ? (still || !canRead) : reported.contains { $0.overlaps(seen) }
    }

    /// 拿这次拍到的和上一次比：位置没动、这一格的笔画也几乎没变才算站稳
    nonisolated static func checkSteady(
        _ bar: CGImage,
        scale: CGFloat,
        before: Runs,
        icons: [ClosedRange<Double>],
        lastBar: Runs?,
        sameIcons: Bool
    ) -> SteadyCheck {
        let now = Runs(bar, scale: scale)
        guard let lastBar, sameIcons, now.isStill(since: lastBar) else {
            return SteadyCheck(now: now, isSteady: false, place: nil, run: nil)
        }
        // 它报了位置，那里的笔画也得都是新冒出来的：它可能被挤没了，常驻的正好挪到那里
        let fresh = Runs.fresh(before: before, after: now), isKept = now.list.indices.contains { i in !fresh.contains(i) && icons.contains { $0.contains((now.list[i].start + now.list[i].end) / 2) } }
        let place = icons.isEmpty ? Runs.added(before: before, after: now) : isKept ? nil : now.span(of: icons)
        let run = place.flatMap { now.run(in: $0) }
        let lastRun = place.flatMap { lastBar.run(in: $0) }
        let sameLook = run.flatMap { nowRun in lastRun.map { nowRun.difference($0) < 0.03 } } ?? false
        return SteadyCheck(now: now, isSteady: sameLook, place: place, run: run)
    }

    /// 最多等 seconds 秒；超时就先返回 nil，不等卡住的那个。
    nonisolated static func askWithTimeout<T: Sendable>(
        _ seconds: Double,
        _ work: @escaping @Sendable () async -> T
    ) async -> T? {
        await withCheckedContinuation { cont in
            let done = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (T?) -> Void = { value in
                let first = done.withLock { sent -> Bool in
                    guard !sent else { return false }
                    sent = true
                    return true
                }
                if first { cont.resume(returning: value) }
            }
            let job = Task { finish(await work()) }
            Task {
                try? await Task.sleep(for: .milliseconds(Int(max(10, seconds * 1000))))
                job.cancel()
                finish(nil)
            }
        }
    }
}
