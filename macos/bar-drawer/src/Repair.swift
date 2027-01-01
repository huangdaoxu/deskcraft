// 开关失灵时的修复：一次只做一步，更打扰人的下一步由界面先问用户。
import AppKit

/// 试一次或修复之后的结果，界面照着说人话。
enum TryResult: Equatable {
    case ok(width: Double)
    /// 开关拨了，图标没消失 / 没回来 / 写不进去，什么都没改
    case notGone, notBack, refused
    /// 开关正常收放了，但量不出图标动没动（比如刘海屏上太挤），请用户看一眼
    case unsure
}
enum RepairStep: Int, CaseIterable { case relist, relaunchApp, restartMenuBar }
enum RepairResult: Equatable {
    /// 修好了。系统重新登记后，这个 App 在名单里的键可能变了，之后要用新的 id。
    case repaired(id: String)
    /// 这一步没修好，下一步更打扰人，先问用户
    case needs(RepairStep)
    case failed
}

extension FoldEngine {
    private var newBackup: URL { home.appendingPathComponent("backups/list-\(Int(Date().timeIntervalSince1970 * 1000)).plist") }

    /// 开关在它名下，里面登记的却全是别的程序，拨了没用：App 换了画图标的程序，系统没跟着改（ChatGPT 就是）。
    /// 看到图标确实是它自己画的，就把它补进自己那条，马上就管用，不用重开它。只管用户要收起来的
    private func needsMend(_ id: String) -> Bool { !stopped && phase == .ready && settings.enabled && settings.arrangement.zone(of: id) != .keep && misfiled.contains(id) }
    func mend() {
        let now = awakeTime()
        for id in misfiled.subtracting(pending) where needsMend(id) && mending[id, default: 0] <= now {
            mending[id] = now + 30 // 它可能真没有图标，别每次收放都去问一遍
            Task { [weak self] in
                guard let self, let app = await self.painter(of: id, waits: self.world.waits) else { return }
                self.enqueue { [weak self] in self?.mend(id, app) }
            }
        }
    }
    /// 刚拖进来，等着核对的：只问一次，问不到就先核对，回头再补
    func mendFirst(_ id: String) async { if needsMend(id), let app = await painter(of: id, waits: [0]) { mend(id, app) } }
    /// 图标是它的哪个进程画的。菜单栏挤的时候它被系统藏着，问不到，别的收走以后才露出来，所以隔一会儿再问
    private func painter(of id: String, waits: [Int]) async -> RunningApp? {
        guard let apps = processes[id], world.canPress(apps.map(\.id)) else { return nil }
        let draws = world.draws
        for wait in waits {
            if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
            guard needsMend(id) else { return nil }
            if let app = await inBackground({ apps.first(where: draws) }) { return app }
        }
        return nil
    }
    private func mend(_ id: String, _ app: RunningApp) {
        // 问它的工夫，用户可能又拖了回去，它登记的那个程序可能也开了
        guard needsMend(id), let places = store.load()?.entry(id)?.places, !world.running().contains(where: { places.contains($0.id) }) else { return }
        let book = Ledger(home: home), isOurs = book.ids.contains(id)
        guard !isOurs || book.widen(id, with: app.id) else { return }
        writes += 1
        // 用户自己关过的，因为登记错了，其实一直露着。补上的那一刻，旧的「关」就会生效，账上又没有，以后就叫不出来了。所以先改成开，再照常记账、收起
        switch store.mend(id, with: app.id, places: places, opening: !isOurs, backup: newBackup) {
        case true?: noEffect.remove(id); Trace.add("\(id) 的开关里登记的是 \(places.joined(separator: "、"))，把它自己补进去了") // 日志
        case false?: broken[id] = places
        case nil: break
        }
        reconcile()
    }
    /// 打开折叠栏时看见这几个还在菜单栏上，那一条里就不再画。其中已经收过的，是开关不管用：标成失灵，用户可以点「修复…」
    func sawOutside(_ ids: Set<String>) {
        if outside != ids { outside = ids }
        let stuck = (store.load()?.entries ?? []).filter { e in e.id.map { ids.contains($0) && closed.contains($0) } == true }
        guard !stuck.isEmpty else { return }
        for e in stuck { broken[e.id!] = e.places; Trace.add("\(e.id!) 收了还在菜单栏上，开关不管用") } // 日志
        reconcile()
    }
    func fix(_ asked: String, step: RepairStep) async -> RepairResult {
        reconcile()
        let id = processes[asked] == nil ? rekeyed[asked] ?? asked : asked
        let targets = processes[id] ?? repairing[id] ?? []
        guard !stopped, phase == .ready, !targets.isEmpty, let list = store.load() else { return .failed }
        repairing[id] = targets
        fixing = id; reconcile() // 动手之前先放回
        defer { fixing = nil }
        switch step {
        case .relist:
            // 同一个 App 名下别的过期记录一起删，不然它会换个键接着挡路
            let running = world.running()
            let dead = targets.flatMap { app in app.family.filter { list.entry($0)?.isLeftover(of: app, among: running) == true } }
            for key in Set(dead + [id]) where list.entry(key) != nil {
                writes += 1
                guard store.forget(key, backup: newBackup) else { return .failed }
            }
        case .relaunchApp:
            guard await world.relaunch(targets) else { return .failed }
        case .restartMenuBar:
            world.restartMenuBar()
        }
        let wait = world.patience[step.rawValue], next = RepairStep(rawValue: step.rawValue + 1)
        // 后两步旧记录可能原样还在，马上去看会以为已经好了，先等图标出来
        if step != .relist { try? await Task.sleep(for: .seconds(wait / 4)) }
        guard let new = await registered(targets, within: wait), !stopped else {
            fixing = nil; reconcile()
            return next.map { .needs($0) } ?? .failed
        }
        repairing[id] = nil; fixing = nil; noEffect.remove(id); noEffect.remove(new); broken[id] = nil; broken[new] = nil
        reconcile {
            if new != id, let now = store.load() { rename(id, to: new, now.entries) }
            // 要收的先别关，下面单独收它、用尺子核对
            if mode == .folded, settings.enabled, settings.arrangement.zone(of: new) != .keep { pending.insert(new) }
        }
        await check(new)
        // 记录补上了图标还是不消失，就接着走下一步
        if noEffect.contains(new) {
            if new != asked { rekeyed[asked] = new }
            return next.map { .needs($0) } ?? .failed
        }
        rekeyed[asked] = nil
        return .repaired(id: new)
    }

