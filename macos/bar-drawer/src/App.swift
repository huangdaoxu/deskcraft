// 程序入口：认命令行、保证只开一份、启动和退出。
import AppKit
import Combine

private let arguments = Array(CommandLine.arguments.dropFirst())
/// 命令行里 name 后面跟着的值
private func option(_ name: String) -> String? {
    arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
}
/// 让正在运行的那一份做事。object 带上 home，测试不会打扰到正式运行的那份；userInfo 里的 do 是 settings、unfold 或 fold。
private let request = Notification.Name("com.local.BarDrawer.request")
private func ask(_ what: String, _ home: URL) {
    DistributedNotificationCenter.default().postNotificationName(request, object: home.path, userInfo: ["do": what], deliverImmediately: true)
}

/// 过一会儿在主线程做。退出这条路上不能用 DispatchQueue.main：terminate 会在原地转着 run loop 等回复，
/// 如果它是从主队列里调的，主队列那一圈里不会再派活，就永远等不到了。
@MainActor private func soon(_ seconds: Double = 0, _ work: @escaping @MainActor () -> Void) {
    RunLoop.main.add(Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { work() } }, forMode: .common)
}

/// 同一个 home 只能开一份。锁跟着进程走，进程一结束系统自动放开。
private enum InstanceLock {
    static func path(_ home: URL) -> String { home.appendingPathComponent("lock").path }

    static func take(_ home: URL) -> Bool {
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        // O_CLOEXEC：看门狗不能继承这把锁，否则主程序死了锁还占着
        let fd = open(path(home), O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        if fd < 0 { return true } // 建不了锁文件就照常开；那样账本也写不了，引擎本来就不会收
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return false }
        ftruncate(fd, 0)
        _ = "\(getpid())".withCString { write(fd, $0, strlen($0)) }
        return true // fd 故意不关
    }

    /// 占着锁的进程号；没人占着返回 nil，读不出进程号返回 0。
    static func holder(_ home: URL) -> pid_t? {
        let fd = open(path(home), O_RDONLY | O_CLOEXEC)
        if fd < 0 { return nil }
        defer { close(fd) } // 试锁成功的话，关文件时一起放开
        if flock(fd, LOCK_SH | LOCK_NB) == 0 { return nil }
        return (try? String(contentsOfFile: path(home), encoding: .utf8)).flatMap { pid_t($0) } ?? 0
    }
}

/// `BarDrawer restore`：救急用。从终端读写系统名单会弹授权窗口，所以这里绝不碰名单，只请 App 去做。
private func restore(home: URL, file: URL) -> Int32 {
    let ledger = Ledger(home: home)
    // 账本在但读不出来，也算还欠着
    func owing() -> Bool {
        FileManager.default.fileExists(atPath: ledger.url.path) && (try? JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: ledger.url))) != [:]
    }
    guard owing() else {
        print(String(localized: "没有要放回的图标。"))
        if InstanceLock.holder(home) != nil { print(String(localized: "折栏还在运行。不想让它再收起图标，请在它的右键菜单里选「暂停折栏」。")) }
        return 0
    }
    if let pid = InstanceLock.holder(home) {
        print(String(localized: "折栏正在运行，请它放回图标并退出…"))
        if pid > 0 { kill(pid, SIGTERM) }
    } else if Bundle.main.bundlePath.hasSuffix(".app") {
        print(String(localized: "正在打开折栏来放回图标…"))
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = ["-g", "-n", Bundle.main.bundlePath, "--args", "--put-back", "--home", home.path, "--file", file.path]
        try? opener.run()
    }
    let end = Date().addingTimeInterval(20)
    var done = false
    repeat { usleep(200_000); done = !owing() && InstanceLock.holder(home) == nil } while !done && Date() < end

    // 「不再收起」记成暂停，排列保留。要等 App 退出后再写，免得被它盖掉。编译脚本升级前放回时不改设置。
    let pause = !arguments.contains("--keep-settings")
    if pause { var s = Settings.load(home); s.enabled = false; s.save(home) }
    if done {
        print(pause ? String(localized: "图标已经全部放回。折栏现在是暂停状态；想继续用，打开它，在右键菜单里选「继续折栏」。") : String(localized: "图标已经全部放回。"))
        return 0
    }
    print(String(localized: "没能确认图标都放回来了。请打开「系统设置 → 菜单栏」，在「允许在菜单栏显示」里手动打开。"))
    if !ledger.ids.isEmpty { print(String(localized: "还记在账上的：\(ledger.ids.joined(separator: ", "))")) }
    return 1
}

