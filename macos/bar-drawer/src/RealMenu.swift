// App 自己的系统菜单：读里面有什么，在遮挡后面打开一下拍小图标，替用户按其中一项。
// macOS 不让挪别人的系统菜单，要让它出现在下方那一条下面，只能照着弹一个一样的（MenuPopup.swift），真的那个用户看不见。
import AppKit
import ApplicationServices

/// 菜单里的一项。
struct MenuEntry: Sendable, Equatable {
    var title = "", isEnabled = true
    /// 前面的记号，比如 ✓
    var mark = ""
    /// 快捷键的字母，和系统的那套标志：1 是 ⇧，2 是 ⌥，4 是 ⌃，8 是不带 ⌘
    var key = "", flags = 0
    /// 按住 ⌥ 这类键才换出来的
    var isAlternate = false
    /// 在屏幕上的位置，菜单开着时才有
    var frame = CGRect.zero
    var item: AXItem?, submenu: AXItem?
    /// 已经读好的下级。没有就等展开时再读，内容最新
    var children: [MenuEntry]?
    var hasSubmenu: Bool { submenu != nil || children != nil }
    var isSeparator: Bool { title.isEmpty && !hasSubmenu }

    /// 从最外层走到某一项的一步。有的 App 每次打开都重做菜单，位置靠不住，所以记名字。
    struct Step: Sendable, Equatable {
        /// 同名的有 count 个，它是第 nth 个
        private let title: String, nth: Int, count: Int
        /// 去掉数字的名字，全名找不到时用：有的项里写着实时的数字，一会儿一变。不止一项这样叫就是 nil，分不清
        private let plain: String?
        /// 这一层的每一项
        static func all(_ level: [MenuEntry]) -> [Step] {
            let plains = level.map(plain), same = Dictionary(grouping: level.indices) { level[$0].title }, alike = Dictionary(grouping: level.indices) { plains[$0] }
            return level.indices.map { i in
                let twins = same[level[i].title] ?? [i]
                return Step(title: level[i].title, nth: twins.firstIndex(of: i) ?? 0, count: twins.count, plain: plains[i].isEmpty || alike[plains[i]]?.count != 1 ? nil : plains[i])
            }
        }
        /// 同名的个数变了，分不清是哪一个，就当没找到
        func pick(_ level: [MenuEntry]) -> MenuEntry? {
            let same = level.filter { $0.title == title }
            if same.count == count { return same[nth] }
            let alike = plain.map { plain in level.filter { Self.plain($0) == plain } } ?? []
            return alike.count == 1 ? alike[0] : nil
        }
        private static func plain(_ e: MenuEntry) -> String { e.title.filter { !$0.isNumber } }
    }
    static func find(_ path: [Step], in top: [MenuEntry]) -> MenuEntry? {
        var level = top, found: MenuEntry?
        for step in path {
            guard let next = step.pick(level) else { return nil }
            found = next; level = next.children ?? next.submenu.flatMap { list($0) } ?? []
        }
        return found
    }

