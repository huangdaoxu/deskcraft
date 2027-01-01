// 先收图标，再合上本场翻开的系统箭头。两侧都恢复后才揭开幕布。
import AppKit

extension Backstage {
    /// 正在收、还没揭开的幕布，和怎么催它
    private static var closing: [Int: () -> Void] = [:]
    private static var closings = 0
    /// 正在拉新的幕布，旧的先别撤：撤的动作排在 held 里，等新的盖好再做
    static var holds = 0, held: [@MainActor () -> Void] = []
    static func release() { let drops = held; held = []; drops.forEach { $0() } }
    /// 菜单栏还在动，下一场要等前面几场都揭完，最多两秒。
    /// atOnce：用户要点菜单栏上别的图标，图标一淡完就揭。不能更早：系统放出一个图标至少让它待满 0.75 秒，那时揭开就全看见了
    static func settled(atOnce: Bool = false) async {
        if atOnce { for rush in Array(closing.values) { rush() }; release() }
        let end = awakeTime() + 2
        while !closing.isEmpty, awakeTime() < end { try? await Task.sleep(for: .milliseconds(30)) }
    }
    /// 等菜单栏变回拉上幕布前的样子，而且站稳了，最多一秒。
    /// 图标一收走，旁边的会被带着往左挪一点多，再弹回来，前后半秒。在半路上揭开，用户就看见菜单栏抖一下。
    /// 所以要一个像素都不差、保持 0.15 秒才算。别的图标正好也变了、对不上时，等它连着 0.3 秒不动：
    /// 等得太短，会把还没淡完的当成「别的图标变了」，一揭就看见它
    /// isRushed：用户等着点菜单栏上别的图标。也得看一眼再揭，慢的机器上图标会多淡一会儿，但最多再等 0.15 秒，也不等它站稳
    static func restored(_ shoot: @MainActor () async -> CGImage?, scale: CGFloat, _ front: Runs, spillEdge: Double? = nil, isRushed: @MainActor () -> Bool = { false }) async {
        var end = awakeTime() + 1, wasRushed = false
        var calm: Runs?, calmSince = awakeTime() // 跟站稳那一刻比，不跟上一张比：回弹的尾巴很慢，相邻两张几乎看不出差别
        while true {
            if spillEdge == nil, isRushed(), !wasRushed { wasRushed = true; end = min(end, awakeTime() + 0.15) }
            let asked = awakeTime()
            guard asked < end else { return }
            guard let bar = await shoot() else {
                if spillEdge == nil { return }
                try? await Task.sleep(for: .milliseconds(30))
                continue
            }
            let now = await inBackground { Runs(bar, scale: scale) }
            // iconsStart 可能把左侧残影划进 App 菜单，右边不动也不能揭。仍受外层两秒保底限制。
            if let edge = spillEdge, !now.leftRestored(before: front, edge: edge) {
                calm = nil
                try? await Task.sleep(for: .milliseconds(30))
                continue
            }
            if wasRushed, now.isStill(since: front) { return }
            if calm.map({ now.isStill(since: $0, within: 0.25) }) != true { (calm, calmSince) = (now, asked) }
            if awakeTime() - calmSince >= (now.isStill(since: front, within: 0.25) ? 0.15 : 0.3) { return }
            try? await Task.sleep(for: .milliseconds(wasRushed ? 10 : 30))
        }
    }

    /// 等菜单栏恢复原样再揭开幕布，不早于 soonest，也不会晚过两秒。只揭一次
    /// tidy：图标都淡完以后、揭开以前，还要收拾一下的。drop：撤掉幕布，正好在拉新的就等它盖好
    static func whenRestored(_ rig: StageRig, _ front: Runs, notBefore soonest: Double, tidy: (@MainActor () async -> Void)? = nil, drop: @escaping @MainActor () -> Void = {}, lift: @escaping (String) -> Void) {
        closings += 1
        let number = closings
        var isRushed = false
        func once(_ note: String) {
            guard closing.removeValue(forKey: number) != nil else { return }
            if holds > 0, !isRushed {
                held.append(drop)
                Task { try? await Task.sleep(for: .seconds(1.5)); drop() } // 新的迟迟盖不上（屏幕睡了，截图没有回音），也不能一直留着
            } else { drop() }
            lift(note)
        }
        closing[number] = { isRushed = true }
        // 屏幕睡了之类，截图可能一直没有回音。幕布不能留在那里，到点一定撤
        let latest = Task {
            try? await Task.sleep(for: .seconds(2))
            once("没等到恢复") // 日志
        }
        Task {
            // 先等它该淡完，再看恢复没有。刚拨完开关时，截图里它会先没了，几十毫秒后又冒出来慢慢淡，早看的不作数
            try? await Task.sleep(for: .seconds(max(0, soonest - awakeTime())))
            await tidy?()
            await restored(rig.bar, scale: rig.scale, front, spillEdge: tidy == nil ? nil : rig.notch ?? rig.leftCovering().map { $0.area.maxX / rig.scale }, isRushed: { isRushed })
            once(isRushed ? "用户点了菜单栏" : "菜单栏恢复了") // 日志
            latest.cancel()
        }
    }
}
