#!/usr/bin/env bash
# 编译折栏。
#   ./build.sh              编译到 build/BarDrawer.app
#   ./build.sh --install    编译并装到 /Applications（先让旧版放回图标）
#   ./build.sh --uninstall  卸载（先放回图标）
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="BarDrawer"
BUNDLE_ID="com.local.BarDrawer"
VERSION="0.1.0"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
INSTALLED="/Applications/BarDrawer.app"
LEDGER="${HOME:?}/Library/Application Support/BarDrawer/ledger.json"

case "${1:-}" in
    "" | --install | --uninstall) ;;
    *) echo "用法：./build.sh [--install | --uninstall]" >&2; exit 2 ;;
esac

# 账本里还有东西，就是还有图标没放回来
owing() { [[ -f "$LEDGER" && "$(tr -d '[:space:]' < "$LEDGER")" != "{}" ]]; }
running() { pgrep -x -U "$(id -u)" "$APP_NAME" >/dev/null; }

# 让旧版放回图标并退出。做不到就返回失败，调用的地方不能再替换或删除 App。
stop_old() {
    local pid app="$INSTALLED"
    if running; then
        echo "==> 请正在运行的折栏放回图标并退出..."
        for pid in $(pgrep -x -U "$(id -u)" "$APP_NAME"); do
            # 看门狗不用动它，主程序退出后它自己会走
            [[ "$(ps -o args= -p "$pid")" == *" --watch "* ]] || kill -TERM "$pid" 2>/dev/null || true
        done
    elif owing; then
        echo "==> 上次有图标没放回来，先放回..."
        [[ -x "$app/Contents/MacOS/$APP_NAME" ]] || app="$APP_BUNDLE"
        "$app/Contents/MacOS/$APP_NAME" restore --keep-settings || true
    fi
    for _ in $(seq 100); do # 最多 20 秒
        running || owing || return 0
        sleep 0.2
    done
    echo "没能确认图标都放回来了（折栏还没退出，或者账本还在），App 原样保留。" >&2
    echo "请打开「系统设置 → 菜单栏」，把没出现的图标手动打开。账本在：$LEDGER" >&2
    return 1
}

if [[ "${1:-}" == "--uninstall" ]]; then
    stop_old || exit 1
    if [[ -x "$INSTALLED/Contents/MacOS/$APP_NAME" ]]; then
        "$INSTALLED/Contents/MacOS/$APP_NAME" --remove-login-item ||
            echo "登录项没能取消，请到「系统设置 → 通用 → 登录项」里删掉。"
    fi
    rm -rf "/Applications/BarDrawer.app"
    rm -rf "${HOME:?}/Library/Application Support/BarDrawer"
    defaults delete com.local.BarDrawer >/dev/null 2>&1 || true
    echo "==> 卸载完成。"
    exit 0
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR/zh-Hans.lproj"

echo "==> 1. 使用苹果自带 swiftc 编译源码..."
swiftc \
    -O \
    -parse-as-library \
    -target arm64-apple-macosx27.0 \
    -o "$MACOS_DIR/$APP_NAME" \
    "$PROJECT_DIR"/src/*.swift
strip -x "$MACOS_DIR/$APP_NAME"

echo "==> 2. 生成应用图标..."
ICONSET_DIR="$BUILD_DIR/$APP_NAME.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
swift -e '
import Cocoa

let dir = CommandLine.arguments[1]
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        // 都按 1024 的画布画，再缩到要的大小
        let zoom = NSAffineTransform()
        zoom.scale(by: CGFloat(px) / 1024)
        zoom.concat()
        let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
        NSGradient(starting: NSColor(srgbRed: 0.38, green: 0.67, blue: 0.98, alpha: 1),
                   ending: NSColor(srgbRed: 0.15, green: 0.35, blue: 0.78, alpha: 1))!.draw(in: tile, angle: -90)
        // 白色的折栏图案，和菜单栏上收起时一样（18×16 的坐标，y 向下）
        let unit: CGFloat = 36
        let glyph = NSAffineTransform()
        glyph.translateX(by: 512 - 9 * unit, yBy: 512 + 6.8 * unit)
        glyph.scaleX(by: unit, yBy: -unit)
        glyph.concat()
        NSColor.white.set()
        let bar = NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 14, height: 4.5), xRadius: 1.6, yRadius: 1.6)
        bar.lineWidth = 1.3
        bar.stroke()
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 9, y: 8))
        arrow.line(to: NSPoint(x: 16, y: 8))
        arrow.line(to: NSPoint(x: 12.5, y: 12.2))
        arrow.close()
        arrow.fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(points)x\(points)\(suffix).png"))
    }
}
' "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "==> 3. 写入 Info.plist..."
# 显示名「折栏」写在 InfoPlist.strings 里。访达只有在这里的名字和文件名一致时才用本地化名字
cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh-Hans</string>
    <key>CFBundleLocalizations</key>
    <array><string>zh-Hans</string></array>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>LSHasLocalizedDisplayName</key>
    <true/>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>27.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF
printf '"CFBundleName" = "折栏";\n"CFBundleDisplayName" = "折栏";\n' > "$RESOURCES_DIR/zh-Hans.lproj/InfoPlist.strings"

echo "==> 4. 本地自签名..."
# 没有开发者证书时，默认的身份会随每次编译变化，「系统与App保护覆盖」就得重新允许。这里改成只认标识。
# 代价是：本机上别的程序冒用这个标识，也会继承这个权限。有证书的话，用 SIGN_ID=证书名 ./build.sh 更稳妥。
if [[ -n "${SIGN_ID:-}" ]]; then
    codesign --force --sign "$SIGN_ID" --identifier "$BUNDLE_ID" "$APP_BUNDLE"
else
    codesign --force --sign - --identifier "$BUNDLE_ID" --requirements "=designated => identifier \"$BUNDLE_ID\"" "$APP_BUNDLE"
fi

echo "==> 编译完成: $APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    stop_old || exit 1
    echo "==> 5. 安装到 $INSTALLED ..."
    rm -rf "/Applications/BarDrawer.app"
    ditto "$APP_BUNDLE" "$INSTALLED"
    echo "==> 安装完成，在「应用程序」里打开折栏即可。"
fi
