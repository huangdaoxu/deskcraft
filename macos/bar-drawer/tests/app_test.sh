#!/usr/bin/env bash
# 外壳的测试。只用临时目录里的假名单，不往菜单栏放图标，不弹窗，不装到 /Applications。约一分钟。
# 标着 [引擎] 的几项要正式引擎才能过；src/FoldEngine.swift 还是骨架时自动跳过。
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bardrawer-apptest.XXXXXX")"
TAG="$(basename "$WORK")" # 本次测试的进程命令行里都带着它，清理时只认这个
APP="$WORK/BarDrawer.app"
BIN="$APP/Contents/MacOS/BarDrawer"
cleanup() {
    for p in $(pgrep -f "$TAG" || true); do kill -9 "$p" 2>/dev/null || true; done
    [[ ! -d "$WORK/volume/BarDrawer.app" ]] || hdiutil detach "$WORK/volume" -force -quiet
    "$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
    rm -rf "$WORK"
}
trap cleanup EXIT

FAILED=0
LATER=()
expect() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then echo "通过 $name"; else echo "失败 $name"; FAILED=$((FAILED + 1)); fi; }
ENGINE=1
grep -q '【骨架】' src/FoldEngine.swift && ENGINE=0
engine() { if ((ENGINE)); then expect "[引擎] $1" "${@:2}"; else LATER+=("$1"); fi; }

# 刚编好的就直接用：build.sh 记下了它是用哪些源码编的，一个字没动就不再编
if [[ -s build/source.sum && "$(cat build/source.sum)" == "$(shasum build.sh src/*.swift lang/*/*)" ]]; then BUILDING=""; else ./build.sh >"$WORK/build.log" 2>&1 & BUILDING=$!; fi

# 和编译同时跑，结果最后再看
mkdir -p build/shots
cat > "$WORK/Check.swift" <<'EOF'
import AppKit
import Combine

@MainActor final class FoldEngine: ObservableObject {
    enum Phase { case needsFile, ready, unknownFormat }
    @Published var phase = Phase.ready
    @Published var isFolded = false
    @Published var settings = Settings()
    var calls: [String] = []
    var opensBelow = false, staged = false
    func primaryAction(all: Bool = false, byKey: Bool = false) { calls.append("click") }
    func fold() { calls.append("fold") }
    func unfold(all: Bool = false) { calls.append("unfold"); isFolded = false }
    func setEnabled(_ on: Bool) { settings.enabled = on }
    var broken = false // 要收的开关都失灵了
    func canToggle(all: Bool = false) -> Bool {
        phase == .ready && settings.enabled && !broken && !(settings.arrangement.fold + (all ? settings.arrangement.never : [])).isEmpty
    }
}
enum SettingsPage { case arrange, reveal, general }
@MainActor enum Windows { static func showSettings(_ engine: FoldEngine, page: SettingsPage = .arrange) {} }
@MainActor enum Curtain { static func setHandle(folded: Bool, problem: Bool, disabled: Bool) {} }
@MainActor enum Shelf {
    static var anchor: () -> NSRect? = { nil }, changed: () -> Void = {}, stepAside: (Bool) -> Void = { _ in }, darkInk: () -> Bool? = { nil }, isOpen = false, opened = 0
    static func guessInk() {}
    static func open(_ engine: FoldEngine) { opened += 1 }
}