    /// 读一层菜单。里面有照不出来的东西（滑块、按钮、自己画的行）就返回 nil。deep：连下级一起读完。
    static func list(_ menu: AXItem, deep: Int = 0) -> [MenuEntry]? {
        AXUIElementSetMessagingTimeout(menu.element, 0.5)
        guard let items = value(menu.element, kAXChildrenAttribute) as? [AXUIElement], !items.isEmpty else { return nil }
        let names = [kAXTitleAttribute, kAXEnabledAttribute, kAXMenuItemMarkCharAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute, kAXMenuItemPrimaryUIElementAttribute, "AXFrame", kAXChildrenAttribute]
        var found: [MenuEntry] = []
        for item in items {
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(item, names as CFArray, AXCopyMultipleAttributeOptions(), &raw) == .success, let v = raw as? [Any], v.count == names.count else { return nil }
            var e = MenuEntry(title: v[0] as? String ?? "", isEnabled: v[1] as? Bool ?? false, mark: v[2] as? String ?? "", key: v[3] as? String ?? "", flags: v[4] as? Int ?? 0, item: AXItem(element: item))
            if e.key.isEmpty, let code = v[5] as? Int, let key = keys[code] { e.key = key }
            // 快捷键和上一项一样的，系统都说「上一项才是主的」；修饰键不同的才真是换出来的
            if CFGetTypeID(v[6] as CFTypeRef) == AXUIElementGetTypeID(), let main = found.last(where: { !$0.isAlternate }) { e.isAlternate = main.key == e.key && main.flags != e.flags }
            if CFGetTypeID(v[7] as CFTypeRef) == AXValueGetTypeID() { AXValueGetValue(v[7] as! AXValue, .cgRect, &e.frame) }
            let kids = v[8] as? [AXUIElement] ?? []
            // 只认得子菜单。别的下级是自己画的东西；点得了却没有字的，也是自己画的
            guard kids.allSatisfy({ value($0, kAXRoleAttribute) as? String == kAXMenuRole }) else { return nil }
            e.submenu = kids.first.map { AXItem(element: $0) }
            if e.isSeparator, e.isEnabled { return nil }
            if deep > 0, let submenu = e.submenu { e.children = list(submenu, deep: deep - 1) ?? [] }
            found.append(e)
        }
        return found
    }
    /// 不是字母的快捷键：回车、删除、方向键、F1 到 F12
    private static let keys: [Int: String] = {
        var keys = [36: "\r", 48: "\t", 49: " ", 51: "\u{8}", 53: "\u{1b}", 117: "\u{7f}"]
        for (code, key) in [(123, NSLeftArrowFunctionKey), (124, NSRightArrowFunctionKey), (125, NSDownArrowFunctionKey), (126, NSUpArrowFunctionKey)] { keys[code] = String(UnicodeScalar(UInt32(key))!) }
        for (n, code) in [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].enumerated() { keys[code] = String(UnicodeScalar(UInt32(NSF1FunctionKey + n))!) }
        return keys
    }()
    static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success ? result : nil
    }
}

/// 问别的 App 的事都放到后台线程，它弹着菜单时不回话。
func inBackground<T: Sendable>(_ job: @escaping @Sendable () -> T) async -> T { await Task.detached(priority: .userInitiated) { job() }.value }

/// 点这个图标会弹出来的系统菜单。没标 @MainActor 的都在后台线程调用。
struct RealMenu: Sendable {
    let icon: IconPresser.Icon, right: Bool, pids: Set<pid_t>
    /// 点了才临时弹的，关掉以后就读不到了：要一次读完，按的时候再打开一次
    var isBrief = false
    /// 打开着的样子
    struct Open: Sendable { let window: BarWindow, menu: AXItem, entries: [MenuEntry] }

    /// 挂在图标上的菜单，不打开也能读、能按。App 点了才临时弹的没有。
    var attached: AXItem? {
        (MenuEntry.value(icon.item.element, kAXChildrenAttribute) as? [AXUIElement])?.first { MenuEntry.value($0, kAXRoleAttribute) as? String == kAXMenuRole }.map { AXItem(element: $0) }
    }
    static func isMenu(_ w: BarWindow) -> Bool { w.layer >= NSWindow.Level.popUpMenu.rawValue && w.isVisible }
    private func windows() -> [BarWindow] { BarWindow.onScreen().filter { pids.contains($0.pid) && Self.isMenu($0) } }

