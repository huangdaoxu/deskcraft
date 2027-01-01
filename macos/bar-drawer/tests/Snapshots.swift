// 离屏把每个页面、每种状态画成 PNG（浅色、深色各一套）到 build/shots/，再跑界面行为检查。
// 窗口从不显示到屏幕上。在仓库根目录运行：
//   mkdir -p build/tests
//   swiftc -parse-as-library $(ls src/*.swift | grep -v '/App\.swift$') tests/{Snapshots,ShelfShots,StripShots,MenuShots}.swift -o build/tests/snapshots && build/tests/snapshots
// 看英文版的排版：把它和 lang/en.lproj 放到同一个目录，加上 --shots <存到哪> 运行，只截图、不检查。tests/ui.sh 两样都会做。
import AppKit
import SwiftUI
@testable import BarDrawer

/// 没显示的窗口永远不是「当前窗口」，开关和按钮会画成灰的。截图时装作是。
final class ActiveLook: FoldWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func hasKeyAppearance() -> Bool { true }
    @objc func hasMainAppearance() -> Bool { true }
}

private final class RefuseQuit: NSObject, NSApplicationDelegate {
    var asked = false
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { asked = true; return .terminateCancel }
}

@main @MainActor struct Snapshots {
    static let only = CommandLine.arguments.firstIndex(of: "--shots").map { CommandLine.arguments[$0 + 1] }
    static let out = URL(fileURLWithPath: only ?? "build/shots")
    static var failed = 0, count = 0
    static var presented: [NSMenu] = []

