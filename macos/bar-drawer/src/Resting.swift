// 收着的图标，不放出来，直接按开。
// 图标好好露过一次面，系统就一直记得它：开关关着，辅助功能里照样问得到，位置是上次露面的地方；按一下，面板照样弹，菜单栏一点不动。
// 2027-01-01 在刘海屏的 MacBook 上拿 iStat Menus 试了三次，0.12 到 0.18 秒就开；放出来再按要 0.2 到 1.4 秒，还得请别人让位。
// 问不到的有两种：还没露过面；上次放出来时放不下，被系统藏进了「«」。那就照老办法放出来再按。
import AppKit

extension Serving {
    /// 能直接按的图标，没有就是 nil。只给宽的用：它们一放出来就得请别人让位，还可能放不下。
    /// 窄的照旧。已经在台上的也照旧，那一格里的数字还能接着变
    func resting(_ stage: Backstage?) async -> [IconPresser.Icon]? {
        guard (stage?.book ?? .shared).width(of: id) ?? 0 > 60, stage?.isOut(id) != true else { return nil }
        let pids = Array(pids), found: [IconPresser.Icon]
        if let stage { found = await stage.rig.icons(pids) } else { found = await inBackground { IconPresser.icons(pids) } }
        guard !found.isEmpty, !isOver else { return nil }
        Trace.add("\(id) 收着直接按，菜单栏不动") // 日志
        return found.map { IconPresser.Icon(item: $0.item, frame: $0.frame, isResting: true) }
    }
}

extension Backstage {
    /// 正在换的别换了
    func interrupt() { turn += 1 }
    /// 手头的活停下，台上就这样别动：用户点的那个不用上台，等他看完再接着拍
    func hold() { work?.cancel(); interrupt() }
    /// 它已经在台上露着，位置也知道
    func isOut(_ id: String) -> Bool { onStage == id && look != nil || crowd.places[id] != nil }
    /// 别人都让开了，空地也明摆着不够。只为拍张照就别放了：一放，系统就把它藏进「«」，以后连直接按都按不到它。那一格先照旧样子画
    func isCramped(_ id: String) -> Bool {
        guard isEmpty, rig.notch != nil, let width = book.width(of: id), width + 16 > before.room(notch: rig.notch) else { return false }
        Trace.add("\(id) 要 \(Int(width)) 点，只空着 \(Int(before.room(notch: rig.notch)))，先不拍它") // 日志
        sawArrow = true // 不是没有图标，是放不下
        return true
    }
}
