// 引擎测试用的假名单、假进程、假菜单栏。
import AppKit

func id(_ s: String) -> [String: Any] { ["bundle": ["_0": s]] }
func binary(_ path: String) -> [String: Any] { ["adhocBinary": ["_0": ["relative": URL(fileURLWithPath: path).absoluteString]]] }
func entry(_ key: String, _ on: Bool = true, _ places: [[String: Any]]? = nil) -> [Any] { [id(key), ["isAllowed": on, "menuItemLocations": places ?? [id(key)]] as [String: Any]] }
func pack(_ v: Any) -> Data { try! PropertyListSerialization.data(fromPropertyList: v, format: .binary, options: 0) }
func app(_ name: String, _ pid: pid_t, in parent: String? = nil, at path: String? = nil) -> RunningApp {
    RunningApp(id: name, parent: parent, path: path ?? "/Applications/\(name).app", pid: pid, name: name)
}

let chat = "com.example.chat", mail = "com.example.mail", vpn = "com.example.vpn", helper = "com.example.vpn.helper"
let own = "com.example.off", clock = "com.example.clock", stats = "com.example.stats", meter = "com.example.stats.bar" // own：用户自己关掉的
let tool: [Any] = [["path": ["_0": "/opt/tool"]], ["isAllowed": true, "menuItemLocations": [Any](), "hint": 7] as [String: Any]]
let standard: [Any] = entry(chat) + entry(mail) + entry(vpn, true, [id(helper)]) + entry(own, false) + entry(clock) + tool
let usual = [app(chat, 101), app(mail, 102), app(vpn, 103), app(helper, 104, in: vpn, at: "/Applications/com.example.vpn.app/Contents/Library/Helper.app"), app(own, 105)]
let meterApp = app(meter, 201, in: stats, at: "/Applications/Stats.app/Contents/Resources/Bar.app")
let gone = binary("/old/place/Bar.app/Contents/MacOS/Bar")
let renamed = entry(stats, true, [id(meter)])
let everything: Set<String> = [chat, mail, vpn, own, clock]

/// 假菜单栏：图标按名单里的开关出现或消失，尺子跟着移。
@MainActor final class FakeBar {
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bardrawer-engine-\(getpid())")
    let file: URL, home: URL
    var store: SwitchStore { SwitchStore(file: file) }
    var running = usual
    var windows: [BarWindow] = []
    var pointer = false, offScreen = false, sticky = false, canPress = false
    var crowded = false // 刘海屏放不下，系统自己会藏图标
    var stuck: Set<String> = [] // 开关拨了图标不消失
    var clock: Date?
    var changed: (() -> Void)?
    var rulers = 0, most = 0, placed = 0, restarts = 0, farthest = 0.0
    var onRelaunch: () -> Bool = { true }

    init(file: URL, home: URL) { self.file = file; self.home = home }
    init(_ name: String, _ list: [Any] = standard, data: Data? = nil) {
        let dir = Self.folder.appendingPathComponent(name)
        try! FileManager.default.createDirectory(at: dir.appendingPathComponent("list"), withIntermediateDirectories: true)
        file = dir.appendingPathComponent("list/list.plist"); home = dir.appendingPathComponent("home")
        try! pack(["trackedApplications": data ?? pack(list), "other": 123]).write(to: file)
    }
    var world: Surroundings {
        Surroundings(running: { self.running }, watch: { self.changed = $0; return nil },
                     lookup: { (String($0.split(separator: ".").last!), NSImage()) }, ownID: "com.example.bardrawer",
                     ruler: { FakeRuler(self) }, windows: { self.windows }, pointerOnBar: { self.pointer }, now: { self.clock ?? Date() }, canPress: { _ in self.canPress },
                     settled: { $0.settled($1, on: $2, within: $3) }, watchdog: { _, _ in },
                     relaunch: { _ in self.onRelaunch() }, restartMenuBar: { self.restarts += 1 }, patience: [0.6, 0.6, 0.6])
    }
    func engine(fold: [String] = [], never: [String] = [], start: Bool = true, enabled: Bool = true) -> FoldEngine {
        var s = Settings(); s.arrangement.fold = fold; s.arrangement.never = never; s.enabled = enabled; s.save(home)
        let e = FoldEngine(store: store, home: home); e.world = world
        if start { e.start() }
        return e
    }
    var hidden: Set<String> { Set((store.load()?.entries ?? []).filter { !$0.on }.compactMap(\.id)) }
    var ledger: [String] { Ledger(home: home).ids }
    /// 除了开关本身，名单里每个字都和原来一样
    func untouched(_ original: [Any]) -> Bool {
        let before = SwitchList(pack(original))!.entries
        var now = store.load()!
        for (i, e) in now.entries.enumerated() { now.set(e, on: before[i].on) }
        return (now.raw as NSArray).isEqual(original)
    }
    /// 模拟系统在别处改名单
    func rewrite(_ list: [Any]) {
        let domain = file.deletingPathExtension().path as CFString
        CFPreferencesSetValue(SwitchStore.key as CFString, pack(list) as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
    func add(_ e: [Any]) { rewrite(store.load()!.raw + e) }
    func userSets(_ key: String, _ on: Bool) { _ = store.flip([key], on: on) }
}

@MainActor final class FakeRuler: MenuRuler {
    let bar: FakeBar
    var removed = false
    var isConclusive: Bool { !bar.crowded }
    init(_ bar: FakeBar) { self.bar = bar; bar.rulers += 1; bar.most = max(bar.most, bar.rulers); bar.placed += 1 }
    var x: Double? {
        if bar.offScreen { return nil }
        let now = 500 + 30 * Double((bar.store.load()?.entries ?? []).filter { !$0.on && !bar.stuck.contains($0.id ?? "") }.count)
        bar.farthest = max(bar.farthest, now)
        return bar.sticky ? bar.farthest : now // sticky：消失的图标不肯回来
    }
    func remove() { if !removed { removed = true; bar.rulers -= 1 } }
}

// 引擎测试不带界面，这两个只记下被叫过
@MainActor enum Shelf {
    static var isOpen = false, justClosed = false, log: [String] = [], anchor: () -> NSRect? = { nil }
    static func open(_ engine: FoldEngine, all: Bool = false, byKey: Bool = false) { log.append("open" + (all ? " all" : "") + (byKey ? " keys" : "")) }
    static func close() { log.append("close") }
    static func hint(_ text: String, at x: CGFloat? = nil) { log.append("hint") }
}
@MainActor enum Windows {
    static var opened = 0
    static func showSettings(_ engine: FoldEngine) { opened += 1 }
    static var askedToPress = false, guided: [String] = [], allow: () -> Void = {}
    static func showPressGuide(_ name: String?, allowed: @escaping () -> Bool, then: @escaping () -> Void) { guided.append(name ?? ""); allow = then }
}
