// 不点图标也能展开：快捷键 ⌃⌥M，鼠标停在菜单栏上。
import AppKit
import Carbon.HIToolbox
import Combine

@MainActor final class Triggers {
    /// 快捷键回调是 C 函数，带不了上下文，从这里找回来
    private static weak var current: Triggers?
    private let engine: FoldEngine
    private var watches: Set<AnyCancellable> = []
    private(set) var hotKey: EventHotKeyRef?
    private(set) var monitor: Any?
    /// 测试时换成假的鼠标位置
    var mouse = { NSEvent.mouseLocation }
    private var waiting: DispatchWorkItem?
    /// 鼠标得先离开过菜单栏才算数。否则刚点完收起，手一抖又展开了。
    private var armed = false

    init(engine: FoldEngine) {
        self.engine = engine
        Self.current = self
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { Triggers.current?.engine.primaryAction(byKey: true) }
            return noErr
        }, 1, &pressed, nil, nil)
        engine.$settings.map(\.hotKey).removeDuplicates()
            .sink { [weak self] on in self?.setHotKey(on) }.store(in: &watches)
        // 只有「开着悬停展开」并且「现在收着」时才监听，其他时候一点开销都没有
        engine.$settings.map(\.hover).combineLatest(engine.$isFolded).map { $0 && $1 }.removeDuplicates()
            .sink { [weak self] on in self?.setHover(on) }.store(in: &watches)
    }

    private func setHotKey(_ on: Bool) {
        if on, hotKey == nil {
            let id = EventHotKeyID(signature: 0x4252_4457, id: 1)
            let status = RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
            if status != noErr { NSLog("折栏：快捷键 ⌃⌥M 注册失败（%d）", status) }
        } else if !on, let key = hotKey {
            UnregisterEventHotKey(key)
            hotKey = nil
        }
    }

    private func setHover(_ on: Bool) {
        if on, monitor == nil {
            armed = !Self.onMenuBar(mouse())
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                MainActor.assumeIsolated { if let self { self.moved(to: self.mouse()) } }
            }
        } else if !on, let old = monitor {
            NSEvent.removeMonitor(old)
            monitor = nil
            stopWaiting()
        }
    }

    func moved(to point: NSPoint) {
        guard Self.onMenuBar(point) else { armed = true; return stopWaiting() }
        guard armed, waiting == nil else { return }
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.stayed() } }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func stayed() {
        waiting = nil
        // 正按着鼠标多半是在点或者拖别的东西
        guard engine.isFolded, NSEvent.pressedMouseButtons == 0, Self.onMenuBar(mouse()), engine.canToggle() else { return }
        armed = false
        if !engine.opensBelow { engine.unfold() } else if !Shelf.isOpen { Shelf.open(engine) }
    }

    private func stopWaiting() {
        waiting?.cancel()
        waiting = nil
    }

    static func onMenuBar(_ point: NSPoint) -> Bool {
        NSScreen.screens.contains { screen in
            // 菜单栏自动隐藏时高度是 0，留两点让鼠标顶到头也算
            let height = max(screen.frame.maxY - screen.visibleFrame.maxY, 2)
            let bar = NSRect(x: screen.frame.minX, y: screen.frame.maxY - height, width: screen.frame.width, height: height)
            return NSMouseInRect(point, bar, false) // 鼠标顶到屏幕最上沿时 y 等于 maxY，CGRect.contains 会漏掉
        }
    }
}
