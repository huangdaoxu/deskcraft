// 最近发生了什么。只记在内存里，`BarDrawer status` 会一起打印，排查问题用。
import Foundation

@MainActor enum Trace {
    private(set) static var lines: [String] = []
    static func add(_ text: String) {
        if lines.count >= 150 { lines.removeFirst(50) }
        lines.append(Date().formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits).\(secondFraction: .fractional(3))", timeZone: .current, calendar: .current)) + " " + text)
    }
    static func ms(_ since: Double) -> String { "\(Int((awakeTime() - since) * 1000)) 毫秒" } // 日志
}
