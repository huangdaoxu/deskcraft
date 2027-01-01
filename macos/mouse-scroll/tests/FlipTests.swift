// 反转的规则对不对。事件是自己造的，不发出去，不用任何权限。由 run.sh 编译运行
import CoreGraphics
import Foundation

@main struct FlipTests {
    nonisolated(unsafe) static var failed = 0
    static func check(_ name: String, _ ok: Bool, _ more: String = "") { print(ok ? "通过" : "失败", name, more); if !ok { failed += 1 } }

    /// 鼠标滚轮一格一格地滚；触控板按像素连着滚
    static func wheel(_ up: Int32, _ side: Int32 = 0) -> CGEvent { CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: up, wheel2: side, wheel3: 0)! }
    static func trackpad(_ up: Int32, _ side: Int32 = 0) -> CGEvent { CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: up, wheel2: side, wheel3: 0)! }
    /// 上下三个数、左右三个数。软件读哪个的都有，少翻一个，就有的软件反了、有的没反
    static func numbers(_ e: CGEvent) -> [Double] {
        [Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis1)), e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1), Double(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)),
         Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis2)), e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2), Double(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))]
    }
    static func run(_ name: String, _ e: CGEvent, vertical: Bool, horizontal: Bool, _ kind: LastScrollKind, flips: (up: Bool, side: Bool)) {
        let before = numbers(e), said = ScrollEngine.flip(e, vertical: vertical, horizontal: horizontal), after = numbers(e)
        let want = before.enumerated().map { $0.offset < 3 ? (flips.up ? -$0.element : $0.element) : (flips.side ? -$0.element : $0.element) }
        check(name, after == want && said == kind, "\(before) → \(after)")
    }

    static func main() {
        check("造出来的滚轮事件是一格一格的", wheel(3).getIntegerValueField(.scrollWheelEventIsContinuous) == 0 && numbers(wheel(3))[0] == 3)
        check("造出来的触控板事件是连着的", trackpad(30).getIntegerValueField(.scrollWheelEventIsContinuous) != 0)
        run("滚轮往上，反过来", wheel(3), vertical: true, horizontal: false, .mouseReversed, flips: (true, false))
        run("滚轮往下，反过来", wheel(-1), vertical: true, horizontal: false, .mouseReversed, flips: (true, false))
        run("只开上下，左右不动", wheel(2, 4), vertical: true, horizontal: false, .mouseReversed, flips: (true, false))
        run("只开左右，上下不动", wheel(2, 4), vertical: false, horizontal: true, .mouseReversed, flips: (false, true))
        run("两个都开，都反过来", wheel(2, -4), vertical: true, horizontal: true, .mouseReversed, flips: (true, true))
        run("两个都关，原样", wheel(3, 3), vertical: false, horizontal: false, .mousePassedThrough, flips: (false, false))
        run("这个方向没动，原样", wheel(0, 3), vertical: true, horizontal: false, .mousePassedThrough, flips: (false, false))
        run("触控板，开着也不动", trackpad(30, -12), vertical: true, horizontal: true, .trackpadPassedThrough, flips: (false, false))
        print(failed == 0 ? "全部通过" : "\(failed) 项失败"); exit(failed == 0 ? 0 : 1)
    }
}
