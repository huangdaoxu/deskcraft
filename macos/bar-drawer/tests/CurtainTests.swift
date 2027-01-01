// 幕布选图核对测试：纯色底走合成图，毛玻璃底改用整屏截图并无缝盖掉折栏那一格，不透明底色免重拍。
import AppKit
@testable import BarDrawer

extension StageTests {
    @MainActor static func curtainPickTests() {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
        let w = 1512 * 2, h = 33 * 2
        let area = CGRect(x: 848 * 2, y: 0, width: 520 * 2, height: h)
        let handleSpec = Spec(width: 18, seed: 0b110110110), keptSpec = Spec(width: 20, seed: 0b011101001)
        let fg = draw([handleSpec, keptSpec])
        // 折栏图标在图里的大致位置，换算到 area 局部坐标
        let runs = Runs(fg, scale: 2)
        let mine = runs.icons[runs.icons.count - 4]
        let handleGlobal = CGRect(x: ((mine.start - 6) * 2).rounded(), y: 0, width: ((mine.width + 12) * 2).rounded(), height: CGFloat(h))
        let handleLocal = CGRect(x: handleGlobal.minX - area.minX, y: 0, width: handleGlobal.width, height: area.height)
        let erased = Curtain.erase(fg, rect: handleGlobal)!

        func bytes(_ img: CGImage) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: img.width * img.height * 4)
            CGContext(data: &px, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4, space: srgb, bitmapInfo: info)!.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
            return px
        }
        func makeSolid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat, width: Int = w, height: Int = h) -> CGImage {
            let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: srgb, bitmapInfo: info)!
            c.setFillColor(CGColor(colorSpace: srgb, components: [r, g, b, a])!)
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return c.makeImage()!
        }

        let ground = makeSolid(0.2, 0.35, 0.65, 1, height: h + 40)

        // 1. 纯色底（不透明灰底 + 底部两行透明）：合成图和眼前整屏图一致 -> 走第一条路（usesView == false），且 isOpaque == true
        do {
            let rawCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            rawCtx.setFillColor(CGColor(colorSpace: srgb, components: [0.855, 0.855, 0.855, 1])!)
            rawCtx.fill(CGRect(x: 0, y: 2, width: w, height: h - 2)) // 最底两行留透明
            rawCtx.draw(fg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let raw = rawCtx.makeImage()!
            let peeled = Backdrop.peel(raw)
            // 眼前整屏截图 = ground + raw（和系统真正画出来的纯色底一致）
            let viewCtx = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            viewCtx.draw(ground, in: CGRect(x: 0, y: 0, width: w, height: h + 40))
            viewCtx.draw(raw, in: CGRect(x: 0, y: 40, width: w, height: h))
            let liveView = viewCtx.makeImage()!

            let picked = Curtain.pick(ground: ground, fill: peeled.fill, icons: Curtain.erase(peeled.image, rect: handleGlobal)!, view: liveView, area: area, handleLocal: handleLocal)!
            check("纯色底：合成图和眼前一致，走第一条路（不改用整屏截图）", !picked.usesView)
            check("纯色不透明底（底部留 2px 透明）：isOpaque 为 true，免重复拍桌面", Curtain.isOpaque(peeled.fill))
            // 全屏的菜单栏刚滑出来时，后面的网页还没让开。要是把它画进幕布，菜单栏底边就多一条细线
            let px = bytes(picked.image), rows = (0..<h).map { y in (0..<picked.image.width).map { px[(y * picked.image.width + $0) * 4 + 3] } }
            check("底部留白的两行在幕布上也空着，别的地方都不透明", rows.suffix(2).allSatisfy { $0.allSatisfy { $0 == 0 } } && rows.dropLast(2).allSatisfy { $0.allSatisfy { $0 >= 254 } })
            viewCtx.setFillColor(.black); viewCtx.fill(CGRect(x: 0, y: 40, width: w, height: 2))
            let panel = NSPanel.covering(NSRect(x: 300, y: 300, width: 8, height: 8)) // 全透明，看不见
            panel.isOpaque = false; panel.backgroundColor = .clear; panel.orderFrontRegardless(); RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            check("幕布上空着的地方也接得住点击", NSWindow.windowNumber(at: NSPoint(x: 304, y: 304), belowWindowWithWindowNumber: 0) == panel.windowNumber)
            panel.orderOut(nil)
            check("后面让开以后，不会当成没盖住", !Curtain.changed(from: picked.image, to: viewCtx.makeImage()!.cropping(to: area)!, at: 0...100, scale: 2, height: CGFloat(h) / 2))
        }

        // 2. 半透明纯色底：走第一条路，且 isOpaque == false（仍需跟桌面阴影同步）
        do {
            let rawCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            rawCtx.setFillColor(CGColor(colorSpace: srgb, components: [0.85, 0.85, 0.85, 0.55])!)
            rawCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            rawCtx.draw(fg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let raw = rawCtx.makeImage()!
            let peeled = Backdrop.peel(raw)
            let viewCtx = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            viewCtx.draw(ground, in: CGRect(x: 0, y: 0, width: w, height: h + 40))
            viewCtx.draw(raw, in: CGRect(x: 0, y: 40, width: w, height: h))
            let picked = Curtain.pick(ground: ground, fill: peeled.fill, icons: Curtain.erase(peeled.image, rect: handleGlobal)!, view: viewCtx.makeImage()!, area: area, handleLocal: handleLocal)!
            check("半透明纯色底：走第一条路且 isOpaque 为 false", !picked.usesView && !Curtain.isOpaque(peeled.fill))
        }

        // 3. 毛玻璃底（view 沿横向缓慢变化，和单一 fill 叠出来的图不同）：走第二条路，且折栏那一格用左边一列无缝盖掉
        do {
            let uniformFill = makeSolid(0.8, 0.8, 0.8, 0.55, width: 1, height: h)
            // 造一张毛玻璃底的整屏 view：沿横向从 0.55 缓慢过渡到 0.85，再叠上包含折栏图标在内的图标
            let frostedBg = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            for x in 0..<w {
                let t = 0.55 + 0.30 * CGFloat(x) / CGFloat(w)
                frostedBg.setFillColor(CGColor(colorSpace: srgb, components: [t, t * 0.96, t * 0.92, 1])!)
                frostedBg.fill(CGRect(x: x, y: 0, width: 1, height: h + 40))
            }
            let pureFrosted = frostedBg.makeImage()!
            let viewCtx = CGContext(data: nil, width: w, height: h + 40, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb, bitmapInfo: info)!
            viewCtx.draw(pureFrosted, in: CGRect(x: 0, y: 0, width: w, height: h + 40))
            viewCtx.draw(fg, in: CGRect(x: 0, y: 40, width: w, height: h))
            let frostedView = viewCtx.makeImage()!

            let picked = Curtain.pick(ground: ground, fill: uniformFill, icons: erased, view: frostedView, area: area, handleLocal: handleLocal)!
            // 核对折栏那一格：应该已经盖成毛玻璃底色，看不出原来的折栏图标，也和纯毛玻璃底几乎一致
            let cellOut = picked.image.cropping(to: handleLocal)!
            let cellRef = pureFrosted.cropping(to: area)!.cropping(to: handleLocal)!
            let diff = zip(bytes(cellOut), bytes(cellRef)).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
            // 38pt 宽在 1512pt 上渐变约 0.30 * 38 / 1512 * 255 ≈ 2 个灰阶，完全看不出来；绝不会残留黑色图标（差 > 150）
            check("毛玻璃底：检出色差走第二条路（usesView == true）", picked.usesView)
            check("毛玻璃底：折栏那一格用左边一列拉开盖掉，无残留图标且几乎无色差（最大差 \(diff)）", diff <= 4)
        }

        // 4. 透明底（fill == nil）：直接走第一条路，不看 view
        do {
            let dummyView = makeSolid(1, 0, 0, 1, height: h + 40) // 就算传入完全不同的 view 也不应走第二条路
            let picked = Curtain.pick(ground: ground, fill: nil, icons: erased, view: dummyView, area: area, handleLocal: handleLocal)!
            check("透明底（fill == nil）：直接走第一条路，不触发整屏核对", !picked.usesView && !Curtain.isOpaque(nil))
        }
    }

    /// 排列页每行铺的底色。截图比菜单栏高一截，下面是别人的窗口；贴着菜单栏的窗口还会往上投阴影
    @MainActor static func pageGroundTests() {
        func picture(_ high: Int, _ paint: (CGContext) -> Void) -> CGImage {
            let c = CGContext(data: nil, width: 800, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.translateBy(x: 0, y: CGFloat(high)); c.scaleBy(x: 1, y: -1); paint(c); return c.makeImage()!
        }
        let bar = picture(66) { c in c.setFillColor(gray: 0, alpha: 1); c.fill([CGRect(x: 20, y: 10, width: 80, height: 40), CGRect(x: 600, y: 10, width: 60, height: 40)]) }
        let view = picture(186) { c in
            c.setFillColor(red: 0.6, green: 0.7, blue: 0.8, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 800, height: 66))
            c.setFillColor(gray: 0, alpha: 0.7); c.fill(CGRect(x: 0, y: 36, width: 800, height: 30)) // 阴影
            c.setFillColor(gray: 0.05, alpha: 1); c.fill(CGRect(x: 0, y: 66, width: 800, height: 120)) // 深色窗口
        }
        let runs = Runs(bar, scale: 2), made = Mirror.ground(view, runs, high: bar.height, darkInk: true)
        check("排列页的底色：只取菜单栏上半截，底下的窗口和它投的阴影都不掺进来", made?.count == 16 && made!.allSatisfy { c in abs(c.redComponent - 0.6) < 0.03 && abs(c.blueComponent - 0.8) < 0.03 })
        let half = picture(186) { c in c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 800, height: 186)) }
        check("底色和字配不上（拍在进出全屏的半路上）就不要", Mirror.ground(half, runs, high: bar.height, darkInk: true) == nil && Mirror.ground(view, runs, high: bar.height, darkInk: false) == nil && Mirror.ground(half, runs, high: bar.height, darkInk: false)?.count == 16)
    }

    @MainActor static func curtainFollowTests() {
        let main = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let side = CGRect(x: 1024, y: 0, width: 1920, height: 1080)
        let backdrop = SystemBar.Tag(owner: "WindowManager", name: "Fullscreen Backdrop", layer: -2147483622, onScreen: true, frame: main)
        let barShown = SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: true, frame: CGRect(x: 0, y: 0, width: 1024, height: 30))
        let barSliding = SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: true, frame: CGRect(x: 0, y: -12, width: 1024, height: 30))
        let barOff = SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: false, frame: CGRect(x: 0, y: -62, width: 1024, height: 30))
        let barWayUp = SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: true, frame: CGRect(x: 0, y: -62, width: 1024, height: 30))
        let sideBar = SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: true, frame: CGRect(x: 1024, y: 0, width: 1920, height: 30))

        // 1. 全屏空间识别（按屏区分）
        check("普通桌面（无 Fullscreen Backdrop）：不当全屏", !SystemBar.isFullScreen(in: [barShown], on: main))
        check("全屏空间：只在有 Fullscreen Backdrop 的那块屏判全屏", SystemBar.isFullScreen(in: [backdrop, sideBar], on: main) && !SystemBar.isFullScreen(in: [backdrop, sideBar], on: side))

        // 2. 菜单栏显隐和偏移判断
        check("菜单栏完全露着：偏移为 0", SystemBar.offset(in: [backdrop, barShown], on: main) == 0)
        check("菜单栏正在往上滑（y=-12）：报偏移 -12", SystemBar.offset(in: [backdrop, barSliding], on: main) == -12)
        check("菜单栏收起（on=false 或 y=-62）：报 nil", SystemBar.offset(in: [backdrop, barOff], on: main) == nil && SystemBar.offset(in: [backdrop, barWayUp], on: main) == nil)
        check("菜单栏多高：收着的也问得到，别的屏幕的不算", SystemBar.height(in: [backdrop, barOff], on: main) == 30 && SystemBar.height(in: [sideBar], on: main) == nil)
        check("菜单栏在不在原位：全屏时露着才算，正在滑、收走了都不算；平时一直算", SystemBar.isResting(in: [backdrop, barShown], on: main, hidesOnDesktop: false) && !SystemBar.isResting(in: [backdrop, barSliding], on: main, hidesOnDesktop: false)
              && !SystemBar.isResting(in: [backdrop, barOff], on: main, hidesOnDesktop: false) && SystemBar.isResting(in: [], on: main, hidesOnDesktop: false) && !SystemBar.isResting(in: [barOff], on: main, hidesOnDesktop: true))
        // 刘海屏全屏（在真机上量的）：菜单栏留在原地，系统拿一条一样大的黑窗口压住它
        let mask = SystemBar.Tag(owner: "MenuBarAgent", name: "", layer: 25, onScreen: true, frame: barShown.frame, id: 7)
        let agent = SystemBar.Tag(owner: "MenuBarAgent", name: "", layer: 24, onScreen: true, frame: barShown.frame), pill = SystemBar.Tag(owner: "MenuBarAgent", name: "", layer: 25, onScreen: true, frame: CGRect(x: 800, y: 0, width: 60, height: 30))
        check("刘海屏全屏：菜单栏被系统的黑条压住，算收着；黑条撤了、或者只是同层的、只有一小块，都算露着",
              SystemBar.isAway(in: [backdrop, mask, barShown], on: main, hidesOnDesktop: false) && !SystemBar.isResting(in: [backdrop, mask, barShown], on: main, hidesOnDesktop: false)
              && SystemBar.offset(in: [backdrop, SystemBar.Tag(owner: "MenuBarAgent", name: "", layer: 25, onScreen: false, frame: barShown.frame), agent, pill, barShown], on: main) == 0)
        check("读不到窗口名字，看见黑条也知道是收着", SystemBar.isAway(in: [mask, barShown], on: main, hidesOnDesktop: false) && !SystemBar.isAway(in: [mask, barShown], on: side, hidesOnDesktop: false))
        let sliding = SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: true, frame: CGRect(x: 300, y: 0, width: 1024, height: 30))
        check("换桌面空间时菜单栏横着滑：看得出来；停好的、别的屏幕的不算", SystemBar.isSliding(in: [backdrop, sliding], on: main) && !SystemBar.isSliding(in: [backdrop, barShown, sideBar], on: main) && !SystemBar.isSliding(in: [sideBar], on: side))
        check("盯菜单栏收没收走时，连那条黑的一起盯", SystemBar.watched(in: [backdrop, mask, pill, barShown], on: main) == [0, 7])
        let small = NSPanel.covering(NSRect(x: 5, y: 300, width: 20, height: 20)); small.orderFrontRegardless()
        /// 窗口露面、收起都要过一小会儿才查得到
        func soon(_ ok: () -> Bool) -> Bool { for _ in 0..<100 { if ok() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; return false }
        let isThere = soon { SystemBar.tags(of: [999_999_999, small.windowNumber]).contains { $0.onScreen && $0.id == small.windowNumber && $0.frame.width == 20 } }; small.orderOut(nil)
        let isGone = soon { !SystemBar.tags(of: [999_999_999, small.windowNumber]).contains(where: \.onScreen) }
        check("盖在菜单栏上的窗口没有系统的缩放动画：不然一出现、一收起，整条菜单栏跟着抖", small.animationBehavior == .none)
        var lead = Curtain.Lead()
        let way: [CGFloat?] = [0, 0, -9, -9, -30, nil, nil, -42, -42, -37, -22, -22, -10, 0, 0, -6, -6, -4, -4]
        check("幕布跟着菜单栏：往下滑出来时一直领先，问到同一个数也不退回去；往上收、停着时老实跟着",
              way.map { lead.next($0) } == [0, 0, -9, -9, -30, -30, nil, -22, -22, -17, -2, -2, 0, 0, 0, -6, -6, 0, 0])
        lead = Curtain.Lead()
        check("幕布：有一眼看不到菜单栏，不算收走；连着两眼都没有才藏", [0, nil, 0, nil, nil, nil, 0].map { lead.next($0) } == [0, 0, 0, 0, nil, nil, 0])
        // 屏幕睡着时系统不更新：窗口收起来了，它还说露着
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { print("跳过 只问几个窗口在不在：屏幕睡着，查不了") } else {
            check("只问几个窗口在不在：有一个露着、都收起来、根本没有，都答得对", isThere && isGone && SystemBar.tags(of: []).isEmpty && !SystemBar.tags(of: [0, 999_999_999]).contains(where: \.onScreen))
        }
        check("副屏菜单栏不干扰主屏判断", SystemBar.offset(in: [backdrop, sideBar], on: main) == nil && SystemBar.offset(in: [backdrop, sideBar], on: side) == 0)

        // 菜单栏是不是自己收走了
        func away(_ windows: [SystemBar.Tag], _ hides: Bool = false) -> Bool { SystemBar.isAway(in: windows, on: main, hidesOnDesktop: hides) }
        check("全屏里菜单栏露着、正在滑：不算收走", !away([backdrop, barShown]) && !away([backdrop, barSliding]))
        check("全屏里菜单栏不见了：收走了", away([backdrop, barOff]) && away([backdrop]))
        var barFaded = barShown; barFaded.alpha = 0
        check("窗口还在，但已经全透明：也算收走了", away([backdrop, barFaded]))
        check("普通桌面上认不出菜单栏的窗口：当它还在", !away([]) && !away([barOff]))
        check("设了自动隐藏的桌面：不见了就是收走了", away([barOff], true) && !away([barShown], true))

        let above = SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: true, frame: CGRect(x: -200, y: -1080, width: 1920, height: 24))
        check("找这块屏幕的菜单栏：收着的也算，摆在上面的那块屏幕的不算", SystemBar.all(in: [barShown, above, barOff], on: main).map(\.frame.minY) == [barShown, barOff].map(\.frame.minY))

        // 3. 幕布跟随位置与上下屏边界保护
        let rest = NSRect(x: 400, y: 737, width: 300, height: 31)
        check("菜单栏可见：幕布在原位", Curtain.curtainFrame(rest: rest, offset: 0, hasScreenAbove: false) == rest)
        check("菜单栏上滑 12pt：幕布同步上移 12pt", Curtain.curtainFrame(rest: rest, offset: -12, hasScreenAbove: false) == NSRect(x: 400, y: 749, width: 300, height: 31))
        check("菜单栏收起：幕布收起（返回 nil）", Curtain.curtainFrame(rest: rest, offset: nil, hasScreenAbove: false) == nil)
        check("上方紧挨另一块屏幕时：菜单栏在滑，幕布原地盖着，不画到上面那块屏上", Curtain.curtainFrame(rest: rest, offset: -5, hasScreenAbove: true) == rest)

        // 4. 假窗口列表按「露着 → 滑走 → 收起 → 滑回 → 到位」变化，幕布位置跟着走（上方有屏时原地不动，滑完才收）
        let frames: [[SystemBar.Tag]] = [
            [backdrop, barShown],
            [backdrop, barSliding],
            [backdrop, barOff],
            [backdrop, SystemBar.Tag(owner: "Window Server", name: "Menubar", layer: 24, onScreen: true, frame: CGRect(x: 0, y: -6, width: 1024, height: 30))],
            [backdrop, barShown],
        ]
        let singlePath = frames.map { Curtain.curtainFrame(rest: rest, offset: SystemBar.offset(in: $0, on: main), hasScreenAbove: false) }
        let stackedPath = frames.map { Curtain.curtainFrame(rest: rest, offset: SystemBar.offset(in: $0, on: main), hasScreenAbove: true) }
        check("露着→滑走→收起→滑回→到位：单屏幕布同步挪动、收起再出现",
              singlePath == [rest, NSRect(x: 400, y: 749, width: 300, height: 31), nil, NSRect(x: 400, y: 743, width: 300, height: 31), rest])
        check("露着→滑走→收起→滑回→到位：上方有屏时原地盖着，滑完才收，一露头就回来",
              stackedPath == [rest, rest, nil, rest, rest])
    }
}
