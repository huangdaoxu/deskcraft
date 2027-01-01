// 乱点耐力测试：用真鼠标随机点、连点、右键、切面板、移菜单栏、重启假 App、进出全屏，持续约 6 分钟。
// 带随机种子可重放；每 15-25 步收尾核对不变量，全程逐帧盯紧菜单栏防漏图标，头尾对比内存与窗口数。
import AppKit

/// 确定性随机数（SplitMix64），同一颗种子完全重放同一串动作与间隔。
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9e3779b97f4a7c15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
    mutating func double(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + Double(next() >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }
    mutating func int(in range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.upperBound - range.lowerBound + 1))
    }
    mutating func pick<T>(_ list: [T]) -> T { list[int(in: 0...(list.count - 1))] }
}

private func postRight(_ type: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .right)?.post(tap: .cghidEventTap) }
private func quickMove(_ p: CGPoint) {
    let a = CGEvent(source: nil)!.location
    for i in 1...3 { post(.mouseMoved, CGPoint(x: a.x + (p.x - a.x) * Double(i) / 3, y: a.y + (p.y - a.y) * Double(i) / 3)); usleep(4000) }
}
private func quickClick(_ p: CGPoint) { quickMove(p); usleep(8_000); post(.leftMouseDown, p); usleep(25_000); post(.leftMouseUp, p) }
private func rightClick(_ p: CGPoint) { quickMove(p); usleep(15_000); postRight(.rightMouseDown, p); usleep(35_000); postRight(.rightMouseUp, p) }
private func rapidClicks(_ p: CGPoint, times: Int, gapMs: Int) {
    quickMove(p); usleep(15_000)
    for i in 0..<times {
        post(.leftMouseDown, p); usleep(30_000); post(.leftMouseUp, p)
        if i + 1 < times { usleep(UInt32(gapMs * 1000)) }
    }
}