@main @MainActor struct Check {
    static var failed = 0
    static func check(_ name: String, _ ok: Bool) { print(ok ? "通过" : "失败", name); if !ok { failed += 1 } }
    static func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    static func main() {
        _ = NSApplication.shared
        let e = FoldEngine()
        func menu() -> [String] { Handle.menu(for: e, target: nil).items.map { $0.isSeparatorItem ? "—" : $0.title + ($0.isEnabled ? "" : "（灰）") } }
        check("菜单的项目和顺序", menu() == ["收起（灰）", "排列图标…", "折栏设置…", "—", "暂停折栏", "—", "退出折栏（图标会全部放回）"])
        e.settings.arrangement.fold = ["com.example.chat"]; e.isFolded = true
        check("收起时菜单第一项是「展开」", menu().first == "展开" && Handle.state(of: e).contains("已收起"))
        e.isFolded = false; e.settings.enabled = false
        check("暂停中：菜单能继续", menu().first == "收起（灰）" && menu().contains("继续折栏") && Handle.state(of: e).contains("暂停"))
        e.settings.enabled = true; e.phase = .needsFile
        check("没有开关文件：说清楚", Handle.state(of: e).contains("开关文件"))
        e.phase = .ready; e.broken = true
        check("要收的都失灵了：说收不了", Handle.state(of: e).contains("收不了"))
        e.broken = false; e.settings.arrangement.never = ["com.example.mail"]; e.settings.arrangement.fold = []; e.isFolded = true
        check("只有始终隐藏的：提示按 ⌥", Handle.state(of: e).contains("⌥"))
        e.settings.arrangement.fold = ["com.example.chat"]; e.settings.arrangement.never = []; e.isFolded = false

        let screen = NSScreen.screens[0].frame
        let onBar = NSPoint(x: screen.midX, y: screen.maxY), below = NSPoint(x: screen.midX, y: screen.midY)
        var pointer = onBar
        let triggers = Triggers(engine: e)
        triggers.mouse = { pointer }
        func move(_ p: NSPoint) { pointer = p; triggers.moved(to: p) }
        check("快捷键默认注册", triggers.hotKey != nil)
        e.settings.hotKey = false
        check("关掉快捷键就注销", triggers.hotKey == nil)
        e.settings.hotKey = true
        check("打开后重新注册", triggers.hotKey != nil)
        e.settings.hotKey = false
        e.isFolded = true
        check("没开悬停：收起时也不监听", triggers.monitor == nil)
        e.settings.hover = true
        check("开了悬停并且收起：才监听", triggers.monitor != nil)
        move(onBar); wait(0.7)
        check("刚收起时鼠标就在菜单栏上：不马上又展开", e.calls.isEmpty)
        move(below); move(onBar); wait(0.2); move(below); wait(0.5)
        check("不满 0.5 秒就离开：不展开", e.calls.isEmpty)
        move(onBar); wait(0.8)
        check("停满 0.5 秒：展开", e.calls == ["unfold"])
        check("展开后撤掉监听", triggers.monitor == nil)
        e.isFolded = true; e.opensBelow = true; e.calls = []
        move(below); move(onBar); wait(0.8)
        check("在下方弹出时：停满半秒弹出那一条，菜单栏不动", e.calls.isEmpty && Shelf.opened == 1)

        // 图标：四种状态 × 浅色深色菜单栏，放大 8 倍。上色和暂停时的变淡是照系统的样子模拟的
        let shots = URL(fileURLWithPath: CommandLine.arguments[1])
        let states = [("folded", true, false, false), ("expanded", false, false, false), ("paused", false, false, true), ("problem", false, true, false)]
        let looks = [("light", NSColor(white: 0.92, alpha: 1), NSColor.black), ("dark", NSColor(white: 0.17, alpha: 1), NSColor.white)]
        func cell(_ state: (String, Bool, Bool, Bool), _ look: (String, NSColor, NSColor), at origin: NSPoint) {
            look.1.setFill()
            NSRect(x: origin.x, y: origin.y, width: 26, height: 24).fill()
            let glyph = NSRect(x: origin.x + 4, y: origin.y + 4, width: 18, height: 16)
            let context = NSGraphicsContext.current!.cgContext
            context.saveGState()
            context.setAlpha(state.3 ? 0.35 : 0.85)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            Handle.image(folded: state.1, problem: state.2).draw(in: glyph)
            look.2.set()
            glyph.fill(using: .sourceAtop)
            context.endTransparencyLayer()
            context.restoreGState()
        }
        func png(_ name: String, _ size: NSSize, _ draw: () -> Void) {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 8, pixelsHigh: Int(size.height) * 8, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            draw()
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: shots.appendingPathComponent(name))
        }
        for look in looks { for state in states { png("icon-\(state.0)-\(look.0).png", NSSize(width: 26, height: 24)) { cell(state, look, at: .zero) } } }
        png("icons.png", NSSize(width: 26 * 4, height: 24 * 2)) {
            for (row, look) in looks.enumerated() { for (column, state) in states.enumerated() { cell(state, look, at: NSPoint(x: column * 26, y: (1 - row) * 24)) } }
        }
        exit(failed == 0 ? 0 : 1)
    }
}
EOF
{ swiftc -parse-as-library src/Handle.swift src/Triggers.swift src/Model.swift "$WORK/Check.swift" -o "$WORK/check" &&
    "$WORK/check" "$ROOT/build/shots"; } >"$WORK/check.log" 2>&1 & CHECKING=$!