    static func check(_ name: String, _ ok: Bool) { print(ok ? "通过" : "失败", name); if !ok { failed += 1 } }
    static func pump(_ seconds: Double = 0.15) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    static func shot(_ window: NSWindow, _ name: String, activeLook: Bool = true, contentOnly: Bool = false) {
        if activeLook, let fold = window as? FoldWindow { object_setClass(fold, ActiveLook.self) }
        for (suffix, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: look)
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            let drawn = settled(window, contentOnly ? window.contentView! : window.contentView!.superview!) // sheet 没有标题栏
            // 毛玻璃底离屏画不出来，垫上系统的窗口底色
            let flat = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: drawn.pixelsWide, pixelsHigh: drawn.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: flat)
            let whole = NSRect(x: 0, y: 0, width: drawn.pixelsWide, height: drawn.pixelsHigh)
            window.effectiveAppearance.performAsCurrentDrawingAppearance { NSColor.windowBackgroundColor.setFill(); whole.fill() }
            drawn.draw(in: whole, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
            try! flat.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(name)-\(suffix).png"))
            count += 1
        }
        if window.isVisible { check("\(name)：窗口没有显示到屏幕上", false) }
    }
    /// 画到不再变为止：连着四次画出来一模一样，才算画好了。一直在转的，最多等一秒
    static func settled(_ window: NSWindow, _ view: NSView) -> NSBitmapImageRep {
        var last: NSBitmapImageRep?, same = 0
        for _ in 0..<30 where same < 3 {
            window.layoutIfNeeded(); window.displayIfNeeded(); pump(0.02)
            let next = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: next)
            let isSame = last.map { $0.pixelsWide == next.pixelsWide && $0.pixelsHigh == next.pixelsHigh && memcmp($0.bitmapData!, next.bitmapData!, next.bytesPerRow * next.pixelsHigh) == 0 } ?? false
            same = isSame ? same + 1 : 0; last = next
        }
        return last!
    }
    static func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
    }
    static func key(_ window: NSWindow, _ characters: String, code: UInt16, command: Bool = false, shift: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? .command : shift ? .shift : [], timestamp: 0, windowNumber: window.windowNumber,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        AppTile.present = { menu, _ in presented.append(menu) }
        try? FileManager.default.removeItem(at: out)
        try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        arrangeShots(); preferenceShots(); welcomeShots(); repairShots(); shelfShots(); guideShots(); stripShots(); menuShots()
        if only != nil { print("共 \(count) 张图，在 \(out.path)"); exit(0) }
        holdOpenChecks(); arrangeChecks(); flowChecks(); quitCheck(app)
        print("共 \(count) 张图，在 \(out.path)")
        print(failed == 0 ? "全部通过" : "\(failed) 项失败"); exit(failed == 0 ? 0 : 1)
    }

    // MARK: 截图
    static func fakeApp(_ n: Int, _ name: String, running: Bool = true, health: BarApp.Health = .ok) -> BarApp {
        let icons = ["Messages", "Maps", "Calculator", "Weather", "Notes", "Preview", "Stocks", "Music", "Clock", "Passwords", "Automator", "Photos"]
        return BarApp(id: "com.example.\(n)", name: name, icon: NSWorkspace.shared.icon(forFile: "/System/Applications/\(icons[n % icons.count]).app"), pids: running ? [pid_t(n + 1)] : [], health: health)
    }
    static func settingsWindow(_ engine: FoldEngine, _ page: SettingsPage, replace view: AnyView? = nil) -> SettingsController {
        let controller = SettingsController(engine)
        if let view { (controller.tabViewItems[SettingsPage.allCases.firstIndex(of: page)!].viewController as! NSHostingController<AnyView>).rootView = view }
        controller.open(page)
        return controller
    }

    static func arrangeShots() {
        let engine = FoldEngine.preview()
        let normal = settingsWindow(engine, .arrange)
        shot(normal.window, "arrange-normal")
        engine.move("chat", to: .fold)
        shot(normal.window, "arrange-after-move")
        if let zone = all(ZoneView.self, in: normal.view).first(where: { $0.zone == .never }) {
            zone.isTargeted = true
            shot(normal.window, "arrange-drag-over")
        } else { check("找得到「始终隐藏」那一栏", false) }

        func state(_ name: String, _ content: ArrangeContent) {
            shot(settingsWindow(FoldEngine.preview(), .arrange, replace: AnyView(content)).window, name)
        }
        state("arrange-empty", ArrangeContent(phase: .ready, apps: [], arrangement: Arrangement()))
        let sick = [fakeApp(0, "聊天"), fakeApp(1, "名字特别长的菜单栏小工具"), fakeApp(2, "没在运行", running: false), fakeApp(3, "记录过期", health: .stale), fakeApp(4, "拨了没用", health: .noEffect)]
        state("arrange-health", ArrangeContent(phase: .ready, apps: sick, arrangement: Arrangement(fold: ["com.example.3", "com.example.4"])))
        let many = (0..<30).map { fakeApp($0, "工具 \($0 + 1)") }
        state("arrange-many", ArrangeContent(phase: .ready, apps: many, arrangement: Arrangement(fold: many[3..<27].map(\.id), never: many[27...].map(\.id)), canUndo: true))
        state("arrange-disabled", ArrangeContent(phase: .ready, apps: sick, arrangement: Arrangement(), enabled: false))
        state("arrange-needs-file", ArrangeContent(phase: .needsFile, apps: [], arrangement: Arrangement()))
        state("arrange-needs-file-wrong", ArrangeContent(phase: .needsFile, apps: [], arrangement: Arrangement(), pickError: SwitchFile.Outcome.wrong.message))
        state("arrange-unknown-format", ArrangeContent(phase: .unknownFormat, apps: [], arrangement: Arrangement()))
    }

    static func preferenceShots() {
        let engine = FoldEngine.preview()
        shot(settingsWindow(engine, .reveal).window, "reveal")
        let off = LoginControl(isOn: { false }, set: { _ in false }), on = LoginControl(isOn: { true }, set: { $0 })
        shot(settingsWindow(engine, .general, replace: AnyView(GeneralPage(engine: engine, login: on))).window, "general")
        shot(settingsWindow(engine, .general, replace: AnyView(GeneralPage(engine: engine, login: off, loginFailed: true))).window, "general-login-failed")
        let alert = GeneralPage.restoreAlert()
        alert.layout()
        shot(alert.window, "general-restore-confirm", activeLook: false)
    }

    static func welcome(_ setUp: (WelcomeModel) -> Void) -> WelcomeController {
        let controller = WelcomeController(FoldEngine.preview()) {}
        controller.model.login = LoginControl(isOn: { false }, set: { $0 })
        setUp(controller.model)
        return controller
    }
    static func welcomeShots() {
        func step(_ name: String, _ setUp: (WelcomeModel) -> Void) { shot(welcome(setUp).window, "welcome-\(name)") }
        step("1-intro") { _ in }
        step("2-file") { $0.step = .file }
        step("2-file-wrong") { $0.step = .file; $0.fileError = SwitchFile.Outcome.wrong.message }
        step("3-trial") { $0.go(.trial) }
        step("3-trial-running") { $0.go(.trial); $0.trial = .running }
        for (name, result) in [("ok", TryResult.ok(width: 30)), ("not-gone", .notGone), ("not-back", .notBack), ("refused", .refused), ("unsure", .unsure)] {
            step("3-trial-\(name)") { $0.go(.trial); $0.trial = .result(result) }
        }
        step("3-trial-no-app") { $0.apps = { [] }; $0.go(.trial) }
        step("4-usage") { $0.step = .usage }
        step("unknown-format") { $0.phase = { .unknownFormat }; $0.step = .file }
    }

    static func repairShots() {
        let one: [RepairStep] = [.relist], two: [RepairStep] = [.relist, .relaunchApp], three = RepairStep.allCases
        let states: [(String, RepairModel.State, [RepairStep])] = [
            ("1-intro", .intro, []), ("2-relist", .running(.relist), one), ("3-ask-relaunch", .ask(.relaunchApp), one),
            ("4-relaunching", .running(.relaunchApp), two), ("5-ask-restart", .ask(.restartMenuBar), two),
            ("6-restarting", .running(.restartMenuBar), three), ("7-done", .done, two), ("8-failed", .failed, three)]
        for (name, state, done) in states {
            let model = RepairModel(name: "系统监控", appID: "com.example.monitor", repair: { _, _ in .failed })
            model.state = state; model.done = done
            shot(RepairSheet.window(model), "repair-\(name)", contentOnly: true)
        }
    }

    static func guideShots() {
        for (name, app) in [("guide-clicked", "系统监控" as String?), ("guide-settings", nil)] {
            let window = FoldWindow(contentViewController: NSHostingController(rootView: PressGuide(name: app)))
            window.styleMask = [.titled, .closable]; window.title = "折栏"
            shot(window, name)
        }
    }

    // MARK: 行为
    static func holdOpenChecks() {
        let engine = FoldEngine.preview(), controller = SettingsController(engine), window = controller.window!
        var heights: [SettingsPage: CGFloat] = [:]
        func expect(_ what: String, _ hold: Bool) {
            pump(); heights[controller.page] = window.frame.height
            check("holdOpen=\(engine.holdOpen)  \(what)（标题「\(window.title)」，高 \(Int(window.frame.height))）", engine.holdOpen == hold)
        }
        expect("刚建好窗口、还没打开", false)
        controller.open(.arrange); expect("打开排列页", true)
        let top = window.frame.maxY
        controller.selectedTabViewItemIndex = 1; expect("切到展开页", false)
        check("标题跟着当前页走", window.title == "展开")
        check("切页后左上角不动", window.frame.maxY == top)
        controller.selectedTabViewItemIndex = 0; expect("切回排列页", true)
        controller.selectedTabViewItemIndex = 2; expect("切到通用页", false)
        controller.open(.arrange); expect("开着时从菜单再点「排列图标」", true)
        window.close(); expect("关掉窗口", false)
        controller.open(.arrange); expect("再打开", true)
        _ = window.performKeyEquivalent(with: key(window, "w", code: 13, command: true)); expect("按 ⌘W", false)
        controller.open(.general); expect("关着时直接打开通用页", false)
        check("窗口高度随页面变化 \(heights.values.map { Int($0) })", Set(heights.values).count == 3)
    }

    static func arrangeChecks() {
        let engine = FoldEngine.preview(), controller = settingsWindow(engine, .arrange), window = controller.window!
        pump(0.3)
        func tile(_ id: String) -> AppTile? { all(AppTile.self, in: controller.view).first { $0.app.id == id } }
        func zoneView(_ zone: Zone) -> ZoneView { all(ZoneView.self, in: controller.view).first { $0.zone == zone }! }

        check("每个 App 一格（\(all(AppTile.self, in: controller.view).count) 格）", all(AppTile.self, in: controller.view).count == engine.apps.count)
        let menu = tile("box")!.makeMenu()
        check("失灵的菜单：\(menu.items.map { $0.isSeparatorItem ? "—" : $0.title })", menu.items.map(\.title) == ["留在菜单栏", "收进折栏", "始终隐藏", "", "修复…"])
        check("当前所在栏打勾", menu.items.prefix(3).map(\.state) == [.off, .off, .on])
        check("没失灵的没有「修复…」", tile("chat")!.makeMenu().items.count == 3)

        // 键盘：发真的 Tab 键事件，走遍每个图标
        func tab(back: Bool = false) -> String {
            window.sendEvent(key(window, back ? "\u{19}" : "\t", code: 48, shift: back)); pump(0.05)
            return (window.firstResponder as? AppTile)?.app.id ?? "不是图标"
        }
        window.makeFirstResponder(nil)
        var visited = [tab()]
        check("没有焦点时按 Tab 进到第一个图标", visited == ["chat"])
        for _ in 1..<engine.apps.count { visited.append(tab()) }
        check("Tab 走遍全部 \(visited.count) 个图标：\(visited.joined(separator: " "))", Set(visited) == Set(engine.apps.map(\.id)))
        check("走到头回到第一个，⇧Tab 能往回走", tab() == "chat" && tab(back: true) == visited.last)
        window.makeFirstResponder(tile("chat"))
        for (name, characters, code) in [("空格", " ", UInt16(49)), ("回车", "\r", 36), ("向下箭头", "\u{F701}", 125)] {
            presented = []
            window.sendEvent(key(window, characters, code: code)); pump()
            check("焦点在图标上按\(name)弹菜单", presented.count == 1)
        }
        presented.first?.performActionForItem(at: 1); pump(0.4)
        check("在菜单里选「收进折栏」就移过去", engine.settings.arrangement.zone(of: "chat") == .fold && zoneView(.fold).tiles.contains { $0.app.id == "chat" })
        for _ in 0..<20 where (window.firstResponder as? AppTile)?.app.id != "chat" { pump() } // 云主机慢，0.4 秒不一定画得完
        check("用键盘移完，焦点跟着图标走", (window.firstResponder as? AppTile)?.app.id == "chat")

        // ⌘Z
        _ = window.performKeyEquivalent(with: key(window, "z", code: 6, command: true)); pump(0.3)
        check("⌘Z 撤销", engine.settings.arrangement.zone(of: "chat") == .keep && !engine.canUndo)
        engine.move("chat", to: .fold)
        controller.open(.reveal)
        _ = window.performKeyEquivalent(with: key(window, "z", code: 6, command: true))
        check("不在排列页时 ⌘Z 不动排列", engine.settings.arrangement.zone(of: "chat") == .fold)
        controller.open(.arrange); pump(0.3)

        // 拖放的落点逻辑（真正的拖动手势离屏测不了）
        check("同一栏里拖：不收", !zoneView(.fold).accepts("chat") && !zoneView(.fold).drop("chat"))
        check("没带图标的拖动：不收", !zoneView(.never).drop(nil))
        check("拖到另一栏：移过去", zoneView(.never).drop("chat") && engine.settings.arrangement.zone(of: "chat") == .never)

        // 旁白拿到的元素（按钮的 cell）上读到的内容。旁白本身离屏测不了
        pump(0.4)
        for (name, words) in [("聊天", "聊天，始终隐藏"), ("容器", "容器，始终隐藏，开关失灵"), ("取色器", "取色器，始终隐藏，没在运行")] {
            let button = all(AppTile.self, in: controller.view).first { $0.app.name == name }!
            let element = NSAccessibility.unignoredDescendant(of: button) as? NSAccessibilityProtocol
            let label = element?.accessibilityLabel() ?? "", actions = element?.accessibilityCustomActions()?.map(\.name) ?? []
            check("旁白：\(label)；动作 \(actions)", label == words && actions.count >= 2)
        }
        let actions = (NSAccessibility.unignoredDescendant(of: tile("chat")!) as? NSAccessibilityProtocol)?.accessibilityCustomActions()
        _ = actions?.first { $0.name == "移到「留在菜单栏」" }?.handler?()
        check("旁白的移栏动作真的移过去", engine.settings.arrangement.zone(of: "chat") == .keep)
        check("三栏作为分组带着栏名", all(ZoneView.self, in: controller.view).compactMap { $0.accessibilityLabel() }.sorted() == Zone.allCases.map(\.title).sorted())
    }

    static func flowChecks() {
        var model = welcome { _ in }.model
        model.start()
        check("已经能读到名单就跳过选文件", model.step == .trial)
        check("默认选一个正在运行、没失灵的（\(model.selected)）", model.candidates.first?.id == model.selected && model.candidates.allSatisfy { $0.isRunning && $0.health == .ok })
        model.phase = { .needsFile }; model.start()
        check("读不到名单时停在选文件", model.step == .file)
        model.picked(.cancelled); check("取消：停在这一步，不报错", model.step == .file && model.fileError == nil)
        check("选错文件认得出来", SwitchFile.check(URL(fileURLWithPath: "/tmp/other.plist"), model.engine) == .wrong)
        model.picked(.wrong); check("选错：停在这一步并请重选", model.step == .file && model.fileError != nil)
        check("选对文件", SwitchFile.check(model.engine.store.file, model.engine) == .ok)
        model.picked(.ok); check("选对后进到试一次", model.step == .trial)
        model.tryOnce = { _ in .notGone }; model.runTrial()
        check("试的时候是进行中", model.trial == .running)
        pump(); check("拿到结果", model.trial == .result(.notGone))
        model.repaired("com.example.new"); check("修好后换成能选的新结果", model.trial == .idle && !model.selected.isEmpty)

        let closing = welcome { _ in }
        closing.window.close()
        check("中途关窗口不算走完", !closing.model.engine.settings.welcomed)
        var opened = 0, closed = 0
        model = welcome { $0.openArrange = { opened += 1 }; $0.close = { closed += 1 } }.model
        model.finish()
        check("「开始排列」：记下走完、关窗、打开排列页", model.engine.settings.welcomed && opened == 1 && closed == 1)

        // 修复：一步一步走
        var asked: [RepairStep] = [], newID = ""
        let repair = RepairModel(name: "系统监控", appID: "com.example.old", repair: { _, step in
            asked.append(step)
            try? await Task.sleep(for: .milliseconds(50))
            return step == .relist ? .needs(.relaunchApp) : step == .relaunchApp ? .needs(.restartMenuBar) : .repaired(id: "com.example.new")
        }, repaired: { newID = $0 })
        repair.start(.relist); repair.start(.relist)
        check("修复中不能重复开始", repair.isBusy)
        pump(0.3); check("第一步没补上，先问要不要重开", repair.state == .ask(.relaunchApp) && asked == [.relist])
        repair.start(.relaunchApp); pump(0.3); check("再问要不要重启菜单栏", repair.state == .ask(.restartMenuBar))
        repair.start(.restartMenuBar); pump(0.3)
        check("修好后用新的 id", repair.state == .done && repair.appID == "com.example.new" && newID == "com.example.new" && asked == RepairStep.allCases)
        let sheetModel = RepairModel(name: "系统监控", appID: "x", repair: { _, _ in .failed }), sheet = RepairSheet.window(sheetModel)
        pump(); let tall = sheet.frame.height
        sheetModel.state = .done; pump(0.3)
        check("sheet 高度跟着内容变（\(Int(tall)) → \(Int(sheet.frame.height))）", sheet.frame.height != tall)
        sheetModel.state = .running(.relist)
        check("修到一半时 ⌘W 关不掉", sheet.canCloseSheet?() == false)
        check("开着 sheet 也不挡退出和注销", !sheet.preventsApplicationTerminationWhenModal && !GeneralPage.restoreAlert().window.preventsApplicationTerminationWhenModal)
        let engine = FoldEngine.preview()
        RepairSheet.follow(engine, from: "box", to: "com.example.box2", was: .never)
        check("修好后键变了，新键回到原来那一栏", engine.settings.arrangement.zone(of: "com.example.box2") == .never)
        RepairSheet.follow(engine, from: "chat", to: "com.example.chat2", was: .keep)
        check("本来就常驻的不动排列", engine.settings.arrangement.zone(of: "com.example.chat2") == .keep)
        let skipping = RepairModel(name: "x", appID: "x", repair: { _, step in step == .relist ? .needs(.restartMenuBar) : .failed })
        skipping.start(.relist); pump(); check("引擎跳过的那步不标「没补上」", skipping.mark(.relaunchApp) == .waiting && skipping.mark(.relist) == .tried)

        let many = (0..<60).map { fakeApp($0, "工具 \($0)") }
        let low = ArrangeContent(phase: .ready, apps: many, arrangement: Arrangement(), maxHeight: 360)
        let short = settingsWindow(FoldEngine.preview(), .arrange, replace: AnyView(low))
        for _ in 0..<4 { short.window.layoutIfNeeded(); short.window.displayIfNeeded(); pump() }
        let height = short.window.contentView!.frame.height
        let scrolls = all(NSScrollView.self, in: short.view).contains { ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height }
        check("屏幕矮时窗口停在上限（\(Int(height))），排列页能滚动", height <= 360 && scrolls)
        shot(short.window, "arrange-short-screen")

        let hopeless = RepairModel(name: "x", appID: "x", repair: { _, _ in .failed })
        hopeless.start(.relist); pump(); check("修不好就说修不好", hopeless.state == .failed)
    }

    static func quitCheck(_ app: NSApplication) {
        let delegate = RefuseQuit()
        app.delegate = delegate
        let window = settingsWindow(FoldEngine.preview(), .arrange).window!
        _ = window.performKeyEquivalent(with: key(window, "q", code: 12, command: true))
        check("⌘Q 走 NSApp.terminate", delegate.asked)
    }
}
