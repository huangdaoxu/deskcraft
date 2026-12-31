// 照着 App 自己的系统菜单弹一个一样的。
import AppKit

@MainActor final class MenuPopup: NSObject, NSMenuDelegate {
    /// 选了哪项（没选是 nil），是不是按键关掉的，关掉时鼠标在哪
    struct End: Sendable { var entry: MenuEntry?, path: [MenuEntry.Step] = [], byKey = false, mouse = NSPoint.zero }
    /// 菜单项背后记着的
    private final class Origin: NSObject {
        let entry: MenuEntry, path: [MenuEntry.Step]
        init(_ entry: MenuEntry, _ path: [MenuEntry.Step]) { self.entry = entry; self.path = path }
    }
    /// 在后台先把下级读好。那个 App 正忙时会等很久，不能让界面跟着卡住
    private final class Fetch: @unchecked Sendable {
        private let done = DispatchSemaphore(value: 0)
        private var found: [MenuEntry]?
        init(_ source: AXItem) { DispatchQueue.global(qos: .userInitiated).async { self.found = MenuEntry.list(source); self.done.signal() } }
        /// 最多等 0.6 秒，没等到是 nil
        func result() -> [MenuEntry]? {
            guard done.wait(timeout: .now() + 0.6) == .success else { return nil }
            done.signal(); return found
        }
    }
    private let entries: [MenuEntry], pictures: [String: NSImage]
    private var chosen: Origin?, waiting: [ObjectIdentifier: Origin] = [:], fetches: [ObjectIdentifier: Fetch] = [:], end = End()
    private var menu: NSMenu?, isCancelled = false

    init(_ entries: [MenuEntry], pictures: [String: NSImage] = [:]) { self.entries = entries; self.pictures = pictures }

    /// point 是菜单的左上角（屏幕坐标）。等它关掉才返回。
    func pop(at point: NSPoint) async -> End {
        await withCheckedContinuation { done in
            // 菜单开着时会一直占住这里。从主队列里弹的话，别的事（比如 iStat 的实时画面）就都停了，所以交给 run loop
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated {
                let menu = self.build(); self.menu = menu; self.fetch()
                if !self.isCancelled { menu.popUp(positioning: nil, at: NSPoint(x: point.x, y: point.y - 5), in: nil) } // 菜单会从这一点再往上长 5 点
                self.menu = nil
                self.end.entry = self.chosen?.entry; self.end.path = self.chosen?.path ?? []
                done.resume(returning: self.end)
            } }
        }
    }
    /// 一关就记下是怎么关的。淡出还要两三百毫秒，等淡完鼠标可能已经移开了
    func menuDidClose(_ menu: NSMenu) {
        guard menu.supermenu == nil else { return }
        end.byKey = [.keyDown, .keyUp].contains(NSApp.currentEvent?.type); end.mouse = NSEvent.mouseLocation
    }
    /// 不等用户选了，关掉
    func cancel() { isCancelled = true; menu?.cancelTracking() }
    func build() -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false; menu.delegate = self
        fill(menu, entries, []); return menu
    }
    private func fill(_ menu: NSMenu, _ entries: [MenuEntry], _ path: [MenuEntry.Step]) {
        let steps = MenuEntry.Step.all(entries)
        for (i, e) in entries.enumerated() {
            if e.isSeparator { menu.addItem(.separator()); continue }
            let item = menu.addItem(withTitle: e.title, action: #selector(choose(_:)), keyEquivalent: e.key.lowercased()), origin = Origin(e, path + [steps[i]])
            item.target = self; item.isEnabled = e.isEnabled; item.representedObject = origin
            var keys: NSEvent.ModifierFlags = e.flags & 8 == 0 ? .command : []
            for (bit, flag) in [(1, NSEvent.ModifierFlags.shift), (2, .option), (4, .control)] where e.flags & bit != 0 { keys.insert(flag) }
            item.keyEquivalentModifierMask = keys; item.isAlternate = e.isAlternate
            item.state = e.mark.isEmpty ? .off : ["-", "–", "—"].contains(e.mark) ? .mixed : .on
            if path.isEmpty, let picture = pictures[e.title] { item.image = picture; item.preferredImageVisibility = .visible } // macOS 27 起默认不显示
            if e.hasSubmenu {
                let sub = NSMenu(); sub.autoenablesItems = false; item.submenu = sub; item.action = nil
                if let children = e.children { fill(sub, children, origin.path) } else { sub.delegate = self; waiting[ObjectIdentifier(sub)] = origin }
            }
        }
    }
    private func fetch() { for (id, origin) in waiting where fetches[id] == nil { fetches[id] = origin.entry.submenu.map(Fetch.init) } }
    /// 展开时填上下级
    func menuNeedsUpdate(_ menu: NSMenu) {
        let id = ObjectIdentifier(menu)
        guard let origin = waiting[id], let fetch = fetches[id], menu.items.isEmpty else { return }
        if let found = fetch.result() { fill(menu, found, origin.path); self.fetch() } else { menu.addItem(withTitle: String(localized: "这个 App 没有回应"), action: nil, keyEquivalent: "").isEnabled = false }
    }
    @objc private func choose(_ item: NSMenuItem) { chosen = item.representedObject as? Origin }
}
