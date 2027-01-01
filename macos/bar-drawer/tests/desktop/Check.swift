// 真桌面测试：点开折栏、点开里面的图标、关掉、连点，普通桌面和全屏各走一遍。
// 菜单栏上放着 6 个假 App，收着 4 个：Boxes 和 Cloud 点开是菜单，Clips 是气泡，Stats 很宽、数字一直变、点开是大面板。
import AppKit

/// 在后台盯着一样东西（那一条在哪、系统菜单栏在哪），记下它每一次变化。nil 是不在屏幕上
final class Eye<Seen: Equatable & Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [(time: Double, seen: Seen?)] = [], isOver = false
    init(_ look: @escaping @Sendable () -> Seen?) {
        Thread { [self] in
            while !lock.withLock({ isOver }) {
                let seen = look()
                lock.withLock { if log.isEmpty || log.last!.seen != seen { log.append((now(), seen)) } }
                usleep(4000)
            }
        }.start()
    }
    func close() -> [(time: Double, seen: Seen?)] { lock.withLock { isOver = true; return log } }
}

@main struct Check {
    nonisolated(unsafe) static var failed = 0
    static func check(_ name: String, _ ok: Bool, _ more: String = "") { print(ok ? "通过" : "失败", name, more); fflush(stdout); if !ok { failed += 1 } }
    static func ms(_ a: Double, _ b: Double) -> String { "\(Int((b - a) * 1000)) 毫秒" }
    /// 等到成立为止，返回等到的时刻
    static func wait(_ seconds: Double, _ ready: () -> Bool) async -> Double? {
        let end = now() + seconds
        while now() < end { if ready() { return now() }; try? await Task.sleep(for: .milliseconds(8)) }
        return nil
    }

