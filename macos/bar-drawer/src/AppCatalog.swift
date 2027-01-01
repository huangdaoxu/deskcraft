// 找 App：正在运行的进程各归名单里的哪个键，哪些记录过期了，排列页要列哪些。
import AppKit
import UniformTypeIdentifiers

struct RunningApp: Equatable {
    let id: String
    /// 外层 App 的标识。画图标的常常是它里面的小程序。
    var parent: String? = nil
    let path: String
    let pid: pid_t
    var name = ""
    var launched: Date? = nil
    /// 自己和外层 App 的标识。小程序不一定放在外层 App 里面，所以标识去掉最后一段也算。
    var family: [String] {
        let parts = id.split(separator: ".")
        return [id, parent, parts.count > 3 ? parts.dropLast().joined(separator: ".") : nil].compactMap { $0 }
    }

    @MainActor private static var cachedAll: [RunningApp]?
    @MainActor private static var cachedLookups: [String: (name: String, icon: NSImage)?] = [:]
    @MainActor private static var cachedParents: [String: String?] = [:]
    @MainActor private static var cacheObserver: NSKeyValueObservation?

    /// 进程列表变化时清缓存，平时切图标不重复扫系统进程和查图标
    @MainActor static func invalidate() { cachedAll = nil; cachedLookups.removeAll(); cachedParents.removeAll() }
    @MainActor private static func armCache() {
        guard cacheObserver == nil else { return }
        cacheObserver = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { invalidate() } }
        }
    }

    @MainActor static func all() -> [RunningApp] {
        armCache()
        if let cachedAll { return cachedAll }
        let list = NSWorkspace.shared.runningApplications.compactMap { a -> RunningApp? in
            guard let id = a.bundleIdentifier, let url = a.bundleURL else { return nil }
            let parts = url.pathComponents
            var parent: String?
            if let i = parts.firstIndex(where: { $0.hasSuffix(".app") }), i < parts.count - 1 {
                let outer = NSString.path(withComponents: Array(parts[...i]))
                if let hit = cachedParents[outer] { parent = hit }
                else { let found = Bundle(path: outer)?.bundleIdentifier; cachedParents[outer] = found; parent = found }
            }
            return RunningApp(id: id, parent: parent, path: url.path, pid: a.processIdentifier, name: a.localizedName ?? id, launched: a.launchDate)
        }
        cachedAll = list
        return list
    }
    /// 没有 Dock 图标的 App 启动时不发通知，只能观察这个列表。
    @MainActor static func watch(_ changed: @escaping @MainActor @Sendable () -> Void) -> AnyObject? {
        NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { invalidate(); changed() } }
        }
    }
    @MainActor static func lookup(_ id: String) -> (name: String, icon: NSImage)? {
        armCache()
        if let hit = cachedLookups[id] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { cachedLookups.updateValue(nil, forKey: id); return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        let result = (name.hasSuffix(".app") ? String(name.dropLast(4)) : name, NSWorkspace.shared.icon(forFile: url.path))
        cachedLookups[id] = result
        return result
    }
}

extension SwitchList.Entry {
    /// 是不是这个 App 更新或搬家后留下的旧记录：只按文件路径登记，那些路径上现在没有 App 在跑，文件也没了。
    /// 文件还在的，只是画图标的那个程序这会儿没开，开关好好的。
    /// 登记在别的标识名下时，程序名还要和它或它外层的 App 对得上，免得把没在运行的另一个 App 当成旧记录。
    func isLeftover(of app: RunningApp, among running: [RunningApp]) -> Bool {
        func apps(_ path: String) -> [Substring] { path.split(separator: "/").filter { $0.hasSuffix(".app") } }
        let names = apps(app.path)
        return !places.isEmpty && places.allSatisfy { place in
            place.hasPrefix("/") && !running.contains { place.hasPrefix($0.path + "/") } && !FileManager.default.fileExists(atPath: place) && (id == app.id || apps(place).last.map(names.contains) == true)
        }
    }
}

extension Arrangement {
    mutating func rename(_ old: String, to new: String) {
        let taken = (keep + fold + never).contains(new)
        for zone in Zone.allCases {
            guard let i = self[zone].firstIndex(of: old) else { continue }
            if taken { self[zone].remove(at: i) } else { self[zone][i] = new }
        }
    }
}

@MainActor struct AppCatalog {
    private(set) var apps: [BarApp] = []
    /// 每个键是哪些进程在画图标
    private(set) var processes: [String: [RunningApp]] = [:]
    private(set) var stale: Set<String> = []
    /// 记录在它自己名下，里面登记的却全是别的程序，拨了没用
    private(set) var misfiled: Set<String> = []

    init(_ list: [SwitchList.Entry], _ running: [RunningApp], arranged: [String], noEffect: Set<String>, broken: [String: [String]] = [:], remembered: [String: [RunningApp]],
         own: String, lookup: (String) -> (name: String, icon: NSImage)?) {
        func ordinary(_ id: String) -> Bool { id != own && !id.hasPrefix("com.apple.") }
        var claimed: Set<pid_t> = []
        for app in running where ordinary(app.id) {
            var key = list.owner(of: app.id, at: app.path)?.id
            if key == nil, let dead = app.family.compactMap({ list.entry($0) }).first(where: { $0.isLeftover(of: app, among: running) })?.id {
                key = dead; stale.insert(dead)
            }
            guard let key, ordinary(key) else { continue }
            processes[key, default: []].append(app); claimed.insert(app.pid)
        }
        // 记录就在它自己名下，里面登记的却是另一个没在运行的程序：App 换了画图标的程序，系统没跟着改（ChatGPT 就是）
        let taken = Set(processes.keys)
        for app in running where ordinary(app.id) && !claimed.contains(app.pid) && !taken.contains(app.id) {
            guard let mine = list.entry(app.id), !mine.places.isEmpty, mine.places.allSatisfy({ !$0.hasPrefix("/") }) else { continue }
            processes[app.id, default: []].append(app); claimed.insert(app.pid); misfiled.insert(app.id)
        }
        // 拨了开关还看得见的。记录一变就重新算
        for (id, places) in broken where list.entry(id)?.places == places { stale.insert(id) }
        // 修复到一半记录删掉了，还要接着列出来
        for (key, before) in remembered where processes[key] == nil {
            let ids = Set(before.map(\.id)), now = running.filter { ids.contains($0.id) }
            if !now.isEmpty, !now.contains(where: { claimed.contains($0.pid) }) { processes[key] = now; stale.insert(key) }
        }
        let quiet = arranged.filter { processes[$0] == nil && ordinary($0) && list.entry($0) != nil }
        apps = Set(quiet).union(processes.keys).map { key in
            let found = lookup(key), mine = processes[key] ?? []
            return BarApp(id: key, name: found?.name ?? mine.first?.name ?? key, icon: found?.icon ?? NSWorkspace.shared.icon(for: .applicationBundle),
                          pids: Set(mine.map(\.pid)), health: stale.contains(key) ? .stale : noEffect.contains(key) ? .noEffect : .ok)
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// 系统重新登记后键可能变了：手里还是旧键、现在归新键管的。
    static func renames(_ list: [SwitchList.Entry], _ running: [RunningApp], _ known: Set<String>) -> [String: String] {
        var found: [String: String] = [:]
        for app in running {
            guard let new = list.owner(of: app.id, at: app.path)?.id else { continue }
            // 旧键没有记录了，或者记录过期了，才算换了键
            for old in app.family where old != new && known.contains(old) && list.entry(old)?.isLeftover(of: app, among: running) != false { found[old] = new }
        }
        return found
    }
}
