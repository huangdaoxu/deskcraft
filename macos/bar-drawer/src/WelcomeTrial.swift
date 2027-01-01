// 欢迎第 3 步：拿一个 App 收起 3 秒再放回。五种结果各有说法和下一步。
import SwiftUI

struct TrialStep: View {
    @ObservedObject var model: WelcomeModel

    private var name: String { model.selectedName }

    var body: some View {
        WelcomeLayout.page {
            WelcomeLayout.header("menubar.arrow.down.rectangle", .blue, String(localized: "拿一个 App 试一次"), String(localized: "它的图标会从菜单栏消失 3 秒，再自己回来。\n点了以后看一眼屏幕右上角。"))
            if model.candidates.isEmpty {
                WelcomeLayout.notice("info.circle.fill", .blue, String(localized: "现在没有能试的 App。开着一个有菜单栏图标的 App 再来，或者先跳过。"))
                Button("重新查找") { model.engine.refresh(); model.pickDefault() }
            } else {
                Picker("用哪个 App", selection: $model.selected) {
                    ForEach(model.candidates) { app in
                        Label { Text(app.name) } icon: { Image(nsImage: small(app.icon)) }.tag(app.id)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .disabled(model.trial == .running)
                .onChange(of: model.selected) { if model.trial != .running { model.trial = .idle } }
                status
            }
        } buttons: {
            buttons
        }
        // 引擎的名单可能晚一点才到，到了再补上默认选中
        .onChange(of: model.candidates.map(\.id)) { model.pickDefault() }
    }

    @ViewBuilder private var status: some View {
        switch model.trial {
        case .idle: EmptyView()
        case .running:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("正在收起，3 秒后放回…").foregroundStyle(.secondary) }
        case .result(let result):
            GroupBox {
                Group {
                    switch result {
                    case .ok: WelcomeLayout.notice("checkmark.circle.fill", .green, String(localized: "成功了：「\(name)」消失了一下，又回来了。"))
                    case .notGone: WelcomeLayout.notice("exclamationmark.triangle.fill", .orange, String(localized: "开关拨了，菜单栏没有变化。「\(name)」可能本来就没有显示图标，换一个试试。图标明明在的话，多半是它更新或搬过家，修一下就好。"))
                    case .notBack: WelcomeLayout.notice("exclamationmark.triangle.fill", .red, String(localized: "「\(name)」的图标没有回来。请打开「系统设置 → 菜单栏」，在「允许在菜单栏显示」里把它打开。"))
                    case .refused: WelcomeLayout.notice("xmark.circle.fill", .red, String(localized: "开关写不进去，什么都没有改，「\(name)」照常显示。可以重新选一次开关文件。"))
                    case .unsure:
                        VStack(alignment: .trailing, spacing: 10) {
                            WelcomeLayout.notice("questionmark.circle.fill", .blue, NSScreen.underMouse?.hasNotch == true
                                ? String(localized: "刘海屏放不下时，系统会自己藏起一些图标，所以量不出来。刚才「\(name)」的图标消失又回来了吗？")
                                : String(localized: "量不出图标动没动。刚才「\(name)」的图标消失又回来了吗？"))
                            HStack {
                                if NSScreen.underMouse?.hasNotch == true { Button("本来就看不见") { model.go(.usage) } }
                                else { Button("没回来") { model.trial = .result(.notBack) } }
                                Button("没消失") { model.trial = .result(.notGone) }
                                Button("消失又回来了") { model.trial = .result(.ok(width: 0)) }.keyboardShortcut(.defaultAction)
                            }
                        }
                    }
                }
                .padding(6)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        // 主按钮本来就是「往下走」的时候，不再重复一个「跳过」
        switch model.trial {
        case .result(.ok), .result(.notBack): EmptyView()
        default: Button("跳过") { model.go(.usage) }.disabled(model.trial == .running)
        }
        Spacer()
        switch model.trial {
        case .idle, .running:
            Button("试一次") { model.runTrial() }
                .keyboardShortcut(.defaultAction)
                .disabled(model.trial == .running || model.candidates.isEmpty)
        case .result(.ok):
            Button("继续") { model.go(.usage) }.keyboardShortcut(.defaultAction)
        case .result(.notGone):
            Button("再试一次") { model.runTrial() }
            Button("修复…") { RepairSheet.present(model.engine, appID: model.selected, on: NSApp.keyWindow) { model.repaired($0) } }
                .keyboardShortcut(.defaultAction)
        case .result(.notBack):
            Button("打开菜单栏设置…") { openMenuBarSettings() }
            Button("已经打开了，继续") { model.go(.usage) }.keyboardShortcut(.defaultAction)
        case .result(.refused):
            Button("重新选开关文件…") { model.go(.file) }
            Button("再试一次") { model.runTrial() }.keyboardShortcut(.defaultAction)
        case .result(.unsure):
            EmptyView()
        }
    }

    private func small(_ icon: NSImage) -> NSImage {
        let copy = icon.copy() as! NSImage
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }
    private func openMenuBarSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!)
    }
}