/// 运行命令行并取输出，用于内存和截屏等外部检查。
private func shellOut(_ path: String, _ args: [String]) -> String {
    let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = out; p.standardError = Pipe()
    guard (try? p.run()) != nil else { return "" }
    let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

private func crashReports() -> Set<String> {
    let fm = FileManager.default
    let dirs = [fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports"), URL(fileURLWithPath: "/Library/Logs/DiagnosticReports")]
    return Set(dirs.flatMap { d in ((try? fm.contentsOfDirectory(atPath: d.path)) ?? []).filter { $0.localizedCaseInsensitiveContains("BarDrawer") }.map { "\(d.path)/\($0)" } })
}

private func resourceSnapshot(pid: pid_t) -> (rssKB: Int, drawerWins: Int, drawerDetail: String, allWins: Int, footprint: String) {
    let rss = Int(shellOut("/bin/ps", ["-o", "rss=", "-p", "\(pid)"])) ?? -1
    let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    let mine = all.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid }
    let detail = mine.map { w -> String in
        let l = w[kCGWindowLayer as String] as? Int ?? -1
        let on = (w[kCGWindowIsOnscreen as String] as? Bool) == true ? "显" : "隐"
        let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        return "层\(l)\(on)(\(Int(b.width))x\(Int(b.height)))"
    }.joined(separator: ",")
    let fpRaw = shellOut("/usr/bin/footprint", ["-p", "\(pid)"])
    let fpLine = fpRaw.split(separator: "\n").first { $0.contains("phys_footprint") || $0.contains("Footprint") }.map(String.init) ?? ""
    return (rss, mine.count, detail, all.count, fpLine)
}

@main struct Monkey {
    static let foldedNames = ["Stats", "Boxes", "Clips", "Cloud"]
    static let foldedIDs = Set(foldedNames.map { "lab.fake." + $0.lowercased() })
    static let keptNames = ["Chat", "Music"]
    static let allFakeIDs = (foldedNames + keptNames).map { "lab.fake." + $0.lowercased() }

    static func wait(_ seconds: Double, _ ready: () -> Bool) async -> Double? {
        let end = now() + seconds
        while now() < end { if ready() { return now() }; try? await Task.sleep(for: .milliseconds(8)) }
        return nil
    }
    static func fmtSec(_ t: Double, since start: Double) -> String { String(format: "%6.2fs", t - start) }

    static func main() async throws {
        let appsDir = URL(fileURLWithPath: CommandLine.arguments[1])
        let shotsDir = URL(fileURLWithPath: CommandLine.arguments[2])
        let seedArg = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : ""
        let durArg = CommandLine.arguments.count > 4 ? CommandLine.arguments[4] : ""
        let seed: UInt64 = UInt64(seedArg) ?? UInt64.random(in: 1...UInt64.max)
        let duration: Double = Double(durArg) ?? 360.0
        var rng = SeededRNG(seed: seed)

        let screen = CGDisplayBounds(CGMainDisplayID())
        let drawer = Drawer()
        let initialPID = drawer.pid
        guard initialPID != 0, let initialHandle = drawer.handle else {
            print("失败 折栏没在运行或找不到折栏图标"); exit(1)
        }
        let initialCrashes = crashReports()
        let film = Film(width: Int(screen.width), height: 90)
        try await film.start()
        await pause(1.5)

        let t0 = now()
        print("== 乱点耐力测试开始 种子=\(seed) 时长=\(Int(duration))秒 折栏PID=\(initialPID) 屏幕=\(Int(screen.width))x\(Int(screen.height)) 折栏图标=\(initialHandle)")
        let headRes = resourceSnapshot(pid: initialPID)
        print("资源(开始): RSS=\(headRes.rssKB)KB (\(String(format: "%.1f", Double(headRes.rssKB) / 1024))MB) 折栏窗口=\(headRes.drawerWins)[\(headRes.drawerDetail)] 系统窗口=\(headRes.allWins)\(headRes.footprint.isEmpty ? "" : " | \(headRes.footprint)")")
        fflush(stdout)

        let away = CGPoint(x: 300, y: screen.height - 200)
        var inFullscreen = false, fullBarVisible = true
        var totalSteps = 0, totalSegments = 0, totalFailures = 0, leakShots = 0, failShots = 0
        var ignoreFilm: [ClosedRange<Double>] = []
        var counts: [String: Int] = [:]

        func currentSpot() -> CGPoint { let h = drawer.handle ?? initialHandle; return CGPoint(x: h.midX, y: 12) }
        func ensureBarForHandle() async { if inFullscreen && !fullBarVisible && drawer.row == nil { await setFullBar(true) } }
        // 折栏图标左边那一截本来是空的。常驻的 App 重开以后，折栏图标会换位置，取这一段里它到过的最左边
        var leftmost = initialHandle.minX
        func noteHandle() { if let x = drawer.handle?.minX, x > 460 { leftmost = min(leftmost, x) } }
        func drawerLeftovers() -> [Window] { let pid = process(Drawer.id); return windows().filter { $0.pid == pid && ($0.layer >= 24 || $0.layer < 0) && ($0.frame.width > 50 || $0.frame.height > 35) } }
        func fakeLeftovers() -> [(String, Window)] {
            let wins = windows()
            return allFakeIDs.flatMap { id -> [(String, Window)] in
                let pid = process(id); guard pid != 0 else { return [] }
                return wins.filter { $0.pid == pid && $0.layer >= 24 && $0.frame.height > 40 }.map { (id, $0) }
            }
        }
        func visibleContent() -> (kind: String, win: Window)? {
            let wins = windows(), statsPid = process("lab.fake.stats"), clipsPid = process("lab.fake.clips"), drawerPid = process(Drawer.id)
            if let w = wins.first(where: { $0.pid == drawerPid && $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) && $0.frame.height > 60 && $0.frame.minY > 70 }) {
                return ("menu", w)
            }
            if let w = wins.first(where: { $0.pid == statsPid && $0.layer >= 24 && $0.frame.height > 200 }) { return ("Stats", w) }
            if let w = wins.first(where: { $0.pid == clipsPid && $0.layer >= 24 && $0.frame.height > 100 }) { return ("Clips", w) }
            return nil
        }
        func setFullBar(_ on: Bool) async {
            CFPreferencesSetValue("AppleMenuBarVisibleInFullscreen" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            DistributedNotificationCenter.default().postNotificationName(.init("AppleInterfaceFullScreenMenuBarVisibilityChangedNotification"), object: nil, userInfo: nil, deliverImmediately: true)
            _ = await wait(3.0) { windows().contains { $0.layer == 24 && $0.frame.minY == 0 && $0.frame.width == screen.width } == on }
            fullBarVisible = on
        }
        func launchApp(_ name: String) {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = name == "Full" ? [appsDir.appendingPathComponent("Full.app").path] : ["-g", appsDir.appendingPathComponent("\(name).app").path]
            try? p.run(); p.waitUntilExit()
        }
        func quitApp(_ bundleID: String) async {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach { $0.terminate() }
            if await wait(2.0, { process(bundleID) == 0 }) == nil {
                NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach { $0.forceTerminate() }
                _ = await wait(1.0) { process(bundleID) == 0 }
            }
        }
        /// 已知的限制，不算失败：菜单栏自己收着时，右键没法替用户点，只能把图标放回去请他自己点；那时打开的那一条也没有幕布
        func knownGaps(since last: String?) -> [ClosedRange<Double>] {
            let all = drawer.trace, clock = DateFormatter(); clock.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
            let today = clock.string(from: Date()).prefix(11)
            func at(_ line: String) -> Double { clock.date(from: String(today) + String(line.prefix(12))).map { now() - Date().timeIntervalSince($0) } ?? now() }
            // 放回去的那个刚收起来，马上又打开：幕布拍下的画面里还有它，要等这一次关掉才没有
            var gaps: [ClosedRange<Double>] = [], from: Double?, reopened = false
            for line in all[(last.flatMap { all.lastIndex(of: $0) }.map { $0 + 1 } ?? 0)...] {
                if line.contains("unreachable") || line.contains("拍不到，重新找了一遍") { from = from ?? at(line) - 0.3 }
                if line.contains("打开那一条"), from != nil { reopened = true }
                if line.contains("揭开幕布"), reopened, let a = from { gaps.append(a...max(a, at(line) + 0.5)); from = nil; reopened = false }
            }
            return gaps + (from.map { [$0...now()] } ?? [])
        }
        func saveShot(_ name: String) { guard failShots < 12 else { return }; failShots += 1; _ = shellOut("/usr/sbin/screencapture", ["-x", shotsDir.appendingPathComponent(name).path]) }
        func reportFailure(seg: Int, title: String, detail: String, actions: [String], traceBefore: String?) {
            totalFailures += 1
            print("失败 [第\(seg)段 种子=\(seed)] \(title)：\(detail)")
            print("  -- 本段动作（\(actions.count) 步）：")
            for a in actions { print("     \(a)") }
            let all = drawer.trace
            let from = traceBefore.flatMap { all.lastIndex(of: $0) }.map { $0 + 1 } ?? max(0, all.count - 30)
            print("  -- 折栏日志（\(all.count - from) 条）：")
            for line in all[from...] { print("     \(line)") }
            fflush(stdout)
        }

        // 确保开始前干净
        click(away); await pause(1.0)
        film.forget()
        var segStart = now()

        while now() - t0 < duration {
            totalSegments += 1
            let seg = totalSegments
            let stepsInSeg = rng.int(in: 15...25)
            let traceBefore = drawer.trace.last
            var actions: [String] = []
            ignoreFilm.removeAll()

            for step in 1...stepsInSeg {
                if now() - t0 >= duration { break }
                totalSteps += 1
                let roll = rng.int(in: 0...99)
                // 约 50% 短间隔并用快点（~40ms），制造真实动作碰撞；50% 正常滑行点击
                let fast = rng.int(in: 0...99) < 50
                let tap: (CGPoint) -> Void = { p in if fast { quickClick(p) } else { click(p) } }
                let ts = fmtSec(now(), since: t0)
                var desc = "", kind = ""

                switch roll {
                case 0..<15: // 点折栏图标
                    kind = "handle"; await ensureBarForHandle()
                    let p = currentSpot(); tap(p)
                    desc = "点折栏图标(\(Int(p.x)),\(Int(p.y)))"
                case 15..<41: // 点那一条里某一格
                    let name = rng.pick(foldedNames)
                    if drawer.row != nil, let c = drawer.cell(name) {
                        kind = "cell"; tap(c); desc = "点格子 \(name)(\(Int(c.x)),\(Int(c.y)))"
                    } else {
                        kind = "handle"; await ensureBarForHandle()
                        let p = currentSpot(); tap(p); desc = "那一条未开→点折栏(\(Int(p.x)),\(Int(p.y)))"
                    }
                case 41..<53: // 连点同一格两三下，或快速连切不同格
                    kind = "rapid"
                    let times = rng.int(in: 2...3), gapMs = rng.int(in: 30...100)
                    if drawer.row != nil, rng.int(in: 0...1) == 0 {
                        var hit: [String] = []
                        for i in 0..<times {
                            let n = rng.pick(foldedNames)
                            if let c = drawer.cell(n) { quickClick(c); hit.append(n) }
                            if i + 1 < times { usleep(UInt32(gapMs * 1000)) }
                        }
                        desc = "快切不同格 \(hit.joined(separator: "→"))(间隔\(gapMs)ms)"
                    } else if drawer.row != nil, let n = Optional(rng.pick(foldedNames)), let c = drawer.cell(n) {
                        rapidClicks(c, times: times, gapMs: gapMs)
                        desc = "连点格子 \(n) x\(times)(间隔\(gapMs)ms)"
                    } else {
                        await ensureBarForHandle(); let p = currentSpot()
                        rapidClicks(p, times: times, gapMs: gapMs)
                        desc = "连点折栏图标 x\(times)(间隔\(gapMs)ms)"
                    }
                case 53..<65: // 点空白处
                    kind = "away"
                    let p = CGPoint(x: rng.double(in: 80...420), y: rng.double(in: 220...560))
                    tap(p); desc = "点空白(\(Int(p.x)),\(Int(p.y)))"
                case 65..<75: // 点开以后在面板/气泡/复制菜单里点一下
                    kind = "inside"
                    func clickInside(_ item: (kind: String, win: Window)) -> String {
                        let w = item.win.frame
                        let y = item.kind == "menu" ? w.minY + CGFloat(rng.pick([18, 42, 66])) : w.midY
                        let p = CGPoint(x: w.midX, y: min(y, w.maxY - 8)); tap(p)
                        return "点\(item.kind)内部(\(Int(p.x)),\(Int(p.y)))"
                    }
                    if let cur = visibleContent() {
                        desc = clickInside(cur)
                    } else if drawer.row != nil, let target = Optional(rng.pick(foldedNames)), let c = drawer.cell(target) {
                        quickClick(c); await pause(0.45)
                        if let cur = visibleContent() { desc = "点 \(target) 并" + clickInside(cur) }
                        else { desc = "点 \(target)(0.45s内未见内容)" }
                    } else {
                        await ensureBarForHandle(); let p = currentSpot(); tap(p); desc = "无开着内容→点折栏"
                    }
                case 75..<83: // 鼠标移到菜单栏最上边再移回来
                    kind = "hoverTop"
                    let topPt = CGPoint(x: rng.double(in: 180...820), y: 2)
                    let backPt = CGPoint(x: rng.double(in: 180...760), y: rng.double(in: 200...520))
                    move(topPt); await pause(rng.double(in: 0.05...0.22)); move(backPt)
                    desc = "划顶边(\(Int(topPt.x)),2)→回(\(Int(backPt.x)),\(Int(backPt.y)))"
                case 83..<90: // 点常驻图标 Chat / Music
                    kind = "kept"
                    let name = rng.pick(keptNames), bid = "lab.fake." + name.lowercased()
                    if let r = drawer.icon(process(bid)) {
                        let p = CGPoint(x: r.midX, y: 12); tap(p)
                        desc = "点常驻图标 \(name)(\(Int(p.x)),12)"
                    } else {
                        tap(away); desc = "常驻图标 \(name) 未找到→点空白"
                    }
                case 90..<96: // 右键点某一格
                    kind = "right"
                    let name = rng.pick(foldedNames)
                    if drawer.row != nil, let c = drawer.cell(name) {
                        rightClick(c); desc = "右键格子 \(name)(\(Int(c.x)),\(Int(c.y)))"
                    } else {
                        await ensureBarForHandle(); let p = currentSpot(); tap(p); desc = "那一条未开→点折栏(原计划右键\(name))"
                    }
                case 96..<98: // 假 App 退出再启动（优先挑当前正开着面板/气泡的那个）
                    kind = "restart"
                    let openName = visibleContent().flatMap { ["Stats", "Clips"].contains($0.kind) ? $0.kind : nil }
                    let name = openName ?? rng.pick(foldedNames), bid = "lab.fake." + name.lowercased()
                    let oldPid = process(bid)
                    await quitApp(bid); await pause(rng.double(in: 0.3...0.8))
                    launchApp(name)
                    _ = await wait(3.0) { process(bid) != 0 && process(bid) != oldPid }
                    await pause(0.5)
                    desc = "重启假App \(name)\(openName != nil ? "(面板开着时)" : "")(\(oldPid)→\(process(bid)))"
                case 98..<100: // 进出全屏或切换全屏菜单栏显隐
                    kind = "space"
                    if !inFullscreen {
                        let a0 = now(); launchApp("Full"); await pause(2.8)
                        inFullscreen = process("lab.fake.full") != 0
                        if inFullscreen { await setFullBar(true) }
                        ignoreFilm.append(a0...now()); desc = "进全屏(菜单栏=露)"
                    } else if drawer.row != nil && fullBarVisible {
                        await setFullBar(false); desc = "全屏菜单栏收走(那一条开着)"
                    } else if !fullBarVisible {
                        await setFullBar(true); desc = "全屏菜单栏重新露出来"
                    } else {
                        let a0 = now(); await quitApp("lab.fake.full"); await pause(2.2)
                        inFullscreen = false; fullBarVisible = true
                        ignoreFilm.append(a0...now()); desc = "退全屏回桌面"
                    }
                default: break
                }
                counts[kind, default: 0] += 1; noteHandle()
                actions.append("#\(step) [\(ts)]\(fast ? "快" : "") \(desc)")
                await pause(fast ? rng.double(in: 0.03...0.22) : rng.double(in: 0.25...1.5))
            }

            // 1) 收尾：点空白处，等 3 秒（连同关掉和揭开幕布的全程一起纳入本段录屏检查）
            click(away)
            await pause(3.0)

            // 1a) 全程录屏逐帧检查：本段内（含打开、乱点、关掉揭幕）收着的图标不能在真菜单栏里冒出来
            noteHandle()
            let gap = 460..<max(461, Int(leftmost) - 3)
            let segFrames = film.since(segStart)
            var badMarks: [String] = [], passed = 0
            let known = knownGaps(since: traceBefore)
            for f in segFrames {
                if ignoreFilm.contains(where: { $0.contains(f.time) }) { continue }
                let m = f.marks(film.width, x: gap, y: 4..<26)
                guard !m.isEmpty else { continue }
                if known.contains(where: { $0.contains(f.time) }) { passed += 1; continue }
                if badMarks.count < 4, leakShots < 12 {
                    leakShots += 1
                    f.save(film.width, to: shotsDir.appendingPathComponent("leak-\(leakShots)-seg\(seg)-\(Int((f.time - segStart) * 1000))ms.png"))
                }
                badMarks.append("\(Int((f.time - segStart) * 1000))ms(\(m.map { "\($0.lowerBound)-\($0.upperBound)" }.joined(separator: ",")))")
            }
            if !badMarks.isEmpty {
                reportFailure(seg: seg, title: "真菜单栏冒出收着的图标", detail: "\(badMarks.count)/\(segFrames.count) 帧有异物（gap=\(gap)）：\(badMarks.prefix(6).joined(separator: "，"))", actions: actions, traceBefore: traceBefore)
            }

            // 2a) 屏幕上不该有任何残余（那一条、幕布、遮挡、面板、气泡、菜单）
            let dLeft = drawerLeftovers(), fLeft = fakeLeftovers()
            if !dLeft.isEmpty || !fLeft.isEmpty {
                saveShot("fail-seg\(seg)-leftover.png")
                let dStr = dLeft.map { "折栏层\($0.layer)(\(Int($0.frame.minX)),\(Int($0.frame.minY)),\(Int($0.frame.width))x\(Int($0.frame.height)) 透明度\($0.alpha))" }
                let fStr = fLeft.map { "\($0.0)层\($0.1.layer)(\(Int($0.1.frame.minX)),\(Int($0.1.frame.minY)),\(Int($0.1.frame.width))x\(Int($0.1.frame.height)))" }
                reportFailure(seg: seg, title: "点空白 3 秒后仍有残余窗口", detail: (dStr + fStr).joined(separator: "；"), actions: actions, traceBefore: traceBefore)
            }

            // 2b) closed 和 mode 核对
            // 已知的限制：菜单栏收着时按右键，图标会放回菜单栏请用户自己点，不算错。收回去再往下走
            let own = drawer.trace, first = (traceBefore.flatMap { own.lastIndex(of: $0) }.map { $0 + 1 } ?? 0)
            if drawer.mode.hasPrefix("one("), own[first...].contains(where: { $0.contains("unreachable") }) {
                print("  （第\(seg)段：\(drawer.mode) 是右键时菜单栏收着，图标放回去了，属于已知限制）")
                _ = shellOut("/Applications/BarDrawer.app/Contents/MacOS/BarDrawer", ["fold"])
                _ = await wait(5) { Set(drawer.closedApps) == foldedIDs && drawer.mode == "folded" }; await pause(1)
            }
            let closedSet = Set(drawer.closedApps), curMode = drawer.mode
            if closedSet != foldedIDs || curMode != "folded" {
                saveShot("fail-seg\(seg)-closed.png")
                reportFailure(seg: seg, title: "收起状态不对", detail: "mode=\(curMode) closed=\(closedSet.sorted()) 期望=\(foldedIDs.sorted())", actions: actions, traceBefore: traceBefore)
            }

            // 2c) 进程 PID 不变、无崩溃报告
            let nowPID = process(Drawer.id)
            let newCrashes = crashReports().subtracting(initialCrashes)
            if nowPID != initialPID || !newCrashes.isEmpty {
                reportFailure(seg: seg, title: "折栏进程异常或崩溃", detail: "PID \(initialPID)→\(nowPID) 新增崩溃日志=\(newCrashes.sorted())", actions: actions, traceBefore: traceBefore)
            }
            let segRes = resourceSnapshot(pid: nowPID)

            // 若当前在全屏且菜单栏收着，先把菜单栏露出来再核对常驻图标与点折栏重开
            if inFullscreen && !fullBarVisible {
                await setFullBar(true)
            }

            // 2d) 常驻图标都在
            let missingKept = keptNames.filter { drawer.icon(process("lab.fake." + $0.lowercased())) == nil }
            if !missingKept.isEmpty || drawer.handle == nil {
                saveShot("fail-seg\(seg)-kept.png")
                reportFailure(seg: seg, title: "菜单栏常驻图标或折栏图标丢失", detail: "缺常驻=\(missingKept) 折栏图标=\(drawer.handle != nil)", actions: actions, traceBefore: traceBefore)
            }

            // 2e) 再点折栏图标，0.5 秒内那一条要弹出来，格子数对（4 格）；从这里起无缝接入下一段录屏
            film.forget()
            segStart = now(); leftmost = .infinity; noteHandle()
            if leftmost == .infinity { leftmost = initialHandle.minX }
            let reopenStart = click(currentSpot())
            let openedAt = await wait(0.5) { drawer.row.map { $0.alpha > 0.99 } == true }
            let openMs = openedAt.map { Int(($0 - reopenStart) * 1000) } ?? -1
            var foundCells = foldedNames.filter { drawer.cell($0) != nil }
            if openedAt != nil && foundCells.count < foldedNames.count {
                _ = await wait(0.25) { foldedNames.allSatisfy { drawer.cell($0) != nil } }
                foundCells = foldedNames.filter { drawer.cell($0) != nil }
            }
            if openedAt == nil || foundCells.count != foldedNames.count {
                saveShot("fail-seg\(seg)-reopen.png")
                reportFailure(seg: seg, title: "收尾后再点折栏重开异常", detail: "打开耗时=\(openMs)ms(上限500ms) 格子=\(foundCells)(\(foundCells.count)/\(foldedNames.count)) row=\(String(describing: drawer.row?.frame))", actions: actions, traceBefore: traceBefore)
            }

            // 如本段出现过残留或未收起，记录完后再尝试复位，避免下一段被旧残留连带污染
            if !dLeft.isEmpty || !fLeft.isEmpty || closedSet != foldedIDs {
                click(away); await pause(0.5)
                _ = shellOut("/Applications/BarDrawer.app/Contents/MacOS/BarDrawer", ["fold"])
                await pause(0.6)
            }

            let segFP = segRes.footprint.isEmpty ? "" : " | \(segRes.footprint)"
            print("完成 第\(seg)段(\(actions.count)步, 累计\(totalSteps)步, \(Int(now() - t0))/\(Int(duration))s, 全屏=\(inFullscreen), 录屏\(segFrames.count)帧\(passed > 0 ? "（\(passed) 帧属于已知限制）" : ""), 重开=\(openMs)ms, RSS=\(String(format: "%.1f", Double(segRes.rssKB) / 1024))MB, 窗口=\(segRes.drawerWins), 累计失败=\(totalFailures))\(segFP)")
            fflush(stdout)
        }

        // 结束前清理并做尾部资源采样
        if inFullscreen { await quitApp("lab.fake.full"); await pause(1.5) }
        click(away); await pause(1.5)
        await film.stop()

        let tailPID = process(Drawer.id)
        let tailRes = resourceSnapshot(pid: tailPID)
        let summary = counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        print("动作分布: \(summary)")
        print("资源(结束): RSS=\(tailRes.rssKB)KB (\(String(format: "%.1f", Double(tailRes.rssKB) / 1024))MB, 变化=\(tailRes.rssKB - headRes.rssKB)KB) 折栏窗口=\(tailRes.drawerWins)[\(tailRes.drawerDetail)](变化=\(tailRes.drawerWins - headRes.drawerWins)) 系统窗口=\(tailRes.allWins)(变化=\(tailRes.allWins - headRes.allWins))\(tailRes.footprint.isEmpty ? "" : " | \(tailRes.footprint)")")
        print("== 乱点耐力测试结束 种子=\(seed) 共\(totalSegments)段 \(totalSteps)步 用时\(Int(now() - t0))秒 失败=\(totalFailures) 漏图=\(leakShots)张 失败图=\(failShots)张")
        exit(totalFailures == 0 ? 0 : 1)
    }
}
