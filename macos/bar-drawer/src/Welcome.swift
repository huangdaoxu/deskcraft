// 首次使用：欢迎 → 选开关文件 → 拿一个 App 试一次 → 怎么用。一步一页。
import SwiftUI

@MainActor final class WelcomeModel: ObservableObject {
    enum Step { case intro, file, trial, usage }
    enum Trial: Equatable { case idle, running, result(TryResult) }

    @Published var step = Step.intro
    @Published var selected = ""
    @Published var trial = Trial.idle
    @Published var fileError: String?
    let engine: FoldEngine

    // 下面几个测试时换掉
    var tryOnce: (String) async -> TryResult
    var apps: () -> [BarApp]
    var phase: () -> FoldEngine.Phase
    var login = LoginControl.system
    var close: () -> Void = {}
    var openArrange: () -> Void = {}

    init(_ engine: FoldEngine) {
        self.engine = engine
        tryOnce = { await engine.tryOnce($0) }
        apps = { engine.apps }
        phase = { engine.phase }
    }

    /// 能拿来试的：正在运行、开关开着也没失灵。已经选中的留着，试完被标成失灵也不会从列表里消失。
    var candidates: [BarApp] {
        let off = engine.offIDs
        return apps().filter { $0.isRunning && ($0.id == selected || $0.health == .ok && !off.contains($0.id)) }
    }
    var selectedName: String { apps().first { $0.id == selected }?.name ?? String(localized: "这个 App") }

    func go(_ step: Step) {
        self.step = step
        if step == .trial {
            engine.refresh()
            trial = .idle
            pickDefault()
        }
    }
    func pickDefault() {
        if !candidates.contains(where: { $0.id == selected }) { selected = candidates.first?.id ?? "" }
    }
    /// 已经能读到名单就不用再选文件
    func start() { go(phase() == .ready ? .trial : .file) }
    func picked(_ outcome: SwitchFile.Outcome) {
        fileError = outcome.message
        if outcome == .ok { go(.trial) }
    }
    func runTrial() {
        guard trial != .running, !selected.isEmpty else { return }
        trial = .running
        let id = selected
        Task { trial = .result(await tryOnce(id)) }
    }
    /// 修好后键可能变了
    func repaired(_ id: String) { selected = id; trial = .idle; pickDefault() }
    func finish() {
        engine.update { $0.welcomed = true }
        close()
        openArrange()
    }
}

struct WelcomeView: View {
    static let size = CGSize(width: 500, height: 530)
    @ObservedObject var model: WelcomeModel
    @ObservedObject var engine: FoldEngine

    init(model: WelcomeModel) { self.model = model; engine = model.engine }

    var body: some View {
        Group {
            if model.phase() == .unknownFormat, model.step != .intro {
                WelcomeLayout.page {
                    WelcomeLayout.header("exclamationmark.triangle", .orange, String(localized: "系统的名单格式变了"), String(localized: "折栏看不懂新的格式，已经停手，什么都没有改。所有图标照常显示。"))
                } buttons: {
                    Spacer()
                    Button("关闭") { model.close() }.keyboardShortcut(.defaultAction)
                }
            } else {
                switch model.step {
                case .intro: intro
                case .file: file
                case .trial: TrialStep(model: model)
                case .usage: usage
                }
            }
        }
        .frame(width: Self.size.width)
        .frame(maxHeight: .infinity)
    }

    private var intro: some View {
        WelcomeLayout.page {
            VStack(spacing: 14) {
                AppBadge(size: 64)
                Text("欢迎使用折栏").font(.title.bold())
            }
            VStack(alignment: .leading, spacing: 18) {
                feature("switch.2", String(localized: "用的是 macOS 自己的开关"), String(localized: "「系统设置 → 菜单栏」里，每个 App 都有「允许在菜单栏显示」。收起就是关掉它，展开就是打开它。"))
                feature("clock.arrow.circlepath", String(localized: "随时能恢复"), String(localized: "改之前先记下原来的样子，退出时全部放回。哪天不用折栏了，你也能在系统设置里自己打开。"))
                feature("eye.slash", String(localized: "不联网，不记录按键"), String(localized: "想看到图标原来的样子，要另外允许「录屏」：只截菜单栏和弹出的位置，图片只留在这台电脑上。"))
            }.padding(.top, 14)
        } buttons: {
            Spacer()
            Button("继续") { model.start() }.keyboardShortcut(.defaultAction)
        }
    }