/// `BarDrawer status`：权限是给 App 的，终端里问不出来，所以请正在运行的那一份来写。
private func status(_ home: URL) -> Int32 {
    let file = Report.file(home); try? FileManager.default.removeItem(at: file)
    guard InstanceLock.holder(home) != nil else { print(String(localized: "折栏没在运行。")); return 1 }
    ask("status", home)
    for _ in 0..<50 { if let text = try? String(contentsOf: file, encoding: .utf8) { print(text); try? FileManager.default.removeItem(at: file); return 0 }; usleep(100_000) }
    print(String(localized: "折栏没有回话。")); return 1
}

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine: FoldEngine
    /// --no-bar 只给测试用：不放图标、不接快捷键、不弹任何窗口
    private let quiet = arguments.contains("--no-bar")
    private var handle: Handle?
    private var triggers: Triggers?
    private var signals: [DispatchSourceSignal] = []
    private var quitting = false, idle: AnyCancellable?

    private init(_ engine: FoldEngine) { self.engine = engine }

    static func main() {
        let home = option("--home").map { URL(fileURLWithPath: $0) } ?? FoldEngine.defaultHome
        let file = option("--file").map { URL(fileURLWithPath: $0) } ?? SwitchStore.real
        if let parent = option("--watch").flatMap({ pid_t($0) }) { Watchdog.run(parent: parent, store: SwitchStore(file: file), home: home) }
        if arguments.first == "restore" { exit(restore(home: home, file: file)) }
        if let what = arguments.first, ["fold", "unfold", "permissions"].contains(what) {
            guard InstanceLock.holder(home) != nil else { print(String(localized: "折栏没在运行。")); exit(1) }
            ask(what, home); exit(0)
        }
        // BarDrawer open iStat：不用鼠标，直接打开一个收起来的图标。名字或标识里包含这几个字就行
        if arguments.first == "open", arguments.count > 1 {
            guard InstanceLock.holder(home) != nil else { print(String(localized: "折栏没在运行。")); exit(1) }
            ask("open:" + arguments[1], home); exit(0)
        }
        if arguments.first == "status" { exit(status(home)) }
        // 卸载脚本用。登录项只有 App 自己能取消
        if arguments.contains("--remove-login-item") { exit(LoginItem.set(false) ? 1 : 0) }

        guard InstanceLock.take(home) else {
            if arguments.contains("--put-back") { exit(1) }
            ask("settings", home); exit(0) // 已经在运行：请那一份打开设置
        }
        let app = NSApplication.shared, delegate = AppDelegate(FoldEngine(store: SwitchStore(file: file), home: home))
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        signals = [SIGTERM, SIGINT, SIGHUP].map { s in Self.onSignal(s) { [weak self] in self?.quit() } }
        // restore 打开的那一次：只放回，不收起
        if arguments.contains("--put-back") { exit(Ledger(home: engine.home).restore(engine.store) ? 0 : 1) }
        // 还在安装窗口或「下载」里就打开，权限和登录项都留不住：前一种推出 dmg 它就没了，后一种系统会把它放到一个临时位置运行。这两个地方都是只读的
        if (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true { return askToMove() }

        DistributedNotificationCenter.default().addObserver(forName: request, object: engine.home.path, queue: .main) { [weak self] note in
            let what = note.userInfo?["do"] as? String
            MainActor.assumeIsolated { self?.answer(what) }
        }
        if !quiet { handle = Handle(engine: engine); triggers = Triggers(engine: engine) }
        LookBook.shared.load(engine.home)
        engine.start()
        // 启动以后，和每次有 App 打开、退出以后，等一会儿再准备
        if !quiet { idle = engine.$apps.debounce(for: .seconds(1.2), scheduler: DispatchQueue.main).sink { [engine] _ in Backstage.forgetRoom(); Shelf.prepare(engine) } }
        note("就绪") // 日志
        if !engine.settings.welcomed || engine.phase == .needsFile { reopen() }
        if !quiet { warnAboutRivals() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { reopen(); return false }

    /// 用户又双击了一次，或者启动时发现有事要用户办。欢迎流程没走完的先接着走。
    private func reopen() { show(welcome: !engine.settings.welcomed) }

    private func answer(_ what: String?) {
        switch what {
        case "unfold": if engine.isFolded, !Shelf.isOpen { engine.primaryAction() }
        case "fold": if Shelf.isOpen { Shelf.close(force: true) } else { engine.fold() }
        case let what? where what.hasPrefix("open:"):
            let word = what.dropFirst(5).lowercased(), a = engine.settings.arrangement
            if let app = engine.apps.first(where: { (a.fold + a.never).contains($0.id) && $0.isRunning && ($0.name + $0.id).lowercased().contains(word) }) {
                if engine.opensBelow, !Shelf.isOpen { engine.fold(); Shelf.open(engine) }
                Shelf.pick(app, engine)
            }
        case "status": Report.write(engine)
        case "permissions": NSApp.activate(); if !Camera.allowed { Camera.request() }; if !BarReader.allowed { Windows.showPressGuide(nil) }
        default: reopen()
        }
    }

    private func show(welcome: Bool) {
        if quiet { note(welcome ? "打开欢迎窗口" : "打开设置窗口") } else if welcome { Windows.showWelcome(engine) } else { Windows.showSettings(engine) } // 日志
    }

    /// 测试靠这几行输出知道走到了哪一步
    private func note(_ line: String) {
        if quiet { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }
    }

    /// 还什么都没做，说完就退出
    private func askToMove() {
        if quiet { note("请用户先拖进应用程序"); exit(0) } // 日志
        let alert = NSAlert()
        alert.messageText = String(localized: "请先把折栏拖进「应用程序」")
        alert.informativeText = String(localized: "在这里直接打开，macOS 记不住给它的权限，登录时也启动不了。拖过去，再从「应用程序」里打开就好。")
        alert.addButton(withTitle: String(localized: "退出"))
        NSApp.activate()
        alert.runModal()
        exit(0)
    }

    // MARK: 退出

    private nonisolated static func onSignal(_ number: Int32, _ then: @escaping @MainActor () -> Void) -> DispatchSourceSignal {
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
        source.setEventHandler {
            // 不经过 DispatchQueue.main：有模态框是从主队列里打开的话，主队列是堵着的
            CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) { MainActor.assumeIsolated { then() } }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        source.resume()
        return source
    }

    /// 信号走这里。开着的小窗和对话框会挡住退出，先关掉。
    private func quit() {
        if quitting { return }
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        if NSApp.modalWindow == nil { return NSApp.terminate(nil) }
        NSApp.abortModal()
        soon(0.1) { self.quit() }
    }

    /// 退出、注销、重启、关机都走这里。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !quitting {
            quitting = true
            // 窗口先收掉再花两三秒放回图标，界面才不像卡住了
            for window in sender.windows where window.styleMask.contains(.titled) { window.orderOut(nil) }
            soon(0.1) { [engine] in engine.stop(); NSApp.reply(toApplicationShouldTerminate: true) }
        }
        return .terminateLater
    }

    // MARK: 别的折叠工具

    /// 两个折叠工具一起用会互相打架。同一个只提醒一次。
    private func warnAboutRivals() {
        // 按名字认，忽略空格和版本号
        let plain = { (name: String) in name.lowercased().filter(\.isLetter) }
        let running = Set(NSWorkspace.shared.runningApplications
            .flatMap { [$0.localizedName, $0.bundleURL?.deletingPathExtension().lastPathComponent] }
            .compactMap { $0.map(plain) })
        let told = UserDefaults.standard.stringArray(forKey: "warnedRivals") ?? []
        let found = ["Bartender", "Ice", "Thaw", "Hidden Bar", "CapyBar", "BarNest", "Barback"].filter { running.contains(plain($0)) && !told.contains($0) }
        if found.isEmpty { return }
        UserDefaults.standard.set(told + found, forKey: "warnedRivals")
        let alert = NSAlert()
        alert.messageText = String(localized: "\(found.joined(separator: String(localized: "、"))) 也在运行")
        alert.informativeText = String(localized: "两个菜单栏折叠工具一起用会互相打架，图标可能乱跳或找不到。建议只留一个。")
        alert.addButton(withTitle: String(localized: "知道了"))
        alert.window.preventsApplicationTerminationWhenModal = false // 不能因为这个框挡住注销
        NSApp.activate()
        alert.runModal()
    }
}