    static func main() async throws {
        let screen = CGDisplayBounds(CGMainDisplayID()), drawer = Drawer(), film = Film(width: Int(screen.width), height: 90)
        let stats = process("lab.fake.stats")
        guard drawer.pid != 0, stats != 0, var handle = drawer.handle else { print("折栏或假 App 没在运行"); exit(1) }
        try await film.start(); await pause(3)
        let shots = URL(fileURLWithPath: CommandLine.arguments[2])
        var spot: CGPoint { CGPoint(x: handle.midX, y: 12) }
        let away = CGPoint(x: 300, y: screen.height - 200)
        // 收着的图标放出来会占的地方：App 菜单和折栏图标之间
        var gap: Range<Int> { 460..<Int(handle.minX) - 3 }
        /// 折栏留下的东西：那一条、幕布、遮挡、照着弹的菜单，还有垫在最底下接点击的那张纸
        func left() -> [Window] { windows().filter { $0.pid == drawer.pid && ($0.layer > 24 || $0.layer < 0) && $0.frame.width > 60 } }
        /// Stats 点开的大面板
        func panel() -> Window? { windows().first { $0.pid == stats && $0.layer >= 24 && $0.frame.height > 200 } }
        /// Clips 点开的气泡
        func bubble() -> Window? { windows().first { $0.pid == process("lab.fake.clips") && $0.layer > 24 && $0.frame.height > 100 } }

        /// 常驻的图标一个都不能少
        func kept(_ when: String) {
            let all = ["Chat", "Music"].map { name -> (name: String, pid: pid_t, frame: CGRect?) in let pid = process("lab.fake.\(name.lowercased())"); return (name, pid, pid == 0 ? nil : drawer.icon(pid)) }
            let isFine = all.allSatisfy { $0.frame.map { $0.minX > 460 && abs($0.minY) < 40 } == true }
            check("\(when)：常驻的图标都在，折栏也在", isFine && drawer.handle != nil, isFine ? "" : all.map { "\($0.name) 进程 \($0.pid) 位置 \($0.frame.map { "\($0)" } ?? "没有")" }.joined(separator: "；") + "；关着的 \(drawer.closedApps)；模式 \(drawer.mode)")
        }

        func tour(_ mode: String) async {
            print("== \(mode)"); handle = drawer.handle ?? handle // 过了午夜，日期一变宽窄，图标就全挪了位置
            let failedBefore = failed, traceBefore = drawer.trace.last
            defer { // 出了错，把它这一段自己记的日志也打出来
                if failed > failedBefore { let all = drawer.trace; print("-- 折栏的日志"); let from = traceBefore.flatMap { all.lastIndex(of: $0) }.map { $0 + 1 } ?? 0; for line in all[from...] { print("   ", line) } }
            }
            move(spot); await pause(0.5)
            film.forget(); let base = film.last!, eye = Eye { drawer.row.flatMap { $0.alpha > 0.99 ? $0.frame : nil } }
            /// 从 since 起有没有图标冒出来；strict：折栏图标以外，任何一点都不能变
            func calm(_ name: String, since: Double, strict: Bool) {
                let frames = film.since(since), right = Int(handle.maxX) + 3, end = Int(drawer.icon(process("lab.fake.chat"))?.maxX ?? handle.maxX + 60)
                var bad: [String] = []
                for f in frames {
                    let new = f.marks(film.width, x: gap, y: 4..<26)
                    let moved = strict ? f.changes(from: base, film.width, x: 0..<gap.upperBound, y: 0..<30) + f.changes(from: base, film.width, x: right..<end, y: 0..<30) : f.changes(from: base, film.width, x: gap, y: 26..<30) // 气泡的小三角会探进菜单栏下沿
                    if !new.isEmpty || !moved.isEmpty {
                        if bad.count < 6 { f.save(film.width, to: shots.appendingPathComponent("\(mode)-\(name)-\(Int((f.time - since) * 1000)).png")) }
                        bad.append("\(Int((f.time - since) * 1000)) 毫秒 \((new + moved).map { "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: " "))")
                    }
                }
                check("\(mode)：\(name)", bad.isEmpty, bad.isEmpty ? "（看了 \(frames.count) 帧）" : "\(bad.count)/\(frames.count) 帧不对：" + bad.prefix(6).joined(separator: "，"))
            }

            /// 折栏图标自己：只在该换样子的时候换，换好就不能再动。盖上、揭开时画偏一点点，看着就是抖一下
            func steady(_ name: String, since: Double, turns: Int) {
                let frames = film.since(since), cell = Int(handle.minX)..<Int(handle.maxX)
                let moved = zip(frames, frames.dropFirst()).filter { !$1.changes(from: $0, film.width, x: cell, y: 0..<30).isEmpty }.map(\.1)
                if moved.count != turns { for f in moved.prefix(4) { f.save(film.width, to: shots.appendingPathComponent("\(mode)-\(name)-\(Int((f.time - since) * 1000)).png")) } }
                check("\(mode)：\(name)", moved.count == turns, "看了 \(frames.count) 帧，变了 \(moved.count) 次\(moved.isEmpty ? "" : "，在 \(moved.prefix(8).map { "\(Int(($0.time - since) * 1000))" }.joined(separator: "、")) 毫秒")")
            }

            // 打开
            var start = click(spot); await pause(3)
            let log = eye.close().compactMap { entry in entry.seen.map { (time: entry.time, frame: $0) } }
            check("\(mode)：点一下，那一条弹出来", !log.isEmpty, log.first.map { ms(start, $0.time) } ?? "")
            check("\(mode)：弹出来以后大小和位置没再变", log.count == 1, log.count > 1 ? log.map { "\(ms(start, $0.time)) \($0.frame)" }.joined(separator: " → ") : "")
            calm("打开的时候，菜单栏上别的都没动", since: start, strict: true)
            steady("打开以后，折栏图标自己也没抖", since: (log.first?.time ?? start) + 0.15, turns: 0)
            guard let row = drawer.row else { return }
            guard let cell = drawer.cell("Stats") else { return check("\(mode)：找得到 Stats 那一格", false) }
            // 不去点它，里面的数字也在变。它每秒变一次；刚打开的一秒要拍别的图标，后面就不能停
            var changes: [Double] = [], last: Frame?
            for f in film.since(start + 0.5) {
                if let last, !f.changes(from: last, film.width, x: Int(cell.x) - 80..<Int(cell.x) + 80, y: 42..<78).isEmpty, f.time - (changes.last ?? 0) > 0.3 { changes.append(f.time) }
                last = f
            }
            let stall = zip(changes, changes.dropFirst()).map { $1 - $0 }.max() ?? 9
            check("\(mode)：打开后，里面的数字一直在变，没停过 2.5 秒", stall < 2.5, "在 \(changes.map { ms(start, $0) }.joined(separator: "、")) 变的")
            // 点开大面板
            start = click(cell)
            let opened = await wait(2) { panel().map { abs($0.frame.minY - row.frame.maxY - 5) < 3 } == true }
            check("\(mode)：点 Stats，面板在那一条下面打开", opened != nil, opened.map { ms(start, $0) } ?? panel().map { "面板在 \($0.frame)，那一条在 \(row.frame)" } ?? "没有面板")
            await pause(1); calm("点开面板的时候，没有图标冒出来", since: start, strict: false)
            // 换一个：菜单
            if let boxes = drawer.cell("Boxes") {
                start = click(boxes)
                let menu = await wait(2) { windows().contains { $0.pid == drawer.pid && $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) && $0.frame.minY > row.frame.maxY && $0.frame.height > 60 } && panel() == nil }
                check("\(mode)：直接换到 Boxes，面板关了，菜单在那一条下面", menu != nil, menu.map { ms(start, $0) } ?? "")
                await pause(0.6); click(boxes); await pause(0.8)
                check("\(mode)：再点一次只关菜单，那一条还在", drawer.row != nil && !windows().contains { $0.pid == drawer.pid && $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) })
                calm("换来换去的时候，没有图标冒出来", since: start, strict: false)
            }
            // 再换一个：气泡。它四周各有 13 点空白，小三角藏在那一条后面
            if let clips = drawer.cell("Clips") {
                start = click(clips)
                let shown = await wait(5) { bubble().map { (-14...6).contains($0.frame.minY - row.frame.maxY) && abs($0.frame.midX - clips.x) < 60 } == true }
                check("\(mode)：换到 Clips，气泡贴在那一条下面、对着它", shown != nil && drawer.row != nil, shown.map { ms(start, $0) } ?? bubble().map { "气泡在 \($0.frame)，那一条在 \(row.frame)" } ?? "没有气泡")
                await pause(0.6); calm("气泡出来的时候，没有图标冒出来", since: start, strict: false)
            }
            // 关掉
            move(spot); await pause(0.8); start = click(spot)
            let quiet = (await wait(1) { bubble() == nil } ?? now()) + 0.1
            let gone = await wait(2) { left().isEmpty }
            check("\(mode)：再点折栏图标，全收干净", gone != nil, gone.map { ms(start, $0) } ?? "\(left())")
            await pause(0.6); check("\(mode)：4 个都收着", drawer.closed == 4, "\(drawer.closed) 个")
            calm("关掉的时候，没有图标冒出来", since: start, strict: false)
            calm("关掉以后，幕布一揭，菜单栏上什么都没动", since: quiet, strict: true)
            steady("关掉的时候，折栏图标只换一次样子", since: start, turns: 1)
            // 连开几次，看快不快
            var times: [Double] = []
            for _ in 0..<5 {
                let t = click(spot); if let shown = await wait(1, { drawer.row.map { $0.alpha > 0.99 } == true }) { times.append((shown - t) * 1000) }
                await pause(0.7); click(spot); _ = await wait(2) { left().isEmpty }; await pause(0.7)
            }
            times.sort(); check("\(mode)：按下以后很快弹出来", times.count == 5 && times[2] < 300, "5 次从快到慢 \(times.map { Int($0) }) 毫秒")
            if let slow = times.last, slow > 300 { print("   （有一次慢了，折栏记的：\(drawer.trace.filter { $0.contains("打开那一条") || $0.contains("揭开幕布") }.suffix(12).joined(separator: "；"))）") }
            // 连点
            start = now(); let clock = Date()
            for i in 0..<10 { click(spot); await pause([0.12, 0.2, 0.3][i % 3]) }
            await pause(2.5); if drawer.row != nil { click(spot) }
            _ = await wait(3) { left().isEmpty }
            await pause(0.6); check("\(mode)：连点 10 次以后，什么都没留下", left().isEmpty && drawer.closed == 4, "剩 \(left().count) 个窗口，收着 \(drawer.closed) 个")
            let hadFailed = failed
            calm("连点的时候，没有图标冒出来", since: start, strict: false)
            if failed > hadFailed { print("   （从 \(clock.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(3)))) 开始连点）") }
            kept("\(mode)，连点以后")
        }

        /// macOS 默认「点按墙纸以显示桌面」：点一下墙纸，所有窗口都被推到屏幕边上，再点一下才回来
        func wallpaper() async {
            func plain() -> CGRect? { windows().first { $0.pid == process("lab.fake.plain") && $0.layer == 0 && $0.frame.height > 100 }?.frame }
            func s(_ f: CGRect?) -> String { f.map { "\($0)" } ?? "没有" }
            let home = plain()
            click(spot); _ = await wait(1.5) { drawer.row?.alpha ?? 0 > 0.99 }; await pause(0.6)
            guard let row = drawer.row?.frame, home != nil else { return check("那一条和普通窗口都在", false, "\(s(home))") }
            click(away); let gone = await wait(2) { left().isEmpty }; await pause(1.2)
            check("点墙纸：那一条收了，别的窗口没被推开", gone != nil && plain() == home, "普通窗口原来在 \(s(home))，现在在 \(s(plain()))")
            var bad: [String] = []
            for i in 1...4 {
                click(away); await pause(1.2) // 那一条没开着，这一下就归系统管
                if plain() == home { bad.append("第 \(i) 次系统没把窗口推开"); continue }
                click(spot); let shown = await wait(1.5) { drawer.row.map { $0.alpha > 0.99 && abs($0.frame.minY - row.minY) < 1 && abs($0.frame.midX - row.midX) < 30 } == true }
                if shown == nil { bad.append("第 \(i) 次那一条在 \(s(drawer.row?.frame))") }
                await pause(0.8)
                if let cell = drawer.cell("Stats"), let now = drawer.row?.frame {
                    click(cell); if await wait(2, { panel().map { abs($0.frame.minY - now.maxY - 5) < 3 && abs($0.frame.midX - cell.x) < 160 } == true }) == nil { bad.append("第 \(i) 次 Stats 面板在 \(s(panel()?.frame))") }
                }
                await pause(0.5)
                if let clips = drawer.cell("Clips") { click(clips); if await wait(3, { bubble() != nil }) == nil { bad.append("第 \(i) 次 Clips 没弹出气泡") }; await pause(0.5) } // 它这时画在哪由系统定，折栏管不了，但要收得掉
                click(away); if await wait(3, { left().isEmpty && panel() == nil && bubble() == nil }) == nil { bad.append("第 \(i) 次没收干净：剩 \(left().count) 个窗口，气泡在 \(s(bubble()?.frame))") }
                await pause(0.8); click(away); if await wait(2, { plain() == home }) == nil { bad.append("第 \(i) 次再点墙纸，窗口没回来") }
                await pause(0.6)
            }
            check("窗口被系统推开以后，点折栏：那一条和 Stats 面板 4 次都在原处，也都收得干净", bad.isEmpty, bad.joined(separator: "；"))
        }
        /// 面板开着，App 自己又把它摆回图标底下。每次停在错的地方的时间越短越好，长了看着就是跳一下
        func back() async {
            click(spot); _ = await wait(1.5) { drawer.row?.alpha ?? 0 > 0.99 }; await pause(0.8)
            guard let row = drawer.row?.frame, let cell = drawer.cell("Stats") else { return check("找得到 Stats 那一格", false) }
            click(cell); await pause(2)
            let eye = Eye { windows().first { $0.pid == stats && $0.layer >= 24 && $0.frame.height > 200 }?.frame.minY }
            for i in 0..<8 { DistributedNotificationCenter.default().postNotificationName(.init("lab.fake.back"), object: nil, userInfo: nil, deliverImmediately: true); await pause(0.5 + Double(i) * 0.013) }
            let log = eye.close(), wrong = zip(log, log.dropFirst()).filter { ($0.0.seen ?? 999) < row.maxY - 3 }.map { Int(($0.1.time - $0.0.time) * 1000) }, mean = wrong.reduce(0, +) / max(1, wrong.count)
            check("App 把面板摆回去 8 次，都马上挪回那一条下面", wrong.count >= 6 && mean < 45 && panel().map { abs($0.frame.minY - row.maxY - 5) < 3 } == true, "看到 \(wrong.count) 次，停在错的地方 \(wrong) 毫秒，平均 \(mean)")
            click(away); _ = await wait(2) { left().isEmpty && panel() == nil }; await pause(1)
        }
        /// Clips 点了以后，过几秒才弹出来
        func delay(_ seconds: Double?) { CFPreferencesSetAppValue("Delay" as CFString, seconds as CFNumber?, "lab.fake.clips" as CFString); CFPreferencesAppSynchronize("lab.fake.clips" as CFString) }
        /// 菜单和气泡换着开几次
        func again(_ mode: String) async {
            var bad: [String] = []
            for i in 1...5 {
                click(spot); _ = await wait(1.5) { drawer.row?.alpha ?? 0 > 0.99 }; await pause(1.2)
                if let boxes = drawer.cell("Boxes") { click(boxes); await pause(0.9); click(boxes); await pause(1) }
                guard let row = drawer.row, let clips = drawer.cell("Clips") else { bad.append("第 \(i) 次找不到 Clips"); click(away); await pause(2); continue }
                click(clips)
                let shown = await wait(4) { bubble().map { (-14...6).contains($0.frame.minY - row.frame.maxY) && abs($0.frame.midX - clips.x) < 60 } == true }
                if shown == nil { bad.append("第 \(i) 次气泡在 \(bubble().map { "\($0.frame)" } ?? "没有")，那一条在 \(row.frame)") }
                await pause(0.5); click(away); _ = await wait(2) { left().isEmpty && bubble() == nil }; await pause(0.8)
                if drawer.row != nil { click(away); await pause(1) }
            }
            check("\(mode)：菜单和气泡换着开 5 次，气泡次次都在那一条下面", bad.isEmpty, bad.joined(separator: "；"))
        }
        /// 慢的电脑上，App 头一次弹气泡要两秒多。用户还等着，那一条就不能先收，气泡来了照样放到下面
        func patient(_ mode: String) async {
            delay(2.3); click(spot); _ = await wait(1) { drawer.row != nil }; await pause(1.5)
            guard let row = drawer.row, let clips = drawer.cell("Clips") else { return check("\(mode)：找得到 Clips 那一格", false) }
            let t = click(clips), shown = await wait(4.5) { bubble().map { (-14...6).contains($0.frame.minY - row.frame.maxY) && abs($0.frame.midX - clips.x) < 60 } == true && drawer.row != nil }
            check("\(mode)：气泡两秒多才弹出来，用户还等着：那一条不收，照样放到下面", shown != nil, shown.map { ms(t, $0) } ?? "气泡 \(bubble().map { "\($0.frame)" } ?? "没有")，那一条 \(drawer.row.map { "\($0.frame)" } ?? "没了")")
            delay(nil); click(away); _ = await wait(2) { left().isEmpty && bubble() == nil }; await pause(1)
            check("\(mode)：慢气泡点别处也收干净", left().isEmpty && bubble() == nil && drawer.closed == 4, "剩 \(left().count) 个窗口，收着 \(drawer.closed) 个")
        }

        /// 有的 App 答应得很快，气泡过一秒才弹出来。这时用户早就点了别处，没人管的话它会一直留着，点哪都关不掉。
        /// 放在最后测：碰上这种气泡，系统会让全屏的菜单栏一直露着，后面几项就没法看了
        func late(_ mode: String) async {
            let traceBefore = drawer.trace.last, failedBefore = failed
            delay(1.2); click(spot); _ = await wait(1) { drawer.row != nil }; await pause(1.5)
            guard let clips = drawer.cell("Clips") else { return check("\(mode)：找得到 Clips 那一格", false) }
            click(clips); await pause(0.5); click(away)
            let came = await wait(4) { bubble() != nil }, went = await wait(4) { bubble() == nil }; await pause(1)
            let back = bubble().map { "，又冒出来在 \($0.frame)" } ?? "", rest = left().isEmpty ? "" : "，留下 \(left())"
            check("\(mode)：气泡晚一秒才弹出来，用户已经点了别处：替他关掉", came != nil && went != nil && back.isEmpty && rest.isEmpty, came == nil ? "没弹出来" : (went.map { "弹出来 \(Int(($0 - came!) * 1000)) 毫秒后关了" } ?? "一直留着") + back + rest)
            delay(nil); click(away); await pause(1); kept("\(mode)，晚来的气泡关掉以后")
            if failed > failedBefore { let all = drawer.trace; print("-- 折栏的日志"); for line in all[(traceBefore.flatMap { all.lastIndex(of: $0) }.map { $0 + 1 } ?? 0)...] { print("   ", line) } }
        }

        move(away); await pause(1)
        await tour("普通桌面")
        await wallpaper()
        await back()
        await again("普通桌面")
        await patient("普通桌面")
        let full = Process(); full.executableURL = URL(fileURLWithPath: "/usr/bin/open"); full.arguments = [CommandLine.arguments[1]]; try full.run(); full.waitUntilExit()
        await pause(5)
        // 云主机的假鼠标推不出全屏的菜单栏，就让它一直露着：和系统设置里把「自动隐藏和显示菜单栏」改成「永不」一样
        func showBar(_ on: Bool) async -> Bool {
            CFPreferencesSetValue("AppleMenuBarVisibleInFullscreen" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            DistributedNotificationCenter.default().postNotificationName(.init("AppleInterfaceFullScreenMenuBarVisibilityChangedNotification"), object: nil, userInfo: nil, deliverImmediately: true)
            return await wait(4) { windows().contains { $0.layer == 24 && $0.frame.minY == 0 && $0.frame.width == screen.width } == on } != nil
        }
        check("全屏的菜单栏露出来了", await showBar(true)); await pause(1.5)
        await tour("全屏")
        // 真机上鼠标一离开顶边，菜单栏就自己收走，所以用户点那一条里的图标时，它正好不在。点开以后，系统又会把它滑出来
        move(spot); await pause(0.6); film.forget(); let base = film.last!
        /// 点那一条里的一格。逐帧看：图标不能在真菜单栏里冒出来；菜单栏要是滑出来停稳了，得和原来一模一样
        func clickHidden(_ name: String, covered: Bool = true, _ isOpen: @escaping (Window) -> Bool) async {
            guard let row = drawer.row, let cell = drawer.cell(name) else { return check("菜单栏收走以后，那一条还在", false) }
            let bar = Eye { windows().first { $0.layer == 24 && $0.frame.width == screen.width && $0.frame.height < 80 }?.frame.minY }
            let start = click(cell), opened = await wait(3) { isOpen(row) }
            check("菜单栏收走以后，点 \(name) 照样在那一条下面打开", opened.map { $0 - start < 1.2 } ?? false, opened.map { ms(start, $0) } ?? "\(windows().filter { $0.pid == process("lab.fake." + name.lowercased()) || $0.pid == drawer.pid })")
            await pause(1.2)
            let log = bar.close(), frames = film.since(start), right = Int(handle.maxX) + 3, end = Int(drawer.icon(process("lab.fake.chat"))?.maxX ?? handle.maxX + 60)
            func isResting(_ time: Double) -> Bool { log.last { $0.time <= time - 0.06 }?.seen == 0 && log.last { $0.time <= time }?.seen == 0 }
            var bad: [String] = [], rested = 0
            for f in frames {
                var wrong = f.marks(film.width, x: gap, y: 4..<26)
                if isResting(f.time) { rested += 1; wrong += f.changes(from: base, film.width, x: 0..<gap.upperBound, y: 0..<30) + f.changes(from: base, film.width, x: right..<end, y: 0..<30) }
                guard !wrong.isEmpty else { continue }
                if bad.count < 4 { f.save(film.width, to: shots.appendingPathComponent("收走-\(name)-\(covered)-\(Int((f.time - start) * 1000)).png")) }
                bad.append("\(ms(start, f.time)) \(wrong.map { "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: " "))")
            }
            let slid = log.map { "\(ms(start, $0.time)) \($0.seen.map { "\(Int($0))" } ?? "收着")" }
            let more = "（看了 \(frames.count) 帧，停稳的 \(rested) 帧；菜单栏：\(slid.count > 8 ? slid.prefix(4).joined(separator: "，") + " … " + slid.suffix(3).joined(separator: "，") : slid.joined(separator: "，"))）"
            let said = bad.isEmpty ? more : "\(bad.count)/\(frames.count) 帧不对：" + bad.prefix(5).joined(separator: "，") + more
            if covered { check("菜单栏收走以后，点 \(name)，真菜单栏上看不到它", bad.isEmpty, said) } else { print("   （没有幕布时点 \(name)：\(bad.isEmpty ? "也看不到它" : "看得到它")，\(said)）") }
        }
        func isUnder(_ w: Window?, _ row: Window, _ gap: ClosedRange<Double>) -> Bool { w.map { gap.contains($0.frame.minY - row.frame.maxY) } ?? false }
        func leave() async { click(away); let gone = await wait(3) { left().isEmpty && panel() == nil && bubble() == nil }; await pause(1); check("点别处，全收干净", gone != nil && drawer.closed == 4, "收着 \(drawer.closed) 个，\(left())") }
        click(spot); await pause(1.5)
        check("全屏的菜单栏收走了", await showBar(false)); await pause(0.5)
        check("菜单栏收走以后，上面没有留下盖着的画面", !left().contains { $0.layer > 0 && $0.frame.minY < 30 }, "\(left())")
        await clickHidden("Stats") { isUnder(panel(), $0, 2...8) }
        await clickHidden("Clips") { isUnder(bubble(), $0, -14...6) }
        await clickHidden("Stats") { isUnder(panel(), $0, 2...8) }
        await leave()
        // 菜单栏收着的时候也能用快捷键打开那一条。这里用命令行代替
        let open = Process(); open.executableURL = URL(fileURLWithPath: "/Applications/BarDrawer.app/Contents/MacOS/BarDrawer"); open.arguments = ["unfold"]; try open.run(); open.waitUntilExit()
        check("菜单栏收着的时候也能打开那一条", await wait(2) { drawer.row != nil } != nil); await pause(1)
        await clickHidden("Clips", covered: false) { isUnder(bubble(), $0, -14...6) }
        await clickHidden("Stats", covered: false) { isUnder(panel(), $0, 2...8) }
        await leave()
        if await showBar(true) { await pause(1.5); await late("全屏") } else { check("全屏的菜单栏又露出来了", false) }
        await film.stop()
        print(failed == 0 ? "全部通过" : "\(failed) 项失败"); exit(failed == 0 ? 0 : 1)
    }
}