    private var file: some View {
        WelcomeLayout.page {
            WelcomeLayout.header("doc.badge.gearshape", .blue, String(localized: "选一次开关文件"), String(localized: "菜单栏的开关记在系统的一个文件里。\nmacOS 要你亲手选一次，折栏才能读写它。"))
            GroupBox {
                HStack(spacing: 12) {
                    Image(nsImage: NSWorkspace.shared.icon(for: .propertyList)).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.store.file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Text("下一个窗口已经帮你定位好，直接按「允许」。").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }.padding(6)
            }
            if let error = model.fileError { WelcomeLayout.notice("exclamationmark.circle.fill", .orange, error) }
        } buttons: {
            Button("上一步") { model.go(.intro) }
            Spacer()
            Button("选择开关文件…") { SwitchFile.choose(engine, in: NSApp.keyWindow) { model.picked($0) } }.keyboardShortcut(.defaultAction)
        }
    }

    private var usage: some View {
        WelcomeLayout.page(spacing: 14) {
            Text("怎么用").font(.title.bold())
            VStack(alignment: .leading, spacing: 9) {
                tip("cursorarrow.click", engine.opensBelow ? String(localized: "点折栏图标，下面会弹出一条，点哪个就用哪个") : String(localized: "点折栏图标展开，再点一下收起"))
                tip("option", String(localized: "按住 ⌥ 点，连「始终隐藏」的一起出现"))
                tip("contextualmenu.and.cursorarrow", String(localized: "右键点它，有菜单"))
                tip("macwindow", String(localized: "点开以后和平时一样用，面板开着不会收起"))
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text("现在做一步：按住 ⌘，把折栏图标拖到最右边").font(.headline)
                    Text("拖到挨着控制中心的位置，只需要拖这一次。\n以后展开和收起时，它都不会动。")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    DragHint(folded: engine.isFolded)
                }.padding(6)
            }
            Form { LoginToggle(login: model.login) }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .scrollContentBackground(.hidden) // 不然它的底色会盖住上面那个框
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, -20).padding(.vertical, -20) // 去掉 Form 自带的留白，和上面的框对齐
        } buttons: {
            Spacer()
            Button("开始排列") { model.finish() }.keyboardShortcut(.defaultAction)
        }
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title).foregroundStyle(.blue).frame(width: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.blue).frame(width: 24).accessibilityHidden(true)
            Text(text)
        }
    }
}

/// 欢迎窗口几步共用的排版。
@MainActor enum WelcomeLayout {
    /// 每一步的骨架：内容在上，按钮钉在底部。
    static func page(spacing: CGFloat = 18, @ViewBuilder content: () -> some View, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: spacing, content: content)
            Spacer(minLength: 12)
            HStack(content: buttons).controlSize(.large)
        }
        .padding(.horizontal, 32).padding(.top, 8).padding(.bottom, 22)
    }
    static func header(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(color).frame(height: 56).accessibilityHidden(true)
            Text(title).font(.title.bold())
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }
    static func notice(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// 一小段菜单栏：折栏图标现在在最左边，要拖到控制中心旁边。
private struct DragHint: View {
    let folded: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: Handle.image(folded: folded, problem: false))
                .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 5))
            ForEach(["message.fill", "shield.fill", "cloud.fill"], id: \.self) { Image(systemName: $0).foregroundStyle(.tertiary) }
            Image(systemName: "arrow.right").font(.title3.bold()).foregroundStyle(.tint).frame(maxWidth: .infinity)
            RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 30, height: 22)
            Image(systemName: "switch.2")
            Text("13:20").monospacedDigit()
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("示意图：把菜单栏上的折栏图标拖到控制中心旁边。折栏图标是一条横栏加一个小三角。")
    }
}

@MainActor final class WelcomeController {
    let window: FoldWindow
    let model: WelcomeModel

    init(_ engine: FoldEngine, closed: @escaping () -> Void) { // closed：窗口关掉时
        model = WelcomeModel(engine)
        let host = NSHostingController(rootView: WelcomeView(model: model))
        host.sizingOptions = [] // 大小固定，每一步不跳
        window = FoldWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.setContentSize(WelcomeView.size)
        window.title = String(localized: "欢迎使用折栏")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.autorecalculatesKeyViewLoop = true
        // 中途关窗口不算走完，welcomed 只在「开始排列」里写
        window.onClose = closed
        model.close = { [weak self] in self?.window.close() }
        model.openArrange = { Windows.showSettings(engine, page: .arrange) }
    }

    func show() {
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window.orderFrontRegardless()
    }
}
