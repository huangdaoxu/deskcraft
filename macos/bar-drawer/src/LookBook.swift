// 图标在菜单栏上真实的样子，由后台拍下来（Stage.swift），下方那一条和排列页都用它。
import AppKit

/// 上次见到的存在本机，下次一打开就有。
@MainActor final class LookBook: ObservableObject {
    static let shared = LookBook()
    @Published private(set) var looks: [String: NSImage] = [:]
    /// 菜单栏上的字是深色还是浅色，由桌面背景决定。底色要跟着配，不然看不清。两种各存一套，换桌面时不用重拍
    @Published private(set) var darkInk = UserDefaults.standard.object(forKey: "darkInk") as? Bool ?? true
    /// 放出来也没多出东西的：在运行，但现在没有菜单栏图标。记下是什么时候看的
    @Published private(set) var blank: [String: Date] = [:]
    /// 每个样子的缩略图，用来在菜单栏的截图里认出它
    private(set) var faces: [String: Runs.Run] = [:]
    /// 上次去看它是什么时候。未读数这类会变，隔一阵就重看
    private var seen: [String: Double] = [:]
    private var home: URL?
    private var folder: URL? { home?.appendingPathComponent(darkInk ? "looks/dark" : "looks/light") }
    private var blankFile: URL? { home?.appendingPathComponent("looks/none.json") }

    func load(_ home: URL) {
        self.home = home
        if let blankFile, let data = try? Data(contentsOf: blankFile) { blank = (try? JSONDecoder().decode([String: Date].self, from: data)) ?? [:] }
        reload()
    }
    private func reload() {
        var found: [String: NSImage] = [:]; faces = [:]; seen = [:]
        for file in folder.flatMap({ try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }) ?? [] where file.pathExtension == "png" {
            guard let image = NSImage(contentsOf: file), image.size.width > 0, let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let id = file.deletingPathExtension().lastPathComponent
            found[id] = image; faces[id] = Runs(picture, scale: CGFloat(picture.width) / image.size.width).whole
        }
        looks = found
    }
    /// save：存到本机。实时画面一秒变两次，不存。
    func set(_ id: String, _ picture: CGImage, scale: CGFloat, save: Bool) {
        let size = NSSize(width: CGFloat(picture.width) / scale, height: CGFloat(picture.height) / scale)
        looks[id] = NSImage(cgImage: picture, size: size)
        guard save else { return }
        seen[id] = awakeTime(); faces[id] = Runs(picture, scale: scale).whole
        if blank.removeValue(forKey: id) != nil { saveBlank() }
        guard let folder else { return }
        let rep = NSBitmapImageRep(cgImage: picture); rep.size = size
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(id + ".png"), options: .atomic)
    }
    /// 去看了，没看到图标。以前见过的，照旧用以前的样子；sure：它自己也说没有图标，旧的就不要了。
    func missing(_ id: String, sure: Bool = false) {
        seen[id] = awakeTime()
        if sure, looks.removeValue(forKey: id) != nil { faces[id] = nil; if let folder { try? FileManager.default.removeItem(at: folder.appendingPathComponent(id + ".png")) } }
        if looks[id] == nil { blank[id] = Date(); saveBlank() }
    }
    private func saveBlank() {
        guard let blankFile else { return }
        try? FileManager.default.createDirectory(at: blankFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(blank).write(to: blankFile, options: .atomic)
    }
    /// 该重看了：有图标的 20 秒，没图标的 10 分钟
    func isOld(_ id: String) -> Bool { blank[id].map { Date().timeIntervalSince($0) > 600 } ?? (awakeTime() - (seen[id] ?? -.infinity) > 20) }
    /// 桌面背景换了，字的颜色也变了：换另一套
    func ink(dark: Bool) {
        guard dark != darkInk else { return }
        UserDefaults.standard.set(dark, forKey: "darkInk"); darkInk = dark; reload()
    }
}
