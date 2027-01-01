// 排列页里的一栏。有「录屏」权限时画得和菜单栏一样，没有就画 App 图标加名字。
// 用 AppKit 写：点和拖要分得清，键盘要走得到每个图标，菜单要是系统自己的。
import SwiftUI

/// 一格：某个 App 的图标，或者收不了的（app 是 nil）
struct ZoneItem: Equatable {
    var app: BarApp?
    /// 菜单栏上的样子。没有就画 App 图标
    var face: NSImage?
    /// 左右各留多少。从菜单栏上整段剪下来的自带间距
    var margin: CGFloat = 0
    /// 放不下，被系统藏起来了
    var isCrowdedOut = false
    /// 看不见的画淡一点
    var isFaint: Bool { isCrowdedOut || app?.isRunning == false }
}

enum ZoneStyle: Equatable {
    /// App 图标加名字
    case grid
    /// 和菜单栏一样的一条
    case strip(ground: NSImage?, darkInk: Bool)
    var isStrip: Bool { self != .grid }
    var rowHeight: CGFloat { isStrip ? 33 : 56 }
    func width(_ item: ZoneItem) -> CGFloat { isStrip ? (item.face.map { $0.size.width } ?? 18) + (item.face == nil ? 16 : item.margin * 2) : 70 }
}

struct ZoneRow: NSViewRepresentable {
    let zone: Zone
    let items: [ZoneItem]
    var style = ZoneStyle.grid
    let move: (String, Zone) -> Void
    let repair: (String) -> Void
    /// 鼠标或键盘焦点指着谁
    var point: (String?) -> Void = { _ in }

    func makeNSView(context: Context) -> ZoneView { ZoneView() }
    func updateNSView(_ view: ZoneView, context: Context) { view.update(zone, items, style, move: move, repair: repair, point: point) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ZoneView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 560
        return CGSize(width: width, height: ZoneView.height(items, style, width: width))
    }
}

/// 图标从左往右排，放不下就换行；整栏是拖放的落点。
final class ZoneView: NSView {
    private static let inset: CGFloat = 5

    private(set) var zone: Zone = .keep
    private(set) var tiles: [AppTile] = []
    private(set) var style = ZoneStyle.grid
    /// 从左到右的每一格：App 的，和收不了的
    private var parts: [(view: NSView, width: CGFloat)] = []
    private var fixed: [NSImageView] = []
    private var move: (String, Zone) -> Void = { _, _ in }
    private let empty = NSTextField(labelWithString: String(localized: "把图标拖到这里"))
    /// 有图标拖到这一栏上面
    var isTargeted = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        registerForDraggedTypes([AppTile.pasteboardType])
        empty.alignment = .center
        addSubview(empty)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 整个排列页里排在最前面的图标
    static func firstTile(in view: NSView) -> AppTile? {
        func zones(_ view: NSView) -> [ZoneView] { ((view as? ZoneView).map { [$0] } ?? []) + view.subviews.flatMap(zones) }
        let order = zones(view).sorted { Zone.allCases.firstIndex(of: $0.zone)! < Zone.allCases.firstIndex(of: $1.zone)! }
        return order.lazy.compactMap(\.tiles.first).first
    }

    /// 一行一行地放，每行放得下几格
    private static func rows(_ widths: [CGFloat], in width: CGFloat) -> [Range<Int>] {
        var rows: [Range<Int>] = [], start = 0, used: CGFloat = 0
        for (i, w) in widths.enumerated() {
            if i > start, used + w > width - inset * 2 { rows.append(start..<i); start = i; used = 0 }
            used += w
        }
        return rows + [start..<widths.count]
    }
    static func height(_ items: [ZoneItem], _ style: ZoneStyle, width: CGFloat) -> CGFloat {
        CGFloat(rows(items.map(style.width), in: width).count) * style.rowHeight + (style.isStrip ? 0 : inset * 2)
    }

    func update(_ zone: Zone, _ items: [ZoneItem], _ style: ZoneStyle, move: @escaping (String, Zone) -> Void, repair: @escaping (String) -> Void, point: @escaping (String?) -> Void) {
        self.zone = zone; self.move = move; self.style = style
        setAccessibilityLabel(zone.title)
        var old = Dictionary(tiles.map { ($0.app.id, $0) }) { first, _ in first }, spare = fixed
        tiles = []; fixed = []; parts = []
        for item in items {
            let view: NSView
            if let app = item.app {
                let tile = old.removeValue(forKey: app.id) ?? AppTile(app)
                tile.configure(app, item, style, zone: zone, move: move, repair: repair, point: point)
                tiles.append(tile); view = tile
            } else {
                let image = spare.popLast() ?? NSImageView()
                image.image = item.face; image.imageScaling = .scaleNone; image.alphaValue = 0.4
                image.toolTip = String(localized: "系统图标、时钟和折栏自己，收不了"); image.setAccessibilityElement(false)
                fixed.append(image); view = image
            }
            if view.superview == nil { addSubview(view) }
            parts.append((view, style.width(item)))
        }
        old.values.forEach { $0.removeFromSuperview() }; spare.forEach { $0.removeFromSuperview() }
        empty.isHidden = !items.isEmpty
        if case .strip(_, let dark) = style { empty.textColor = NSColor(white: dark ? 0 : 1, alpha: 0.5) } else { empty.textColor = .tertiaryLabelColor }
        needsLayout = true; needsDisplay = true
        // 键盘用户移走一个图标后，焦点跟着它到新的一栏
        if let tile = tiles.first(where: { $0.app.id == AppTile.refocus }) {
            AppTile.refocus = nil
            DispatchQueue.main.async { tile.window?.makeFirstResponder(tile) }
        }
    }

    override func layout() {
        super.layout()
        var y = style.isStrip ? 0 : Self.inset
        for row in Self.rows(parts.map(\.width), in: bounds.width) {
            // 菜单栏的图标是靠右排的
            var x = style.isStrip ? bounds.width - Self.inset - parts[row].reduce(0) { $0 + $1.width } : Self.inset
            for part in parts[row] { part.view.frame = NSRect(x: x, y: y, width: part.width, height: style.rowHeight); x += part.width }
            y += style.rowHeight
        }
        let text = empty.intrinsicContentSize
        empty.frame = NSRect(x: 0, y: (bounds.height - text.height) / 2, width: bounds.width, height: text.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        if case .strip(let ground, let dark) = style {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).addClip()
            NSColor(white: dark ? 0.88 : 0.22, alpha: 1).setFill(); bounds.fill()
            ground?.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            NSGraphicsContext.restoreGraphicsState()
        }
        guard isTargeted else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        NSColor.controlAccentColor.withAlphaComponent(0.15).setFill(); path.fill()
        NSColor.controlAccentColor.setStroke(); path.lineWidth = 2; path.stroke()
    }

    // MARK: 拖放
    /// 同一栏里拖没有作用（首版排不了先后），所以不亮、不收，也不画插入位置。
    func accepts(_ id: String?) -> Bool { id != nil && !tiles.contains { $0.app.id == id } }
    @discardableResult func drop(_ id: String?) -> Bool {
        isTargeted = false
        guard let id, accepts(id) else { return false }
        move(id, zone)
        return true
    }
    private func dragged(_ info: NSDraggingInfo) -> String? { info.draggingPasteboard.string(forType: AppTile.pasteboardType) }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { isTargeted = accepts(dragged(sender)); return isTargeted ? .move : [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { isTargeted ? .move : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { isTargeted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { isTargeted = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { drop(dragged(sender)) }
}
