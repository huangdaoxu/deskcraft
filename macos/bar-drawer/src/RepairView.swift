// 开关失灵时的说明和修复。从排列页或欢迎窗口打开的一张 sheet。
import SwiftUI

@MainActor final class RepairModel: ObservableObject {
    enum State: Equatable { case intro, running(RepairStep), ask(RepairStep), done, failed }
    /// 一步的状态
    enum Mark {
        case waiting, running, asking, tried, fixed
        /// 旁白读出来的话
        var spoken: String { switch self { case .waiting: String(localized: "还没做"); case .running: String(localized: "正在做"); case .asking: String(localized: "等你决定"); case .tried: String(localized: "做过了，没补上"); case .fixed: String(localized: "修好了") } }
    }

    @Published var state: State = .intro
    /// 动手做过的步骤，按先后
    @Published var done: [RepairStep] = []
    let name: String
    /// 修好后名单里的键可能变了，这里跟着换
    private(set) var appID: String
    weak var window: NSWindow?
    private let repair: (String, RepairStep) async -> RepairResult
    private let repaired: (String) -> Void

    var isBusy: Bool { if case .running = state { true } else { false } }

    init(name: String, appID: String, repair: @escaping (String, RepairStep) async -> RepairResult, repaired: @escaping (String) -> Void = { _ in }) {
        self.name = name; self.appID = appID; self.repair = repair; self.repaired = repaired
    }

    func start(_ step: RepairStep) {
        guard !isBusy else { return }
        state = .running(step)
        done.append(step)
        Task {
            switch await repair(appID, step) {
            case .repaired(let id): appID = id; repaired(id); state = .done
            case .needs(let next): state = .ask(next)
            case .failed: state = .failed
            }
        }
    }

    /// 只有真做过的步骤才标「没补上」，引擎跳过的那步保持空心
    func mark(_ step: RepairStep) -> Mark {
        switch state {
        case .running(step): .running
        case .ask(step): .asking
        case .done where done.last == step: .fixed
        default: done.contains(step) ? .tried : .waiting
        }
    }

    var title: String {
        switch state {
        case .done: String(localized: "修好了")
        case .failed: String(localized: "没能修好")
        default: String(localized: "修复「\(name)」的开关")
        }
    }
    var message: String {
        switch state {
        case .intro: String(localized: "多半是「\(name)」更新或搬过家，系统的开关还指着旧位置，\n所以拨了没反应。修复前会备份。\n三步从轻到重，往下走之前会先问你。")
        case .running: String(localized: "正在修复，请稍等。")
        case .ask(.relaunchApp): String(localized: "系统还没补上新记录。重开一下「\(name)」，让它重新登记？\n它里面没保存的内容请先保存。")
        case .ask(.restartMenuBar): String(localized: "还是没补上。要重启系统的菜单栏进程吗？\n菜单栏会闪一下，图标几秒内回来。")
        case .ask(.relist): String(localized: "要再删一次旧记录吗？")
        case .done: String(localized: "「\(name)」的开关可以用了。")
        case .failed: String(localized: "「\(name)」会照常显示在菜单栏上，不影响其他图标。\n修改前的名单有备份。")
        }
    }
    func stepTitle(_ step: RepairStep) -> String {
        switch step {
        case .relist: String(localized: "备份名单，删掉旧记录，等系统重新登记")
        case .relaunchApp: String(localized: "重开「\(name)」")
        case .restartMenuBar: String(localized: "重启系统的菜单栏进程")
        }
    }
}

struct RepairView: View {
    @ObservedObject var model: RepairModel
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.title).font(.title2.bold())
            Text(model.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            GroupBox {
                VStack(spacing: 0) {
                    ForEach(RepairStep.allCases, id: \.self) { step in
                        if step != .relist { Divider() }
                        row(step)
                    }
                }.padding(.horizontal, 6)
            }
            HStack {
                Spacer()
                buttons
            }.padding(.top, 8)
        }
        .padding(20)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ step: RepairStep) -> some View {
        let mark = model.mark(step)
        return HStack(spacing: 10) {
            Group {
                switch mark {
                case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
                case .running: ProgressView().controlSize(.small)
                case .asking: Image(systemName: "questionmark.circle.fill").foregroundStyle(.blue)
                case .tried: Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                case .fixed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            .frame(width: 18, height: 18)
            Text(model.stepTitle(step)).foregroundStyle(mark == .waiting || mark == .tried ? .secondary : .primary)
            Spacer()
            if mark == .tried { Text("没补上").font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityValue(mark.spoken)
    }

    @ViewBuilder private var buttons: some View {
        switch model.state {
        case .intro:
            Button("取消", action: close).keyboardShortcut(.cancelAction)
            Button("修复") { model.start(.relist) }.keyboardShortcut(.defaultAction)
        case .running:
            Button("正在修复…") {}.disabled(true)
        case .ask(let step):
            Button("先不了", action: close).keyboardShortcut(.cancelAction)
            Button(step == .relaunchApp ? "重开「\(model.name)」" : step == .restartMenuBar ? "重启菜单栏" : "再试一次") { model.start(step) }
                .keyboardShortcut(.defaultAction)
        case .done:
            Button("完成", action: close).keyboardShortcut(.defaultAction)
        case .failed:
            Button("好", action: close).keyboardShortcut(.defaultAction)
        }
    }
}

@MainActor enum RepairSheet {
    static func window(_ model: RepairModel) -> FoldWindow {
        let view = RepairView(model: model) { [weak model] in
            if let sheet = model?.window { sheet.sheetParent?.endSheet(sheet) }
        }
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize] // 每一步的高度不一样，sheet 跟着变
        let window = FoldWindow(contentViewController: host)
        window.styleMask = [.titled]
        window.title = String(localized: "修复开关") // sheet 上看不见，旁白会读
        window.isReleasedWhenClosed = false
        // 修到一半也不能挡住注销和关机
        window.preventsApplicationTerminationWhenModal = false
        window.canCloseSheet = { [weak model] in model?.isBusy != true }
        model.window = window
        return window
    }

    static func present(_ engine: FoldEngine, appID: String, on parent: NSWindow?, done: @escaping (String) -> Void = { _ in }) {
        guard let parent = parent ?? NSApp.windows.first(where: { $0 is FoldWindow && $0.isVisible }), parent.attachedSheet == nil else { return }
        let zone = engine.settings.arrangement.zone(of: appID)
        let model = RepairModel(name: engine.apps.first { $0.id == appID }?.name ?? appID, appID: appID,
                                repair: { await engine.repair($0, step: $1) }) { new in
            follow(engine, from: appID, to: new, was: zone)
            done(new)
        }
        parent.beginSheet(window(model))
    }

    /// 修好后键可能变了：原来收起或隐藏的，新键放回同一栏（引擎已经挪过就不动）。
    static func follow(_ engine: FoldEngine, from old: String, to new: String, was zone: Zone) {
        if new != old, zone != .keep, engine.settings.arrangement.zone(of: new) == .keep { engine.move(new, to: zone) }
        engine.refresh()
    }
}
