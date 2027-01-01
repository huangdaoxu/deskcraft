// 和系统打交道的唯一入口：读写「系统设置 → 菜单栏 → 允许在菜单栏显示」里的开关。
// 系统升级后如果收起失灵，先看这个文件。
// 名单格式和读写方式参考了 CapyBar（MIT，https://github.com/stepn1k/CapyBar）。
import Foundation

/// 开机以来醒着的秒数，睡眠不算。等东西的期限都用它：刚收起就合上盖子，再打开时还没轮到写盘，不能当成超时。
func awakeTime() -> Double { ProcessInfo.processInfo.systemUptime }

/// 系统的开关名单：键和值成对排列。键是 App，值里的 isAllowed 是开关，menuItemLocations 写着它管哪个程序。
struct SwitchList {
    private(set) var raw: [Any]
    let format: PropertyListSerialization.PropertyListFormat

    struct Entry {
        let index: Int
        /// 系统设置里显示的那个 App 的标识。少数记录不按标识登记，这里是 nil，折栏不碰它们。
        let id: String?
        let on: Bool
        /// 它管着哪些程序：App 标识，或者程序文件的路径。
        let places: [String]
    }

    /// 只认看得懂的格式；有任何一条不对劲，就整份不碰。
    init?(_ data: Data) {
        var f = PropertyListSerialization.PropertyListFormat.binary
        guard let list = try? PropertyListSerialization.propertyList(from: data, options: [], format: &f) as? [Any],
              list.count % 2 == 0 else { return nil }
        for v in stride(from: 1, to: list.count, by: 2).map({ list[$0] }) {
            guard Self.flag(v) != nil, (v as? [String: Any])?["menuItemLocations"] is [Any] else { return nil }
        }
        raw = list; format = f
    }

    private static func flag(_ v: Any) -> Bool? {
        guard let n = (v as? [String: Any])?["isAllowed"] as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }
    private static func bundleID(_ v: Any) -> String? { ((v as? [String: Any])?["bundle"] as? [String: Any])?["_0"] as? String }
    private static func place(_ v: Any) -> String? {
        if let id = bundleID(v) { return id }
        guard let url = (((v as? [String: Any])?["adhocBinary"] as? [String: Any])?["_0"] as? [String: Any])?["relative"] as? String else { return nil }
        return URL(string: url)?.path
    }

    var entries: [Entry] {
        stride(from: 0, to: raw.count, by: 2).map { i in
            let places = ((raw[i + 1] as? [String: Any])?["menuItemLocations"] as? [Any] ?? []).compactMap(Self.place)
            return Entry(index: i, id: Self.bundleID(raw[i]), on: Self.flag(raw[i + 1])!, places: places)
        }
    }
    func entry(_ id: String) -> Entry? { entries.entry(id) }
    func owner(of id: String, at app: String) -> Entry? { entries.owner(of: id, at: app) }
    mutating func set(_ e: Entry, on: Bool) {
        var value = raw[e.index + 1] as! [String: Any]; value["isAllowed"] = on; raw[e.index + 1] = value
    }
    /// 让这条记录也管着这个程序。格式照系统自己写的
    mutating func add(_ program: String, to e: Entry) {
        var value = raw[e.index + 1] as! [String: Any]
        value["menuItemLocations"] = (value["menuItemLocations"] as? [Any] ?? []) + [["bundle": ["_0": program]]]
        raw[e.index + 1] = value
    }
    mutating func remove(_ e: Entry) { raw.removeSubrange(e.index...(e.index + 1)) }
    func data() -> Data? { try? PropertyListSerialization.data(fromPropertyList: raw, format: format, options: 0) }
}

/// 拆好的名单。直接问 SwitchList，每次都要把整份重新拆一遍；要查很多次时，先取 entries 再查。
extension [SwitchList.Entry] {
    func entry(_ id: String) -> Element? { first { $0.id == id } }
    /// 真正管着某个正在运行的程序的那条记录。App 更新或搬家后，记录可能还指着旧位置，那样的不算。
    func owner(of id: String, at app: String) -> Element? {
        first { $0.id != nil && $0.places.contains { $0 == id || $0.hasPrefix(app + "/") } }
    }
    /// 账上的这个开关现在是哪一条。系统有时给同一个程序换个键重新登记；旧键没了，就找还管着同样程序的那条。
    func current(_ id: String, places: [String]) -> Element? {
        entry(id) ?? first { $0.id != nil && !Set($0.places).isDisjoint(with: places) }
    }
}

