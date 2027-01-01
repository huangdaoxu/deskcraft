// 给图标拍样子：排列页要一个个单独拍；拍不到的，要不要记成「没有图标」。
import AppKit

extension Backstage {
    /// 一个个单独拍。返回拍过的；中途被打断，剩下的下次再拍。
    func portraits(_ ids: [String], _ progress: (Int) -> Void) async -> [String] {
        guard !Self.isLeaky(rig.displayID) else { return [] }
        var done: [String] = []
        for id in ids.sorted(by: { a, _ in engine.settings.arrangement.zone(of: a) != .keep }) {
            // 菜单栏正展开着：要拍的已经在上面了，全收起来才看得出多了谁
            if old != .folded {
                turn += 1
                guard await clear(turn) == true else { break }
            }
            let seen = await show(id)
            guard isMine else { break }
            if !seen { await missing(id) }
            done.append(id)
            progress(done.count)
        }
        return done
    }
    /// 放出来也没看到。没证实相机能拍到眼前菜单栏、或对方自己报得出图标，都不记成空白
    func missing(_ id: String) async {
        guard verified, !isSpilled, !sawArrow else { return }
        let sure = canRead(id)
        if sure, await icons(id)?.isEmpty != true { return }
        book.missing(id, sure: sure)
    }
}
