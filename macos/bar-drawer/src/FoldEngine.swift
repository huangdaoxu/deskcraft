// 引擎：决定什么时候收起、展开、放回。界面只通过这里操作，不直接碰系统。
// 改开关的事全走 reconcile()；尺子和自动收起在 BarProbe.swift，找 App 在 AppCatalog.swift，修复在 Repair.swift。
import AppKit
import Combine

@MainActor final class FoldEngine: ObservableObject {
    enum Phase: Equatable {
        /// 还没选过开关文件，或者授权没了
        case needsFile
        case ready
        /// 名单格式看不懂，什么都不写，所有图标照常显示
        case unknownFormat
    }
    @Published private(set) var phase: Phase = .ready
    /// 能排的 App：正在运行的，加上用户排过但没在运行的。
    @Published private(set) var apps: [BarApp] = []
    /// true：该收的都收起了。false：展开着，或者没有要收的，或者暂停了。
    @Published private(set) var isFolded = false
    /// 展开时连「始终隐藏」的一起展开了
    @Published var showsNever = false
    @Published private(set) var settings = Settings()
    @Published private(set) var canUndo = false
    /// 能不能改图标的先后顺序。首版还不能，界面要据此藏起排先后的入口。
    @Published private(set) var canReorder = false
    /// 排列页开着时设为 true，期间不自动收起。
    var holdOpen = false { didSet { quietSince = world.now() } }

    let store: SwitchStore
    let home: URL
    nonisolated static let defaultHome = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BarDrawer")

    /// 外面的世界。测试在 start() 之前换成假的。
    var world = Surroundings.live
    /// one：只借出这一个。some：同时放出这几个（solo 为 true 时常驻的也先收）。solo：只留这一个（或全收）单独拍照
    enum Mode: Equatable { case folded, open, all, one(String), some(Set<String>, solo: Bool = false), solo(String?) }
    var mode = Mode.folded
    /// 后台正拿着它们拍照，先别自动收
    var staged = false { didSet { quietSince = world.now() } }
    /// 只放回的那一个，面板已经打开过了
    var used = false
    /// 现在由折栏关着的
    private(set) var closed: Set<String> = []
    /// 账本里已经打开、还没在磁盘上确认的
    private var released: Set<String> = [], verified: Set<String> = [] // verified：关掉并且在磁盘上确认过的
    /// 上次打开折叠栏时，看见还留在菜单栏上的
    @Published var outside: Set<String> = []
    /// 拨了没变化的。再移一次、再试一次成功，或者修好了，才去掉。
    var noEffect: Set<String> = [] { didSet { if noEffect != oldValue { settings.noEffect = noEffect.sorted(); save() } } }
    /// pending：等着用尺子单独核对的，先别关。broken：拨了开关还看得见的，和那时登记的是哪些程序。misfiled：登记的全是别的程序。mending：补过的，什么时候可以再试
    var pending: Set<String> = [], broken: [String: [String]] = [:], misfiled: Set<String> = [], mending: [String: Double] = [:], trying: String?
    var fixing: String?
    /// 修复中途记录会被删掉，先记着它画图标的进程
    var repairing: [String: [RunningApp]] = [:]
    /// 修到一半换了键：界面手里还是旧键，接着修时要认得
    var rekeyed: [String: String] = [:]
    private(set) var processes: [String: [RunningApp]] = [:]
    private(set) var stale: Set<String> = []
    /// 写过几次开关。量到一半又写过，那次量的就不算
    var writes = 0 { didSet { wroteAt = awakeTime() } }
    private(set) var wroteAt = -10.0
    /// 现在开着、收得了的
    private var foldable: Set<String> = []
    var canFold: Bool { !foldable.isEmpty }
    private(set) var stopped = false
    private var started = false, rejected = false
    private(set) var isPreview = false
    private var generation = 0, confirming = false
    private var past: [Arrangement] = []
    private var watcher: AnyObject?
    private var appsDirty = false, appsWaiting = false
    private var lastJob: Task<Void, Never>?
    var ruler: (any MenuRuler)?
    var timer: Timer?, vigil: NSObjectProtocol?, quietSince = Date.distantPast, baseline: Set<Int> = []

    init(store: SwitchStore = SwitchStore(file: SwitchStore.real), home: URL = FoldEngine.defaultHome) {
        self.store = store; self.home = home; settings = Settings.load(home); noEffect = Set(settings.noEffect)
    }