[[ -z "$BUILDING" ]] || wait "$BUILDING" || { cat "$WORK/build.log"; exit 1; }
expect "编译没有警告" bash -c "test -e build/compile.log && ! grep -q 'warning:' build/compile.log"
expect "产物不超过 2 MB" test "$(du -sk build/BarDrawer.app | cut -f1)" -le 2048
cp -R build/BarDrawer.app "$APP"

# ---------- 下面跑编译好的程序 ----------
# 假名单：两个假 App。参数是两个开关的初始值 true / false
fake() {
    local file="$1" inner="$1.inner" pair
    {
        echo '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><array>'
        for pair in "com.example.chat $2" "com.example.vpn $3"; do
            set -- $pair
            echo "<dict><key>bundle</key><dict><key>_0</key><string>$1</string></dict></dict>"
            echo "<dict><key>isAllowed</key><$2/><key>menuItemLocations</key><array><dict><key>bundle</key><dict><key>_0</key><string>$1</string></dict></dict></array></dict>"
        done
        echo '</array></plist>'
    } >"$inner"
    plutil -convert binary1 "$inner"
    printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>trackedApplications</key><data>%s</data></dict></plist>' "$(base64 -i "$inner")" >"$file"
    plutil -convert binary1 "$file"
}
# 两个开关现在的值。live 是系统偏好服务里的（立刻生效的那份），disk 是磁盘文件
switches() {
    local src="$F"
    if [[ $1 == live ]]; then src="$WORK/read.plist"; defaults export "${F%.plist}" "$src"; fi
    plutil -extract trackedApplications raw -o - "$src" | base64 --decode >"$WORK/read.inner"
    echo "$(plutil -extract 1.isAllowed raw -o - "$WORK/read.inner") $(plutil -extract 3.isAllowed raw -o - "$WORK/read.inner")"
}
are() { [[ "$(switches "$1")" == "$2" ]]; }
new() { # 一个新的 home。new 名字 [chat开关] [vpn开关]
    H="$WORK/$1"; F="$H/list.plist"; OUT="$H/out"; mkdir -p "$H"
    fake "$F" "${2:-true}" "${3:-true}"
    echo '{"welcomed":true,"autoFold":0,"hotKey":false,"arrangement":{"keep":[],"fold":["com.example.chat"],"never":["com.example.vpn"]}}' >"$H/settings.json"
}
owe() { echo '{"com.example.chat":[],"com.example.vpn":[]}' >"$H/ledger.json"; }
waitfor() { local end=$((SECONDS + $1)); shift; while ! "$@" >/dev/null 2>&1; do ((SECONDS < end)) || return 1; sleep 0.05; done; }
start() { rm -f "$OUT"; "$BIN" --home "$H" --file "$F" --no-bar >"$OUT" 2>&1 & PID=$!; waitfor 10 grep -q 就绪 "$OUT" || { echo "启动失败："; cat "$OUT"; }; sleep 0.2; }
# 有没有不属于本次测试的折栏进程
others() { local p; for p in $(pgrep -x BarDrawer); do [[ "$(ps -o args= -p "$p")" == *"$TAG"* ]] || return 0; done; return 1; }
stop() { kill -TERM "$PID" 2>/dev/null; waitfor 20 gone "$PID" || kill -9 "$PID"; wait "$PID" 2>/dev/null; }
cli() { "$BIN" "$@" --home "$H" --file "$F" -AppleLanguages "(${SPEAK:-zh-Hans})"; } # 核对的是中文提示，英文系统上也要说中文
gone() { ! kill -0 "$1" 2>/dev/null; }
windows() { [[ $(grep -c '打开.*窗口' "$OUT") -ge $1 ]]; }
has_ledger() { [[ -e "$H/ledger.json" ]]; }
no_ledger() { [[ ! -e "$H/ledger.json" ]]; }
no_procs() { ! pgrep -f "$H/" >/dev/null; }
paused() { grep -q '"enabled" : false' "$H/settings.json" && grep -q com.example.chat "$H/settings.json"; }
untouched() { ! grep -q '"enabled"' "$H/settings.json"; }
folded() { waitfor 10 has_ledger && waitfor 5 are live "false false"; }

