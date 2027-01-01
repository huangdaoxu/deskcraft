// 引擎测试：假名单、假菜单栏、假进程。不碰真的系统开关，不放状态栏图标，不动别的进程。
// 运行：tests/run.sh
import AppKit

private func argument(_ name: String) -> String? { CommandLine.arguments.firstIndex(of: name).flatMap { CommandLine.arguments.dropFirst($0 + 1).first } }

@main struct EngineTests {
    @MainActor static var failed = 0
    static let started = Date()
    /// 每行带上秒数，跑得慢时看得出慢在哪
    @MainActor static func check(_ name: String, _ ok: Bool) { print(String(format: "%5.1f", -started.timeIntervalSinceNow), ok ? "通过" : "失败", name); if !ok { failed += 1 } }
    static func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    @MainActor static func until(_ seconds: Double = 5, _ ok: () -> Bool) async -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        while !ok() { if Date() > end { return false }; await pause(0.05) }
        return true
    }
    @MainActor static func health(_ e: FoldEngine, _ id: String) -> BarApp.Health? { e.apps.first { $0.id == id }?.health }

    // MARK: 收放
    @MainActor static func folding() async {
        let bar = FakeBar("fold"), e = bar.engine(fold: [chat, vpn, own, clock], never: [mail])
        check("启动就按设置收起，先记账", bar.hidden == everything && e.isFolded && !e.showsNever && bar.ledger == [chat, clock, mail, vpn])
        check("收起后没有计时器，也没放尺子", e.timer == nil && bar.placed == 0)
        let row = Dictionary(uniqueKeysWithValues: e.apps.map { ($0.id, $0) })
        check("列出在运行和排过的 App，小程序算在外层名下", Set(row.keys) == everything && row[vpn]?.pids == [104] && row[clock]?.isRunning == false && row[vpn]?.health == .ok)
        e.unfold()
        check("展开：始终隐藏的还关着，别的回来", bar.hidden == [mail, own] && !e.isFolded && !e.showsNever)
        let confirmed = await until { bar.ledger == [mail] }
        check("写进磁盘以后才销账", confirmed && bar.store.onDisk(chat) == true)
        e.unfold(all: true)
        let cleared = await until { bar.ledger.isEmpty }
        check("⌥ 展开：只剩用户自己关的", bar.hidden == [own] && e.showsNever && cleared)
        var good = true
        for _ in 0..<20 { e.toggle(); good = good && bar.hidden == everything && e.isFolded; e.toggle(); good = good && bar.hidden == [mail, own] && !e.isFolded }
        check("连续收放 20 次", good)
        e.toggle(all: true); good = bar.hidden == [own] && e.showsNever; e.toggle(all: true)
        check("⌥ 点：展开全部，再点收起", good && bar.hidden == everything)
        check("用户自己关掉的还关着，账本里没有它", bar.hidden.contains(own) && !bar.ledger.contains(own))
        check("开关以外一个字都没动", bar.untouched(standard))
        e.setEnabled(false); e.toggle()
        check("暂停：一个都不关，点了也不收", bar.hidden == [own] && !e.isFolded && e.timer == nil)
        e.setEnabled(true)
        check("继续：照原样收起", bar.hidden == everything && e.isFolded)
        e.stop()
        check("退出：全部放回，写进磁盘才返回，销账", bar.hidden == [own] && bar.ledger.isEmpty && [chat, vpn, clock, mail].allSatisfy { bar.store.onDisk($0) == true } && !e.isFolded)
        e.fold(); e.move(chat, to: .never); e.unfold()
        check("退出以后不再响应", bar.hidden == [own] && e.settings.arrangement.zone(of: chat) == .fold)
    }
    /// 展开后马上再收起，上一次的确认不能把账销掉。slow：确认得很慢而且总说"磁盘上就是你要的"，漏了编号核对一定销错账。
    @MainActor static func trap(_ name: String, slow: Bool) -> (FakeBar, FoldEngine) {
        let bar = FakeBar(name), e = bar.engine(fold: [chat, vpn, own, clock], never: [mail])
        if slow { e.world.settled = { _, _, _, _ in usleep(600_000); return true } }
        e.unfold(); e.fold()
        return (bar, e)
    }

    /// 点折栏图标时有没有东西可收可放
    @MainActor static func clickable() {
        let bar = FakeBar("click"), e = bar.engine(fold: [chat], never: [mail]), folded = e.canToggle(); e.unfold()
        check("有要收的：收起和展开时都能点", folded && e.canToggle())
        e.move(chat, to: .keep); e.fold()
        let plain = e.canToggle(), all = e.canToggle(all: true); e.unfold(all: true)
        check("只有始终隐藏的：⌥ 点才有东西，展开后普通点能收", !plain && all && e.canToggle() && bar.hidden == [own])
        e.setEnabled(false)
        check("暂停时没有", !e.canToggle(all: true))
        e.setEnabled(true); e.restoreAll()
        check("没排过的没有；offIDs 是用户自己关掉的", !e.canToggle(all: true) && e.offIDs == [own])
        e.stop()
        let dead = make("click-stale", entry(chat) + entry(meter, true, [gone]), [meterApp]).engine(fold: [meter])
        check("要收的都失灵了，也没有", !dead.canToggle(all: true) && !dead.isFolded)
        dead.stop()
    }

    // MARK: 恢复
    @MainActor static func crash() async {
        let bar = FakeBar("crash")
        _ = bar.engine(fold: [chat, vpn, own, clock], never: [mail], start: false)
        let p = Process(); p.executableURL = Bundle.main.executableURL
        p.arguments = ["--crash", bar.file.path, "--home", bar.home.path]; try! p.run(); p.waitUntilExit()
        let died = Date(); while bar.hidden != [own], Date().timeIntervalSince(died) < 5 { usleep(20_000) }
        let ms = Int(Date().timeIntervalSince(died) * 1000)
        check("收起状态下被 SIGKILL，\(ms) 毫秒内放回", p.terminationReason == .uncaughtSignal && ms < 1000 && bar.hidden == [own])
        let cleared = await until(15) { bar.ledger.isEmpty }
        check("看门狗确认写进磁盘后销账", cleared && bar.store.onDisk(chat) == true)
    }
    @MainActor static func leftover() async {
        let bar = FakeBar("leftover")
        bar.userSets(chat, false); bar.userSets(mail, false); _ = Ledger(home: bar.home).open([chat, mail])
        let e = bar.engine(fold: [chat])
        let done = await until { bar.ledger == [chat] }
        check("上次没放回的账接得上：还要收的收着，不收的放回并销账", bar.hidden == [chat, own] && e.isFolded && done)
        e.stop()
        let second = FakeBar("leftover-paused")
        second.userSets(chat, false); _ = Ledger(home: second.home).open([chat])
        let p = second.engine(fold: [chat], enabled: false)
        check("暂停状态下启动也放回上次的账", second.hidden == [own] && second.ledger.isEmpty && !p.isFolded)
        p.stop()
    }
    @MainActor static func userOpens() {
        let bar = FakeBar("user"), e = bar.engine(fold: [chat, vpn, clock], never: [mail])
        e.move(clock, to: .keep)
        bar.userSets(chat, true); e.unfold()
        check("系统设置里打开了收起的图标：展开后归到常驻", e.settings.arrangement.zone(of: chat) == .keep && Settings.load(bar.home).arrangement.zone(of: chat) == .keep && e.settings.arrangement.zone(of: vpn) == .fold)
        e.fold()
        check("之后收起不再碰它", bar.hidden == [mail, own, vpn])
        e.undo()
        check("这不算一步撤销：撤销别的操作也不会把它收回去", e.settings.arrangement.zone(of: chat) == .keep && e.settings.arrangement.zone(of: clock) == .fold && bar.hidden == [mail, own, vpn, clock] && !e.canUndo)
        bar.running = usual.map { var a = $0; a.launched = Date(); return a }
        bar.userSets(vpn, true); e.refresh()
        check("刚启动 10 秒内开关被打开，当作系统重新登记，照旧收着", e.settings.arrangement.zone(of: vpn) == .fold && bar.hidden.contains(vpn))
        bar.running = usual
        _ = Ledger(home: bar.home).restore(bar.store); e.refresh()
        check("别处按账本放回的，不当成用户打开，排列不变", e.settings.arrangement.zone(of: vpn) == .fold && e.settings.arrangement.zone(of: mail) == .never)
        e.unfold(); bar.userSets(mail, true); e.fold()
        check("始终隐藏的被用户打开，也归到常驻", e.settings.arrangement.zone(of: mail) == .keep && !bar.hidden.contains(mail))
        e.stop()
    }

    // MARK: 自动收起
    @MainActor static func autoFold() async {
        let bar = FakeBar("auto"), e = bar.engine(fold: [chat])
        bar.clock = Date(timeIntervalSince1970: 1_000_000)
        func after(_ s: Double) -> Bool { bar.clock! += s; e.tick(); return e.isFolded }
        func window(_ n: Int, _ pid: pid_t = 101, layer: Int = 25, alpha: Double = 1, side: Double = 300) -> BarWindow { BarWindow(id: n, pid: pid, layer: layer, alpha: alpha, width: side, height: side) }
        bar.windows = [window(1)]
        e.unfold()
        check("展开着有计时器，不让系统放慢它", e.timer != nil && e.vigil != nil)
        let early = after(9), late = after(2)
        check("到 10 秒才收；一直挂着的浮层不挡", !early && late && e.timer == nil)
        e.unfold(); bar.pointer = true
        var held = !after(100); bar.pointer = false; held = held && !after(9)
        check("鼠标在菜单栏上不收，移开后重新计时", held && after(2))
        e.unfold(); e.holdOpen = true
        held = !after(100); e.holdOpen = false; held = held && !after(9)
        check("holdOpen 时不收，结束后重新计时", held && after(2))
        e.unfold(); bar.windows = [window(1), window(2, layer: 24)]
        held = !after(600); bar.windows = [window(1)]; held = held && !after(9)
        check("面板开着不收，关掉后重新计时", held && after(2))
        e.unfold(); bar.windows = [window(3, layer: 0), window(4, alpha: 0), window(5, side: 30), window(6, 999)]
        check("普通窗口、透明的、很小的、别人的窗口都不挡", after(11))
        e.unfold(); e.update { $0.autoFold = 0 }
        check("从不自动收起：没有计时器", e.timer == nil && !e.isFolded)
        bar.clock = nil; e.update { $0.autoFold = 1 }
        let real = await until(3) { e.isFolded }
        check("计时器真的会走，收起后就停掉", real && e.timer == nil && e.vigil == nil)
        e.stop()
    }

    // MARK: 核对和试一次
    @MainActor static func noEffect() async {
        let bar = FakeBar("noeffect"), e = bar.engine()
        check("没有要收的：isFolded 是 false", !e.isFolded && e.timer == nil)
        bar.stuck = [chat]
        e.move(chat, to: .fold)
        let at = e.settings.arrangement.zone(of: chat) == .fold && Settings.load(bar.home).arrangement.zone(of: chat) == .fold
        e.move(mail, to: .fold); await e.idle()
        check("排列马上改好、马上保存", at)
        check("拨了没变化：做个记号，照样收着，别的不受影响", health(e, chat) == .noEffect && health(e, mail) == .ok && bar.hidden == [chat, mail, own] && e.isFolded)
        check("连续移动排队核对，一次一把尺子，量完拿掉", bar.placed == 2 && bar.most == 1 && bar.rulers == 0)
        e.unfold(); e.fold()
        check("之后收放都带上它", bar.hidden == [chat, mail, own])
        bar.stuck = [vpn]; bar.offScreen = true
        e.move(vpn, to: .never); await e.idle()
        check("量不了时当作正常，不误判", health(e, vpn) == .ok && bar.hidden == [chat, mail, vpn, own])
        bar.offScreen = false; bar.stuck = []
        e.move(chat, to: .never); await e.idle()
        check("再移一次就重新试", health(e, chat) == .ok && bar.hidden == [mail, vpn, chat, own])
        e.unfold(all: true); e.move(clock, to: .fold); await e.idle()
        check("展开着移进折栏：顺便收起", e.isFolded && !e.showsNever && bar.hidden == everything)
        e.stop()
    }
    @MainActor static func trying() async {
        let bar = FakeBar("try"), e = bar.engine()
        let ok = await e.tryOnce(chat, hold: 0.2)
        check("试一次：收起再放回，量出宽度", ok == .ok(width: 30) && bar.hidden == [own] && !e.isFolded)
        var refused = true
        for id in [own, clock, "com.example.none"] { let r = await e.tryOnce(id, hold: 0.1); refused = refused && r == .refused }
        check("没正常显示着的一律 refused，什么都不改", refused && bar.hidden == [own])
        bar.stuck = [chat]
        let notGone = await e.tryOnce(chat, hold: 0.1)
        check("图标没消失：notGone，开关放回", notGone == .notGone && health(e, chat) == .noEffect && bar.hidden == [own])
        bar.stuck = []; bar.sticky = true; bar.farthest = 0
        let notBack = await e.tryOnce(mail, hold: 0.1)
        bar.sticky = false
        check("图标没回来：notBack", notBack == .notBack && bar.hidden == [own])
        bar.offScreen = true
        let unsure = await e.tryOnce(vpn, hold: 0.1)
        bar.offScreen = false
        check("量不了：unsure", unsure == .unsure && bar.hidden == [own] && health(e, vpn) == .ok)
        let again = await e.tryOnce(chat, hold: 0.1)
        let done = await until { bar.ledger.isEmpty }
        check("再试成功就摘掉 noEffect，账是清的", again == .ok(width: 30) && health(e, chat) == .ok && done)
        e.stop()
    }

    // MARK: 过期记录和修复
    @MainActor static func stale() async {
        let list = entry(chat) + entry(meter, true, [gone])
        func make(_ name: String, _ list: [Any]) -> FakeBar { let bar = FakeBar(name, list); bar.running = [app(chat, 101), meterApp]; return bar }
        let bar = make("stale", list), e = bar.engine(fold: [chat, meter])
        check("过期记录：stale，不拨它", health(e, meter) == .stale && bar.hidden == [chat] && e.isFolded)
        var r = await e.repair(meter, step: .relist)
        let backups = (try? FileManager.default.contentsOfDirectory(at: bar.home.appendingPathComponent("backups"), includingPropertiesForKeys: nil)) ?? []
        let saved = backups.first.flatMap { try? Data(contentsOf: $0) }.flatMap { SwitchList($0) }
        check("relist 没补上：问下一步；删前整份备份，只删这一条", r == .needs(.relaunchApp) && bar.store.load()?.entries.map(\.id) == [chat] && backups.count == 1 && saved?.entries.count == 2 && health(e, meter) == .stale)
        bar.onRelaunch = { false }
        r = await e.repair(meter, step: .relaunchApp)
        check("退不掉：failed", r == .failed)
        bar.onRelaunch = { true }
        r = await e.repair(meter, step: .relaunchApp)
        check("重开后还没补上：问下一步", r == .needs(.restartMenuBar))
        r = await e.repair(meter, step: .restartMenuBar)
        check("最后一步还不行：failed", r == .failed && bar.restarts == 1 && bar.hidden == [chat])
        bar.onRelaunch = { bar.add(renamed); return true }
        r = await e.repair(meter, step: .relaunchApp)
        check("重开后补上：返回新键，排列跟着换，接着收起", r == .repaired(id: stats) && e.settings.arrangement.fold == [chat, stats] && bar.hidden == [chat, stats] && health(e, stats) == .ok && e.apps.count == 2)
        e.stop()

        let second = make("stale-relist", list), f = second.engine(fold: [chat, meter])
        f.move(chat, to: .never) // 让撤销历史里也有旧键
        let system = Task { while second.store.load()?.entry(meter) != nil { await pause(0.02) }; second.add(renamed) }
        let fixed = await f.repair(meter, step: .relist)
        await system.value
        check("relist 后系统补上，键变了排列跟着换", fixed == .repaired(id: stats) && f.settings.arrangement.fold == [stats] && second.hidden == [chat, stats])
        f.undo()
        check("撤销历史里的旧键也换了", f.settings.arrangement.fold == [chat, stats])
        f.stop()

        let third = FakeBar("stuck-repair"), g = third.engine()
        third.stuck = [chat]; g.move(chat, to: .fold); await g.idle()
        var s = await g.repair(chat, step: .relaunchApp)
        check("记录没问题、图标还是不消失：接着问下一步", s == .needs(.restartMenuBar) && health(g, chat) == .noEffect && third.hidden == [chat, own])
        third.stuck = []
        s = await g.repair(chat, step: .restartMenuBar)
        check("好了就收起", s == .repaired(id: chat) && health(g, chat) == .ok && third.hidden == [chat, own])
        g.stop()

        let fourth = make("rename", entry(chat) + renamed), h = fourth.engine(fold: [chat, meter])
        check("系统换了键：排列里的旧键换成新键，栏位不变", h.settings.arrangement.fold == [chat, stats] && fourth.hidden == [chat, stats])
        h.stop()
        let fifth = make("rekey", entry(meter)), i = fifth.engine(fold: [meter])
        fifth.rewrite(entry(stats, false, [id(meter)])); i.refresh()
        let followed = fifth.ledger == [stats] && i.settings.arrangement.fold == [stats]
        i.unfold()
        check("关着的时候换了键，账跟过去，照样放得回", followed && fifth.hidden.isEmpty)
        i.stop()
    }
    /// 拖进折栏，里外却各有一个：开关里登记的是别的程序，拨了没用。用户在 ChatGPT 上遇到的
    @MainActor static func misfiled() async {
        let others = entry(vpn, true, [id(helper)]) + entry(own, false) + tool, old = id("com.example.chat.old")
        func bar(_ name: String, _ draws: Set<String>, on: Bool = true) -> FakeBar {
            let b = make(name, entry(chat, on, [old]) + others, [usual[0], usual[2]]); b.drawing = draws; b.canPress = true; return b
        }
        func places(_ b: FakeBar) -> [String]? { b.store.load()?.entry(chat)?.places }
        let wrong = ["com.example.chat.old"]
        func settle() async { try? await Task.sleep(for: .milliseconds(250)) } // 该问的都问过了

        let a = bar("misfiled-drag", [chat]), e = a.engine(); e.move(chat, to: .fold)
        let fixed = await until(5) { a.hidden == [chat, own] && places(a) == wrong + [chat] }
        let saved = (try? FileManager.default.contentsOfDirectory(at: a.home.appendingPathComponent("backups"), includingPropertiesForKeys: nil)) ?? []
        check("拖进折栏：把它自己补进那条记录，真的收走，不用重开它", fixed && e.closed.contains(chat) && health(e, chat) == .ok)
        check("补之前整份备份；别的记录一个字没动", saved.count == 1 && saved.first.flatMap { try? Data(contentsOf: $0) }.flatMap { SwitchList($0)?.entry(chat)?.places } == wrong
              && (Array(a.store.load()!.raw.dropFirst(2)) as NSArray).isEqual(others))
        await e.idle(); e.unfold(); let back = a.hidden == [own]; e.fold(); e.refresh(); await e.idle()
        check("之后照常收放，不再补第二次", back && a.hidden == [chat, own] && places(a) == wrong + [chat])
        e.stop(); check("退出时放回", a.hidden == [own])

        let b = bar("misfiled-start", [chat]); b.shy = 2; let f = b.engine(fold: [chat]) // 菜单栏挤，它正被系统藏着，头两次问不到
        let healed = await until(5) { places(b) == wrong + [chat] && b.hidden == [chat, own] }
        check("早就排进去了的：启动时自己补上，一时问不到就多问几次", healed)
        b.rewrite(entry("com.example.chat.new", false, [id(chat)]) + others); f.stop()
        check("补过以后系统又换了键，只留下真正的程序：照样放得回来", b.hidden == [own])

        let off = bar("misfiled-off", [chat], on: false), u = off.engine(fold: [chat])
        let taken = await until(5) { places(off) == wrong + [chat] && off.ledger == [chat] && off.hidden == [chat, own] }; u.stop()
        check("用户在系统设置里关过它，因为登记错了其实一直露着：收得走，退出时也放得回来", taken && off.hidden == [own])

        let c = bar("misfiled-quiet", []), g = c.engine(fold: [chat, vpn]); await settle()
        check("看不见它自己画图标，就不动记录", places(c) == wrong && c.store.load()?.entry(vpn)?.places == [helper]); g.stop()
        let k = bar("misfiled-keep", [chat]), h = k.engine(); h.solo(vpn); h.fold(); await settle()
        check("留在菜单栏上的，不动它的记录", places(k) == wrong); h.stop()
        let o = bar("misfiled-paused", [chat]), r = o.engine(fold: [chat], enabled: false); await settle()
        check("暂停着，不动记录", places(o) == wrong); r.stop()
        let x = bar("misfiled-undo", [chat]); x.shy = 3; let y = x.engine(fold: [chat]); y.move(chat, to: .keep); await settle()
        check("还没问到，用户又拖回去了：不动记录", places(x) == wrong && x.hidden == [own]); y.stop()
        let t = bar("misfiled-taken", [chat]); t.shy = 3; let w = t.engine(fold: [chat]); t.add(entry(mail, true, [id(chat)])); await settle()
        check("还没问到，系统已经让别的记录管着它了：不动", places(t) == wrong); w.stop()

        let d = bar("misfiled-locked", [chat]) // 备份写不了，就不能改
        try? FileManager.default.createDirectory(at: d.home, withIntermediateDirectories: true); try? Data().write(to: d.home.appendingPathComponent("backups"))
        let n = d.engine(fold: [chat]), flagged = await until(5) { health(n, chat) == .stale }
        check("补不上：标成失灵，开关放回，排列还留着", flagged && places(d) == wrong && d.hidden == [own] && n.settings.arrangement.fold == [chat])
        d.rewrite(entry(chat) + others); n.refresh(); await n.idle()
        check("系统自己登记对了：不再算失灵，照常收起", health(n, chat) == .ok && d.hidden == [chat, own]); n.stop()

        let p = make("outside", entry(chat) + entry(mail), [usual[0], usual[1]]), q = p.engine(fold: [chat, mail]); q.sawOutside([chat])
        check("收了还看得见：标成失灵，开关放回，别的照旧收着", health(q, chat) == .stale && health(q, mail) == .ok && p.hidden == [mail] && q.outside == [chat]); q.stop()
    }
    @MainActor static func catalog() async {
        // ChatGPT 的真实情况：开关在它名下，里面登记的却是另一个没在运行的程序
        let moved = make("moved-drawer", entry(chat, true, [id("com.example.chat.old")]) + entry(vpn, true, [id(helper)]), [usual[0], usual[2], usual[3]]), m = moved.engine(fold: [vpn])
        m.solo(vpn)
        check("开关里登记的是旧程序名：照样认得出它、让得了位；有小程序在跑的，还是只认小程序",
              Set(m.apps.map(\.id)) == [chat, vpn] && health(m, chat) == .ok && moved.hidden == [chat] && m.processes[vpn]?.map(\.pid) == [104])
        m.fold(); check("让完位放回原样", moved.hidden == [vpn])
        m.stop(); await misfiled()
        let parent = make("parent-stale", entry(stats, true, [gone]), [meterApp]).engine()
        check("过期记录登记在外层 App 名下也认得出", parent.apps.map(\.id) == [stats] && health(parent, stats) == .stale)
        let other = app("com.example.other", 202, at: "/Applications/Other.app")
        let alive = make("alive", entry(stats, true, [binary("/Applications/Other.app/Contents/MacOS/Other")]), [meterApp, other]).engine()
        check("登记的路径属于另一个在运行的 App：不算过期", health(alive, stats) == .ok)
        // 主程序没开，只开着它里面的小程序。登记的文件好好的在那里，不是搬过家
        let outer = FakeBar.folder.appendingPathComponent("here/Stats.app"), binaryFile = outer.appendingPathComponent("Contents/MacOS/Stats")
        try? FileManager.default.createDirectory(at: binaryFile.deletingLastPathComponent(), withIntermediateDirectories: true); try? Data().write(to: binaryFile)
        let asleep = make("asleep", entry(stats, true, [binary(binaryFile.path)]), [app(meter, 203, in: stats, at: outer.path + "/Contents/Helpers/Agent.app")]).engine(fold: [stats])
        check("登记的文件还在，只是没开：不算失灵", health(asleep, stats) == .ok && asleep.apps.first?.isRunning == false); asleep.stop()
        let lone = make("vpn", standard, [app(vpn, 103)]), v = lone.engine(fold: [vpn])
        check("登记的是 helper 标识，不误判成过期；小程序没在跑，先当图标是它自己画的", health(v, vpn) == .ok && lone.hidden == [vpn, own] && v.apps.map(\.pids) == [[103]])
        v.stop()
        let skip = make("skip", entry("com.apple.example") + entry("com.example.bardrawer") + entry(chat) + entry(mail), [app("com.apple.example", 1), app("com.example.bardrawer", 2), app(chat, 3)]).engine()
        check("跳过苹果的和折栏自己；没排过又没运行的不列", skip.apps.map(\.id) == [chat])

        let late = make("watch", entry(chat), [app(chat, 101)]), w = late.engine(fold: [chat, mail])
        late.add(entry(mail)); late.running.append(app(mail, 102)); late.changed?()
        let caught = await until(4) { late.hidden == [chat, mail] }
        check("新开的 App 过 1.5 秒收起", caught)
        w.stop()

        let p = FoldEngine.preview(folded: true)
        var ok = p.isFolded && p.apps.count == 12
        p.unfold(all: true); ok = ok && p.showsNever && !p.isFolded
        p.move("chat", to: .fold); ok = ok && p.settings.arrangement.zone(of: "chat") == .fold && p.isFolded && p.canUndo
        p.restoreAll()
        check("预览引擎只在内存里动", ok && p.settings.arrangement.fold.isEmpty && !p.isFolded && p.timer == nil)
    }
    @MainActor static func make(_ name: String, _ list: [Any], _ running: [RunningApp]) -> FakeBar { let bar = FakeBar(name, list); bar.running = running; return bar }

    // MARK: 移动和撤销
    @MainActor static func moves() async {
        let names = (0..<6).map { "com.example.app\($0)" }
        let bar = make("moves", names.flatMap { entry($0) }, names.enumerated().map { app($1, pid_t(300 + $0)) }), e = bar.engine()
        var history: [Arrangement] = [], good = true
        func matches() -> Bool { bar.hidden == Set(e.settings.arrangement.fold + e.settings.arrangement.never) }
        for i in 0..<20 {
            let id = names[i * 5 % 6], zone = Zone.allCases[(Zone.allCases.firstIndex(of: e.settings.arrangement.zone(of: id))! + 1 + i % 2) % 3]
            history.append(e.settings.arrangement)
            e.move(id, to: zone); await e.idle()
            good = good && e.settings.arrangement.zone(of: id) == zone && matches()
        }
        check("移动 20 次，每一步开关都和排列一致", good)
        while let last = history.popLast() { e.undo(); await e.idle(); good = good && e.settings.arrangement == last && matches() }
        check("逐步撤销 20 次，每一步都一致", good && !e.canUndo)
        e.setEnabled(false)
        for i in 0..<55 { e.move(names[i % 6], to: Zone.allCases[(i / 6 + 1) % 3]) }
        var steps = 0; while e.canUndo { e.undo(); steps += 1 }
        check("历史最多 50 步", steps == 50)
        e.restoreAll(); e.setEnabled(true)
        e.move(names[0], to: .fold); e.move(names[1], to: .never); await e.idle()
        let before = e.settings.arrangement
        e.restoreAll()
        check("全部放回：三栏清回常驻", bar.hidden.isEmpty && e.settings.arrangement.fold.isEmpty && e.settings.arrangement.never.isEmpty && !e.isFolded)
        e.undo()
        check("全部放回可以撤销", e.settings.arrangement == before && bar.hidden == [names[0], names[1]])
        e.stop()
    }

    // MARK: 读不到、写不进
    @MainActor static func unreadable() {
        let none = FakeBar("missing"); try! FileManager.default.removeItem(at: none.file)
        let n = none.engine(fold: [chat])
        n.fold(); n.unfold(); n.move(mail, to: .fold); n.restoreAll(); n.stop()
        check("读不到：needsFile，什么都不写", n.phase == .needsFile && !n.isFolded && !FileManager.default.fileExists(atPath: none.file.path) && none.ledger.isEmpty)
        for (name, bad) in [("条数是单数", pack(Array(standard.dropLast()))), ("开关是数字", pack([id(chat), ["isAllowed": 1]] as [Any])), ("不是列表", pack(["a": 1])), ("乱码", Data([0, 1, 2]))] as [(String, Data)] {
            let bar = FakeBar("bad-\(name)", data: bad), before = try! Data(contentsOf: bar.file)
            let e = bar.engine(fold: [chat])
            e.fold(); e.unfold(all: true); e.move(mail, to: .never); e.restoreAll(); let chosen = e.fileChosen(); e.stop()
            check("格式看不懂（\(name)）：unknownFormat，一个字节都没变", e.phase == .unknownFormat && !chosen && !e.isFolded && (try! Data(contentsOf: bar.file)) == before)
        }
        let locked = FakeBar("no-ledger")
        try! FileManager.default.createDirectory(at: locked.home.appendingPathComponent("ledger.json"), withIntermediateDirectories: true)
        let l = locked.engine(fold: [chat])
        check("记账失败就什么都不关", locked.hidden == [own] && !l.isFolded)
    }
    @MainActor static func rejected() async {
        let ro = FakeBar("readonly"), r = ro.engine(fold: [chat, mail], enabled: false)
        let dir = ro.file.deletingLastPathComponent().path, before = try! Data(contentsOf: ro.file)
        chmod(dir, 0o555)
        r.setEnabled(true)
        check("只读文件夹写不进去：needsFile，撤回", r.phase == .needsFile && !r.isFolded && ro.hidden == [own] && (try! Data(contentsOf: ro.file)) == before)
        r.toggle()
        check("之后不再尝试", r.phase == .needsFile && ro.hidden == [own])
        chmod(dir, 0o755)
        let chosen = r.fileChosen()
        check("重新选文件后恢复", chosen && r.phase == .ready && r.isFolded && ro.hidden == [chat, mail, own])
        r.stop()

        // 返回成功、读回来也对，磁盘却一直没变：用假的 settled 模拟
        let quiet = FakeBar("silent"), q = quiet.engine(fold: [chat, mail], start: false)
        q.world.settled = { _, _, on, _ in on }
        q.start()
        let seemed = q.isFolded
        let caught = await until { q.phase == .needsFile }
        check("悄悄被拒：核对磁盘发现，needsFile，撤回", seemed && caught && !q.isFolded && quiet.hidden == [own])
        let cleared = await until { quiet.ledger.isEmpty }
        q.refresh(); q.fold()
        check("账销掉，之后不再尝试", cleared && quiet.hidden == [own] && q.phase == .needsFile)
        q.world.settled = { $0.settled($1, on: $2, within: $3) }
        let back = q.fileChosen()
        check("重新选文件后恢复", back && q.isFolded && q.phase == .ready)
        q.stop()

        let race = FakeBar("silent-race"), w = race.engine(fold: [chat, mail], start: false)
        w.world.settled = { _, _, on, _ in usleep(400_000); return on }
        w.start(); w.unfold()
        await pause(1.5)
        check("核对没完开关又变过，这次结果作废", w.phase == .ready)
        w.stop()

        let moving = FakeBar("silent-move"), m = moving.engine()
        m.world.settled = { _, _, on, _ in on }
        moving.stuck = [chat]; m.move(chat, to: .fold); await m.idle()
        let noticed = await until { m.phase == .needsFile }
        check("移动时写入被拒：不怪到 App 头上", noticed && health(m, chat) == .ok && moving.hidden == [own])
        m.stop()
        let trial = FakeBar("silent-try"), t = trial.engine()
        t.world.settled = { _, _, on, _ in on }
        trial.stuck = [chat]
        let result = await t.tryOnce(chat, hold: 0.1)
        check("试一次时写入被拒：refused", result == .refused && t.phase == .needsFile && trial.hidden == [own])
        t.stop()
    }

    @MainActor static func main() async {
        if let p = argument("--watch"), let pid = pid_t(p) { Watchdog.run(parent: pid, store: SwitchStore(file: URL(fileURLWithPath: argument("--file")!)), home: URL(fileURLWithPath: argument("--home")!)) }
        if let path = argument("--crash") { // 收起后被强杀
            let bar = FakeBar(file: URL(fileURLWithPath: path), home: URL(fileURLWithPath: argument("--home")!))
            let e = FoldEngine(store: bar.store, home: bar.home); var world = bar.world
            world.watchdog = { Watchdog.start(store: $0, home: $1) }; e.world = world; e.start()
            guard e.isFolded, bar.hidden == everything else { exit(2) }
            usleep(500_000); kill(getpid(), SIGKILL)
        }
        setlinebuf(stdout)
        let part = argument("--part") // run.sh 分三份同时跑；不带就从头跑到尾
        if part == nil || part == "1" {
            let traps = [("真实的确认", trap("trap-real", slow: false)), ("很慢的确认", trap("trap-slow", slow: true))]
            await folding(); clickable(); await crash(); await leftover(); userOpens(); await autoFold(); await noEffect()
            await pause(max(0, 15.5 - Date().timeIntervalSince(started)))
            for (name, (bar, e)) in traps {
                check("展开后马上再收起，15 秒后账本还在（\(name)）", bar.ledger == [chat, clock, mail, vpn] && bar.hidden == everything && e.isFolded && e.phase == .ready)
                e.stop()
            }
        }
        if part == nil || part == "2" { await trying(); await stale(); await catalog() }
        if part == nil || part == "3" {
            await moves(); unreadable(); await rejected()
            whoStarted(); rekeyed(); await neighbours(); oddLists(); floatingPanel(); await remembersFailure(); await repairKeepsGoing()
            await crowded(); borrowing(); clicking(); portraits()
        }
        try? FileManager.default.removeItem(at: FakeBar.folder)
        print(failed == 0 ? "全部通过" : "\(failed) 项失败"); exit(failed == 0 ? 0 : 1)
    }
}