    // MARK: 生命周期
    /// 先把上次没放回来的放回来，再读名单、按设置收起。
    func start() {
        guard !started, !stopped, !isPreview else { return }
        started = true
        world.watchdog(store, home)
        watcher = world.watch { [weak self] in self?.appsChanged() }
        // 上一个看门狗可能还在收尾，它做完会删账本，所以记新账之前等它一下
        let book = Ledger(home: home)
        if !book.ids.isEmpty, book.restore(store) { usleep(300_000) }
        reconcile { mode = settings.enabled ? .folded : .all; showsNever = !settings.enabled }
    }
    /// 全部放回，等确认写进磁盘才返回。退出前调用，会阻塞两三秒。
    func stop() {
        guard !stopped else { return }
        stopped = true; watcher = nil
        disarm()
        ruler?.remove(); ruler = nil
        if !isPreview { Ledger(home: home).restore(store) }
        closed = []; isFolded = false; showsNever = false
    }
    /// 用户刚在打开面板里选好文件。返回能不能读到名单。
    func fileChosen() -> Bool {
        if isPreview { phase = .ready; return true }
        var readable = false
        if case .list = store.read() { readable = true }
        if readable {
            rejected = false
            // 上次被拒的写入可能只留在内存里，再推一遍到磁盘
            if !released.isEmpty { _ = store.flip(Array(released), on: true) }
        }
        refresh()
        return readable
    }
    /// 重新读名单和正在运行的 App。设置窗口出现时调用。
    func refresh() { reconcile() }
    /// App 开了或关了。攒 1.5 秒再看，系统登记新 App 也要一点时间。
    private func appsChanged() {
        appsDirty = true
        guard !appsWaiting else { return }
        appsWaiting = true
        Task {
            while appsDirty, !stopped { appsDirty = false; try? await Task.sleep(for: .seconds(1.5)); reconcile() }
            appsWaiting = false
        }
    }

    // MARK: 收起和展开
    /// 点一下有没有东西可收可放。没排过，或者开关都失灵了，就没有。all：连「始终隐藏」的一起算。
    func canToggle(all: Bool = false) -> Bool {
        let a = settings.arrangement
        return phase == .ready && settings.enabled && !foldable.union(closed).isDisjoint(with: a.fold + (all || showsNever ? a.never : []))
    }
    /// 开关现在关着的，包括用户自己关掉的。
    var offIDs: Set<String> { Set((store.load()?.entries ?? []).filter { !$0.on }.compactMap(\.id)) }
    func toggle(all: Bool = false) { if isFolded || (all && !showsNever) { unfold(all: all) } else { fold() } }
    func fold() { reconcile { mode = .folded; showsNever = false } }
    func unfold(all: Bool = false) {
        guard !stopped else { return }
        let already = mode == .folded ? [] : shownPids
        if mode == .folded { baseline = [] }
        reconcile { mode = all ? .all : .open; showsNever = all }
        // 展开这一刻就挂着的窗口（常驻浮层）不算「面板开着」
        if !isPreview { baseline.formUnion(floating(shownPids.subtracting(already))) }
        quietSince = world.now()
    }
    func setEnabled(_ on: Bool) {
        guard !stopped else { return }
        settings.enabled = on; save()
        if on { fold() } else { unfold(all: true) }
    }

    // MARK: 编排
    /// 立刻生效，并记进撤销历史。移进「收进折栏」或「始终隐藏」时会核对图标真的消失，没消失就把 health 标成 noEffect。
    func move(_ id: String, to zone: Zone, before next: String? = nil) {
        var check = false
        reconcile {
            var a = settings.arrangement; a.move(id, to: zone, before: next)
            guard commit(a) else { return }
            pending.remove(id)
            guard zone != .keep else { return }
            noEffect.remove(id)
            if settings.enabled { mode = .folded; showsNever = false }
            check = canCheck(id)
            if check { pending.insert(id) }
        }
        if check { enqueue { [weak self] in await self?.check(id) } }
    }
    func undo() {
        reconcile {
            if let a = past.popLast() { settings.arrangement = a; save() }
            canUndo = !past.isEmpty
        }
    }
    /// 打开所有开关，三栏里的 App 全部移到「留在菜单栏」。可以撤销。
    func restoreAll() {
        reconcile {
            var a = settings.arrangement; for id in a.fold + a.never { a.move(id, to: .keep) }
            commit(a); pending = []
        }
    }
    /// 改其他设置并保存。不要用它改 arrangement 和 enabled。
    func update(_ change: (inout Settings) -> Void) {
        guard !stopped else { return }
        change(&settings); save(); arm()
    }