# 编译脚本里的 stop_old。函数里的 pgrep 换成只认这个 home 的进程；INSTALLED 换成一个带上测试参数的假安装
stop_old_here() (
    set -euo pipefail
    pgrep() { local p found=1; for p in $(command pgrep "$@" || true); do [[ "$(ps -o args= -p "$p")" == *"$H"* ]] && { echo "$p"; found=0; }; done; return $found; }
    APP_NAME=BarDrawer INSTALLED="$H/installed/BarDrawer.app" APP_BUNDLE="$APP" LEDGER="$H/ledger.json"
    eval "$(sed -n -e '/^SYSTEM_LANGUAGE=/p' -e '/^say()/p' -e '/^owing()/p' -e '/^running()/p' -e '/^stop_old()/,/^}/p' "$ROOT/build.sh")"
    stop_old
)
# 每个用例都先写好它：函数万一走到「先放回」，也只会用这次的 home 和假名单
wrap() { # wrap [脚本内容]
    local at="$H/installed/BarDrawer.app/Contents/MacOS"
    mkdir -p "$at"
    printf '#!/bin/sh\n%s\n' "${1:-exec \"$BIN\" \"\$@\" --home \"$H\" --file \"$F\"}" >"$at/BarDrawer"
    chmod +x "$at/BarDrawer"
}

echo "== 单实例"
new single; start
expect "没有 Dock 图标" bash -c "lsappinfo info \"\$(lsappinfo find pid=$PID)\" | grep -q 'type=\"UIElement\"'"
before=$(grep -c '打开.*窗口' "$OUT")
"$BIN" --home "$H" --file "$F" --no-bar >"$H/second" 2>&1 & SECOND=$!
expect "第二份自己退出" waitfor 5 gone "$SECOND"
wait "$SECOND"; code=$?
expect "第二份退出码是 0" test "$code" = 0
expect "第一份收到通知，打开窗口" waitfor 5 windows $((before + 1))
expect "第一份还在运行" kill -0 "$PID"
if others; then
    echo "跳过 再次打开 App 时打开窗口（另有折栏在运行，怕打扰到它）"
else
    before=$(grep -c '打开.*窗口' "$OUT")
    # 参数故意换一个 home：系统要是另开了一份，它通知不到第一份，这项就会失败
    open -g "$APP" --args --home "$WORK/elsewhere" --file "$F" --no-bar
    expect "再次打开 App 时打开窗口（applicationShouldHandleReopen）" waitfor 8 windows $((before + 1))
fi
stop

# 这两项都要等满 20 秒，先放到后台，最后看结果。要等上面测完再开始：它们也会打开同一个 App，
# 系统会把「再次打开」发给它们。
(
    new broken; owe
    printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>trackedApplications</key><data>%s</data></dict></plist>' "$(echo '{ a = 1; }' | base64)" >"$F"
    shasum "$F" >"$H/before"
    cli restore >"$H/restore.log"; echo $? >"$H/code"
) & BROKEN=$!
(new stuck; owe; wrap "exit 1"; stop_old_here >/dev/null 2>&1; echo $? >"$H/code") & STUCK=$!

