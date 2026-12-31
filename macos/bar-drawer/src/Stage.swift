// 后台：把收起来的图标在背后放出来。下方那一条显示的是它们的实时画面；点了哪个，也是背后那个真的被点开。
// 上面的菜单栏盖着一层画面（Curtain.swift），看不出变化。要「录屏」权限，没有就只显示 App 图标。
import AppKit

/// 后台拍菜单栏和盖幕布的手段。真机上接 Camera 和 Curtain，测试时换成假的。
@MainActor struct StageRig {
    var scale: CGFloat, displayID: CGDirectDisplayID, notch: Double?, corner: CGPoint, barHeight: CGFloat
    var bar: @MainActor () async -> CGImage?
    var patch: @MainActor (CGRect) async -> CGImage? = { _ in nil }
    var window: @MainActor (Int) async -> CGImage? = { _ in nil }
    var icons: @MainActor ([pid_t]) async -> [IconPresser.Icon] = { pids in await inBackground { IconPresser.icons(pids) } }
    var systemIcons: @MainActor () async -> [CGRect] = { BarReader.allowed ? await inBackground { BarReader.system() } : [] }
    var letThrough: @MainActor (Bool) -> Void = { _ in }, dropCurtains: @MainActor () -> Void = {}
    var stepAside: @MainActor (Bool) -> Void = { Shelf.stepAside($0) }, changed: @MainActor () -> Void = { Shelf.changed() }
    /// 等图标露面和退场时的时间倍率；测试时调小，避免单测拖慢
    var pace: Double = 1
}

@MainActor final class Backstage {
    /// 正在揭幕布的有几场。菜单栏还在动，下一场要等它
    private static var closing = 0
    /// 放不下、要别人让位才露得出来的，连着是哪块屏幕。记到退出为止，下次直接让
    static var needsRoom: Set<String> = []
    private let engine: FoldEngine, book: LookBook
    private var rig: StageRig
    /// 拉上幕布那一刻的菜单栏
    private let front: Runs
    /// 台上没人时的样子。读不到图标的位置时，拿它比出多了哪一段
    private var before: Runs
    private var work: Task<Void, Never>?, watcher: NSObjectProtocol?
    private(set) var isClosed = false
    /// 放出来的图标在画面上看不到变化，说明拍不到眼前这条菜单栏，已经停手
    private(set) var isBlind = false
    var isActive: Bool { !isClosed }
    /// 常驻的和折栏自己都让位了，台上只有一个。isEmpty：让位以后空着的样子也拍过了
    private var isSolo = false, isEmpty = false
    /// 已经证实相机看得到眼前这条菜单栏的变化（露面或让位都算）
    private var verified = false
    private let old: FoldEngine.Mode
    private(set) var onStage: String?
    /// 台上那个的位置和样子，真的露面了才有
    private var place: ClosedRange<Double>?, look: Runs.Run?
    /// 上一次剪之前看到的，用来知道菜单栏动没动
    private var steady: (icons: [IconPresser.Icon], bar: Runs)?
    /// 第几次换人；cleanAt 之前菜单栏还在淡入淡出，只拍照/实时剪图要等过这个点
    private var turn = 0, cleanAt = 0.0
    /// 正在换的别换了
    func interrupt() { turn += 1 }
    /// 没露出来是卡在哪，记下来排查用
    private var why = ""

