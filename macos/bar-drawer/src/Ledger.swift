// 账本和看门狗：保证折栏关掉的开关，无论怎么退出都会放回来。
import Foundation

/// 改开关之前先记账，放回并确认写入之后才销账。账本还在，就说明有图标没放回来。
/// 账本里只记折栏自己关掉的开关；用户自己在系统设置里关掉的，绝不能记进来。
struct Ledger {
    let url: URL
    init(home: URL) { url = home.appendingPathComponent("ledger.json") }
    /// 关掉了哪些开关，以及它们当时各管着哪些程序。App 更新后系统可能换个键登记，靠后者还能找到它。
    var notes: [String: [String]] { (try? JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: url))) ?? [:] }
    var ids: [String] { notes.keys.sorted() }

    /// 把账改成这几个。places 说出新记的各管着哪些程序；本来就在账上的照旧。
    func open(_ ids: [String], places: (String) -> [String] = { _ in [] }) -> Bool {
        let old = notes
        return write(Dictionary(ids.map { ($0, old[$0] ?? places($0)) }) { first, _ in first })
    }
    /// 名单里要给它补上一个程序，账上先加。以后系统换了键重新登记，靠这个才找得回来
    func widen(_ id: String, with program: String) -> Bool {
        var all = notes
        guard let places = all[id], !places.contains(program) else { return true }
        all[id] = places + [program]
        return write(all)
    }
    private func write(_ new: [String: [String]]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(new).write(to: url, options: .atomic)
            let h = try FileHandle(forUpdating: url); try h.synchronize(); try h.close()
            return notes == new
        } catch { return false }
    }
    func close() { try? FileManager.default.removeItem(at: url) }

    /// 每次记账都会换一个新文件，靠它认出账本是不是已经换了主人。
    private var stamp: Int? { try? FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int }

    /// 把记着的图标都放回来，等确实写进磁盘再销账。没有账就什么都不做。会阻塞两三秒，只在启动和退出时用。
    @discardableResult func restore(_ store: SwitchStore) -> Bool {
        let mine = stamp, all = notes; if all.isEmpty { return true }
        let end = awakeTime() + 20 // 退出和注销等不了太久，放不回的留在账上，下次启动再放
        for _ in 0..<5 where awakeTime() < end {
            if let list = store.load()?.entries {
                let left = all.compactMap { list.current($0.key, places: $0.value)?.id } // 名单里已经没有的，不用放
                if store.flip(left, on: true), left.allSatisfy({ store.settled($0, on: true, within: min(12, end - awakeTime())) }) {
                    if stamp == mine { close() }
                    return true
                }
            }
            if stamp != mine { return true } // 新开的折栏已经接手，别再跟它抢
            usleep(300_000)
        }
        return false
    }
}

/// 主程序的子进程。平时睡着，不占 CPU；主程序一死（崩溃、被强退），它马上醒来把图标放回去，然后自己退出。
@MainActor enum Watchdog {
    private static var child: Process?

    static func start(store: SwitchStore, home: URL) {
        let p = Process(); p.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        p.arguments = ["--watch", "\(getpid())", "--home", home.path, "--file", store.file.path]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        // 看门狗自己被杀掉的话，一秒后补一个
        p.terminationHandler = { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { start(store: store, home: home) } } }
        do { try p.run(); child = p } catch { child = nil }
    }
    /// 命令行带 --watch 时走这里，不会返回。
    nonisolated static func run(parent: pid_t, store: SwitchStore, home: URL) -> Never {
        setsid(); signal(SIGHUP, SIG_IGN)
        let queue = kqueue()
        var watch = kevent(ident: UInt(parent), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD), fflags: NOTE_EXIT, data: 0, udata: nil)
        if kevent(queue, &watch, 1, nil, 0, nil) == 0, getppid() == parent { // 登记之后再确认一次主程序还在
            var event = kevent(); while kevent(queue, nil, 0, &event, 1, nil) < 0, errno == EINTR {}
        }
        exit(Ledger(home: home).restore(store) ? 0 : 1)
    }
}