    func open(through: @escaping @Sendable (Bool) -> Void) -> Open? {
        let before = Set(windows().map(\.id)), end = awakeTime() + 1
        Thread { IconPresser.click(icon, right: right && isBrief, through: through) }.start() // 挂着的菜单左右键都一样
        while awakeTime() < end {
            usleep(8000)
            if let window = windows().first(where: { !before.contains($0.id) }) { return read(window) }
        }
        return nil
    }
    /// 已经弹出来了：读内容和每一行的位置
    func read(_ window: BarWindow) -> Open? {
        guard let menu = attached ?? menu(at: CGPoint(x: window.frame.midX, y: window.frame.midY), window.pid), let entries = MenuEntry.list(menu, deep: isBrief ? 3 : 0) else { return nil }
        return Open(window: window, menu: menu, entries: entries)
    }
    /// 屏幕上这一点是谁的菜单
    private func menu(at point: CGPoint, _ pid: pid_t) -> AXItem? {
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.5)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, var at = hit else { return nil }
        for _ in 0..<5 {
            if MenuEntry.value(at, kAXRoleAttribute) as? String == kAXMenuRole { return AXItem(element: at) }
            guard let up = MenuEntry.value(at, kAXParentAttribute), CFGetTypeID(up) == AXUIElementGetTypeID() else { return nil }
            at = up as! AXUIElement
        }
        return nil
    }
    private func isGone(_ open: Open, _ seconds: Double) -> Bool {
        let end = awakeTime() + seconds
        while awakeTime() < end { if !windows().contains(where: { $0.id == open.window.id }) { return true }; usleep(8000) }
        return false
    }
    /// 关掉，返回关没关上
    func close(_ open: Open) -> Bool {
        // 刚弹出来的那一下可能还不理人，隔一会儿再说一次；还不行就按 Esc
        for n in 0..<6 {
            if n < 4 { AXUIElementPerformAction(open.menu.element, kAXCancelAction as CFString) } else { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(open.window.pid) } }
            if isGone(open, 0.08) { return true }
        }
        return false
    }
    /// 按这一项，返回那边收没收到。正忙着没回话的，也当收到了：宁可没反应，不能执行两次。
    @discardableResult private func press(_ item: AXItem) -> Bool {
        AXUIElementSetMessagingTimeout(item.element, 2)
        return [.success, .cannotComplete].contains(AXUIElementPerformAction(item.element, kAXPressAction as CFString))
    }

    /// 在遮挡后面把它打开，拍下小图标，再关掉。返回最新的内容；打不开、关不上是 nil。
    @MainActor func look(_ stage: Backstage, _ id: String) async -> [MenuEntry]? {
        let through = Backstage.through(stage)
        guard let open = await inBackground({ open(through: through) }) else { return nil }
        return await look(stage, id, open)
    }
    @MainActor func look(_ stage: Backstage, _ id: String, _ open: Open) async -> [MenuEntry]? {
        // 刚露面时还没画完
        try? await Task.sleep(for: .milliseconds(40))
        let photo = await stage.photo(of: open.window), entries = open.entries
        let (isClosed, cuts) = await inBackground { (close(open), photo?.cutAll(entries) ?? [:]) }
        MenuBook.keep(id, entries, cuts)
        return isClosed ? entries : nil
    }
    /// 替用户按。临时弹的那种要在遮挡后面再打开一次。
    /// 每次都重新找，不能按当初读到的那个：菜单一重做，它指的就是现在排在那个位置上的另一项。找不到就不按，返回 false。
    @MainActor func press(_ path: [MenuEntry.Step], _ stage: Backstage?, _ area: CGRect) async -> Bool {
        if !isBrief {
            let item = await inBackground { () -> AXItem? in
                for _ in 0..<4 { if let now = attached.flatMap({ MenuEntry.list($0) }) { return MenuEntry.find(path, in: now)?.item } } // 正忙时读不到，多问几次
                return nil
            }
            guard let item else { return false }
            // App 干活慢，或者弹出一个要回答的窗口时，这里会等很久，不用陪着
            Task.detached(priority: .userInitiated) { press(item) }
            try? await Task.sleep(for: .milliseconds(250)); return true
        }
        let cover = await stage?.cover(area); defer { cover?.drop() }
        let through = Backstage.through(stage)
        guard let open = await inBackground({ open(through: through) }) else { return false }
        return await inBackground {
            let item = MenuEntry.find(path, in: open.entries)?.item
            // 刚弹出来的那一下不理人，等一等再按。明确说没收到才按第二次；菜单关得慢不算，不然会执行两次
            if let item { for _ in 0..<2 { usleep(120_000); if press(item) { break } } }
            if item == nil || !isGone(open, 0.7) { _ = close(open) }
            return item != nil
        }
    }
}

/// 每个 App 的菜单里见过哪些字，前面是什么小图标。只记在内存里：有的菜单里是剪贴板内容这类私密的字。
@MainActor enum MenuBook {
    private static var seen: [String: [String: NSImage]] = [:], titles: [String: Set<String>] = [:]
    /// 看过，一个小图标都没有的。十分钟内不再看
    private static var plain: [String: Double] = [:]

    static func isNew(_ id: String, _ entries: [MenuEntry]) -> Bool {
        if let at = plain[id], awakeTime() - at < 600 { return false }
        return entries.contains { !$0.isSeparator && titles[id]?.contains($0.title) != true }
    }
    static func keep(_ id: String, _ entries: [MenuEntry], _ cuts: [String: MenuPhoto.Cut]) {
        let found = cuts.mapValues { c -> NSImage in
            let image = NSImage(cgImage: c.image, size: c.size)
            image.isTemplate = c.isTemplate
            return image
        }
        seen[id] = found; titles[id] = Set(entries.map(\.title)); plain[id] = found.isEmpty ? awakeTime() : nil
    }
    static func pictures(_ id: String) -> [String: NSImage] { seen[id] ?? [:] }
}
