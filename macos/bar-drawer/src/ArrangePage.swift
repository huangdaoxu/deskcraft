// 排列页：三栏，拖动或点图标换栏。有「录屏」权限时，每一栏画得和菜单栏一样。
import SwiftUI

struct ArrangePage: View {
    @ObservedObject var engine: FoldEngine
    @ObservedObject var mirror: Mirror
    @ObservedObject private var book = LookBook.shared
    @State private var pickError: String?

    var body: some View {
        ArrangeContent(
            phase: engine.phase, apps: engine.apps, arrangement: engine.settings.arrangement,
            enabled: engine.settings.enabled, canUndo: engine.canUndo, pickError: pickError, bar: mirror.look,
            askForLook: !engine.isPreview && !Camera.allowed,
            move: { engine.move($0, to: $1) },
            undo: { engine.undo() },
            repair: { RepairSheet.present(engine, appID: $0, on: NSApp.keyWindow) },
            chooseFile: { SwitchFile.choose(engine, in: NSApp.keyWindow) { pickError = $0.message } })
    }
}

/// 只管画，数据和动作都从外面给，方便把每种状态单独画出来看。
struct ArrangeContent: View {
    /// 刘海屏右边那一条最宽 663 点，要装得下一整条
    static let width: CGFloat = 740

    var phase: FoldEngine.Phase
    var apps: [BarApp]
    var arrangement: Arrangement
    var enabled = true
    var canUndo = false
    var pickError: String?
    /// 菜单栏现在的样子。没有就画 App 图标加名字
    var bar: BarLook?
    /// 还没有「录屏」权限，请用户允许
    var askForLook = false
    /// 图标太多、屏幕又矮时，三栏在这个高度里滚动。在窗口上限高没用：页面的理想高度会把它顶回去。
    var maxHeight = (NSScreen.main?.visibleFrame.height ?? 900) - 100
    var move: (String, Zone) -> Void = { _, _ in }
    var undo: () -> Void = {}
    var repair: (String) -> Void = { _ in }
    var chooseFile: () -> Void = {}
    /// 鼠标指着的图标叫什么，写在那一栏的右上角
    @State private var pointed: [Zone: String] = [:]

    var body: some View {
        switch phase {
        case .ready: zones
        case .needsFile: needsFile
        case .unknownFormat: unknownFormat
        }
    }

    private var style: ZoneStyle { bar.map { .strip(ground: $0.ground, darkInk: $0.darkInk) } ?? .grid }

    private var zones: some View {
        Form {
            if askForLook { Section { LookRow() } }
            ForEach(Zone.allCases) { zone in
                Section {
                    ZoneRow(zone: zone, items: items(in: zone), style: style, move: move, repair: repair) { pointed[zone] = $0 }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(zone.title)
                        Spacer()
                        Text(pointed[zone] ?? zone.hint).font(.callout).fontWeight(.regular).foregroundStyle(pointed[zone] == nil ? .secondary : .primary)
                    }
                } footer: {
                    if zone == Zone.allCases.last { footer }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: Self.width)
        .frame(maxHeight: maxHeight)
    }

    private var footer: some View {
        HStack(alignment: .top, spacing: 16) {
            if let left = bar?.left, left > 0 {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("正在看每个图标在菜单栏上的样子，还有 \(left) 个…") }.font(.callout).foregroundStyle(.secondary)
            } else {
                Text(notes).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("撤销", action: undo).disabled(!canUndo).help("撤销上一步排列（⌘Z）")
        }
        .padding(.top, 4)
    }
    var notes: String {
        if !enabled { return String(localized: "折栏已停用：现在所有图标照常显示，排列会保留。\n到「通用」里启用后生效。") }
        guard let bar else { return String(localized: "拖动图标，或点一下图标来排。\n时钟、控制中心和系统没给开关的 App 收不了，所以不在这里。") }
        var lines = [String(localized: "拖动图标，或点一下图标来排。淡色的系统图标和时钟收不了。")]
        if items(in: .keep).contains(where: \.isCrowdedOut) { lines.append(String(localized: "最左边淡色的几个放不下，被系统藏起来了。把别的收进折栏，它们就会出现。")) }
        let blank = apps.filter { $0.isRunning && bar.blank.contains($0.id) }.map(\.name)
        if !blank.isEmpty { lines.append(String(localized: "在运行但没有菜单栏图标的，不在这里：\(blank.joined(separator: String(localized: "、")))。")) }
        return lines.joined(separator: "\n")
    }

    /// 这一栏从左到右画什么。「留在菜单栏」照着菜单栏的顺序，连收不了的一起画。
    func items(in zone: Zone) -> [ZoneItem] {
        let mine = apps(in: zone)
        guard let bar else { return mine.map { ZoneItem(app: $0) } }
        func item(_ app: BarApp) -> ZoneItem { ZoneItem(app: app, face: bar.faces[app.id], margin: 4) }
        let shown = mine.filter { !bar.blank.contains($0.id) }
        guard zone == .keep else { return shown.map(item) }
        let byID = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0) })
        let placed = bar.cells.compactMap { cell -> ZoneItem? in
            guard let id = cell.app else { return ZoneItem(face: cell.image) }
            return byID[id].map { ZoneItem(app: $0, face: cell.image) }
        }
        let there = Set(bar.cells.compactMap(\.app))
        // 还没认出来的、放不下的，排在最左边。没在运行的不占地方
        return shown.filter { $0.isRunning && !there.contains($0.id) }.map { app in
            var item = item(app); item.isCrowdedOut = bar.crowded.contains(app.id); return item
        } + placed
    }

    /// 没排过的 App 算「留在菜单栏」，排在那一栏的后面。
    func apps(in zone: Zone) -> [BarApp] {
        let order = arrangement[zone]
        return apps.filter { arrangement.zone(of: $0.id) == zone }
            .sorted { (order.firstIndex(of: $0.id) ?? order.count) < (order.firstIndex(of: $1.id) ?? order.count) }
    }

    private var needsFile: some View {
        ContentUnavailableView {
            Label("还不能读写开关", systemImage: "lock.doc")
        } description: {
            Text("菜单栏的开关记在系统的一个文件里。\n请亲手选一次它，折栏才能收起图标。\n窗口已经定位好，直接按「允许」。")
            if let pickError { Text(pickError).foregroundStyle(.red).padding(.top, 8) }
        } actions: {
            Button("选择开关文件…", action: chooseFile).buttonStyle(.borderedProminent).controlSize(.large)
        }
        .frame(width: Self.width, height: 380)
    }

    private var unknownFormat: some View {
        ContentUnavailableView {
            Label("系统的名单格式变了", systemImage: "exclamationmark.triangle")
        } description: {
            Text("折栏看不懂新的格式，已经停手，什么都没有改。\n所有图标照常显示，你的排列会保留。")
        }
        .frame(width: Self.width, height: 380)
    }
}