    /// 等系统补上一条管着它的记录，返回它的键。
    private func registered(_ targets: [RunningApp], within seconds: Double) async -> String? {
        let ids = Set(targets.map(\.id)), end = awakeTime() + seconds
        repeat {
            try? await Task.sleep(for: .milliseconds(200))
            guard let list = store.load()?.entries else { continue }
            for app in world.running() where ids.contains(app.id) {
                if let key = list.owner(of: app.id, at: app.path)?.id { return key }
            }
        } while awakeTime() < end && !stopped
        return nil
    }
}

/// 修复时动别的进程的两个动作。
enum SystemActions {
    /// 正常退出（不强退）画图标的程序，再打开，不抢焦点。5 秒没退出就算了。
    /// 该由后台服务起的，还让它起。iStat Menus 的菜单栏小程序归它自己的后台服务管，直接打开的话，它不认得这一份，
    /// 下次打开 iStat 又会起一份。两份受同一个开关管，一起放出来要两倍的地方，哪个都放不下，点了就打不开
    @MainActor static func relaunch(_ apps: [RunningApp]) async -> Bool {
        // 进程号可能已经换给别人了，标识对得上才动
        let targets = apps.compactMap { a in NSRunningApplication(processIdentifier: a.pid).flatMap { $0.bundleIdentifier == a.id ? (app: $0, path: a.path, family: a.family) : nil } }
        func isAlive(_ app: NSRunningApplication) -> Bool { kill(app.processIdentifier, 0) == 0 }
        // 先查清楚是谁起的，再请它们退出：退出以后就查不到了
        let list = await inBackground { launchctl(["list"]) }
        var jobs: [String: Set<String>] = [:]
        for t in targets {
            let pid = t.app.processIdentifier, program = t.app.executableURL?.path ?? "", family = t.family
            if let name = await inBackground({ job(of: pid, in: list) ?? idle(family, in: list).first { isRunning(program, by: launchctl(["print", "gui/\(getuid())/\($0)"])) } }) { jobs[t.path, default: []].insert(name) }
        }
        for t in targets { t.app.terminate() }
        for _ in 0..<50 where targets.contains(where: { isAlive($0.app) }) { try? await Task.sleep(for: .milliseconds(100)) }
        let stuck = Set(targets.filter { isAlive($0.app) }.map(\.path))
        var isDone = stuck.isEmpty
        for path in Set(apps.map(\.path)).subtracting(stuck) { // 有一个不肯退，别的也要重新打开
            if let names = jobs[path], await revive(names) { continue }
            // 自己已经回来了的，别再开一份。后台服务叫不起来的（被停用了）就直接打开，单独开着总比没有强
            if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == path }) { continue }
            let quietly = NSWorkspace.OpenConfiguration(); quietly.activates = false
            do { _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: quietly) } catch { isDone = false }
        }
        return isDone
    }
    /// 同一家的、现在没在跑的后台服务。以前的「修复」会把程序单独打开，管它的服务就闲着，这回还给它
    nonisolated static func idle(_ family: [String], in list: String) -> [String] {
        list.split(separator: "\n").compactMap { let p = $0.split(separator: "\t"); return p.count == 3 && p[0] == "-" && family.contains(where: p[2].hasPrefix) ? String(p[2]) : nil }
    }
    /// 这个服务起的是不是它。text 是 launchctl print 打印的，写的可能是完整路径，也可能是从外层 App 里算起的
    nonisolated static func isRunning(_ program: String, by text: String) -> Bool {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.contains {
            for start in ["program identifier = ", "program = "] where $0.hasPrefix(start) {
                let path = $0.dropFirst(start.count).replacingOccurrences(of: #" \(mode: \d+\)$"#, with: "", options: .regularExpression)
                return !path.isEmpty && (program == path || program.hasSuffix("/" + path))
            }
            return false
        }
    }
    /// 让后台服务把它们重新起来，等到都在跑。3 秒还没起来就是 false
    @MainActor private static func revive(_ jobs: Set<String>) async -> Bool {
        for name in jobs { _ = await inBackground { launchctl(["kickstart", "gui/\(getuid())/\(name)"]) } }
        for _ in 0..<20 {
            let list = await inBackground { launchctl(["list"]) }
            if jobs.allSatisfy({ isRunning($0, in: list) }) { return true }
            try? await Task.sleep(for: .milliseconds(150))
        }
        Trace.add("后台服务没起来，直接打开") // 日志
        return false
    }
    nonisolated static func isRunning(_ job: String, in list: String) -> Bool {
        list.split(separator: "\n").contains { let p = $0.split(separator: "\t"); return p.count == 3 && p[2] == job && p[0] != "-" }
    }
    /// 这个进程归哪个后台服务管，普通打开的是 nil。list 是 launchctl list 打印的：每行是进程号、上次的退出码、名字，
    /// 普通打开的 App 名字都以 application. 开头
    nonisolated static func job(of pid: pid_t, in list: String) -> String? {
        for line in list.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            if parts.count == 3, parts[0] == "\(pid)" { return parts[2].hasPrefix("application.") ? nil : String(parts[2]) }
        }
        return nil
    }
    private nonisolated static func launchctl(_ arguments: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = arguments
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
    /// 只结束这两个系统进程，系统会马上自动重开。
    @MainActor static func restartMenuBar() {
        for id in ["com.apple.MenuBarAgent", "com.apple.controlcenter"] {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) { kill(app.processIdentifier, SIGTERM) }
        }
    }
}