struct SwitchStore {
    static let real = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist")
    static let key = "trackedApplications"
    let file: URL

    enum Reading { case list(SwitchList), noAccess, unknownFormat }

    private var domain: CFString { file.deletingPathExtension().path as CFString }
    private func sync() -> Bool { CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) }

    func read() -> Reading {
        guard sync(), let value = CFPreferencesCopyValue(Self.key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { return .noAccess }
        guard let data = value as? Data, let list = SwitchList(data) else { return .unknownFormat }
        return .list(list)
    }
    func load() -> SwitchList? { if case .list(let l) = read() { l } else { nil } }

    /// 一次读写翻好几个 App，省得图标一个一个地闪。现读现改，其他记录一个字都不动。
    func flip(_ ids: [String], on: Bool) -> Bool {
        let set = Set(ids)
        return apply(open: on ? set : [], close: on ? [] : set) != nil
    }
    /// 一次写入同时完成打开和关掉两批开关，返回写入后读回的名单；失败返回 nil。
    func apply(open: Set<String>, close: Set<String>) -> SwitchList? {
        guard var list = load() else { return nil }
        for e in list.entries {
            guard let id = e.id else { continue }
            if open.contains(id), !e.on { list.set(e, on: true) }
            else if close.contains(id), e.on { list.set(e, on: false) }
        }
        guard save(list), let verify = load() else { return nil }
        let ok = verify.entries.allSatisfy { e in
            guard let id = e.id else { return true }
            if open.contains(id) { return e.on }
            if close.contains(id) { return !e.on }
            return true
        }
        return ok ? verify : nil
    }
    /// 删掉一条过期记录，等系统重新登记。
    func forget(_ id: String, backup: URL) -> Bool { edit(backup) { list in list.entry(id).map { list.remove($0) } != nil } == true && load()?.entry(id) == nil }
    /// 记录里漏了真正画图标的那个程序，补进去。几毫秒内就管用，不用重开它。places：看的时候里面登记的是谁。
    /// 名单又变过了（系统补好了、有两条同名的、别的记录管着它），就不动，返回 nil。opening：顺便打开开关
    func mend(_ id: String, with program: String, places: [String], opening: Bool, backup: URL) -> Bool? {
        edit(backup) { list in
            let all = list.entries, mine = all.filter { $0.id == id }
            guard mine.count == 1, mine[0].places == places, !all.contains(where: { $0.places.contains(program) }) else { return false }
            list.add(program, to: mine[0]); if opening { list.set(mine[0], on: true) }
            return true
        }.map { $0 && load()?.entry(id)?.places == places + [program] }
    }
    /// 改记录的内容，不只是拨开关。改之前整份备份。change 说不用改就是 nil
    private func edit(_ backup: URL, _ change: (inout SwitchList) -> Bool) -> Bool? {
        guard var list = load(), let old = list.data() else { return false }
        guard change(&list) else { return nil }
        do {
            try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
            try old.write(to: backup, options: .atomic)
        } catch { return false }
        return save(list)
    }
    private func save(_ list: SwitchList) -> Bool {
        guard let d = list.data() else { return false }
        CFPreferencesSetValue(Self.key as CFString, d as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return sync()
    }

    /// 磁盘上的值。改动几毫秒内就生效，但两三秒后才写进磁盘，所以只在销账前用它核对。
    func onDisk(_ id: String) -> Bool? {
        guard let bytes = try? Data(contentsOf: file),
              let top = try? PropertyListSerialization.propertyList(from: bytes, options: [], format: nil) as? [String: Any],
              let d = top[Self.key] as? Data else { return nil }
        return SwitchList(d)?.entry(id)?.on
    }
    func settled(_ id: String, on: Bool, within seconds: Double = 12) -> Bool {
        let end = awakeTime() + seconds
        repeat { if onDisk(id) == on { return true }; usleep(100_000) } while awakeTime() < end
        return false
    }
}
