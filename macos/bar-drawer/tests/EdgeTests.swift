// 审查时发现过的情况，每条都照当时写下的触发步骤来。和 EngineTests.swift 一起编译。
import AppKit

extension EngineTests {
    /// 修复时重开一个程序：后台服务起的，还得让后台服务起，不然下次会多出一份
    @MainActor static func whoStarted() {
        let list = "PID\tStatus\tLabel\n8424\t0\tapplication.com.example.stats.568501023.568501028\n-\t0\tcom.example.idle\n80675\t0\tcom.example.stats.sm\n675\t0\tcom.example.other"
        check("重开：认得出是后台服务起的，还是普通打开的", SystemActions.job(of: 80675, in: list) == "com.example.stats.sm" && SystemActions.job(of: 8424, in: list) == nil && SystemActions.job(of: 675, in: list) == "com.example.other" && SystemActions.job(of: 1, in: list) == nil && SystemActions.job(of: 1, in: "") == nil)
        check("重开：看得出后台服务起来了没有", SystemActions.isRunning("com.example.stats.sm", in: list) && !SystemActions.isRunning("com.example.idle", in: list) && !SystemActions.isRunning("com.example.none", in: list))
        let app = "/Applications/Stats.app/Contents/Resources/Bar.app/Contents/MacOS/Bar", family = ["com.example.idle.bar", "com.example.idle"]
        check("重开：单独开着的，找得到闲着的那个服务", SystemActions.idle(family, in: list) == ["com.example.idle"] && SystemActions.idle(["com.other"], in: list).isEmpty)
        check("重开：服务起的是不是它，看程序在哪", SystemActions.isRunning(app, by: "x = {\n\tprogram identifier = Contents/Resources/Bar.app/Contents/MacOS/Bar (mode: 2)\n}") && SystemActions.isRunning(app, by: "\tprogram = \(app)\n") && !SystemActions.isRunning(app, by: "\tprogram identifier = Contents/MacOS/Agent (mode: 2)") && !SystemActions.isRunning(app, by: ""))
    }
    /// 收起以后，系统给同一个程序换了个键，新记录还是关着的
    @MainActor static func rekeyed() {
        let list = entry(chat) + entry(meter), after = entry(chat, false) + entry(stats, false, [id(meter)])
        let bar = make("rekey-quit", list, [meterApp]), e = bar.engine(fold: [chat, meter])
        bar.rewrite(after); e.stop()
        check("换键后还没刷新就退出：照样放回，销账", bar.hidden.isEmpty && bar.ledger.isEmpty)
        let away = make("rekey-away", list, [meterApp]), a = away.engine(fold: [chat, meter])
        away.running = []; away.rewrite(after); a.refresh()
        let kept = away.ledger == [chat, stats]; a.unfold()
        check("换键时那个程序没在运行：账跟过去，展开放得回", kept && away.hidden.isEmpty)
        a.stop()
        // App 更新换了键，新键一开始就是开着的，旧键过期了但还留在名单里
        let updated = make("rekey-open", entry(meter, true, [binary("/Applications/Stats.app/Contents/Resources/Bar.app/Contents/MacOS/Bar")]), [meterApp])
        let o = updated.engine(fold: [meter])
        updated.rewrite(entry(meter, false, [gone]) + entry(stats, true, [id(meter)]))
        o.refresh()
        check("App 更新换了键，新键是开着的：不当成用户打开的，照旧收着", o.settings.arrangement.fold == [stats] && updated.hidden.contains(stats))
        o.stop()
    }
    /// 标识相近的两个独立 App：正式版和测试版
    @MainActor static func neighbours() async {
        let beta = stats + ".beta", betaApp = app(beta, 301, at: "/Applications/Stats Beta.app")
        let bar = make("beta-ledger", entry(stats) + entry(beta, false), [app(stats, 300, at: "/Applications/Stats.app"), betaApp])
        let e = bar.engine(fold: [stats])
        bar.running = [betaApp]; bar.rewrite(entry(beta, false)); e.refresh(); e.unfold()
        check("正式版卸载了：用户关掉的测试版还关着", bar.hidden == [beta])
        e.stop()
        let old = make("beta-repair", entry(stats, false, [binary("/Applications/Stats.app/Contents/MacOS/Stats")]) + entry(beta, true, [binary("/old/Stats Beta.app/Contents/MacOS/Stats Beta")]), [betaApp])
        let r = old.engine(), result = await r.repair(beta, step: .relist)
        check("修测试版：不动没在运行的正式版的记录", result == .needs(.relaunchApp) && old.store.load()?.entries.map(\.id) == [stats] && old.hidden == [stats])
        r.stop()
        // iStat 的真实情况：旧记录一条指着小程序，一条指着外层 App，都是同一个 App 留下的
        let both = make("outer", entry(meter, true, [gone]) + entry(stats, true, [binary("/old/Stats.app/Contents/MacOS/Stats")]), [meterApp]), b = both.engine()
        _ = await b.repair(meter, step: .relist)
        check("小程序和外层 App 的旧记录一起删", both.store.load()?.entries.isEmpty == true)
        b.stop()
    }
    @MainActor static func oddLists() {
        let twice = make("twice", entry(chat) + entry(mail) + entry(chat, false, [id(helper)]), [app(chat, 101), app(mail, 102)]), t = twice.engine(fold: [chat, mail])
        let folded = twice.store.load()?.entries.map(\.on) == [true, false, false]
        t.unfold(); t.stop()
        check("同一个键有两条：不碰它，别的照常收放", folded && twice.store.load()?.entries.map(\.on) == [true, true, false])
        let bad = FakeBar("places", data: pack([id(chat), ["isAllowed": true, "menuItemLocations": "x"] as [String: Any]] as [Any]))
        let before = try! Data(contentsOf: bad.file), b = bad.engine(fold: [chat])
        b.fold(); b.stop()
        check("位置字段不是列表：unknownFormat，一个字节都没变", b.phase == .unknownFormat && (try! Data(contentsOf: bad.file)) == before)
    }
    @MainActor static func floatingPanel() {
        let bar = FakeBar("floating"), e = bar.engine(fold: [chat])
        bar.clock = Date(timeIntervalSince1970: 1_000_000); e.unfold()
        bar.windows = [BarWindow(id: 9, pid: 101, layer: NSWindow.Level.floating.rawValue, alpha: 1, width: 300, height: 410)]
        bar.clock! += 11; e.tick(); let held = !e.isFolded
        bar.windows = []; bar.clock! += 9; e.tick(); let again = !e.isFolded
        bar.clock! += 2; e.tick()
        check("标准浮动面板开着也不收，关掉后重新计时", held && again && e.isFolded)
        e.stop()
    }
    /// 拨了没变化的，重启后还记得
    @MainActor static func remembersFailure() async {
        let bar = FakeBar("remember"), e = bar.engine()
        bar.stuck = [chat]; e.move(chat, to: .fold); await e.idle(); e.stop()
        let next = FoldEngine(store: bar.store, home: bar.home); next.world = bar.world; next.start()
        next.unfold(); next.fold()
        check("没变化的重启后还记着，照样收着", health(next, chat) == .noEffect && next.isFolded && bar.hidden == [chat, own])
        bar.stuck = []; next.move(chat, to: .never); await next.idle()
        check("再移一次就重新试，好了就忘掉", health(next, chat) == .ok && next.isFolded && Settings.load(bar.home).noEffect.isEmpty)
        next.stop()
    }
    /// 修复时换了键，图标还是不消失
    @MainActor static func repairKeepsGoing() async {
        let bar = make("repair-rekey", entry(chat) + entry(meter, true, [gone]), [app(chat, 101), meterApp]), e = bar.engine(fold: [meter])
        bar.stuck = [stats]; bar.onRelaunch = { bar.add(renamed); return true }
        var r = await e.repair(meter, step: .relaunchApp)
        check("键变了、图标没消失：不说修好了，接着问下一步", r == .needs(.restartMenuBar) && health(e, stats) == .noEffect)
        r = await e.repair(meter, step: .restartMenuBar)
        check("界面还拿着旧键也能接着修，不行就说没修好", r == .failed && health(e, stats) == .noEffect)
        bar.stuck = []
        r = await e.repair(meter, step: .restartMenuBar)
        check("修好了：返回新键，照排列收起", r == .repaired(id: stats) && health(e, stats) == .ok && bar.hidden == [stats])
        e.stop()
    }

