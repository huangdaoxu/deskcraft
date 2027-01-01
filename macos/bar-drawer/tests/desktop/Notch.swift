// 刘海屏 + 菜单栏很满的真桌面测试：每轮先等紫点灭掉，再点折栏并打开目标。
// 场景一：让位后放得下 Stats（5 轮）、Clips（2 轮）、Boxes（2 轮）。
// 场景二：常驻加一个无开关记录的 125 点宽图标，让位后两个仍放不下，系统会藏起一个，藏谁不固定。两种都得打得开，折栏说的还得和实际一致。
// 场景三：前台 App 的菜单很长，谁让位都放不下 Stats。
// 露过面的 Stats，收着就能直接按开，放不放得下都一样。所以后两个场景里都把它重开一次：系统还没见过新的这一份，只能放出来；
// 场景三里放出来也没地方，一定走兜底：27.3 起按「«」，以前「不看画面」。
import AppKit

/// 窗口列表里还有没有系统录屏紫点（Window Server 的 StatusIndicator）
private func hasPurpleDot() -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains {
        ($0[kCGWindowOwnerName as String] as? String) == "Window Server" &&
        ($0[kCGWindowName as String] as? String) == "StatusIndicator"
    }
}

/// 顶栏附近 Window Server 窗口摘要，排查紫点用
private func topWindowServer() -> String {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w -> String? in
        guard (w[kCGWindowOwnerName as String] as? String) == "Window Server",
              let b = w[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: b), r.minY < 40 else { return nil }
        let name = w[kCGWindowName as String] as? String ?? ""
        return "\(name)(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))"
    }.joined(separator: " | ")
}

/// 前台假 App 菜单栏最右边界
private func menuBarRightEdge(_ pid: pid_t) -> Double? {
    guard pid != 0, let bar = value(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { return nil }
    let items = value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []
    return items.compactMap(frame).map { Double($0.maxX) }.max()
}

/// 启动无 bundle ID 的裸二进制常驻宽图标，系统开关名单里没有 bundle 记录，折栏让位时动不了它
private func spawnFixed(_ fakePath: String, width: Int) -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: fakePath)
    p.arguments = ["fixed", "\(width)"]
    // 不继承测试进程的标准输出管道，防止子进程拖住 tee 挂起
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
    return p
}

private enum Target: String { case stats = "Stats", clips = "Clips", boxes = "Boxes" }
/// 别人都让了位以后，放不放得下：放得下、系统会藏起一个但不一定是它、一定放不下
private enum Room { case fits, unsure, none }

@main struct Notch {
    nonisolated(unsafe) static var failed = 0
    static let forbidden = ["没盖住", "停手", "crowded"]

    static func check(_ name: String, _ ok: Bool, _ more: String = "") {
        print(ok ? "通过" : "失败", name, more)
        fflush(stdout)
        if !ok { failed += 1 }
    }
    static func ms(_ a: Double, _ b: Double) -> String { "\(Int((b - a) * 1000)) 毫秒" }
    static func wait(_ seconds: Double, _ ready: () -> Bool) async -> Double? {
        let end = now() + seconds
        while now() < end {
            if ready() { return now() }
            try? await Task.sleep(for: .milliseconds(8))
        }
        return nil
    }

