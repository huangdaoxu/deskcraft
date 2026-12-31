// 后台成批拍照：菜单栏放得下时，把要看的图标一次全放出来，站稳后用一张截图把每个剪好存盘；
// 一批放不下就分批拍，每批把最宽的捎上让它一直不下台，最后只留它继续实时刷新。
import AppKit

extension Backstage {
    /// 成批在台上时记着哪几个出来了、各自在哪、长什么样
    struct CrowdState {
        var ids: Set<String> = []
        var places: [String: ClosedRange<Double>] = [:]
        var looks: [String: Runs.Run] = [:]
        var icons: [String: [IconPresser.Icon]] = [:]
    }

    /// 菜单栏现在应该处在哪种模式，用来和 engine.mode 对账
    var expectedMode: FoldEngine.Mode {
        if !crowd.ids.isEmpty { return .some(crowd.ids, solo: isSolo) }
        if isSolo { return .solo(onStage) }
        return onStage.map { .one($0) } ?? old
    }

    /// 这一批还没被打断，台上还是预期的这几个
    func stillCrowd(_ batch: Set<String>, _ mine: Int) -> Bool {
        mine == turn && isMine && crowd.ids == batch && !Task.isCancelled
    }

    /// 放得下就一批接一批拍完，每批都把最宽的捎上（一直不下台）；拍不下或对不上才留给老路。
    func runCrowd(_ ids: [String]) async {
        guard isMine, !Task.isCancelled else { return }
        func width(_ id: String) -> Double { book.width(of: id) ?? 0 }
        let star = ids.max { width($0) < width($1) }.flatMap { width($0) > 60 ? $0 : nil }

        while isMine, !Task.isCancelled {
            let sorted = ids.sorted { width($0) > width($1) }
            let need = sorted.filter { book.isOld($0) }
            guard !need.isEmpty else { return }
            // 每批都把最宽的捎上，拍完继续留在台上刷新，不用先收再放
            var targets = need
            if let star, !targets.contains(star) { targets.insert(star, at: 0) }
            let eligible = targets.filter {
                canRead($0) && width($0) > 0 && engine.settings.arrangement.zone(of: $0) != .keep
            }
            guard eligible.count >= 2 else { return }
            if await isAway() { return }
            guard isMine, !Task.isCancelled else { return }

            turn += 1
            let mine = turn
            let needsClear = !isEmpty && (isSolo || (rig.notch != nil && (
                eligible.contains { Self.needsRoom.contains("\(rig.displayID)/\($0)") }
                || packCrowd(eligible, room: front.room(notch: rig.notch)).count < eligible.count
            )))
            if needsClear {
                // 刘海屏空地不够时先请常驻和折栏让位，再按让位后的空地分批
                guard await clear(mine) else {
                    if await isAway() { return }
                    if mine == turn, isMine, !Task.isCancelled { giveUp() }
                    return
                }
            }
            let room = (isEmpty ? before : front).room(notch: rig.notch)
            let batch = packCrowd(eligible, room: room)
            let batchSet = Set(batch)
            guard batch.count >= 2,
                  batch.contains(where: { book.isOld($0) }),
                  !badCrowds.contains(batchSet) else { return }

            // 换批时先收掉上一批里的别人；如果最宽的已经在台上且这一批还要它，只收别人不让它下台
            let hasOther = (!crowd.ids.isEmpty && !crowd.ids.isSubset(of: batchSet))
                || (onStage.map { !batchSet.contains($0) } ?? false)
            if hasOther {
                let keep = star.flatMap { (crowd.ids.contains($0) || onStage == $0) && batchSet.contains($0) ? $0 : nil }
                let cleared = if let keep { await vacateOthers(keeping: keep, mine: mine) } else { await vacate(mine) }
                guard cleared else { return }
            }

            if crowd.ids != batchSet || onStage != nil {
                clearSlot()
                crowd.ids = batchSet
                shownAt = awakeTime()
                cleanAt = max(cleanAt, shownAt + 0.30 * rig.pace)
                engine.reveal(batchSet, solo: isSolo)
            }
            let progressed = await appearCrowd(batch, mine: mine)
            if !progressed {
                if stillCrowd(batchSet, mine) { badCrowds.insert(batchSet) }
                return
            }
        }
    }