echo "== 还在安装窗口里就打开"
new installer
mkdir "$WORK/disk"; cp -R "$APP" "$WORK/disk/"
hdiutil makehybrid -hfs -quiet -o "$WORK/install.dmg" "$WORK/disk" 2>/dev/null
hdiutil attach "$WORK/install.dmg" -nobrowse -readonly -mountpoint "$WORK/volume" >/dev/null 2>&1
"$WORK/volume/BarDrawer.app/Contents/MacOS/BarDrawer" --home "$H" --file "$F" --no-bar >"$OUT" 2>&1 & PID=$!
expect "请用户先拖进「应用程序」，然后退出" waitfor 10 gone "$PID"
expect "  提示说了" grep -qx 请用户先拖进应用程序 "$OUT"
expect "  没有开始干活" test "$(grep -c 就绪 "$OUT") $(switches disk)" = "0 true true"
gone "$PID" || kill -9 "$PID"; wait "$PID" 2>/dev/null

echo "== 正常退出"
for sig in TERM INT HUP; do
    new "sig$sig"; start
    kill -"$sig" "$PID"
    expect "SIG$sig 后退出" waitfor 10 gone "$PID"
    wait "$PID"; code=$?
    expect "  是正常退出，不是被信号打死" test "$code" = 0
done
new twice; start
kill -TERM "$PID"; kill -TERM "$PID" 2>/dev/null
expect "连发两次 SIGTERM 也能退出" waitfor 10 gone "$PID"
wait "$PID"; code=$?
expect "  退出码是 0" test "$code" = 0

new quit; start
((ENGINE)) && folded
engine "启动后按设置收起" are live "false false"
engine "锁只有主程序拿着，看门狗没有继承" test "$(lsof -t "$H/lock" | tr '\n' ' ')" = "$PID "
stop
engine "SIGTERM 退出时图标放回（已写进磁盘）" are disk "true true"
engine "  账本销掉" no_ledger

echo "== fold / unfold 命令"
new command; echo '{"welcomed":true,"autoFold":0,"hotKey":false,"style":"inBar","arrangement":{"keep":[],"fold":["com.example.chat"],"never":["com.example.vpn"]}}' >"$H/settings.json"
expect "没在运行时说一声，退出码非 0" bash -c "! '$BIN' unfold --home '$H' --file '$F'"
start; folded
cli unfold; expect "unfold：放回来，始终隐藏的不动" waitfor 5 are live "true false"
cli fold; expect "fold：收起" waitfor 5 are live "false false"
stop

echo "== 强杀"
new crash; start
((ENGINE)) && folded
ms() { perl -MTime::HiRes=time -e 'printf "%d", time * 1000'; }
kill -9 "$PID"; died=$(ms); wait "$PID" 2>/dev/null
if ((ENGINE)); then
    waitfor 5 are live "true true"; took=$(($(ms) - died))
    engine "SIGKILL 后看门狗在 1 秒内放回（$took 毫秒）" test "$took" -lt 1000
    engine "  确认写进磁盘后销账" waitfor 20 no_ledger
    engine "  磁盘上的开关是开着的" are disk "true true"
else
    engine "SIGKILL 后看门狗在 1 秒内放回" false
fi
new relaunch; start; kill -9 "$PID"; wait "$PID" 2>/dev/null; start
expect "被强杀后能马上重新启动（锁没有残留）" kill -0 "$PID"
stop

echo "== restore：没有账"
new none
out="$(cli restore)"; code=$?
expect "说没有要放回的，退出码 0" test "$code" = 0 -a "$out" = "没有要放回的图标。"
expect "  没改设置，也没启动 App" bash -c "! grep -q enabled '$H/settings.json' && [ ! -e '$H/lock' ]"
for lang in en ja; do expect "  系统语言是 ${lang}：说英文" test "$(SPEAK=$lang cli restore)" = "No icons to put back."; done

