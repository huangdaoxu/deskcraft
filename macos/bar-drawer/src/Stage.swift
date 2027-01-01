// 后台：把收起来的图标在背后放出来。下方那一条显示的是它们的实时画面；点了哪个，也是背后那个真的被点开。
// 上面的菜单栏盖着一层画面（Curtain.swift），看不出变化。要「录屏」权限，没有就只显示 App 图标。
// 拍图、认图和搭真机幕布的纯手段放在 StageRig.swift 里。
import AppKit

@MainActor final class Backstage {
    /// 放不下、要别人让位才露得出来的，连着是哪块屏幕。记到退出为止，下次直接让
    static var needsRoom: Set<String> = []
    /// 让了位还要按系统的「«」才露得出来的
    static var needsArrow: Set<String> = []
    let engine: FoldEngine, book: LookBook
    var rig: StageRig
    /// 拉上幕布那一刻的菜单栏
    let front: Runs
    /// 台上没人时的样子。读不到图标的位置时，拿它比出多了哪一段
    var before: Runs
    private var work: Task<Void, Never>?, watcher: NSObjectProtocol?
    private(set) var isClosed = false
    /// 放出来的图标在画面上看不到变化，说明拍不到眼前这条菜单栏，已经停手
    private(set) var isBlind = false
    var isActive: Bool { !isClosed }
    /// 常驻的和折栏自己都让位了，台上只有一个。isEmpty：让位以后空着的样子也拍过了
    var isSolo = false, isEmpty = false
    /// 刚刚那次收放是菜单栏收着时做的，没有画面可以对照。之后只要正常收放过一次，就不算了
    var wentUnseen = false
    /// 已经证实相机看得到眼前这条菜单栏的变化（露面或让位都算）；头一个露面时，也核对过幕布盖得住
    var verified = false, isProven = false
    let old: FoldEngine.Mode
    /// 上次收放完，引擎真正摆成的样子。和现在对不上，就是用户另外收放过了
    private var posed: FoldEngine.Mode
    let born: (writes: Int, at: Double) // 开场时拨过几次开关，是什么时候
    var onStage: String?
    /// 成批在台上时各图标的位置和样子（见 StageCrowd.swift）
    var crowd = CrowdState()
    /// 这次打开期间成批对不上的组合，不再反复重试，直接留给老路
    var badCrowds: Set<Set<String>> = []
    /// 台上那个的位置和样子，真的露面了才有
    var place: ClosedRange<Double>?, look: Runs.Run?
    /// 上一次剪之前看到的，用来知道菜单栏动没动
    var steady: (icons: [IconPresser.Icon], bar: Runs)?
    /// 第几次换人；等的时候用户可能又点了别的，号变了就停手
    var turn = 0 { didSet { stale.set(); stale = Flag() } }
    /// 这一轮作废没有。已经交给后台去做的事，动手前看一眼它
    private(set) var stale = Flag()
    /// 这个时间之前菜单栏还在淡入淡出，只拍照或实时剪图要等过这个点
    var cleanAt = 0.0
    /// 台上这个是什么时候放出来的
    var shownAt = -1.0
    /// 现在收掉台上这个，多久以后才真的看不见。淡出要 0.2 秒；而且系统放出一个图标，至少让它待满 0.75 秒，提前收也没用
    var fade: Double { max(0.3 * rig.pace, (onStage == nil && crowd.ids.isEmpty) ? 0 : shownAt + 0.85 * rig.pace - awakeTime()) }
    /// 没露出来是卡在哪，记下来排查用
    private var why = ""
    /// 别人都让了位还是放不下，被系统收进了「«」，已经替用户按过它了
    var isSpilled = false, askedAt = 0.0
    /// 这一场里替用户翻开过「«」，收尾时看看要不要合上
    var didSpill = false
    /// 画面上见过「«」：没露出来是因为放不下，不是没有图标
    var sawArrow = false
    /// 正在换的别换了
    func interrupt() { turn += 1 }

