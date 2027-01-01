// 地基测试：开关名单、账本、看门狗。只用临时的假名单，不碰真的系统开关。
// 运行：tests/run.sh
import Foundation
@testable import BarDrawer

private func argument(_ name: String) -> String? { CommandLine.arguments.firstIndex(of: name).flatMap { CommandLine.arguments.dropFirst($0 + 1).first } }
private func id(_ s: String) -> [String: Any] { ["bundle": ["_0": s]] }
private func binary(_ path: String) -> [String: Any] { ["adhocBinary": ["_0": ["relative": URL(fileURLWithPath: path).absoluteString]]] }
private func value(_ on: Bool, _ places: [[String: Any]], _ extra: [String: Any] = [:]) -> [String: Any] { ["isAllowed": on, "menuItemLocations": places].merging(extra) { $1 } }
private func pack(_ v: Any) -> Data { try! PropertyListSerialization.data(fromPropertyList: v, format: .binary, options: 0) }

@main struct CoreTests {
    nonisolated(unsafe) static var failed = 0
    static func check(_ name: String, _ ok: Bool) { print(ok ? "通过" : "失败", name); if !ok { failed += 1 } }

    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bardrawer-core-\(getpid())")
    static func fake(_ name: String, _ tracked: Any) -> (SwitchStore, URL) {
        let file = folder.appendingPathComponent("\(name).plist")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try! pack(["trackedApplications": tracked, "other": 123]).write(to: file)
        return (SwitchStore(file: file), folder.appendingPathComponent("home-\(name)"))
    }
    static func same(_ s: SwitchStore, _ list: [Any]) -> Bool { (s.load()?.raw as NSArray?)?.isEqual(list) == true }

    @MainActor static func main() {
        if let p = argument("--watch"), let pid = pid_t(p) { Watchdog.run(parent: pid, store: SwitchStore(file: URL(fileURLWithPath: argument("--file")!)), home: URL(fileURLWithPath: argument("--home")!)) }
        if let app = argument("--crash") { // 收起后马上被强杀
            let store = SwitchStore(file: URL(fileURLWithPath: argument("--file")!)), home = URL(fileURLWithPath: argument("--home")!)
            Watchdog.start(store: store, home: home); usleep(400_000)
            guard Ledger(home: home).open([app]), store.flip([app], on: false) else { exit(1) }
            kill(getpid(), SIGKILL)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = "com.example.chat", vpn = "com.example.vpn", off = "com.example.off"
        let list: [Any] = [id(chat), value(true, [id(chat)], ["hint": 7]), ["path": ["_0": "/opt/tool"]], value(true, []), id(off), value(false, [id(off)]), id(vpn), value(true, [id(vpn), id(vpn + ".helper")])]

        do {
            let (s, home) = fake("once", pack(list)), book = Ledger(home: home)
            check("收起两个，用户自己关掉的不动", book.open([chat, vpn]) && s.flip([chat, vpn], on: false) && s.load()!.entries.map(\.on) == [false, true, false, false])
            check("放回后和原来一模一样，账也销了", book.restore(s) && same(s, list) && book.ids.isEmpty && !FileManager.default.fileExists(atPath: book.url.path))
            check("没有账的时候什么都不做", book.restore(s) && same(s, list))
            check("账本里有已经卸载的 App，也能销账", book.open([chat, "com.example.gone"]) && s.flip([chat], on: false) && book.restore(s) && same(s, list))
        }
        for (name, bad) in [("条数是单数", pack(Array(list.dropLast()))), ("开关是数字", pack([id(chat), ["isAllowed": 1]] as [Any])), ("不是列表", pack(["a": 1])), ("乱码", Data([0, 1, 2]))] as [(String, Data)] {
            let (s, home) = fake("bad-\(bad.count)", bad), before = try! Data(contentsOf: s.file)
            let refused = !s.flip([chat], on: false) && !s.forget(chat, backup: home.appendingPathComponent("b.plist")); usleep(200_000)
            var unknown = false; if case .unknownFormat = s.read() { unknown = true }
            check("看不懂的格式不碰：\(name)", refused && unknown && (try! Data(contentsOf: s.file)) == before)
        }
        do {
            let old = "/Users/me/Library/Application Support/Old/Bar.app", new = "/Applications/Stats.app/Contents/Resources/Bar.app", bar = "com.example.stats.bar"
            let stale: [Any] = [id(chat), value(true, [id(chat)]), id(bar), value(true, [binary(old + "/Contents/MacOS/Bar")])]
            let (s, home) = fake("stale", pack(stale)), l = s.load()!, backup = home.appendingPathComponent("backup.plist")
            check("记录指着旧位置的不算数", l.owner(of: bar, at: new) == nil && l.owner(of: bar, at: old)?.id == bar)
            check("只删过期的那一条，删之前整份备份", s.forget(bar, backup: backup) && same(s, Array(stale.prefix(2))) && (try? Data(contentsOf: backup)).flatMap { SwitchList($0) }?.entries.count == 2)
            let (t, _) = fake("parent", pack([id("com.example.stats"), value(true, [binary(new + "/Contents/MacOS/Bar")])]))
            check("登记在外层 App 名下的也找得到", t.load()!.owner(of: bar, at: new)?.id == "com.example.stats")
        }
        do {
            let (s, home) = fake("crash", pack(list)), p = Process(); p.executableURL = Bundle.main.executableURL
            p.arguments = ["--crash", chat, "--file", s.file.path, "--home", home.path]; try! p.run(); p.waitUntilExit()
            let died = Date(); while s.load()?.entry(chat)?.on != true, Date().timeIntervalSince(died) < 5 { usleep(20_000) }
            let ms = Int(Date().timeIntervalSince(died) * 1000)
            check("被强杀后 1 秒内放回（\(ms) 毫秒）", p.terminationReason == .uncaughtSignal && ms < 1000 && same(s, list))
            while !Ledger(home: home).ids.isEmpty, Date().timeIntervalSince(died) < 15 { usleep(100_000) }
            check("看门狗确认写进磁盘后销账", Ledger(home: home).ids.isEmpty && s.onDisk(chat) == true)
        }
        do { // 上一个看门狗还在等写盘，新开的折栏已经接手，记了同样的账
            let (s, home) = fake("takeover", pack(list)), book = Ledger(home: home), done = DispatchSemaphore(value: 0)
            _ = book.open([chat]) && s.flip([chat], on: false) && s.settled(chat, on: false) // 关掉的写进了磁盘，放回就要再等两三秒
            DispatchQueue.global().async { book.restore(s); done.signal() }
            usleep(300_000); let took = s.load()?.entry(chat)?.on == true && book.open([chat]); done.wait()
            check("上一个看门狗不会销掉新记的账", took && book.ids == [chat])
        }
        print(failed == 0 ? "全部通过" : "\(failed) 项失败"); exit(failed == 0 ? 0 : 1)
    }
}