    /// 换批时收掉上一批里的别人，但把最宽的留在台上；等别人待满 0.75 秒并淡完，再放下一批。
    private func vacateOthers(keeping keep: String, mine: Int) async -> Bool {
        let oldFade = fade
        let keepPlace = crowd.places[keep] ?? (onStage == keep ? place : nil)
        let keepLook = crowd.looks[keep] ?? (onStage == keep ? look : nil)
        clearSlot()
        onStage = keep
        place = keepPlace
        look = keepLook
        cleanAt = max(cleanAt, awakeTime() + oldFade)
        if isSolo { engine.solo(keep) } else { engine.reveal(keep) }
        return await waitOthersGone(keeping: keep, mine: mine, atLeast: oldFade - 0.07 * rig.pace)
    }

    /// 等同批别人从画面上彻底退净，只剩 before 和留在台上的那一个
    private func waitOthersGone(keeping keep: String, mine: Int, atLeast: Double) async -> Bool {
        let start = awakeTime()
        let end = start + max(atLeast, 0) + 0.8 * rig.pace
        let (scale, base) = (rig.scale, before)
        let keepPids = (engine.processes[keep] ?? []).map(\.pid)
        var matched = 0
        var sameCount = 0
        var last: Runs?
        while awakeTime() < end {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 30 * rig.pace))))
            guard stillOn(keep, mine) else { return false }
            let keepIcons = await rig.icons(keepPids)
            guard stillOn(keep, mine), let bar = await rig.bar(), stillOn(keep, mine) else {
                if stillOn(keep, mine) { continue }
                return false
            }
            let keepSpans = rig.spans(of: keepIcons)
            let prev = last
            let state = await inBackground { () -> (now: Runs, clean: Bool, still: Bool) in
                let now = Runs(bar, scale: scale)
                let still = prev.map { now.isStill(since: $0) } ?? false
                let clean = (now.iconsStart..<(now.list.count - now.clockCount)).allSatisfy { idx in
                    let r = now.list[idx]
                    let mid = (r.start + r.end) / 2
                    return keepSpans.contains { $0.contains(mid) } || base.list.contains {
                        abs($0.start - r.start) < 2.5 && abs($0.end - r.end) < 2.5 && r.looksLike($0)
                    }
                }
                return (now, clean, still)
            }
            guard stillOn(keep, mine) else { return false }
            let elapsed = awakeTime() - start
            if state.clean && state.still {
                matched += 1
                if matched >= 2, elapsed >= atLeast { return true }
            } else {
                matched = 0
                sameCount = state.still ? sameCount + 1 : 0
                if sameCount >= 4, elapsed >= max(atLeast, 0.30 * rig.pace) { return true }
            }
            last = state.now
        }
        return stillOn(keep, mine)
    }

    /// 按宽度之和加每个 16 点尽量多装，装不下的留给下一批或老路
    private func packCrowd(_ candidates: [String], room: Double) -> [String] {
        func greedy(_ list: [String]) -> [String] {
            var out: [String] = []
            var used = 0.0
            for id in list {
                guard let w = book.width(of: id), w > 0, used + w + 16 <= room else { continue }
                out.append(id)
                used += w + 16
            }
            return out
        }
        let wideFirst = greedy(candidates)
        if wideFirst.count >= 2 { return wideFirst }
        // 最宽的单独就快占满空地、带不动别人时，改试把窄的一起拍了
        return greedy(candidates.sorted { (book.width(of: $0) ?? 0) < (book.width(of: $1) ?? 0) })
    }

    /// 并行问这批每个 App 报的位置；单个卡住超过 timeout 就不等它，不拖慢别人。
    private func queryCrowdIcons(_ batch: [String], timeout: Double) async -> (reported: [String: [IconPresser.Icon]], timedOut: Set<String>) {
        let ask = rig.icons
        let pairs = batch.map { ($0, (engine.processes[$0] ?? []).map(\.pid)) }
        var reported: [String: [IconPresser.Icon]] = [:]
        var timedOut: Set<String> = []
        await withTaskGroup(of: (String, [IconPresser.Icon]?).self) { group in
            for (id, pids) in pairs {
                group.addTask { (id, await Self.askWithTimeout(timeout) { await ask(pids) }) }
            }
            for await (id, list) in group {
                if let list { reported[id] = list } else { timedOut.insert(id) }
            }
        }
        return (reported, timedOut)
    }

    /// 等这一批图标全部对上且连着两张都站稳，用同一张截图剪下来存盘。
    /// 只要有一个报了位置的对不上，整批都不收，返回 false 留给老路。
    private func appearCrowd(_ batch: [String], mine: Int) async -> Bool {
        let batchSet = Set(batch)
        let start = awakeTime()
        var end = start + 1.0 * rig.pace
        let (scale, base) = (rig.scale, before)
        let axTimeout = max(0.05, 0.25 * rig.pace)
        var lastBar: Runs?
        var lastReported: [String: [IconPresser.Icon]] = [:]
        var lastLooks: [String: Runs.Run] = [:]
        while awakeTime() < end {
            try? await Task.sleep(for: .milliseconds(Int(max(5, 20 * rig.pace))))
            guard stillCrowd(batchSet, mine) else { return false }
            let (reported, timedOut) = await queryCrowdIcons(batch, timeout: axTimeout)
            guard stillCrowd(batchSet, mine) else { return false }
            let bar = await rig.bar()
            guard stillCrowd(batchSet, mine) else { return false }
            guard let bar else {
                if await isAway() { foldCrowdIfAway(batchSet, mine); return false }
                continue
            }
            let frameMap = reported.mapValues { rig.spans(of: $0) }
            let (prevBar, prevLooks, knownFaces) = (lastBar, lastLooks, book.faces)
            let check = await inBackground {
                Self.matchCrowd(bar, scale: scale, before: base, frames: frameMap, faces: knownFaces, lastBar: prevBar, lastLooks: prevLooks)
            }
            guard stillCrowd(batchSet, mine) else { return false }
            if check.now.icons.isEmpty, await isAway() { foldCrowdIfAway(batchSet, mine); return false }
            if !check.changedFromBefore {
                lastBar = check.now
                lastReported = reported
                lastLooks = [:]
                continue
            }
            if !verified {
                verified = true
                end = max(end, awakeTime() + 0.7 * rig.pace)
            }
            let others = (await rig.systemIcons()).map { $0.offsetBy(dx: -rig.corner.x, dy: -rig.corner.y) }
            guard stillCrowd(batchSet, mine) else { return false }
            let clearItems = check.items.filter { !Self.isCovered($0.value.place, by: others) }
            if !isProven, !clearItems.isEmpty {
                if await leaks(clearItems.values.map(\.place)) { return false }
                guard stillCrowd(batchSet, mine) else { return false }
                isProven = true
            }
            // 凡是报了位置的，必须每一个都配上且互不重叠、没超时、没撞脸，才算数
            let reporting = batch.filter { !(reported[$0] ?? []).isEmpty }
            let allMatched = !reporting.isEmpty && timedOut.isEmpty
                && clearItems.count == reporting.count
                && reporting.allSatisfy { clearItems[$0] != nil }
            if isProven, allMatched {
                crowd.places = clearItems.mapValues(\.place)
                crowd.looks = clearItems.mapValues(\.run)
                crowd.icons = Dictionary(uniqueKeysWithValues: clearItems.keys.compactMap { id in
                    reported[id].map { (id, $0) }
                })
            }
            let allSteady = allMatched && clearItems.values.allSatisfy(\.steady)
            let sameFrames = reported == lastReported
            lastBar = check.now
            lastReported = reported
            // 只有上一张也全部对上，这一张才能算「连着两张都站稳」
            lastLooks = allMatched ? clearItems.mapValues(\.run) : [:]
            guard awakeTime() >= cleanAt, check.barStill, sameFrames, allSteady else { continue }
            let places = clearItems.mapValues(\.place)
            let crops: [String: CGImage] = await inBackground {
                places.compactMapValues { Self.crop(bar, $0, scale: scale) }
            }
            guard stillCrowd(batchSet, mine) else { return false }
            var savedOld = 0
            for id in batch {
                guard let pic = crops[id] else { continue }
                let wasOld = book.isOld(id)
                book.set(id, pic, scale: scale, save: wasOld)
                if wasOld { savedOld += 1 }
            }
            Trace.add("一批拍好了 \(crops.count)/\(batch.count) 个，\(Trace.ms(start))")
            return savedOld > 0
        }
        guard stillCrowd(batchSet, mine) else { return false }
        if await isAway() { foldCrowdIfAway(batchSet, mine); return false }
        if !verified { giveUp(); return false }
        // 超时没全部对上：整批都不收，清空位置缓存留给老路单独拍
        crowd.places = [:]
        crowd.looks = [:]
        crowd.icons = [:]
        return false
    }

    private func foldCrowdIfAway(_ batch: Set<String>, _ mine: Int) {
        guard stillCrowd(batch, mine) else { return }
        clearSlot()
        if isSolo { engine.solo(nil) } else { engine.back(to: old) }
    }

    /// 把最宽的留在台上继续实时刷新；如果它已经在刚才那批里，直接收掉别人、它不下台。
    func keepStar(_ star: String?) async {
        guard let star else { return }
        if crowd.ids.contains(star), let starPlace = crowd.places[star], let starLook = crowd.looks[star] {
            let othersFading = crowd.ids.count > 1
            let oldFade = fade
            clearSlot()
            onStage = star
            place = starPlace
            look = starLook
            if othersFading { cleanAt = max(cleanAt, awakeTime() + oldFade) }
            if isSolo { engine.solo(star) } else { engine.reveal(star) }
            return
        }
        if onStage != star, await !showWhenBack(star) {
            if !isClosed, !Task.isCancelled, isMine {
                clearSlot()
                isSolo = false
                isEmpty = false
                engine.back(to: old)
                rig.stepAside(false)
            }
        }
    }

    /// 用户中途点了某个已经在台上的图标：位置已经认准了就直接返回，不用再换开关。
    func serveFromCrowd(_ id: String) async -> [IconPresser.Icon]? {
        guard crowd.ids.contains(id), let ready = crowd.icons[id], !ready.isEmpty,
              let knownPlace = crowd.places[id], let knownLook = crowd.looks[id] else { return nil }
        turn += 1
        let mine = turn
        if !isProven, await leaks([knownPlace]) { return nil }
        guard mine == turn, isMine, crowd.ids.contains(id), !Task.isCancelled else { return nil }
        isProven = true
        (onStage, place, look, steady) = (id, knownPlace, knownLook, nil)
        Trace.add("\(id) 已在台上，直接用，\(ready.count) 个图标")
        return ready
    }

    /// 在一张截图里把这批 App 报的位置和真实笔画一一配对；
    /// 任意两个重叠、落到旧图标上、或长得像别的 App 不像自己，都拒掉（P0：绝不串格）。
    nonisolated static func matchCrowd(
        _ bar: CGImage,
        scale: CGFloat,
        before: Runs,
        frames: [String: [ClosedRange<Double>]],
        faces: [String: Runs.Run] = [:],
        lastBar: Runs?,
        lastLooks: [String: Runs.Run]
    ) -> CrowdCheck {
        let now = Runs(bar, scale: scale)
        let changed = !now.isStill(since: before)
        let barStill = lastBar.map { now.isStill(since: $0) } ?? false
        let validStart = now.iconsStart
        let validEnd = now.list.count - now.clockCount
        let preExisting = Set(now.list.indices.filter { i in
            let r = now.list[i]
            return before.list.contains { abs($0.start - r.start) < 2.5 && abs($0.end - r.end) < 2.5 && r.looksLike($0) }
        })

        // 第一关：任意两个 App 报的 AX 区域明显重叠（> 4pt，避开相邻 2pt 轻触），双方弃用
        let ids = Array(frames.keys)
        var conflicted: Set<String> = []
        for i in 0..<ids.count {
            guard let fa = frames[ids[i]], !fa.isEmpty else { continue }
            for j in (i + 1)..<ids.count {
                guard let fb = frames[ids[j]], !fb.isEmpty else { continue }
                let touches = fa.contains { a in fb.contains { min(a.upperBound, $0.upperBound) - max(a.lowerBound, $0.lowerBound) > 4 } }
                if touches { conflicted.insert(ids[i]); conflicted.insert(ids[j]) }
            }
        }

        // 第二关：逐个配真实笔画，要求落在有效区、不是旧图标、不是折叠箭头 «，也不像书里别的 App
        struct Candidate { let place: ClosedRange<Double>; let run: Runs.Run; let ink: ClosedRange<Double>; let indices: ClosedRange<Int> }
        var cands: [String: Candidate] = [:]
        for id in ids where !conflicted.contains(id) {
            guard let appFrames = frames[id], !appFrames.isEmpty else { continue }
            let mine = now.list.indices.filter { idx in
                let mid = (now.list[idx].start + now.list[idx].end) / 2
                return appFrames.contains { $0.contains(mid) }
            }
            guard let first = mine.first, let last = mine.last else { continue }
            let clean = (first...last).allSatisfy {
                $0 >= validStart && $0 < validEnd && !preExisting.contains($0) && !now.list[$0].isChevron
            }
            guard clean, let place = now.span(of: appFrames) else { continue }
            let run = now.joined(first, last)
            let likeOwn = faces[id].map { run.looksLike($0) } ?? false
            let likeOther = !likeOwn && faces.contains { $0.key != id && run.looksLike($0.value) }
            guard !likeOther else { continue }
            cands[id] = Candidate(place: place, run: run, ink: now.list[first].start...now.list[last].end, indices: first...last)
        }

        // 第三关：配出来的段或笔画有任何重叠，双方全部拒掉
        let matchedIDs = Array(cands.keys)
        var bad: Set<String> = []
        for i in 0..<matchedIDs.count {
            let a = cands[matchedIDs[i]]!
            for j in (i + 1)..<matchedIDs.count {
                let b = cands[matchedIDs[j]]!
                let spanOverlap = min(a.place.upperBound, b.place.upperBound) - max(a.place.lowerBound, b.place.lowerBound) > 4
                if a.indices.overlaps(b.indices) || a.ink.overlaps(b.ink) || spanOverlap {
                    bad.insert(matchedIDs[i]); bad.insert(matchedIDs[j])
                }
            }
        }

        var items: [String: CrowdItem] = [:]
        for (id, c) in cands where !bad.contains(id) {
            let steady = lastLooks[id].map {
                abs($0.start - c.run.start) < 1 && abs($0.end - c.run.end) < 1 && $0.difference(c.run) < 0.03
            } ?? false
            items[id] = CrowdItem(place: c.place, run: c.run, steady: steady)
        }
        return CrowdCheck(now: now, changedFromBefore: changed, barStill: barStill, items: items)
    }
}