    /// 直接开场（测试用假的 StageRig 走这里）。
    static func start(_ engine: FoldEngine, rig: StageRig, book: LookBook? = nil, front: Runs, old: FoldEngine.Mode) -> Backstage {
        engine.staged = true
        return Backstage(engine, rig, book ?? .shared, front, old)
    }
    private init(_ engine: FoldEngine, _ rig: StageRig, _ book: LookBook, _ front: Runs, _ old: FoldEngine.Mode) {
        self.engine = engine
        self.rig = rig
        self.book = book
        self.front = front
        before = front
        (self.old, posed) = (old, old); born = (engine.writes, awakeTime())
        // 插拔显示器、换了分辨率：盖着的位置已经不对了
        watcher = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    /// 菜单栏还是我摆成的样子：没收工，用户也没有另外收放
    var isMine: Bool { !isClosed && engine.mode == posed }
    /// 收放图标只走这里，请常驻的和折栏自己让位也在这里。返回 false 就是没动成，别往下做了：
    /// 已经收工、被取消、不归我管了，什么都不动，不然会把折栏自己收走；引擎没照办（那个刚被改成常驻，或者暂停了），全部恢复原样
    func pose(_ mode: FoldEngine.Mode) -> Bool {
        guard isMine, !Task.isCancelled else { return false }
        wentUnseen = false
        switch mode { case .solo, .some(_, solo: true): if !isSolo { isSolo = true; rig.stepAside(true) }; default: break }
        switch mode {
        case .one(let id): engine.reveal(id)
        case .some(let ids, let solo): engine.reveal(ids, solo: solo)
        case .solo(let id): engine.solo(id)
        default: engine.back(to: mode)
        }
        posed = engine.mode
        if posed != mode { Trace.add("没照着收放，恢复原样"); retreat() }
        return posed == mode
    }
    /// 台上清空，恢复原样。幕布还盖着
    func retreat() {
        clearSlot()
        if isSolo { (isSolo, isEmpty, wentUnseen, before) = (false, false, false, front); rig.stepAside(false) }
        engine.back(to: old); posed = engine.mode
    }
    /// 这一轮换人还没被打断，台上还是预期的那个
    func stillOn(_ id: String?, _ mine: Int? = nil) -> Bool { (mine == nil || mine == turn) && isMine && onStage == id && !Task.isCancelled }
    func canRead(_ id: String) -> Bool { engine.apps.first { $0.id == id }.map(engine.canPress) == true }
    /// 空着的地方放不放得下它，左右各留八点。没见过它多宽，就当放得下，先试试
    private func fits(_ id: String) -> Bool {
        guard let width = book.looks[id]?.size.width else { return true }
        return Double(width) + 16 <= front.room(notch: rig.notch)
    }
    /// 台上清空。刚收掉的还要淡一会儿，记下来，幕布不能早于那时揭开
    func clearSlot() {
        if onStage != nil || !crowd.ids.isEmpty { cleanAt = max(cleanAt, awakeTime() + fade) }
        (onStage, place, look, steady, crowd) = (nil, nil, nil, nil, CrowdState())
    }
    private func takeCurtains() -> () -> Void {
        let drop = rig.dropCurtains
        rig.dropCurtains = {}
        rig.letThrough = { _ in }
        return drop
    }

    // MARK: 下方那一条
    /// 把列着的重看一遍，再让最宽的留在台上，实时刷新。
    func play(_ ids: [String]) {
        work?.cancel()
        work = Task { [weak self] in await self?.run(ids) }
    }
    func run(_ ids: [String]) async {
        func width(_ id: String) -> Double { book.width(of: id) ?? 0 }
        let seen = await outsiders(ids)
        if isClosed || Task.isCancelled { return }
        if let seen { engine.sawOutside(seen) }
        let ids = ids.filter { !engine.outside.contains($0) }
        await runCrowd(ids)
        if isClosed || Task.isCancelled { return }
        // 最宽的先上，它多半是数字一直在变的那个，用户最想先看到
        for id in ids.sorted(by: { width($0) > width($1) }) where book.isOld(id) {
            let seen = await showWhenBack(id)
            // 等的时候那一条可能已经关了，或者相机拍不到已经停手，或者用户点了别的，不能再动
            if isClosed || Task.isCancelled { return }
            if !seen { await missing(id) }
        }
        let star = ids.max { width($0) < width($1) }.flatMap { width($0) > 60 ? $0 : nil }
        await keepStar(star)
        if !isClosed, !Task.isCancelled, star == nil || onStage == star { await stay(star) }
    }
    /// 台上这个一直留着：每秒刷新一次它的画面。
    private func stay(_ id: String?) async {
        while let id, !isClosed, !Task.isCancelled {
            // 菜单栏收着时拍不到，别白拍
            if stillOn(id), await !rig.isAway(), let picture = await cut(id), !isClosed, !Task.isCancelled {
                book.set(id, picture, scale: rig.scale, save: false)
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }
    /// 用户点了它：别的先别拍了，让它上台，返回真图标。之后它一直留在台上。
    func serve(_ id: String) async -> [IconPresser.Icon]? {
        work?.cancel()
        let icons = await expose(id, still: false)
        if icons != nil, stillOn(id) {
            work = Task { [weak self] in await self?.stay(id) }
        }
        return icons
    }
    /// 把屏幕上这一块现在的样子盖在上面，底下怎么弹都看不见。area 以主屏左上角为原点，下同。用完要 drop()。
    func cover(_ area: CGRect) async -> Cover? { await rig.cover(area) }
    func photo(of window: BarWindow) async -> MenuPhoto? { await rig.photo(of: window) }
    /// 让鼠标穿过盖着的画面，或者不让。哪个线程都能叫，按叫的先后生效
    static func through(_ stage: Backstage?) -> @Sendable (Bool) -> Void { { on in DispatchQueue.main.async { stage?.rig.letThrough(on) } } }
    /// 没有权限替用户点时：让它上台，返回真图标正中间的位置（CGEvent 那套坐标）。
    func bring(_ id: String) async -> CGPoint? {
        work?.cancel()
        guard await expose(id) != nil, let place else { return nil }
        return CGPoint(x: rig.corner.x + (place.lowerBound + place.upperBound) / 2, y: rig.corner.y + rig.barHeight / 2)
    }

    /// 拍不到眼前这条菜单栏，或者盖不住它：立刻停手、恢复原状。
    func giveUp(_ reason: String = "拍不到眼前这条菜单栏") { // 日志
        isBlind = true
        Camera.invalidate() // 可能是留着的相机拍着旧画面，下次重新找
        Trace.add("\(reason)，停手并放回图标")
        close(immediately: true)
    }

    // MARK: 上台
    /// 让这一个上台，拍下来。没有图标可拍是 false。
    func show(_ id: String) async -> Bool { isClosed ? false : await expose(id) != nil }
    /// 让它真的露出来，返回真图标，从左到右（没有权限读的是空的）。放不下，就请常驻的和折栏自己先让位；还露不出来是 nil。
    /// still：等淡入淡出完，拍一张清楚的。用户等着点开时不用等。
    private func expose(_ id: String, still: Bool = true) async -> [IconPresser.Icon]? {
        guard isMine, !Task.isCancelled else { return nil }
        if onStage == id, look != nil { return await icons(id) } // 已经在台上
        let asked = turn
        if !still, let ready = await serveFromCrowd(id) { return ready }
        // 上一个是菜单栏收着时直接按的：现在就算它滑回来了，也照样直接按，不为了重拍让用户等
        if !still, wentUnseen { return await exposeUnseen(id) }
        if await isAway() { return still || asked != turn ? nil : await exposeUnseen(id) }
        guard asked == turn, isMine, !Task.isCancelled else { return nil } // 等的时候用户可能又改主意了
        let key = "\(rig.displayID)/\(id)"
        let alone = isSolo || Self.needsRoom.contains(key) || !fits(id) || engine.settings.arrangement.zone(of: id) == .keep
        turn += 1
        let mine = turn, start = awakeTime()
        for room in alone ? [true] : [false, true] {
            if room, case let isClear = await clear(mine), isClear != true {
                guard mine == turn, isMine, !Task.isCancelled else { return nil }
                if isClear == nil, !still { return await exposeUnseen(id) }
                if isClear == false { giveUp() }
                return nil
            }
            // 只为拍照换人时先收掉旧图标、等回到 before 再放新的，避免淡出残影叠进新图标；用户点开不等
            if still, !crowd.ids.isEmpty || (onStage != nil && onStage != id) {
                guard await vacate(mine) else { return nil }
            }
            // 正在淡掉的别人长什么样，免得认成它。上一个可能还没拍成就被打断了，所以以前的样子也拿来认
            let others = crowd.ids.union([onStage].compactMap { $0 }).subtracting([id])
            let prior = others.flatMap { [crowd.looks[$0], book.faces[$0]].compactMap { $0 } } + (onStage == id ? [] : [look].compactMap { $0 })
            // 后台正好在放它：接着等，不从头再来
            let since = onStage == id && posed == (room ? .solo(id) : .one(id)) ? shownAt : awakeTime()
            clearSlot()
            (onStage, shownAt) = (id, since)
            cleanAt = max(cleanAt, shownAt + 0.30 * rig.pace)
            guard pose(room ? .solo(id) : .one(id)) else { return nil }
            if let icons = await appear(id, mine, within: room ? 1 : 0.5, still: still, after: prior) {
                if room, !alone || !fits(id) { Self.needsRoom.insert(key) } // 别人正好让着位时放的，不算
                Trace.add("\(id) 露出来了\(room ? "，别人都让了位" : "")，\(Trace.ms(start))，\(icons.count) 个图标，在 \(place.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" } ?? "")")
                return icons
            }
            Trace.add("\(id) \(room ? "让了位也" : "")没露出来，\(Trace.ms(start))：\(why)")
            guard stillOn(id, mine) else { return nil }
            if await isAway() { return still || mine != turn ? nil : await exposeUnseen(id) }
            guard stillOn(id, mine) else { return nil }
            // 上回让了位也没有的，这次它自己也说没有，就不折腾了
            if verified, book.blank[id] != nil, await icons(id)?.isEmpty != false { break }
        }
        // 还没在截图里看到过任何变化，放出来的第一个也没变化：说明拍不到眼前这条菜单栏，立刻停手
        if !verified { giveUp() }
        return nil
    }
    /// 收掉台上旧图标并等画面回到 before。
    func vacate(_ mine: Int) async -> Bool {
        let fade = fade
        clearSlot()
        guard pose(isSolo ? .solo(nil) : old) else { return false }
        return await Self.waitCleared(rig.bar, scale: rig.scale, base: before, pace: rig.pace, atLeast: fade - 0.07 * rig.pace) { self.stillOn(nil, mine) }
    }
    /// 常驻的和折栏自己都让位，拍一张空的，好认出后来多了谁。false：拍不到。nil：菜单栏自己收走了，或者被打断
    func clear(_ mine: Int) async -> Bool? {
        guard mine == turn, isMine, !Task.isCancelled else { return nil }
        if isEmpty { return true }
        clearSlot()
        guard pose(.solo(nil)) else { return nil }
        // 开关拨了，图标要过一会儿才动；刚放出来就收掉的，最长要 0.85 秒才淡完。底图里还有它们，后面就认不出谁是新来的
        try? await Task.sleep(for: .milliseconds(Int(max(10, 200 * rig.pace, (cleanAt - awakeTime()) * 1000))))
        guard stillOn(nil, mine) else { return nil }
        let shot = await Self.still(rig.bar, scale: rig.scale, pace: rig.pace, while: { mine == turn })
        guard stillOn(nil, mine) else { return nil }
        // 拍到空的，不能拿来当底。菜单栏正在滑或者收走了，就不算拍不到
        guard let now = shot?.1, !now.icons.isEmpty else { return await rig.isResting() ? false : nil }
        if !now.isStill(since: front) { verified = true }
        // 少了哪几段。只比幕布管的那一截：一截屏系统就亮紫点，时钟跟着挪三点，它在幕布外面，挪了也不是没盖住。
        // 折栏自己那一格是幕布单独画的，也不比
        let span = front.changing(notch: rig.notch)
        let gone = front.list.filter { old in span.contains((old.start + old.end) / 2) && !now.list.contains { abs($0.start - old.start) < 2 } }.map { $0.start...$0.end }.filter { !(front.handle.map($0.contains) ?? false) }
        guard await leaks(gone) == false, stillOn(nil, mine) else { return nil }
        before = now
        isEmpty = true
        return true
    }
    /// 它自己报的图标，不管真露着还是藏着
    func icons(_ id: String) async -> [IconPresser.Icon]? {
        let pids = (engine.processes[id] ?? []).map(\.pid)
        let list = canRead(id) ? await rig.icons(pids) : []
        return stillOn(id) ? list : nil
    }
    /// 等它真的露面，拍下来。藏着的图标也会报一个旧位置，光问它自己不作数：要画面上真的多出来一个，而且就在它报的地方。
    /// 真机上最慢 150 毫秒就回来，淡入还要一会儿。prior：上一个的样子，换人后头一会儿画面上还是它。
    private func appear(_ id: String, _ mine: Int, within seconds: Double, still: Bool, after prior: [Runs.Run]) async -> [IconPresser.Icon]? {
        var end = awakeTime() + seconds * rig.pace
        var last: Runs.Run?
        (why, isSpilled, sawArrow) = ("没拍到画面", false, false) // 日志
        let (scale, base) = (rig.scale, before)
        while awakeTime() < end {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 20 * rig.pace))))
            guard let icons = await icons(id) else { why = "被打断"; return nil }
            let bar = await rig.bar()
            guard stillOn(id, mine) else { why = "被打断"; return nil }
            guard let bar else { if await isAway() { why = "菜单栏自己收走了"; return nil } else { continue } }
            let all = rig.spans(of: icons)
            let (hit, others) = await inBackground { () -> (Sighting?, Runs?) in
                let hit = Self.findAdded(bar, scale: scale, before: base, icons: all, prior: prior)
                return (hit, hit == nil ? Runs(bar, scale: scale) : nil)
            }
            guard stillOn(id, mine) else { why = "被打断"; return nil }
            if hit == nil, await isStuck(id) {
                guard isSolo, stillOn(id, mine) else { why = "放不下，系统把它收进了「«」"; return nil } // 日志
                end = awakeTime() + rig.pace
            }
            guard let hit else {
                if others?.icons.contains(where: \.isChevron) == true { sawArrow = true }
                why = "画面上没多东西。底图 \(Self.note(scale, base))；现在 \(others.map { Self.note(scale, $0) } ?? "")；它说在 \(all.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" })"; last = nil // 日志
                if await isAway() { return nil } else { continue }
            }
            verified = true
            if last == nil { end = max(end, awakeTime() + 0.7 * rig.pace) } // 已经露头了，多等一会儿让它站稳
            let isStill = last.map { abs($0.start - hit.run.start) < 1 && abs($0.end - hit.run.end) < 1 && $0.difference(hit.run) < 0.03 } ?? false
            let middle = (hit.run.start + hit.run.end) / 2
            last = hit.run
            if still, !isStill || awakeTime() < cleanAt { why = "还在动"; continue }
            // 它报的位置和画面对上了，马上就算；对不上的等画面站稳。报的位置会慢一拍。按过「«」的，占的本来就是别人的地方
            guard Self.matchesReport(seen: hit.seen, middle: middle, reported: all, isTaken: hit.isTaken && !isSpilled, isStill: isStill, still: still, canRead: canRead(id)) else {
                why = "多出来的在 \(Int(hit.seen.lowerBound))–\(Int(hit.seen.upperBound))，它说在 \(all.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" })"
                continue
            }
            if still, !isSpilled, await !rig.isClear(hit.place) { why = "被系统的图标压着"; continue }
            if !isProven, await leaks([hit.place]) != false { why = "看不出盖没盖住"; return nil }
            guard stillOn(id, mine) else { why = "被打断"; return nil }
            isProven = true
            (place, look) = (hit.place, hit.run)
            guard still, let picture = await inBackground({ Self.crop(bar, hit.place, scale: scale) }), stillOn(id, mine) else { return icons }
            book.set(id, picture, scale: scale, save: true)
            return icons
        }
        return nil
    }
    /// 剪下台上那个现在的样子。要等菜单栏不动、旧图标彻底淡完再剪：直接换人时旧图标约 0.2 秒才淡完，新图标约 0.25 秒才站稳。
    private func cut(_ id: String) async -> CGImage? {
        let wait = cleanAt - awakeTime()
        if wait > 0 { try? await Task.sleep(for: .milliseconds(Int((wait * 1000).rounded(.up)))) }
        guard stillOn(id) else { return nil }
        let end = awakeTime() + 0.9 * rig.pace
        let (scale, base) = (rig.scale, before)
        while look != nil, awakeTime() < end, let icons = await icons(id), let bar = await rig.bar(), stillOn(id) {
            let all = rig.spans(of: icons)
            let sameIcons = steady?.icons == icons, lastBar = steady?.bar
            let check = await inBackground { Self.checkSteady(bar, scale: scale, before: base, icons: all, lastBar: lastBar, sameIcons: sameIcons) }
            guard stillOn(id) else { return nil }
            steady = (icons, check.now)
            guard check.isSteady else {
                try? await Task.sleep(for: .milliseconds(Int(max(5, 40 * rig.pace))))
                continue
            }
            guard let place = check.place, isSpilled ? true : await rig.isClear(place), stillOn(id) else { return nil }
            // 同一批的别人还在台上：剪下来的得真是它自己
            if crowd.ids.count > 1, check.run.map({ Self.isOwn($0, at: place, id, in: crowd) }) != true { return nil }
            (self.place, look) = (place, check.run ?? look)
            return await inBackground { Self.crop(bar, place, scale: scale) }
        }
        return nil
    }

    // MARK: 收工
    private func finish() {
        (isClosed, engine.staged) = (true, false); stale.set()
        work?.cancel(); work = nil
        if let watcher { NotificationCenter.default.removeObserver(watcher) }; watcher = nil
    }
    /// 先把图标收回去，等菜单栏恢复原样再揭开幕布，最后做 then。immediately：不再等截图恢复，立刻撤幕布。
    func close(immediately: Bool = false, then: @escaping () -> Void = {}) {
        guard !isClosed else { return then() }
        let mine = isMine, fade = fade, tidy = didSpill ? rig.unspill : nil
        let switched = (mine && engine.mode != old) || isSolo
        finish()
        let drop = takeCurtains()
        // 只收自己放出来的。用户已经点开了别的，就别动
        if mine, engine.mode != old { engine.back(to: old) }
        if isSolo { rig.stepAside(false) }
        // 刚收掉的那个可能还在淡出，也要等
        if immediately || !switched && awakeTime() >= cleanAt {
            drop()
            Trace.add("揭开幕布，\(immediately ? "立刻撤掉" : "没动过图标")") // 日志
            rig.changed()
            if let tidy { Task { try? await Task.sleep(for: .milliseconds(400)); await tidy() } }
            return then()
        }
        let start = awakeTime(), changed = rig.changed
        Self.whenRestored(rig, front, notBefore: max(cleanAt, switched ? start + fade : 0), tidy: tidy) { note in
            drop()
            Trace.add("揭开幕布，\(note)，\(Trace.ms(start))") // 日志
            changed()
            then()
        }
    }
    /// 台上那个的面板还开着，不能收：揭开幕布，把它留在菜单栏上，等面板关了由引擎来收。panels 是开着的面板。
    func leave(_ panels: Set<Int>) {
        guard !isClosed else { return }
        finish()
        if isSolo {
            rig.stepAside(false)
            if let onStage { engine.reveal(onStage) }
        } else if !crowd.ids.isEmpty, let onStage {
            engine.reveal(onStage)
        }
        engine.baseline.subtract(panels)
        engine.used = !panels.isEmpty
        takeCurtains()()
    }
}
