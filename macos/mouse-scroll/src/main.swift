import Cocoa
import SwiftUI

/// 管理用户级开机自启（透明的 ~/Library/LaunchAgents/com.local.MouseScroll.plist）
final class LaunchAgentManager: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var lastError: String?

    private let plistURL: URL

    init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        self.plistURL = dir.appendingPathComponent("\(ScrollEngine.bundleID).plist")
        self.isEnabled = FileManager.default.fileExists(atPath: plistURL.path)
    }

    func setEnabled(_ enable: Bool) {
        lastError = nil
        do {
            if enable {
                guard let executablePath = Bundle.main.executablePath else {
                    lastError = String(localized: "无法定位程序路径")
                    return
                }
                let dir = plistURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let plist: [String: Any] = [
                    "Label": ScrollEngine.bundleID,
                    "ProgramArguments": [executablePath, "--background"],
                    "RunAtLoad": true,
                    "KeepAlive": false,
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: plistURL, options: .atomic)
                isEnabled = true
            } else {
                if FileManager.default.fileExists(atPath: plistURL.path) {
                    try FileManager.default.removeItem(at: plistURL)
                }
                isEnabled = false
            }
        } catch {
            lastError = String(localized: "操作失败：\(error.localizedDescription)")
            isEnabled = FileManager.default.fileExists(atPath: plistURL.path)
        }
    }
}

