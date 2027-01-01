// 数据：三栏排列、设置、排列页要显示的 App。
import AppKit

/// 每个 App 属于其中一栏。没排过的 App 算「留在菜单栏」。
enum Zone: String, Codable, CaseIterable, Identifiable {
    case keep, fold, never
    var id: Self { self }
    var title: String { switch self { case .keep: String(localized: "留在菜单栏"); case .fold: String(localized: "收进折栏"); case .never: String(localized: "始终隐藏") } }
    var hint: String { switch self { case .keep: String(localized: "一直看得见"); case .fold: String(localized: "点一下折栏图标就出现"); case .never: String(localized: "按住 ⌥ 点折栏图标才出现") } }
}

/// 点折栏图标后，收起来的图标出现在哪里。
enum RevealStyle: String, Codable, CaseIterable, Identifiable {
    /// onNotch 早先叫 auto，是那时的默认。存着旧名字的读不出来，正好落到现在的默认 below
    case below, onNotch, inBar
    var id: Self { self }
    var title: String { switch self { case .below: String(localized: "在折栏图标下面弹出一条"); case .onNotch: String(localized: "只在刘海屏弹出一条"); case .inBar: String(localized: "放回菜单栏原处") } }
}

/// 三栏的排列，从左到右。存的是系统名单里的键（App 标识），不存图标名字，因为名字会随内容变。
struct Arrangement: Codable, Equatable {
    var keep: [String] = [], fold: [String] = [], never: [String] = []

    subscript(zone: Zone) -> [String] {
        get { switch zone { case .keep: keep; case .fold: fold; case .never: never } }
        set { switch zone { case .keep: keep = newValue; case .fold: fold = newValue; case .never: never = newValue } }
    }
    func zone(of id: String) -> Zone { fold.contains(id) ? .fold : never.contains(id) ? .never : .keep }
    /// 移到某一栏，放在 next 前面；next 是 nil 或不在那一栏时放到末尾。
    mutating func move(_ id: String, to zone: Zone, before next: String? = nil) {
        for z in Zone.allCases { self[z].removeAll { $0 == id } }
        self[zone].insert(id, at: next.flatMap { self[zone].firstIndex(of: $0) } ?? self[zone].endIndex)
    }
}

/// 用户的设置，存在 home/settings.json。旧版本缺的项用默认值补上，读不出来就全部用默认值。
struct Settings: Codable, Equatable {
    var arrangement = Arrangement()
    var enabled = true
    var style = RevealStyle.below
    /// 鼠标离开菜单栏多少秒后自动收起，0 是从不。
    var autoFold = 10
    var hover = false
    /// ⌃⌥M 展开或收起
    var hotKey = true
    /// 首次使用的步骤走完了没有
    var welcomed = false
    /// 试过拨了没反应的 App。不是用户的设置，存下来是为了重启后还记得，不会假装它们收起了。
    var noEffect: [String] = []

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ k: CodingKeys, _ standard: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? standard }
        arrangement = value(.arrangement, Arrangement()); enabled = value(.enabled, true); autoFold = value(.autoFold, 10)
        hover = value(.hover, false); hotKey = value(.hotKey, true); welcomed = value(.welcomed, false)
        noEffect = value(.noEffect, []); style = value(.style, .below)
    }
    static func load(_ home: URL) -> Settings {
        (try? JSONDecoder().decode(Settings.self, from: Data(contentsOf: home.appendingPathComponent("settings.json")))) ?? Settings()
    }
    func save(_ home: URL) {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try? e.encode(self).write(to: home.appendingPathComponent("settings.json"), options: .atomic)
    }
}

/// 排列页里的一个 App。只包含系统名单里有开关的 App，苹果自己的和折栏自己的除外。
struct BarApp: Identifiable, Equatable {
    enum Health: Equatable {
        case ok
        /// 记录还指着旧位置（App 更新或搬过家），拨开关没用，需要修复
        case stale
        /// 开关拨了，菜单栏没变化：可能本来就没有图标，也可能开关不管用。照样收着，只是提醒一声
        case noEffect
    }
    /// 系统名单里的键
    let id: String
    let name: String
    let icon: NSImage
    /// 画图标的那些进程。空的表示没在运行，排列页用淡色显示。
    let pids: Set<pid_t>
    var health: Health = .ok
    var isRunning: Bool { !pids.isEmpty }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.name == b.name && a.pids == b.pids && a.health == b.health }
}
