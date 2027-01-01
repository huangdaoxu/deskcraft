// 引擎测试不带界面，这两个只记下被叫过。后台（Stage）的测试用真的，不编译这个文件
import AppKit

@MainActor enum Shelf {
    static var isOpen = false, justClosed = false, log: [String] = [], anchor: () -> NSRect? = { nil }
    static func open(_ engine: FoldEngine, all: Bool = false, byKey: Bool = false) { log.append("open" + (all ? " all" : "") + (byKey ? " keys" : "")) }
    static func close(force: Bool = false) { log.append("close" + (force ? " force" : "")) }
    static func hint(_ text: String, at x: CGFloat? = nil) { log.append("hint") }
}
@MainActor enum Windows {
    static var opened = 0
    static func showSettings(_ engine: FoldEngine) { opened += 1 }
    static var askedToPress = false, guided: [String] = [], allow: () -> Void = {}
    static func showPressGuide(_ name: String?, allowed: @escaping () -> Bool, then: @escaping () -> Void) { guided.append(name ?? ""); allow = then }
}