/// 命令行控制入口：支持在不打开窗口的情况下直接查询状态或修改开关
enum CLIHandler {
    static func handleIfNeeded(_ args: [String]) -> Int32? {
        let flags = args.dropFirst().filter { $0 != "--background" && !$0.hasPrefix("-psn_") }
        guard let cmd = flags.first else { return nil }

        let defaults = ScrollEngine.makeDefaults()
        defaults.register(defaults: [
            ScrollEngine.Keys.enabled: true,
            ScrollEngine.Keys.reverseVertical: true,
            ScrollEngine.Keys.reverseHorizontal: false,
            ScrollEngine.Keys.showMenuBarIcon: true,
        ])

        let isRunning = {
            !NSRunningApplication.runningApplications(withBundleIdentifier: ScrollEngine.bundleID)
                .filter { $0 != .current }
                .isEmpty
        }

        let notifyRunningApp = {
            defaults.synchronize()
            DistributedNotificationCenter.default().postNotificationName(
                ScrollEngine.configChangedNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            if !isRunning() {
                print(String(localized: "（MouseScroll 没在运行，用 open -a MouseScroll 打开它）"))
            }
        }

        switch cmd {
        case "--help", "-h", "help":
            print(String(localized: "cli.help"))
            return 0

        case "status", "--status":
            let running = isRunning()
            let enabled = defaults.bool(forKey: ScrollEngine.Keys.enabled)
            let vertical = defaults.bool(forKey: ScrollEngine.Keys.reverseVertical)
            let horizontal = defaults.bool(forKey: ScrollEngine.Keys.reverseHorizontal)
            print(running ? String(localized: "正在运行") : String(localized: "没在运行"))
            print(String(localized: "反转鼠标滚轮：\(word(enabled))"))
            print(String(localized: "上下方向：\(word(vertical))"))
            print(String(localized: "左右方向：\(word(horizontal))"))
            return 0

        case "on", "--on":
            defaults.set(true, forKey: ScrollEngine.Keys.enabled)
            notifyRunningApp()
            print(String(localized: "反转鼠标滚轮：\(word(true))"))
            return 0

        case "off", "--off":
            defaults.set(false, forKey: ScrollEngine.Keys.enabled)
            notifyRunningApp()
            print(String(localized: "反转鼠标滚轮：\(word(false))"))
            return 0

        case "vertical":
            guard flags.count >= 2, let val = parseBool(flags[flags.index(after: flags.startIndex)]) else {
                print("MouseScroll vertical on | off")
                return 1
            }
            defaults.set(val, forKey: ScrollEngine.Keys.reverseVertical)
            notifyRunningApp()
            print(String(localized: "上下方向：\(word(val))"))
            return 0

        case "horizontal":
            guard flags.count >= 2, let val = parseBool(flags[flags.index(after: flags.startIndex)]) else {
                print("MouseScroll horizontal on | off")
                return 1
            }
            defaults.set(val, forKey: ScrollEngine.Keys.reverseHorizontal)
            notifyRunningApp()
            print(String(localized: "左右方向：\(word(val))"))
            return 0

        case "show", "--show":
            DistributedNotificationCenter.default().postNotificationName(
                ScrollEngine.showWindowNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            return 0

        case "quit", "--quit":
            DistributedNotificationCenter.default().postNotificationName(
                ScrollEngine.quitNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            print(String(localized: "已经请 MouseScroll 退出"))
            return 0

        default:
            print(String(localized: "不认识 \(cmd)，用 --help 看用法"))
            return 1
        }
    }

    private static func word(_ on: Bool) -> String { on ? String(localized: "开") : String(localized: "关") }
    private static func parseBool(_ str: String) -> Bool? {
        switch str.lowercased() {
        case "on", "true", "1": return true
        case "off", "false", "0": return false
        default: return nil
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let startInBackground: Bool
    private let engine = ScrollEngine()
    private let launchManager = LaunchAgentManager()

    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var toggleMenuItem: NSMenuItem?

    init(startInBackground: Bool) {
        self.startInBackground = startInBackground
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        engine.onMenuBarVisibilityChanged = { [weak self] visible in
            self?.updateStatusItem(visible: visible)
        }
        updateStatusItem(visible: engine.showMenuBarIcon)

        let distCenter = DistributedNotificationCenter.default()
        distCenter.addObserver(
            self,
            selector: #selector(handleExternalConfigChanged),
            name: ScrollEngine.configChangedNotification,
            object: nil
        )
        distCenter.addObserver(
            self,
            selector: #selector(showSettingsWindow),
            name: ScrollEngine.showWindowNotification,
            object: nil
        )
        distCenter.addObserver(
            self,
            selector: #selector(handleExternalQuit),
            name: ScrollEngine.quitNotification,
            object: nil
        )

        if !startInBackground || !engine.isTapActive {
            showSettingsWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        engine.isMonitorVisible = false
        NSApp.setActivationPolicy(.accessory)
    }

    private func updateStatusItem(visible: Bool) {
        if visible {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                if let button = item.button {
                    button.image = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: "MouseScroll")
                    button.image?.isTemplate = true
                }
                let menu = NSMenu()
                let toggleItem = NSMenuItem(title: String(localized: "启用鼠标滚轮反转"), action: #selector(toggleEnabledFromMenu), keyEquivalent: "")
                toggleItem.target = self
                menu.addItem(toggleItem)
                self.toggleMenuItem = toggleItem

                let settingsItem = NSMenuItem(title: String(localized: "打开设置…"), action: #selector(showSettingsWindow), keyEquivalent: ",")
                settingsItem.target = self
                menu.addItem(settingsItem)

                menu.addItem(.separator())

                let quitItem = NSMenuItem(title: String(localized: "退出 MouseScroll"), action: #selector(handleExternalQuit), keyEquivalent: "q")
                quitItem.target = self
                menu.addItem(quitItem)

                menu.delegate = self
                item.menu = menu
                statusItem = item
            }
        } else {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    @objc private func toggleEnabledFromMenu() {
        engine.isEnabled.toggle()
    }

    @objc private func handleExternalConfigChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.engine.reloadFromDefaults()
        }
    }

    @objc private func handleExternalQuit() {
        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }

    @objc func showSettingsWindow() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.window == nil {
                let rootView = SettingsView(engine: self.engine, launchManager: self.launchManager)
                let hosting = NSHostingController(rootView: rootView)
                let win = NSWindow(contentViewController: hosting)
                win.title = String(localized: "MouseScroll 设置")
                win.styleMask = [.titled, .closable, .miniaturizable]
                win.isReleasedWhenClosed = false
                win.delegate = self
                win.center()
                self.window = win
            }
            self.engine.isMonitorVisible = true
            self.engine.refreshStatusAndSync()
            NSApp.setActivationPolicy(.regular)
            self.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        toggleMenuItem?.state = engine.isEnabled ? .on : .off
    }
}

// MARK: - 程序入口

if let exitCode = CLIHandler.handleIfNeeded(CommandLine.arguments) {
    exit(exitCode)
}

// 还在安装窗口或「下载」里就打开，先请用户拖进「应用程序」。不然推出 dmg 它就没了，登录时也启动不了。这两个地方都是只读的
if (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true {
    NSApplication.shared.setActivationPolicy(.accessory)
    let alert = NSAlert()
    alert.messageText = String(localized: "请先把 MouseScroll 拖进「应用程序」")
    alert.informativeText = String(localized: "在这里直接打开，macOS 记不住给它的权限，登录时也启动不了。拖过去，再从「应用程序」里打开就好。")
    alert.addButton(withTitle: String(localized: "退出"))
    NSApp.activate(ignoringOtherApps: true)
    alert.runModal()
    exit(0)
}

// 单实例保护：若已有 MouseScroll 在运行，直接唤出其设置窗口后退出，避免重复拦截导致双次反转抵消
let existingInstances = NSRunningApplication.runningApplications(withBundleIdentifier: ScrollEngine.bundleID)
    .filter { $0 != .current }

if !existingInstances.isEmpty {
    DistributedNotificationCenter.default().postNotificationName(
        ScrollEngine.showWindowNotification,
        object: nil,
        userInfo: nil,
        deliverImmediately: true
    )
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate(startInBackground: CommandLine.arguments.contains("--background"))
app.delegate = delegate
app.run()