    static func main() async throws {
        let screen = CGDisplayBounds(CGMainDisplayID())
        let drawer = Drawer()
        var stats = process("lab.fake.stats")
        let clips = process("lab.fake.clips"), wall = process("lab.fake.notch")
        guard drawer.pid != 0, stats != 0, clips != 0, var handle = drawer.handle else {
            print("失败 折栏或假 App 没在运行"); exit(1)
        }
        let shots = URL(fileURLWithPath: CommandLine.arguments[1])
        let fakePath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : shots.deletingLastPathComponent().appendingPathComponent("fake").path
        let film = Film(width: Int(screen.width), height: 90)
        // 点在 Notch 窗口内部，关掉面板的同时让它一直保持前台，保住约 550 宽的左侧菜单栏
        let away = CGPoint(x: 300, y: screen.height - 200)
        var spot: CGPoint { CGPoint(x: handle.midX, y: 12) }

        func left() -> [Window] { windows().filter { $0.pid == drawer.pid && ($0.layer > 24 || $0.layer < 0) && $0.frame.width > 60 } }
        func panel() -> Window? { windows().first { $0.pid == stats && $0.layer >= 24 && $0.frame.height > 200 } }
        func bubble() -> Window? { windows().first { $0.pid == clips && $0.layer > 24 && $0.frame.height > 100 } }
        func menu(below row: Window?) -> Window? {
            let minY = row?.frame.maxY ?? 30
            return windows().first {
                $0.pid == drawer.pid && $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow))
                    && $0.frame.minY > minY && $0.frame.height > 60
            }
        }
        func leftmostKept(extraPID: pid_t = 0) -> Double {
            var xs = [handle.minX] + ["chat", "music"].compactMap { drawer.icon(process("lab.fake.\($0)"))?.minX }
            if extraPID != 0, let x = drawer.icon(extraPID)?.minX { xs.append(x) }
            return xs.min() ?? handle.minX
        }
        func kept(_ when: String) {
            let all = ["Chat", "Music"].map { name -> (name: String, pid: pid_t, frame: CGRect?) in
                let pid = process("lab.fake.\(name.lowercased())")
                return (name, pid, pid == 0 ? nil : drawer.icon(pid))
            }
            let isFine = all.allSatisfy { $0.frame.map { $0.minX > 460 && abs($0.minY) < 40 } == true }
            let detail = isFine ? "" : all.map { "\($0.name) 进程 \($0.pid) 位置 \($0.frame.map { "\($0)" } ?? "没有")" }.joined(separator: "；")
                + "；关着的 \(drawer.closedApps)；模式 \(drawer.mode)"
            check("\(when)：常驻图标与折栏都在", isFine && drawer.handle != nil, detail)
        }

        click(away); await pause(0.8)
        let menuRight = menuBarRightEdge(wall) ?? 555
        let gapLeft = max(560, Int(menuRight.rounded(.up)) + 4)
        try await film.start(); await pause(0.8)
        let dotWhileFilming = hasPurpleDot(), wsSnap = topWindowServer()
        guard let base = film.last else { print("失败 采不到初始菜单栏画面"); exit(1) }
        await film.stop()

        let chatFrame = drawer.icon(process("lab.fake.chat")), musicFrame = drawer.icon(process("lab.fake.music"))
        let frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "无"
        print("== 刘海满栏测试开始 系统=\(ProcessInfo.processInfo.operatingSystemVersionString) 屏幕=\(Int(screen.width))x\(Int(screen.height)) 前台=\(frontApp) 左侧菜单右沿=\(Int(menuRight)) 空隙=\(gapLeft)..<\(Int(leftmostKept()) - 3)")
        print("== 折栏=\(handle) Chat=\(chatFrame.map { "\($0)" } ?? "无") Music=\(musicFrame.map { "\($0)" } ?? "无")")
        print("== 折栏屏幕信息: \(drawer.screens.joined(separator: " ; "))")
        print("== 录屏中紫点=\(dotWhileFilming) 顶栏窗口=\(wsSnap)")
        if !drawer.trace.isEmpty {
            print("== 开测前已有日志（\(drawer.trace.count) 条）：")
            for line in drawer.trace { print("   ", line) }
        }
        fflush(stdout)

        func waitDotOff(_ tag: String) async {
            await film.stop(); move(away)
            let start = now()
            await pause(6.0)
            let offAt = await wait(9.0) { !hasPurpleDot() }
            let waited = String(format: "%.1f 秒", now() - start)
            check("\(tag)：紫点灭掉后再开始", offAt != nil && !hasPurpleDot(),
                  offAt != nil ? "等了 \(waited)" : "等了 \(waited) 紫点还在：\(topWindowServer())")
        }

        func calm(_ tag: String, since: Double, gap: Range<Int>, required: Bool) {
            let frames = film.since(since)
            guard !frames.isEmpty else {
                if required { check("\(tag)：真菜单栏没有图标冒出来", false, "没录到任何帧") }
                return
            }
            var bad: [String] = []
            for f in frames {
                let new = f.marks(film.width, x: gap, y: 4..<26)
                let moved = f.changes(from: base, film.width, x: gap, y: 26..<30)
                if !new.isEmpty || !moved.isEmpty {
                    if bad.count < 6 { f.save(film.width, to: shots.appendingPathComponent("notch-\(tag)-\(Int((f.time - since) * 1000)).png")) }
                    bad.append("\(Int((f.time - since) * 1000)) 毫秒 \((new + moved).map { "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: " "))")
                }
            }
            let detail = bad.isEmpty ? "（看了 \(frames.count) 帧，空隙 \(gap)）" : "\(bad.count)/\(frames.count) 帧不对（空隙 \(gap)）：" + bad.prefix(6).joined(separator: "，")
            if required { check("\(tag)：真菜单栏没有图标冒出来", bad.isEmpty, detail) } else { print("   （溢出场景录屏观察：\(detail)）") }
        }

        func isOpen(_ target: Target, row: Window, cell: CGPoint) -> Bool {
            switch target {
            case .stats: return panel().map { abs($0.frame.minY - row.frame.maxY - 5) < 3 } == true && drawer.row != nil
            case .clips: return bubble().map { (-14...6).contains($0.frame.minY - row.frame.maxY) && abs($0.frame.midX - cell.x) < 60 } == true && drawer.row != nil
            case .boxes: return menu(below: row) != nil
            }
        }
        func openDetail(_ target: Target, row: Window) -> String {
            switch target {
            case .stats: return panel().map { "面板在 \($0.frame)，那一条在 \(row.frame)" } ?? "没有面板（那一条=\(drawer.row != nil)）"
            case .clips: return bubble().map { "气泡在 \($0.frame)，那一条在 \(row.frame)" } ?? "没有气泡（那一条=\(drawer.row != nil)）"
            case .boxes: return "没有菜单（那一条=\(drawer.row != nil)）"
            }
        }

        /// 执行一轮测试。放不下时校验兜底路径（27.3+ 走按「«」，27.3 以前走「不看画面」）
        func runRound(_ tag: String, target: Target, openLimit: Double, checkCalm: Bool, room: Room, extraPID: pid_t = 0, isNew: Bool = false) async {
            print("== \(tag)"); fflush(stdout)
            var place: CGRect?, edge = 560.0 // 开着的时候，系统说它在哪、左边菜单到哪。藏着的报在菜单底下
            let failedBefore = failed
            await waitDotOff(tag)
            handle = drawer.handle ?? handle
            let roundGap = gapLeft..<max(gapLeft + 1, Int(leftmostKept(extraPID: extraPID)) - 3)
            let traceBefore = drawer.trace.last
            move(spot); await pause(0.2)
            check("\(tag)：点击前紫点仍熄灭", !hasPurpleDot(), hasPurpleDot() ? topWindowServer() : "")

            let openAt = click(spot)
            let rowAt = await wait(1.5) { drawer.row.map { $0.alpha > 0.99 } == true }
            let dotAt = await wait(0.4) { hasPurpleDot() }
            film.forget()
            try? await film.start()
            check("\(tag)：点折栏弹出那一条", rowAt != nil,
                  (rowAt.map { ms(openAt, $0) } ?? "未弹出") + (dotAt.map { "，紫点于 \(ms(openAt, $0)) 亮起" } ?? "，0.4秒内未见紫点"))

            if let row = drawer.row {
                _ = await wait(1.0) { drawer.cell(target.rawValue) != nil }
                if let cell = drawer.cell(target.rawValue) {
                    let clickAt = click(cell)
                    let opened = await wait(openLimit) { isOpen(target, row: row, cell: cell) }
                    let onTime = opened.map { $0 - clickAt <= openLimit } ?? false
                    check("\(tag)：\(Int(openLimit)) 秒内在那一条正下方打开 \(target.rawValue)", onTime,
                          opened.map { ms(clickAt, $0) + (onTime ? "" : "（超过 \(Int(openLimit)) 秒）") } ?? openDetail(target, row: row))
                    await pause(0.6)
                    place = drawer.icon(stats); edge = max(560, menuBarRightEdge(wall) ?? 0)
                } else {
                    check("\(tag)：找得到 \(target.rawValue) 那一格", false)
                }
            }

            let closeAt = click(away)
            let gone = await wait(3.0) { left().isEmpty && panel() == nil && bubble() == nil && menu(below: nil) == nil }
            await pause(0.6)
            let closedCount = drawer.closed, curMode = drawer.mode
            check("\(tag)：点别处 3 秒内收干净", gone != nil && closedCount == 4 && curMode == "folded",
                  (gone.map { ms(closeAt, $0) } ?? "仍有窗口 \(left())") + "，收着 \(closedCount) 个，模式 \(curMode)")
            kept(tag)

            await film.stop()
            calm(tag, since: openAt, gap: roundGap, required: checkCalm)

            let allTrace = drawer.trace
            let from = traceBefore.flatMap { allTrace.lastIndex(of: $0) }.map { $0 + 1 } ?? 0
            let roundTrace = Array(allTrace[from...])
            let badLines = roundTrace.filter { line in forbidden.contains { line.localizedCaseInsensitiveContains($0) } }
            check("\(tag)：折栏日志不含「没盖住」「停手」「crowded」", badLines.isEmpty, badLines.joined(separator: " | "))
            let isDirect = roundTrace.contains { $0.contains("收着直接按，") } && !roundTrace.contains { $0.contains("直接按不行") }
            if isNew { check("\(tag)：刚重开的，没法直接按", !isDirect) }
            if isDirect { check("\(tag)：收着直接按开的，谁都没动", !roundTrace.contains { $0.contains("lab.fake.stats 露出来了") || $0.contains("系统的「«」") || $0.contains("lab.fake.stats 照它自己报的") }) }
            if room != .fits, !isDirect {
                let wantArrow = ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
                let isShown = place.map { $0.minX >= edge } == true, said = roundTrace.contains { $0.contains("lab.fake.stats 露出来了") }
                let matched = roundTrace.filter { $0.contains(wantArrow ? "系统的「«」" : "照它自己报的位置按") }
                let fact = "系统说它在 \(place.map { "\(Int($0.minX))–\(Int($0.maxX))" } ?? "没报")，\(isShown ? "露着" : "藏着")；折栏\(said ? "说露出来了" : matched.first.map { "走了兜底：\($0)" } ?? "没走兜底")"
                // 它替用户按了「«」以后也会露出来，所以露着时两种说法都对
                check("\(tag)：折栏说的和实际一致", isShown ? said || !matched.isEmpty : !said && !matched.isEmpty, fact)
                if room == .none { check("\(tag)：谁让位都放不下，走了兜底", !matched.isEmpty && (wantArrow || !isShown), fact) }
            }
            if failed > failedBefore || room != .fits {
                print("-- \(tag) 折栏日志（\(roundTrace.count) 条）：")
                for line in roundTrace { print("   ", line) }
                fflush(stdout)
            }
            if closedCount != 4 || curMode != "folded" {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/Applications/BarDrawer.app/Contents/MacOS/BarDrawer"); p.arguments = ["fold"]
                try? p.run(); p.waitUntilExit(); await pause(1.0)
            }
        }

        /// 重开假 Stats。新的这一份一直收着，系统没见它露过面
        func reopenStats() async {
            let url = NSRunningApplication(processIdentifier: stats)?.bundleURL, quietly = NSWorkspace.OpenConfiguration(); quietly.activates = false
            kill(stats, SIGTERM); _ = await wait(3) { process("lab.fake.stats") == 0 }
            let new: NSRunningApplication? = if let url { try? await NSWorkspace.shared.openApplication(at: url, configuration: quietly) } else { nil }
            // 优先用系统交回来的进程号。正在运行的名单有时好几秒都不更新，问它会得到 0，后面就全找不到面板
            if let pid = new?.processIdentifier, pid > 0 { stats = pid } else { _ = await wait(5) { process("lab.fake.stats") != 0 }; stats = process("lab.fake.stats") }
            await pause(3); check("重开了 Stats", stats != 0, "进程 \(stats)")
        }

        // 场景一：让位后放得下 Stats（5 轮）、Clips（2 轮）、Boxes（2 轮）
        let plan: [Target] = [.stats, .stats, .stats, .stats, .stats, .clips, .clips, .boxes, .boxes]
        for (i, target) in plan.enumerated() {
            await runRound("第\(i + 1)轮-\(target.rawValue)", target: target, openLimit: 3.0, checkCalm: true, room: .fits) // 云主机有时很慢，快慢要在真机上看
        }

        // 场景二：常驻加一个没有开关记录的 125 点宽图标，让位以后两个仍放不下，系统藏起一个
        print("== 场景二：加入无开关记录的 125 点常驻宽图标")
        let fixed = spawnFixed(fakePath, width: 125)
        _ = await wait(3.0) { drawer.icon(fixed.processIdentifier) != nil }
        await pause(1.0)
        print("== 无开关宽图标位置=\(drawer.icon(fixed.processIdentifier).map { "\($0)" } ?? "未见到") 折栏=\(drawer.handle.map { "\($0)" } ?? "无")")
        fflush(stdout)
        for k in 1...2 {
            if k == 2 { await reopenStats() }
            await runRound("溢出第\(k)轮-Stats", target: .stats, openLimit: 4.0, checkCalm: false, room: .unsure, extraPID: fixed.processIdentifier, isNew: k == 2)
        }
        // exit 不会执行 defer，这里显式停掉子进程，避免残留占着管道
        fixed.terminate()
        fixed.waitUntilExit()

        // 场景三：前台 App 的菜单再长一截，谁让位都放不下 Stats
        DistributedNotificationCenter.default().postNotificationName(.init("lab.fake.longer"), object: nil, userInfo: nil, deliverImmediately: true)
        _ = await wait(5.0) { (menuBarRightEdge(wall) ?? 0) > 612 }
        await pause(1.5)
        let edge = menuBarRightEdge(wall) ?? 0, rest = drawer.handle?.minX ?? 0
        check("场景三：菜单够长，折栏和常驻的又还放得下", edge > 612 && edge < rest - 8, "菜单到 \(Int(edge))，折栏在 \(Int(rest))")
        for k in 1...3 {
            if k == 2 { await reopenStats() }
            await runRound("菜单很长第\(k)轮-Stats", target: .stats, openLimit: 4.0, checkCalm: false, room: .none, isNew: k == 2)
        }

        let allBad = drawer.trace.filter { line in forbidden.contains { line.localizedCaseInsensitiveContains($0) } }
        check("全程日志不含「没盖住」「停手」「crowded」", allBad.isEmpty, allBad.prefix(6).joined(separator: " | "))
        print(failed == 0 ? "全部通过" : "\(failed) 项失败")
        exit(failed == 0 ? 0 : 1)
    }
}