    /// 拉上幕布。没有权限、截不到，或者期间收放过，就返回 nil。clicked：点在盖着的画面上的哪里，是不是右键。
    static func open(_ engine: FoldEngine, on screen: NSScreen?, clicked: @escaping (NSPoint, Bool) -> Void) async -> Backstage? {
        let old = engine.mode
        await settled()
        guard let screen, let camera = await Camera.acquire(screen), let (bar, runs) = await still({ await camera.bar() }, scale: camera.scale), let clock = runs.icons.last else { return nil }
        guard knows(runs, Shelf.anchor(), on: screen.frame) else { Trace.add("画面上找不到折栏自己，什么都不动"); return nil } // 日志
        var curtains = [Curtain(camera, bar, runs, on: screen, clicked: clicked)]
        // 每块屏幕都有自己的菜单栏，图标进进出出时都看得见，全盖上
        for other in NSScreen.screens where other != screen {
            guard let c = await Camera.acquire(other), let bar = await c.bar() else { continue }
            let scale = c.scale, runs = await inBackground { Runs(bar, scale: scale) }
            if !runs.list.isEmpty { curtains.append(Curtain(c, bar, runs, on: other, clicked: clicked)) }
        }
        for c in curtains { guard await c.refresh() else { return nil } }
        let s = camera.scale, dark = await inBackground { Runs.isDark(bar, clock, scale: s) }
        guard engine.mode == old, !engine.staged else { return nil }
        LookBook.shared.ink(dark: dark); curtains.forEach { $0.show() }
        let active = curtains
        let rig = StageRig(
            scale: camera.scale, displayID: screen.displayID,
            notch: screen.auxiliaryTopRightArea.map { $0.minX - screen.frame.minX },
            corner: CGDisplayBounds(screen.displayID).origin, barHeight: screen.menuBarHeight,
            bar: { await camera.bar() }, patch: { await camera.patch($0) }, window: { await camera.window($0) },
            letThrough: { on in active.forEach { $0.letsThrough = on } }, dropCurtains: { active.forEach { $0.drop() } }
        )
        return start(engine, rig: rig, front: runs, old: old)
    }
    /// 直接开场（测试用假的 StageRig 走这里）。
    static func start(_ engine: FoldEngine, rig: StageRig, book: LookBook? = nil, front: Runs, old: FoldEngine.Mode) -> Backstage {
        engine.staged = true; return Backstage(engine, rig, book ?? .shared, front, old)
    }
    /// 这张截图看得懂吗：折栏自己的图标在哪是知道的，那里得真有一个图标，而且不能宽到占了小半个屏幕（那是把菜单栏的底色当成了图标）。
    /// 看不懂就既认不出谁露了面，也盖不住菜单栏，这时一个图标都不能放出来
    static func knows(_ runs: Runs, _ handle: NSRect?, on screen: NSRect) -> Bool {
        guard let handle, (screen.minX...screen.maxX).contains(handle.midX) else { return true }
        let x = handle.midX - screen.minX
        return runs.list.contains { $0.start - 2 <= x && x <= $0.end + 2 && $0.width < screen.width / 3 }
    }
    /// 等前面几场都揭完，最多两秒
    static func settled() async {
        let end = awakeTime() + 2
        while closing > 0, awakeTime() < end { try? await Task.sleep(for: .milliseconds(30)) }
    }
    private init(_ engine: FoldEngine, _ rig: StageRig, _ book: LookBook, _ front: Runs, _ old: FoldEngine.Mode) {
        self.engine = engine; self.rig = rig; self.book = book; self.front = front; before = front; self.old = old
        // 插拔显示器、换了分辨率：盖着的位置已经不对了
        watcher = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }
    /// 等菜单栏不动了再拍：连着两张位置一样才算，最多一秒。
    private static func still(_ shoot: @MainActor () async -> CGImage?, scale: CGFloat, pace: Double = 1, while goOn: () -> Bool = { true }) async -> (CGImage, Runs)? {
        var last: (CGImage, Runs)?, end = awakeTime() + pace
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
    /// 等菜单栏变回拉上幕布前的样子，最多一秒。别的图标正好也变了、对不上时，等它有一阵不动。
    private static func restored(_ shoot: @MainActor () async -> CGImage?, scale: CGFloat, _ front: Runs) async {
        let end = awakeTime() + 1; var last: Runs?, same = 0
        while awakeTime() < end, let bar = await shoot() {
            let now = await inBackground { Runs(bar, scale: scale) }
            if now.isStill(since: front) { return }
            same = last.map(now.isStill) == true ? same + 1 : 0; last = now
            if same >= 4 { return }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }
    /// 菜单栏还是我摆成的样子：没收工，用户也没有另外收放
    private var isMine: Bool { !isClosed && engine.mode == (isSolo ? .solo(onStage) : onStage.map { .one($0) } ?? old) }
    private func canRead(_ id: String) -> Bool { engine.apps.first { $0.id == id }.map(engine.canPress) == true }
    /// 空着的地方放不放得下它，左右各留八点。没见过它多宽，就当放得下，先试试
    private func fits(_ id: String) -> Bool {
        guard let width = book.looks[id]?.size.width else { return true }
        return Double(width) + 16 <= front.room(notch: rig.notch)
    }

    // MARK: 下方那一条
    /// 把列着的重看一遍，再让最宽的留在台上，实时刷新。
    func play(_ ids: [String]) { work?.cancel(); work = Task { [weak self] in await self?.run(ids) } }
    func run(_ ids: [String]) async {
        func width(_ id: String) -> Double { Double(book.looks[id]?.size.width ?? 0) }
        // 最宽的先上，它多半是数字一直在变的那个，用户最想先看到
        for id in ids.sorted(by: { width($0) > width($1) }) where book.isOld(id) {
            let seen = await show(id)
            // 等的时候那一条可能已经关了，或者相机拍不到已经停手，或者用户点了别的，不能再动
            if isClosed || Task.isCancelled { return }
            if !seen { await missing(id) }
        }
        let star = ids.max { width($0) < width($1) }.flatMap { width($0) > 60 ? $0 : nil }
        if let star, onStage != star, await !show(star) {
            if !isClosed, !Task.isCancelled, isMine { onStage = nil; isSolo = false; isEmpty = false; engine.back(to: old); rig.stepAside(false) }
            return
        }
        if !isClosed, !Task.isCancelled { await stay(star) }
    }
    /// 台上这个一直留着：每秒刷新一次它的画面。
    private func stay(_ id: String?) async {
        while let id, !isClosed, !Task.isCancelled {
            if isMine, onStage == id, let picture = await cut(id), !isClosed, !Task.isCancelled { book.set(id, picture, scale: rig.scale, save: false) }
            try? await Task.sleep(for: .seconds(1))
        }
    }
    /// 用户点了它：别的先别拍了，让它上台，返回真图标。之后它一直留在台上。
    func serve(_ id: String) async -> [IconPresser.Icon]? {
        work?.cancel()
        let icons = await expose(id, still: false)
        if icons != nil, isMine, onStage == id { work = Task { [weak self] in await self?.stay(id) } }
        return icons
    }
    /// 把屏幕上这一块现在的样子盖在上面，底下怎么弹都看不见。area 以主屏左上角为原点，下同。用完要 drop()。
    func cover(_ area: CGRect) async -> Cover? { await rig.patch(area.offsetBy(dx: -rig.corner.x, dy: -rig.corner.y)).map { Cover($0, area) { Shelf.close() } } }
    func photo(of window: BarWindow) async -> MenuPhoto? {
        guard let raw = await rig.window(window.id) else { return nil }
        let corner = window.frame.origin, scale = rig.scale; return await inBackground { MenuPhoto(raw, corner: corner, scale: scale) }
    }
    /// 点真图标时让鼠标穿过幕布
    func letThrough(_ on: Bool) { rig.letThrough(on) }

    /// 没有权限替用户点时：让它上台，返回真图标正中间的位置（CGEvent 那套坐标）。
    func bring(_ id: String) async -> CGPoint? {
        work?.cancel()
        guard await expose(id) != nil, let place else { return nil }
        return CGPoint(x: rig.corner.x + (place.lowerBound + place.upperBound) / 2, y: rig.corner.y + rig.barHeight / 2)
    }

    // MARK: 排列页
    /// 一个个单独拍。返回拍过的；中途被打断，剩下的下次再拍。
    func portraits(_ ids: [String], _ progress: (Int) -> Void) async -> [String] {
        var done: [String] = []
        for id in ids.sorted(by: { a, _ in engine.settings.arrangement.zone(of: a) != .keep }) {
            // 菜单栏正展开着：要拍的已经在上面了，全收起来才看得出多了谁
            if old != .folded { turn += 1; guard await clear(turn) else { break } }
            let seen = await show(id)
            guard isMine else { break }
            if !seen { await missing(id) }
            done.append(id); progress(done.count)
        }
        return done
    }

    /// 放出来也没看到。没证实相机能拍到眼前菜单栏、或对方自己报得出图标，都不记成空白
    private func missing(_ id: String) async {
        guard verified else { return }
        if canRead(id) { if await icons(id)?.isEmpty == true { book.missing(id, sure: true) } } else { book.missing(id, sure: false) }
    }
    /// 第一个图标放出来后画面上看不到变化：说明拍不到眼前这条菜单栏，立刻停手、恢复原状。
    private func giveUp() {
        isBlind = true; Camera.invalidate() // 可能是缓存的相机拍着旧画面，下次重新找
        Trace.add("拍不到眼前这条菜单栏，停手并放回图标")
        close(immediately: true)
    }

    // MARK: 上台
    /// 让这一个上台，拍下来。没有图标可拍是 false。
    private func show(_ id: String) async -> Bool { isClosed ? false : await expose(id) != nil }
    /// 让它真的露出来，返回真图标，从左到右（没有权限读的是空的）。放不下，就请常驻的和折栏自己先让位；还露不出来是 nil。
    /// still：等淡入淡出完，拍一张清楚的。用户等着点开时不用等。
    private func expose(_ id: String, still: Bool = true) async -> [IconPresser.Icon]? {
        guard isMine, !Task.isCancelled else { return nil }
        if onStage == id, look != nil { return await icons(id) } // 已经在台上
        let key = "\(rig.displayID)/\(id)", alone = isSolo || Self.needsRoom.contains(key) || !fits(id) || engine.settings.arrangement.zone(of: id) == .keep
        turn += 1
        let start = awakeTime(), mine = turn
        for room in alone ? [true] : [false, true] {
            if room, await !clear(mine) { if mine == turn, isMine, !Task.isCancelled { giveUp() }; return nil }
            // 只为拍照换人时先收掉旧图标、等回到 before 再放新的，避免淡出残影叠进新图标；用户点开(still: false)不等
            if still, onStage != nil, onStage != id { guard await vacate(mine) else { return nil } }
            // 上一个可能还没拍成就被打断了，所以它以前的样子也拿来认
            let prior = onStage == id ? [] : [look, onStage.flatMap { book.faces[$0] }].compactMap { $0 }
            onStage = id; isSolo = room; place = nil; look = nil; steady = nil
            cleanAt = max(cleanAt, awakeTime() + 0.30 * rig.pace)
            if room { engine.solo(id) } else { engine.reveal(id) }
            if let icons = await appear(id, mine, within: room ? 1 : 0.5, still: still, after: prior) { if room { Self.needsRoom.insert(key) }; Trace.add("\(id) 露出来了\(room ? "，别人都让了位" : "")，\(Trace.ms(start))，\(icons.count) 个图标"); return icons }
            Trace.add("\(id) \(room ? "让了位也" : "")没露出来，\(Trace.ms(start))：\(why)")
            guard mine == turn, isMine, onStage == id, !Task.isCancelled else { return nil }
            // 上回让了位也没有的，这次它自己也说没有，就不折腾了
            if verified, book.blank[id] != nil, await icons(id)?.isEmpty != false { break }
        }
        // 还没在截图里看到过任何变化，放出来的第一个也没变化：说明拍不到眼前这条菜单栏，立刻停手
        if !verified { giveUp() }
        return nil
    }
    /// 收掉台上旧图标并等画面回到 before（含 alpha 降到 40 以下后的最后尾影，至少等 200ms）。
    private func vacate(_ mine: Int) async -> Bool {
        onStage = nil; place = nil; look = nil; steady = nil
        let start = awakeTime(), end = start + 1.0 * rig.pace, scale = rig.scale, base = before
        cleanAt = max(cleanAt, start + 0.25 * rig.pace)
        if isSolo { engine.solo(nil) } else { engine.back(to: old) }
        var matched = 0, same = 0, last: Runs?
        while awakeTime() < end {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 30 * rig.pace))))
            guard mine == turn, isMine, onStage == nil, !Task.isCancelled else { return false }
            guard let bar = await rig.bar() else { continue }
            let now = await inBackground { Runs(bar, scale: scale) }
            guard mine == turn, isMine, onStage == nil, !Task.isCancelled else { return false }
            let elapsed = awakeTime() - start
            if now.isStill(since: base) { matched += 1; if matched >= 2, elapsed >= 0.22 * rig.pace { return true } }
            else { matched = 0; same = last.map(now.isStill) == true ? same + 1 : 0; if same >= 4, elapsed >= 0.30 * rig.pace { return true } }
            last = now
        }
        return mine == turn && isMine && onStage == nil && !Task.isCancelled
    }
    /// 常驻的和折栏自己都让位，拍一张空的，好认出后来多了谁。
    private func clear(_ mine: Int) async -> Bool {
        if isEmpty { return true }
        onStage = nil; place = nil; look = nil; steady = nil; isSolo = true
        rig.stepAside(true); engine.solo(nil)
        try? await Task.sleep(for: .milliseconds(Int(max(10, 150 * rig.pace)))) // 开关拨了，图标要过一会儿才动
        guard mine == turn, isMine, let (_, now) = await Self.still(rig.bar, scale: rig.scale, pace: rig.pace, while: { mine == turn }), mine == turn, isMine, onStage == nil, !Task.isCancelled else { return false }
        if !now.isStill(since: front) { verified = true }
        before = now; isEmpty = true; return true
    }
    /// 它自己报的图标，不管真露着还是藏着
    private func icons(_ id: String) async -> [IconPresser.Icon]? {
        let pids = (engine.processes[id] ?? []).map(\.pid), icons = canRead(id) ? await rig.icons(pids) : []
        return isMine && onStage == id && !Task.isCancelled ? icons : nil
    }
    private func spans(_ icons: [IconPresser.Icon]) -> [ClosedRange<Double>] { icons.map { ($0.frame.minX - rig.corner.x)...($0.frame.maxX - rig.corner.x) } }

    /// 等它真的露面，拍下来。藏着的图标也会报一个旧位置，光问它自己不作数：要画面上真的多出来一个，而且就在它报的地方。
    /// 真机上最慢 150 毫秒就回来，淡入还要一会儿。prior：上一个的样子，换人后头一会儿画面上还是它。
    private func appear(_ id: String, _ mine: Int, within seconds: Double, still: Bool, after prior: [Runs.Run]) async -> [IconPresser.Icon]? {
        var end = awakeTime() + seconds * rig.pace, last: Runs.Run?
        why = "没拍到画面"
        let scale = rig.scale, before = before
        while awakeTime() < end {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 20 * rig.pace))))
            guard let icons = await icons(id) else { why = "被打断"; return nil }
            let bar = await rig.bar()
            guard mine == turn, isMine, onStage == id, !Task.isCancelled else { why = "被打断"; return nil }
            guard let bar else { continue }
            let all = spans(icons)
            let hit: (seen: ClosedRange<Double>, run: Runs.Run, place: ClosedRange<Double>)? = await inBackground {
                let now = Runs(bar, scale: scale)
                guard let seen = Runs.added(before: before, after: now), let run = now.run(in: seen), !prior.contains(where: run.looksLike) else { return nil }
                return (seen, run, now.span(of: all) ?? seen)
            }
            guard mine == turn, isMine, onStage == id, !Task.isCancelled else { why = "被打断"; return nil }
            guard let hit else { why = "画面上没多东西"; last = nil; continue }
            let seen = hit.seen, run = hit.run
            verified = true
            if last == nil { end = max(end, awakeTime() + 0.7 * rig.pace) } // 已经露头了，多等一会儿让它站稳
            let isStill = last.map { abs($0.start - run.start) < 1 && abs($0.end - run.end) < 1 && $0.difference(run) < 0.03 } ?? false, middle = (run.start + run.end) / 2
            last = run
            if still, !isStill || awakeTime() < cleanAt { why = "还在动"; continue }
            // 它报的位置和画面对上了，马上就算；对不上的等画面站稳。报的位置会慢一拍
            let near = all + (all.count > 1 ? [all[0].lowerBound...all[all.count - 1].upperBound] : [])
            guard near.contains(where: { abs(($0.lowerBound + $0.upperBound) / 2 - middle) < 6 }) || isStill && (all.isEmpty ? still || !canRead(id) : all.contains { $0.overlaps(seen) }) else { why = "多出来的在 \(Int(seen.lowerBound))–\(Int(seen.upperBound))，它说在 \(all.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" })"; continue }
            let place = hit.place
            if still, await !isClear(place) { why = "被系统的图标压着"; continue }
            guard mine == turn, isMine, onStage == id, !Task.isCancelled else { why = "被打断"; return nil }
            self.place = place; look = run
            if still, let picture = await inBackground({ Self.crop(bar, place, scale: scale) }), mine == turn, isMine, onStage == id, !Task.isCancelled {
                book.set(id, picture, scale: scale, save: true)
            }
            return icons
        }
        return nil
    }
    /// 剪下台上那个现在的样子。要等菜单栏不动、旧图标彻底淡完再剪：刚直接换人时，旧图标约 200ms 才淡完、新图标约 250ms 才站稳。
    private func cut(_ id: String) async -> CGImage? {
        let wait = cleanAt - awakeTime()
        if wait > 0 { try? await Task.sleep(for: .milliseconds(Int((wait * 1000).rounded(.up)))) }
        guard isMine, onStage == id, !Task.isCancelled else { return nil }
        let end = awakeTime() + 0.9 * rig.pace, scale = rig.scale, before = before
        while look != nil, awakeTime() < end, let icons = await icons(id), let bar = await rig.bar(), isMine, onStage == id, !Task.isCancelled {
            let last = steady, all = spans(icons)
            let res = await inBackground { () -> (now: Runs, isSteady: Bool, place: ClosedRange<Double>?, run: Runs.Run?) in
                let now = Runs(bar, scale: scale)
                guard let last, last.icons == icons, now.isStill(since: last.bar) else { return (now, false, nil, nil) }
                let place = now.span(of: all) ?? (icons.isEmpty ? Runs.added(before: before, after: now) : nil)
                let run = place.flatMap { now.run(in: $0) }
                let sameLook = run.flatMap { r in place.flatMap { last.bar.run(in: $0) }.map { r.difference($0) < 0.03 } } ?? false
                return (now, sameLook, place, run)
            }
            guard isMine, onStage == id, !Task.isCancelled else { return nil }
            steady = (icons, res.now)
            guard res.isSteady else { try? await Task.sleep(for: .milliseconds(Int(max(5, 40 * rig.pace)))); continue }
            guard let place = res.place, await isClear(place), isMine, onStage == id, !Task.isCancelled else { return nil }
            self.place = place; look = res.run ?? look
            return await inBackground { Self.crop(bar, place, scale: scale) }
        }
        return nil
    }
    /// 系统自己的图标没有压在这一段上。读不到就当没有
    private func isClear(_ place: ClosedRange<Double>) async -> Bool {
        let others = await rig.systemIcons()
        return !Self.isCovered(place, by: others.map { $0.offsetBy(dx: -rig.corner.x, dy: -rig.corner.y) })
    }
    /// place 左右各带了四点空白，挨着的不算。others 以这块屏幕的左上角为原点
    static func isCovered(_ place: ClosedRange<Double>, by others: [CGRect]) -> Bool {
        others.contains { abs($0.midY) < 40 && min($0.maxX, place.upperBound - 4) - max($0.minX, place.lowerBound + 4) > 2 }
    }
    private nonisolated static func crop(_ bar: CGImage, _ place: ClosedRange<Double>, scale: CGFloat) -> CGImage? {
        bar.cropping(to: CGRect(x: (place.lowerBound * scale).rounded(), y: 0, width: ((place.upperBound - place.lowerBound) * scale).rounded(), height: CGFloat(bar.height)))
    }

    // MARK: 收工
    private func finish() {
        isClosed = true; work?.cancel(); work = nil; engine.staged = false
        if let watcher { NotificationCenter.default.removeObserver(watcher) }; watcher = nil
    }
    /// 先把图标收回去，等菜单栏恢复原样再揭开幕布，最后做 then。immediately：不再等截图恢复，立刻撤幕布。
    func close(immediately: Bool = false, then: @escaping () -> Void = {}) {
        guard !isClosed else { return then() }
        let mine = isMine, touched = (mine && engine.mode != old) || isSolo
        finish()
        let drop = rig.dropCurtains; rig.dropCurtains = {}; rig.letThrough = { _ in }
        // 只收自己放出来的。用户已经点开了别的，就别动
        if mine, engine.mode != old { engine.back(to: old) }
        if isSolo { rig.stepAside(false) }
        if immediately || !touched {
            drop(); Trace.add("揭开幕布，\(immediately ? "立刻撤掉" : "没动过图标")"); rig.changed(); return then() // 日志
        }
        Self.closing += 1
        let start = awakeTime()
        var isLifted = false
        func lift(_ note: String) {
            guard !isLifted else { return }
            isLifted = true; drop(); Self.closing -= 1; Trace.add("揭开幕布，\(note)，\(Trace.ms(start))"); rig.changed(); then()
        }
        let shoot = rig.bar, scale = rig.scale, front = front, soonest = start + 0.3 * rig.pace
        Task {
            await Self.restored(shoot, scale: scale, front)
            // 被盖住的图标系统不一定还画着，拍到「没了」不作数。它淡出要 0.2 秒，揭早了就看得见它在闪
            try? await Task.sleep(for: .seconds(max(0, soonest - awakeTime())))
            lift("菜单栏恢复了") // 日志
        }
        // 屏幕睡了之类，截图可能一直没有回音。幕布不能留在那里，到点一定撤
        Task { try? await Task.sleep(for: .seconds(2)); lift("没等到恢复") } // 日志
    }
    /// 台上那个的面板还开着，不能收：揭开幕布，把它留在菜单栏上，等面板关了由引擎来收。panels 是开着的面板。
    func leave(_ panels: Set<Int>) {
        guard !isClosed else { return }
        finish()
        if isSolo { rig.stepAside(false); if let onStage { engine.reveal(onStage) } }
        engine.baseline.subtract(panels); engine.used = !panels.isEmpty
        let drop = rig.dropCurtains; rig.dropCurtains = {}; rig.letThrough = { _ in }
        drop()
    }
}