echo "== restore：App 没在运行"
new off false false; owe
cli restore >"$H/restore.log"; code=$?
expect "退出码 0" test "$code" = 0
expect "  开关放回（已写进磁盘）" are disk "true true"
expect "  账本销掉" no_ledger
expect "  记成暂停，排列保留" paused
expect "  打开来放回的那一份自己退出了" waitfor 5 no_procs
new keep false false; owe
cli restore --keep-settings >"$H/restore.log"; code=$?
expect "--keep-settings：照样放回，设置不动" test "$code" = 0 -a "$(switches disk)" = "true true"
expect "  没有记成暂停" untouched

echo "== restore：App 在运行"
new on; start
if ((ENGINE)); then folded; else owe; fi
cli restore >"$H/restore.log"; code=$?
expect "请运行中的 App 退出" waitfor 1 gone "$PID"
expect "  记成暂停" paused
engine "开关放回" are disk "true true"
engine "账本销掉，退出码 0" test "$code" = 0 -a ! -e "$H/ledger.json"
wait "$PID" 2>/dev/null

echo "== 编译脚本里「先放回再替换」那一步（只调这个函数，不安装也不卸载）"
new run; wrap; start
expect "App 在运行：让它退出，返回成功" stop_old_here
expect "  进程确实没了" waitfor 1 gone "$PID"
wait "$PID" 2>/dev/null
new owed false false; owe; wrap
expect "App 没在运行、账本还在：先放回，返回成功" stop_old_here
expect "  开关放回，设置没改" test "$(switches disk)" = "true true" -a ! -e "$H/ledger.json"
expect "  没有记成暂停" untouched

echo "== 放不回来的时候（刚才在后台等满了 20 秒）"
wait "$BROKEN" "$STUCK"
expect "stop_old 返回失败，安装和卸载会停在这里" test "$(cat "$WORK/stuck/code")" != 0
H="$WORK/broken"; F="$H/list.plist"
expect "restore 退出码非 0" test "$(cat "$H/code")" != 0
expect "  告诉用户去系统设置手动打开" grep -q "系统设置 → 菜单栏" "$H/restore.log"
expect "  列出还记在账上的" grep -q com.example.chat "$H/restore.log"
expect "  账本还在" has_ledger
expect "  名单一个字节都没动" shasum -c "$H/before"

echo "== 菜单、点击、快捷键、悬停、图标（假引擎）"
wait "$CHECKING" || FAILED=$((FAILED + 1))
cat "$WORK/check.log"
sips -s format png build/BarDrawer.app/Contents/Resources/AppIcon.icns --out build/shots/appicon.png >/dev/null
# 访达和系统设置里看到的，是系统处理过的图标。它认不出圆角方块时，会在外面套一圈灰底：每种大小，最外面一圈都得是蓝的
cat > "$WORK/icon.swift" <<'EOF'
import AppKit
let icon = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1])
for size in [16, 32, 64, 128, 256] {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    let px = c.data!.assumingMemoryBound(to: UInt8.self), row = size / 2 * size * 4
    // 正中那一行，从左往右第一个不透明的点
    guard let x = (0..<size / 2).first(where: { px[row + $0 * 4 + 3] > 230 }) else { print("\(size) 点：什么都没画"); exit(1) }
    let r = Int(px[row + x * 4]), b = Int(px[row + x * 4 + 2])
    print("\(size) 点：最外面红 \(r) 蓝 \(b)")
    guard b - r > 60 else { exit(1) }
}
EOF
swiftc "$WORK/icon.swift" -o "$WORK/icon"
expect "应用图标在每种大小下，系统都没有套灰底" "$WORK/icon" "$APP"
echo "图标 PNG 在 build/shots/（icons.png 是总览，appicon.png 是应用图标）"

echo "== 收尾"
leftovers() { ! pgrep -f "$TAG/" >/dev/null; }
expect "没有残留进程" waitfor 10 leftovers
if ((${#LATER[@]})); then
    echo "引擎还是骨架，下面 ${#LATER[@]} 项等合并后再跑："
    printf '  [引擎] %s\n' "${LATER[@]}"
fi
if ((FAILED)); then echo "$FAILED 项失败"; exit 1; fi
echo "能跑的全部通过"
