// 安装窗口的样子：左边是 App，右边是「应用程序」，中间一个箭头，底下说明第一次打开会被拦。
//   layout <dmg 打开后的那个卷> <App 的文件名>
// 画一张背景图，再写一份 .DS_Store，访达打开这个卷时就照着摆。.DS_Store 是访达自己的格式，苹果没有公开，下面按它实际的样子写。
import AppKit

let volume = URL(fileURLWithPath: CommandLine.arguments[1]), app = CommandLine.arguments[2]
let size = NSSize(width: 600, height: 400), appSpot = NSPoint(x: 155, y: 160), folderSpot = NSPoint(x: 445, y: 160)

// MARK: 背景图

func picture(scale: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()

    let arrow = NSBezierPath(), y = size.height - appSpot.y
    arrow.move(to: NSPoint(x: 264, y: y)); arrow.line(to: NSPoint(x: 336, y: y))
    arrow.move(to: NSPoint(x: 314, y: y + 22)); arrow.line(to: NSPoint(x: 336, y: y)); arrow.line(to: NSPoint(x: 314, y: y - 22))
    arrow.lineWidth = 7; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    NSColor(white: 0.78, alpha: 1).setStroke(); arrow.stroke()

    let middle = NSMutableParagraphStyle(); middle.alignment = .center; middle.lineSpacing = 4
    let words = """
    第一次打开会被 macOS 拦下：到「系统设置 → 隐私与安全性」，往下找，点「仍要打开」
    macOS blocks the first launch: System Settings → Privacy & Security, scroll down, Open Anyway
    """
    words.draw(in: NSRect(x: 20, y: size.height - 330, width: size.width - 40, height: 44),
               withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: 0.4, alpha: 1), .paragraphStyle: middle])
    return rep
}

let folder = volume.appendingPathComponent(".background"), background = folder.appendingPathComponent("background.tiff")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
// 普通屏幕和视网膜屏幕各一张，放在同一个文件里
try NSBitmapImageRep.representationOfImageReps(in: [picture(scale: 1), picture(scale: 2)], using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue])!
    .write(to: background)

// MARK: .DS_Store

extension Data {
    /// 高位在前
    mutating func add(_ n: Int, bytes: Int = 4) { for i in (0..<bytes).reversed() { append(UInt8(truncatingIfNeeded: n >> (8 * i))) } }
    mutating func add(_ s: String) { append(contentsOf: s.utf8) }
    mutating func add(utf16 s: String) { for unit in s.utf16 { add(Int(unit), bytes: 2) } }
}

/// 访达用两种办法记背景图在哪：新的是系统的「书签」，老的是这种「别名」。两种都写上，新旧系统都找得到。
func alias(_ file: URL) throws -> Data {
    let disk = try volume.resourceValues(forKeys: [.volumeNameKey, .volumeCreationDateKey]), name = disk.volumeName!
    func id(_ url: URL) throws -> Int { try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as! Int }
    func since1904(_ date: Date) -> Int { Int(date.timeIntervalSince1970) + 2_082_844_800 }
    let diskMade = since1904(disk.volumeCreationDate!), fileMade = since1904(try file.resourceValues(forKeys: [.creationDateKey]).creationDate!)
    let parent = file.deletingLastPathComponent(), inside = parent.lastPathComponent + "/" + file.lastPathComponent

    var d = Data()
    func short(_ s: String, _ room: Int) { let text = Data(s.utf8.prefix(room - 1)); d.add(text.count, bytes: 1); d += text; d += Data(count: room - 1 - text.count) }
    func item(_ tag: Int, _ value: Data) { d.add(tag, bytes: 2); d.add(value.count, bytes: 2); d += value; if value.count % 2 == 1 { d.add(0, bytes: 1) } }
    func unicode(_ s: String) -> Data { var v = Data(); v.add(s.utf16.count, bytes: 2); v.add(utf16: s); return v }
    func number(_ n: Int, _ bytes: Int) -> Data { var v = Data(); v.add(n, bytes: bytes); return v }

    d.add(0); d.add(0, bytes: 2); d.add(2, bytes: 2) // 第二个数是总长，最后再填
    d.add(0, bytes: 2); short(name, 28); d.add(diskMade); d.add("H+"); d.add(5, bytes: 2) // 5：能推出的磁盘
    d.add(try id(parent)); short(file.lastPathComponent, 64); d.add(try id(file)); d.add(fileMade)
    d.add(0, bytes: 8); d.add(-1, bytes: 2); d.add(-1, bytes: 2); d.add(0); d += Data(count: 12)
    item(0, Data(parent.lastPathComponent.utf8))
    item(16, number(diskMade << 16, 8)); item(17, number(fileMade << 16, 8))
    item(1, number(try id(parent), 4)); item(2, Data((name + ":" + inside.replacingOccurrences(of: "/", with: ":")).utf8))
    item(14, unicode(file.lastPathComponent)); item(15, unicode(name))
    item(18, Data(("/" + inside).utf8)); item(19, Data(("/Volumes/" + name).utf8))
    d.add(-1, bytes: 2); d.add(0, bytes: 2)
    d.replaceSubrange(4..<6, with: number(d.count, 2))
    return d
}

