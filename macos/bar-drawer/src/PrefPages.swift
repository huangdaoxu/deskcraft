// 展开页和通用页。
import ServiceManagement
import SwiftUI

struct RevealPage: View {
    @ObservedObject var engine: FoldEngine

    private func setting<V>(_ key: WritableKeyPath<Settings, V>) -> Binding<V> {
        Binding(get: { engine.settings[keyPath: key] }, set: { new in engine.update { $0[keyPath: key] = new } })
    }

    var body: some View {
        Form {
            Section {
                Picker("收起的图标出现在哪里", selection: setting(\.style)) { ForEach(RevealStyle.allCases) { Text($0.title).tag($0) } }
                LookRow()
                PressRow()
            } footer: {
                Text("弹出一条时，点哪个图标，它的菜单或面板就在那一条下面打开，上面的菜单栏不动。放回原处时，刘海屏放不下的会被系统藏起来。")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("什么时候展开") {
                LabeledContent("点折栏图标") { Text("始终开启") }
                Toggle(isOn: setting(\.hover)) {
                    Text("鼠标停在菜单栏上时展开")
                    Text("停满半秒才展开，路过时不会误触")
                }
                Toggle(isOn: setting(\.hotKey)) {
                    Text("快捷键 ⌃⌥M")
                    Text("在任何地方按下，展开或收起")
                }
            }
            Section {
                Picker(selection: setting(\.autoFold)) {
                    Text("5 秒").tag(5)
                    Text("10 秒").tag(10)
                    Text("30 秒").tag(30)
                    Text("从不").tag(0)
                } label: {
                    Text("自动收起")
                    Text("鼠标离开菜单栏后开始计时")
                }
            } header: {
                Text("展开以后")
            } footer: {
                Text("菜单或面板开着时不会收起，会一直等到它关掉。")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .frame(width: ArrangeContent.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 能不能显示图标在菜单栏上原来的样子。
struct LookRow: View {
    @State private var allowed = Camera.allowed
    var body: some View {
        LabeledContent {
            if allowed { Text("已允许") } else { Button("去允许…") { Camera.request() } }
        } label: {
            Text("显示图标原来的样子")
            Text(allowed ? "只截菜单栏和弹出的位置，图片只留在这台电脑上" : "要允许「录屏」。不允许的话，下方那一条里显示的是 App 图标")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in allowed = Camera.allowed }
    }
}

/// 在下方那一条里点图标时，能不能替用户直接点开。
struct PressRow: View {
    @State private var allowed = BarReader.allowed
    var body: some View {
        LabeledContent {
            if allowed { Text("已允许") } else { Button("去允许…") { Windows.showPressGuide(nil, then: { allowed = true }) } }
        } label: {
            Text("点一下就直接打开")
            Text(allowed ? "在下方点图标时，折栏替你点开它的面板" : "还没允许。现在在下方点图标，只会把它放回菜单栏，要你自己再点它")
        }
        // 用户多半刚从系统设置回来
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in allowed = BarReader.allowed }
    }
}

/// 登录项的读和写。测试时换成假的，不去碰系统。
struct LoginControl {
    var isOn: () -> Bool
    /// 返回设置后的真实状态
    var set: (Bool) -> Bool
    static let system = LoginControl(isOn: { LoginItem.isOn }, set: { LoginItem.set($0) })
}

/// 「登录时自动启动」。开关显示的永远是系统里的真实状态。
struct LoginToggle: View {
    var login: LoginControl
    @State private var on = false
    @State private var failed: Bool

    init(login: LoginControl = .system, failed: Bool = false) {
        self.login = login
        _failed = State(initialValue: failed)
    }

    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { want in on = login.set(want); failed = on != want })) {
            Text("登录时自动启动")
            Text(failed ? "没改成。请到「系统设置 → 通用 → 登录项与扩展」里改。" : "开机登录后，折栏自己打开")
        }
        .onAppear { on = login.isOn() }
        // 用户可能刚在系统设置里改过
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in on = login.isOn() }
        if failed {
            LabeledContent("登录项") { Button("打开系统设置…") { SMAppService.openSystemSettingsLoginItems() } }
        }
    }
}

/// 折栏的标志：欢迎页和通用页用。
struct AppBadge: View {
    let size: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
            .fill(Color.blue.gradient)
            .frame(width: size, height: size)
            .overlay(Image(nsImage: Handle.image(folded: true, problem: false)).resizable().scaledToFit().foregroundStyle(.white).padding(size * 0.18))
            .accessibilityHidden(true)
    }
}

struct GeneralPage: View {
    @ObservedObject var engine: FoldEngine
    var login = LoginControl.system
    var loginFailed = false

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? String(localized: "开发版") }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { engine.settings.enabled }, set: { engine.setEnabled($0) })) {
                    Label {
                        Text("启用折栏")
                        Text("关掉后所有图标照常显示，排列会保留")
                    } icon: {
                        AppBadge(size: 26)
                    }
                }
                LoginToggle(login: login, failed: loginFailed)
            }
            Section("维护") {
                LabeledContent {
                    Button("全部放回…") { confirmRestore() }
                } label: {
                    Text("全部放回")
                    Text("打开所有开关，图标都回到菜单栏")
                }
            }
            Section {
                LabeledContent("版本", value: version)
            } footer: {
                Text("不联网，不收集数据，只改菜单栏的开关。")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .frame(width: ArrangeContent.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    static func restoreAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "把图标全部放回菜单栏？")
        alert.informativeText = String(localized: "收起和隐藏的 App 都会移到「留在菜单栏」。之后可以在排列页撤销。")
        alert.addButton(withTitle: String(localized: "全部放回"))
        alert.addButton(withTitle: String(localized: "取消"))
        // 弹着这个框也不能挡住注销和关机
        alert.window.preventsApplicationTerminationWhenModal = false
        return alert
    }
    private func confirmRestore() {
        let alert = Self.restoreAlert()
        let act = { (response: NSApplication.ModalResponse) in if response == .alertFirstButtonReturn { engine.restoreAll() } }
        if let window = NSApp.keyWindow { alert.beginSheetModal(for: window, completionHandler: act) } else { act(alert.runModal()) }
    }
}