    // MARK: 试一次和修复
    /// 收起 hold 秒再放回，量出宽度。首次使用和自检用。
    func tryOnce(_ id: String, hold: Double = 3) async -> TryResult {
        if isPreview { try? await Task.sleep(for: .seconds(hold)); return .ok(width: 30) }
        return await enqueue { [weak self] in await self?.trial(id, hold: hold) ?? .refused }.value
    }
    /// 修复失灵的开关，一次只做一步，更打扰人的下一步要先问用户。
    func repair(_ id: String, step: RepairStep) async -> RepairResult {
        if isPreview { try? await Task.sleep(for: .seconds(1)); return .repaired(id: id) }
        return await enqueue { [weak self] in await self?.fix(id, step: step) ?? .failed }.value
    }
    /// 用尺子和修复的事排队做，一次只做一件。
    @discardableResult func enqueue<T: Sendable>(_ job: @escaping @MainActor () async -> T) -> Task<T, Never> {
        let previous = lastJob
        let task = Task {
            await previous?.value
            // 没有窗口的 App 会被系统放慢定时器（App Nap），量尺子和等系统时不能慢
            let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "核对菜单栏图标") // 日志
            defer { ProcessInfo.processInfo.endActivity(awake) }
            return await job()
        }
        lastJob = Task { _ = await task.value }
        return task
    }
    /// 排进同一个队里做，不和核对、修复撞上。
    func inTurn(_ job: @escaping @MainActor () async -> Void) async { await enqueue(job).value }
    /// 等排队的事做完，测试用。
    func idle() async { while let job = lastJob { await job.value; if job == lastJob { return } } }

    // MARK: 对账
    /// 唯一改开关的地方：看现在该关着哪些，跟账本和系统名单一比，先记账，再一次写完。
    /// change 是这次操作要改的排列或展开状态；改之前先认下外面的变化。
    func reconcile(_ change: () -> Void = {}) {
        guard !stopped else { return }
        if isPreview {
            change()
            isFolded = mode == .folded && settings.enabled && !(settings.arrangement.fold + settings.arrangement.never).isEmpty
            return
        }
        let running = world.running()
        let list = read()?.entries
        if let list { adopt(list, running) }
        change()
        guard let list else { isFolded = false; arm(); return }
        let before = [closed, released], a = settings.arrangement
        let catalog = AppCatalog(list, running, arranged: a.keep + a.fold + a.never, noEffect: noEffect, broken: broken, remembered: repairing, own: world.ownID, lookup: world.lookup)
        processes = catalog.processes; stale = catalog.stale; misfiled = catalog.misfiled; if apps != catalog.apps { apps = catalog.apps }

        let old = Set(Ledger(home: home).ids)
        let want = wanted(list, ours: old)
        let known = old.filter { list.entry($0) != nil } // 名单里已经没有的，没什么可放
        var close: Set<String> = rejected ? [] : want.subtracting(pending).filter { list.entry($0)?.on == true }
        let open = known.subtracting(want).filter { list.entry($0)?.on == false }
        let bookChanged = known.union(close) != old
        if bookChanged, !record(known.union(close), list) { close = [] } // 记账失败就什么都不关

        let after: [SwitchList.Entry], toClose = rejected ? [] : close
        if !open.isEmpty || !toClose.isEmpty {
            writes += 1
            if let verified = store.apply(open: open, close: toClose) { after = verified.entries }
            else {
                rejected = true
                if !toClose.isEmpty { _ = store.flip(Array(open.union(toClose)), on: true) } // 写不进去时读回来的却是自己写的值，要改回去
                after = store.load()?.entries ?? list
            }
        } else { after = list }
        let book = bookChanged ? Set(Ledger(home: home).ids) : old
        closed = book.intersection(want).filter { after.entry($0)?.on == false }
        released = book.filter { after.entry($0)?.on == true }
        verified.formIntersection(closed)
        foldable = Set(a.fold + a.never).filter { after.entry($0)?.on == true && !stale.contains($0) }
        let need = want.subtracting(pending).filter { $0 != trying }
        show(rejected ? .needsFile : .ready)
        isFolded = !rejected && mode == .folded && settings.enabled && !need.isEmpty && need.isSubset(of: closed)
        arm(); mend()
        confirm(changed: [closed, released] != before)
    }
    /// 现在该关着哪些开关。
    private func wanted(_ list: [SwitchList.Entry], ours: Set<String>) -> Set<String> {
        var ids: [String] = []; let a = settings.arrangement
        // 请别人让位时，名单上别家的都让，不管在不在跑、认不认得出来：漏掉一个，最宽的那个可能就差两三点放不下
        var others: [String] { list.compactMap(\.id).filter { $0 != world.ownID && !$0.hasPrefix("com.apple.") } }
        if settings.enabled {
            switch mode {
            case .folded: ids = a.fold + a.never
            case .open: ids = a.never
            case .all: break
            case .one(let id): ids = (a.fold + a.never).filter { $0 != id }
            case .some(let set, let solo): ids = ((solo ? others : []) + a.fold + a.never).filter { !set.contains($0) }
            case .solo(let id): ids = (others + a.fold + a.never).filter { $0 != id }
            }
        }
        var want = Set(ids).subtracting(stale)
        if let trying { want.insert(trying) }
        if let fixing { want.remove(fixing) }
        // 本来就关着、账本里又没有的，是用户自己关的，不碰。同一个键有两条的，分不清该动哪条，也不碰
        return want.filter { id in
            let mine = list.filter { $0.id == id }
            return mine.count == 1 && (mine[0].on || ours.contains(id))
        }
    }
    /// 读名单。读不到或看不懂时什么都不写。
    private func read() -> SwitchList? {
        switch store.read() {
        case .list(let list): return list
        case .noAccess: show(.needsFile)
        case .unknownFormat: show(.unknownFormat)
        }
        return nil
    }
    private func show(_ p: Phase) { if phase != p { phase = p } }
    /// 这次能单独核对吗：只有正亮着、马上要收的图标，才看得出它消没消失。
    func canCheck(_ id: String) -> Bool {
        !rejected && mode == .folded && settings.enabled && !stale.contains(id) && processes[id] != nil && store.load()?.entry(id)?.on == true
    }

    // MARK: 外面的变化
    /// 系统换了键，或者用户在系统设置里打开了收起的图标。
    private func adopt(_ list: [SwitchList.Entry], _ running: [RunningApp]) {
        // 关着的时候换了键：凭它管着的程序认，那个程序这会儿没在运行也认得出
        for (old, places) in Ledger(home: home).notes {
            if let now = list.current(old, places: places)?.id, now != old { rename(old, to: now, list) }
        }
        let a = settings.arrangement
        let known = Set(a.keep + a.fold + a.never).union(noEffect).union(Ledger(home: home).ids)
        for (old, new) in AppCatalog.renames(list, running, known) { rename(old, to: new, list) }
        // 账已经销掉的是外面放回的（比如命令行 restore），不算用户打开。
        // App 更新换了键，新键一开始就是开着的，也不算：账还在旧键上，下面照旧收起来
        for id in closed.intersection(Ledger(home: home).ids) where list.entry(id)?.on == true {
            closed.remove(id); verified.remove(id)
            // 刚启动的多半是系统重新登记，不是用户打开的，照旧收着
            let fresh = running.contains { list.owner(of: $0.id, at: $0.path)?.id == id && world.now().timeIntervalSince($0.launched ?? .distantPast) < 10 }
            if !fresh { rewrite { if $0.zone(of: id) != .keep { $0.move(id, to: .keep) } } }
        }
    }
    func rename(_ old: String, to new: String, _ list: [SwitchList.Entry]) {
        rewrite { $0.rename(old, to: new) }
        if noEffect.remove(old) != nil { noEffect.insert(new) }
        pending.remove(old)
        // 账只跟着同一个程序走。标识像、管的却是别的程序，那可能是用户自己关掉的另一个 App
        let notes = Ledger(home: home).notes
        if let places = notes[old], let now = list.current(old, places: places), now.id == new, !now.on {
            record(Set(notes.keys).subtracting([old]).union([new]), list)
        }
    }
    /// 外面的变化不算一步撤销：现在的排列和历史一起改，免得撤销又改回去。
    private func rewrite(_ edit: (inout Arrangement) -> Void) {
        var a = settings.arrangement; edit(&a)
        if a != settings.arrangement { settings.arrangement = a; save() }
        var steps: [Arrangement] = []
        for var step in past { edit(&step); if step != steps.last { steps.append(step) } }
        while steps.last == a { steps.removeLast() }
        past = steps; canUndo = !past.isEmpty
    }
    /// 换成新的排列并记进撤销历史；没变化返回 false。
    @discardableResult private func commit(_ a: Arrangement) -> Bool {
        guard a != settings.arrangement else { return false }
        past = Array((past + [settings.arrangement]).suffix(50)); canUndo = true
        settings.arrangement = a; save()
        return true
    }
    private func save() { if !isPreview { settings.save(home) } }

    // MARK: 账本和核对
    @discardableResult private func record(_ ids: Set<String>, _ list: [SwitchList.Entry] = []) -> Bool {
        let book = Ledger(home: home)
        if ids.isEmpty { book.close(); return true }
        return book.open(ids.sorted()) { list.entry($0)?.places ?? [] }
    }
    /// 改动两三秒后才写进磁盘。放回的等写进去才销账；关掉的 12 秒后磁盘上还是开的，就是写入被系统拒了。
    /// 等的时候开关又动过，这次的结果作废。
    private func confirm(changed: Bool) {
        if changed { generation += 1; confirming = false }
        let opened = released, hidden = closed.subtracting(verified)
        // 拍照时一秒拨好几次，拍完再核对
        guard !staged, !confirming, !opened.isEmpty || !hidden.isEmpty else { return }
        confirming = true
        let number = generation, store = store, settled = world.settled
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let end = awakeTime() + 12
            let on = opened.filter { settled(store, $0, true, end - awakeTime()) }
            let off = hidden.filter { settled(store, $0, false, end - awakeTime()) }
            let refused = hidden.subtracting(off).filter { settled(store, $0, true, 0) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.confirmed(number, on: on, off: off, refused: refused) } }
        }
    }
    private func confirmed(_ number: Int, on: Set<String>, off: Set<String>, refused: Set<String>) {
        guard number == generation, !stopped else { return }
        confirming = false
        verified.formUnion(off)
        if !on.isEmpty { released.subtract(on); record(Set(Ledger(home: home).ids).subtracting(on)) }
        if !refused.isEmpty { refuse(refused) }
    }
    /// 写入被系统拒绝：改回去，在用户重新选文件之前不再关任何开关。
    func refuse(_ ids: Set<String>) {
        rejected = true
        closed.subtract(ids)
        writes += 1
        _ = store.flip(Array(ids), on: true)
        reconcile()
    }

    /// 界面预览和截图用的假数据。
    static func preview(folded: Bool = false) -> FoldEngine {
        let e = FoldEngine(store: SwitchStore(file: URL(fileURLWithPath: "/nonexistent/preview.plist")), home: URL(fileURLWithPath: NSTemporaryDirectory() + "bardrawer-preview"))
        func icon(_ s: String) -> NSImage { NSWorkspace.shared.icon(forFile: "/System/Applications/\(s).app") }
        let english = String(localized: "折栏") != "折栏"
        let list = [("chat", "聊天", "Chat", "Messages"), ("vpn", "VPN", "VPN", "Maps"), ("mouse", "MouseScroll", "MouseScroll", "Calculator"), ("cloud", "网盘同步", "Cloud Sync", "Weather"), ("clip", "剪贴板", "Clipboard", "Notes"), ("shot", "截图", "Screenshots", "Preview"), ("monitor", "系统监控", "System Monitor", "Stocks"), ("music", "音乐", "Music", "Music"), ("timer", "番茄钟", "Focus Timer", "Clock"), ("pass", "密码库", "Passwords", "Passwords"), ("box", "容器", "Containers", "Automator"), ("color", "取色器", "Color Picker", "Photos")] // 日志
        e.isPreview = true
        e.apps = list.enumerated().map { BarApp(id: $1.0, name: english ? $1.2 : $1.1, icon: icon($1.3), pids: $1.0 == "color" ? [] : [pid_t($0 + 1)], health: $1.0 == "box" ? .stale : .ok) }
        e.settings.arrangement = Arrangement(keep: ["chat", "vpn", "mouse"], fold: ["cloud", "clip", "shot", "monitor", "music", "timer", "pass"], never: ["box", "color"])
        e.mode = folded ? .folded : .open; e.isFolded = folded
        return e
    }
}
