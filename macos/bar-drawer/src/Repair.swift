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
                let backup = home.appendingPathComponent("backups/list-\(Int(Date().timeIntervalSince1970 * 1000)).plist")
                writes += 1
                guard store.forget(key, backup: backup) else { return .failed }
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
        repairing[id] = nil; fixing = nil; noEffect.remove(id); noEffect.remove(new)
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
    /// 正常退出（不强退）画图标的程序，再从原位置打开，不抢焦点。5 秒没退出就算了。
    @MainActor static func relaunch(_ apps: [RunningApp]) async -> Bool {
        // 进程号可能已经换给别人了，标识对得上才动
        let targets = apps.compactMap { a in NSRunningApplication(processIdentifier: a.pid).flatMap { $0.bundleIdentifier == a.id ? $0 : nil } }
        let pids = targets.map(\.processIdentifier)
        for t in targets { t.terminate() }
        for _ in 0..<50 where pids.contains(where: { kill($0, 0) == 0 }) { try? await Task.sleep(for: .milliseconds(100)) }
        if pids.contains(where: { kill($0, 0) == 0 }) { return false }
        for path in Set(apps.map(\.path)) {
            let quietly = NSWorkspace.OpenConfiguration(); quietly.activates = false
            do { _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: quietly) } catch { return false }
        }
        return true
    }
    /// 只结束这两个系统进程，系统会马上自动重开。
    @MainActor static func restartMenuBar() {
        for id in ["com.apple.MenuBarAgent", "com.apple.controlcenter"] {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) { kill(app.processIdentifier, SIGTERM) }
        }
    }
}