    // MARK: 刘海屏
    /// 刘海屏放不下时系统自己会藏图标，尺子没动不能说明什么
    @MainActor static func crowded() async {
        let bar = FakeBar("crowded"), e = bar.engine()
        bar.crowded = true; bar.stuck = [chat]
        e.move(chat, to: .fold); await e.idle()
        check("刘海屏上没动静：不说失灵，照样收着", health(e, chat) == .ok && e.isFolded && bar.hidden == [chat, own])
        e.move(chat, to: .keep)
        let result = await e.tryOnce(chat, hold: 0.1)
        check("刘海屏上试一次没动静：说量不出来", result == .unsure && health(e, chat) == .ok && bar.hidden == [own])
        bar.stuck = []
        let moved = await e.tryOnce(chat, hold: 0.1)
        check("刘海屏上看到它消失又回来：照样算成功", moved == .ok(width: 30))
        e.stop()
    }
    /// 从下方那一条里点一个：只放回它，用完马上还
    @MainActor static func borrowing() {
        let bar = FakeBar("borrow"), e = bar.engine(fold: [chat, vpn, clock], never: [mail])
        bar.clock = Date(timeIntervalSince1970: 1_000_000)
        func after(_ s: Double) -> Bool { bar.clock! += s; e.tick(); return e.isFolded }
        let panel = BarWindow(id: 7, pid: 101, layer: 24, alpha: 1, width: 300, height: 800)
        e.reveal(chat)
        check("只放回点的那一个，别的还收着", bar.hidden == [vpn, clock, mail, own] && !e.isFolded && e.timer != nil)
        bar.windows = [panel]
        let held = !after(600); bar.windows = []; let soon = !after(0.4)
        check("面板开着不收，关掉后一秒就还回去", held && soon && after(1.1) && bar.hidden == everything && e.timer == nil)
        e.reveal(mail)
        check("始终隐藏的也能借", bar.hidden == [chat, vpn, clock, own])
        e.reveal(vpn)
        check("换一个：上一个还回去", bar.hidden == [chat, clock, mail, own])
        check("没打开面板：到设定时间才收", !after(9) && after(2) && bar.hidden == everything)
        e.update { $0.autoFold = 0 }; e.reveal(chat)
        check("设成从不自动收起：借出来的半分钟后也还", !after(29) && after(2) && e.timer == nil)
        e.reveal(own)
        check("常驻的不归它管", bar.hidden == everything && e.isFolded)
        e.stop()
    }
    /// 排列页给图标单独拍照：别的全收起来，拍完原样放回
    @MainActor static func portraits() {
        let bar = FakeBar("portraits"), e = bar.engine(fold: [mail])
        let calm = bar.hidden, all: Set<String> = [chat, mail, vpn, own, clock] // 时钟没在运行也收：名单上写的未必认得准，漏一个就可能差两三点放不下
        e.staged = true; e.solo(nil)
        check("先把名单上的全收起来，用户自己关掉的不记账", bar.hidden == all && Set(bar.ledger) == all.subtracting([own]))
        e.solo(chat)
        check("只留这一个，常驻的也收着", bar.hidden == all.subtracting([chat]) && Set(bar.ledger).isSuperset(of: [mail, vpn]))
        e.solo(mail)
        check("换一个：上一个收起来", bar.hidden == all.subtracting([mail]))
        // 拍到一半程序死了：看门狗按账本放回，常驻的一个不少
        _ = Ledger(home: bar.home).restore(bar.store)
        check("拍到一半死掉，常驻的全放回来", bar.hidden == [own])
        e.back(to: .folded); e.staged = false
        check("拍完原样放回", bar.hidden == calm && e.isFolded)
        e.setEnabled(false); e.solo(nil)
        check("暂停时不拍", bar.hidden == [own] && e.mode == .all)
        e.stop()
        check("退出后账销掉", bar.ledger.isEmpty && bar.hidden == [own])
    }
    /// 点折栏图标做什么
    @MainActor static func clicking() {
        let bar = FakeBar("clicking"), e = bar.engine(fold: [chat], never: [mail]), away: Set = [chat, mail, own]
        let old = try? JSONDecoder().decode(Settings.self, from: Data(#"{"style":"auto","autoFold":20}"#.utf8))
        check("不管哪块屏，默认都在下方弹出；存着旧的「自动」的也是", e.opensBelow && old?.style == .below && old?.autoFold == 20)
        e.update { $0.style = .inBar }; Shelf.log = []; Windows.opened = 0
        e.primaryAction(); let back = bar.hidden == [mail, own]; e.primaryAction()
        check("放回菜单栏原处：点一下出来，再点收起", back && bar.hidden == away && Shelf.log.isEmpty)
        e.update { $0.style = .below }
        e.primaryAction(); e.primaryAction(all: true, byKey: true)
        check("在下方弹出：菜单栏上的不动，⌥ 连始终隐藏的一起", Shelf.log == ["open", "open all keys"] && bar.hidden == away)
        Shelf.isOpen = true; e.primaryAction(); Shelf.isOpen = false; Shelf.justClosed = true; e.primaryAction(); Shelf.justClosed = false
        check("已经弹着、或者刚因为这一下关掉：不再打开", Shelf.log == ["open", "open all keys", "close", "close"])
        Shelf.isOpen = true; Shelf.log = []; e.primaryAction(byKey: true); Shelf.isOpen = false
        check("按快捷键收：不算点了别处，开着的面板要替它关", Shelf.log == ["close force"])
        e.reveal(chat); e.primaryAction()
        check("上次借出来的先还回去，再弹出", bar.hidden == away && Shelf.log.last == "open")

        // 在那一条里点图标
        e.fold(); Shelf.log = []; Windows.guided = []
        let target = e.apps.first { $0.id == chat }!
        e.use(target)
        check("没有权限：先说清楚怎么允许，不叫用户再点一下", Windows.guided == [target.name] && Shelf.log.isEmpty && bar.hidden == away)
        bar.canPress = true; Windows.allow()
        check("一允许，刚才点的马上打开", e.mode == .one(chat) && !bar.hidden.contains(chat) && Shelf.log.isEmpty)
        e.fold(); Windows.guided = []; e.use(target)
        check("有权限：点一下就打开，什么都不问", e.mode == .one(chat) && Windows.guided.isEmpty && Shelf.log.isEmpty)
        e.fold(); bar.canPress = false; Windows.askedToPress = true; e.use(target)
        check("用户说了以后再说：不再打断，放回菜单栏让他自己点", e.mode == .one(chat) && Windows.guided.isEmpty && Shelf.log == ["hint"])
        Windows.askedToPress = false; e.fold()
        e.setEnabled(false); e.primaryAction(); e.setEnabled(true); e.restoreAll(); e.primaryAction()
        check("暂停时、没有要收的时：打开设置", Windows.opened == 2)
        e.stop()
    }
}
