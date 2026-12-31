// 「点一下就打开」要的权限怎么开。macOS 27.3 起系统不再为它弹窗，只能用户自己到系统设置里加，所以要一步步说清楚。
import SwiftUI

struct PressGuide: View {
    /// 刚才点的那个图标；从设置页打开时没有
    var name: String?
    var open: () -> Void = {}
    var later: () -> Void = {}

    private var isNew: Bool { if #available(macOS 27.3, *) { true } else { false } }
    private var steps: [String] {
        isNew ? [String(localized: "点「＋」，在「最近请求」里选「折栏」。\n没有的话，点「选取App…」，到「应用程序」里选 BarDrawer。"),
                 String(localized: "选「覆盖系统保护」，再点「允许系统与App保护覆盖」。"),
                 String(localized: "输入密码，点「修改设置」。")]
              : [String(localized: "在「辅助功能」的列表里找到「折栏」，打开它的开关。\n没有的话，点「＋」，到「应用程序」里选 BarDrawer。"), String(localized: "输入密码或用触控 ID 确认。")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("允许一次，以后点一下就打开").font(.title2.bold())
            (name.map { Text("要替你点开「\($0)」，macOS 需要你先允许折栏操作别的 App。允许后，刚才点的会马上打开。") } ?? Text("要替你点开菜单栏上的图标，macOS 需要你先允许折栏操作别的 App。"))
                .fixedSize(horizontal: false, vertical: true)
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { n, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "\(n + 1).circle.fill").foregroundStyle(.blue).font(.title3)
                            Text(step).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("这项权限很大：有了它，一个 App 能操作这台 Mac 上的所有 App。菜单栏整理工具一般都要它。折栏只用它点菜单栏图标，不联网。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("以后再说", action: later).keyboardShortcut(.cancelAction)
                Button("打开系统设置", action: open).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor enum PressGuideWindow {
    /// 用户选了「以后再说」：这次运行里不再打断，改成把鼠标送过去
    static var declined = false
    private static var window: FoldWindow?, timer: Timer?

    /// 一允许就关掉窗口，接着做 then。
    static func show(name: String?, allowed: @escaping () -> Bool, then: @escaping () -> Void) {
        close()
        let host = NSHostingController(rootView: PressGuide(name: name, open: { BarReader.request() }, later: { declined = true; close() }))
        host.sizingOptions = [.preferredContentSize]
        let new = FoldWindow(contentViewController: host)
        new.styleMask = [.titled, .closable]; new.title = String(localized: "折栏"); new.isReleasedWhenClosed = false
        new.level = .floating // 打开系统设置后还要照着做，不能被它盖住
        new.onClose = { timer?.invalidate(); timer = nil }
        window = new
        new.center(); NSApp.activate(); new.makeKeyAndOrderFront(nil)
        // 系统不通知，只能自己看
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { if window === new, allowed() { close(); then() } }
        }
    }
    static func close() { window?.close(); window = nil }
}