func plist(_ values: [String: Any]) throws -> Data { try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) }
func spot(_ p: NSPoint) -> Data { var d = Data(); d.add(Int(p.x)); d.add(Int(p.y)); d.add(-1); d.add(0xFFFF_0000); return d }

var records: [(file: String, code: String, type: String, value: Data)] = [
    (".", "bwsp", "blob", try plist(["WindowBounds": "{{200, 200}, {\(Int(size.width)), \(Int(size.height))}}", "ShowToolbar": false, "ShowSidebar": false, "ContainerShowSidebar": false,
                                     "ShowStatusBar": false, "ShowPathbar": false, "ShowTabView": false])),
    (".", "icvl", "type", Data("icnv".utf8)),
    (".", "icvp", "blob", try plist(["viewOptionsVersion": 1, "arrangeBy": "none", "iconSize": 128.0, "textSize": 13.0, "labelOnBottom": true, "showIconPreview": true, "showItemInfo": false,
                                     "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
                                     "backgroundType": 2, "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0, "backgroundImageAlias": try alias(background)])),
    (".", "pBBk", "blob", try background.bookmarkData()),
    (".", "vSrn", "long", { var d = Data(); d.add(1); return d }()),
    (app, "Iloc", "blob", spot(appSpot)),
    ("Applications", "Iloc", "blob", spot(folderSpot)),
]
records.sort { ($0.file.lowercased(), $0.code) < ($1.file.lowercased(), $1.code) } // 访达按文件名排着找

var leaf = Data(); leaf.add(0); leaf.add(records.count)
for r in records {
    leaf.add(r.file.utf16.count); leaf.add(utf16: r.file); leaf.add(r.code); leaf.add(r.type)
    if r.type == "blob" { leaf.add(r.value.count) }
    leaf += r.value
}
precondition(leaf.count <= 4096, "一页装不下了")

// 文件分成几块，每块的大小是 2 的几次方：32 处是总账，2048 处是各块的位置，4096 处是上面那些记录
var summary = Data(); for n in [2, 0, records.count, 1, 4096] { summary.add(n) }
var index = Data(); index.add(3); index.add(0)
for n in [2048 | 11, 32 | 5, 4096 | 12] + [Int](repeating: 0, count: 253) { index.add(n) }
index.add(1); index.add(4, bytes: 1); index.add("DSDB"); index.add(1)
for power in 0..<32 { // 每种大小还空着哪一块
    if (6...10).contains(power) || (13...30).contains(power) { index.add(1); index.add(1 << power) } else { index.add(0) }
}
var store = Data(); store.add(1); store.add("Bud1"); for n in [2048, 2048, 2048] { store.add(n) }
store += Data(count: 4 + 8192 - store.count)
for (at, block) in [(32, summary), (2048, index), (4096, leaf)] { store.replaceSubrange(4 + at..<4 + at + block.count, with: block) }
try store.write(to: volume.appendingPathComponent(".DS_Store"))
