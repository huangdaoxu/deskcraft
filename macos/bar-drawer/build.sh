#!/usr/bin/env bash
# 编译折栏。
#   ./build.sh              编译到 build/BarDrawer.app
#   ./build.sh --install    编译并装到 /Applications（先让旧版放回图标）
#   ./build.sh --package    编译并打成 build/BarDrawer-版本号.zip，给别人下载用
#   ./build.sh --uninstall  卸载（先放回图标）
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="BarDrawer"
BUNDLE_ID="com.local.BarDrawer"
VERSION="0.1.2"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
INSTALLED="/Applications/BarDrawer.app"
LEDGER="${HOME:?}/Library/Application Support/BarDrawer/ledger.json"

# 中文系统说中文，其他说英文
SYSTEM_LANGUAGE="$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2s/[^A-Za-z-]//gp')"
say() { if [[ "$SYSTEM_LANGUAGE" == zh-Hans* ]]; then echo "$1"; else echo "$2"; fi; }

case "${1:-}" in
    "" | --install | --package | --uninstall) ;;
    *) say "用法：./build.sh [--install | --package | --uninstall]" "Usage: ./build.sh [--install | --package | --uninstall]" >&2; exit 2 ;;
esac

# 账本里还有东西，就是还有图标没放回来
owing() { [[ -f "$LEDGER" && "$(tr -d '[:space:]' < "$LEDGER")" != "{}" ]]; }
running() { pgrep -x -U "$(id -u)" "$APP_NAME" >/dev/null; }

# 让旧版放回图标并退出。做不到就返回失败，调用的地方不能再替换或删除 App。
stop_old() {
    local pid app="$INSTALLED"
    if running; then
        say "==> 请正在运行的折栏放回图标并退出..." "==> Asking the running BarDrawer to put the icons back and quit..."
        for pid in $(pgrep -x -U "$(id -u)" "$APP_NAME"); do
            # 看门狗不用动它，主程序退出后它自己会走
            [[ "$(ps -o args= -p "$pid")" == *" --watch "* ]] || kill -TERM "$pid" 2>/dev/null || true
        done
    elif owing; then
        say "==> 上次有图标没放回来，先放回..." "==> Some icons were not put back last time. Putting them back first..."
        [[ -x "$app/Contents/MacOS/$APP_NAME" ]] || app="$APP_BUNDLE"
        "$app/Contents/MacOS/$APP_NAME" restore --keep-settings || true
    fi
    for _ in $(seq 100); do # 最多 20 秒
        running || owing || return 0
        sleep 0.2
    done
    say "没能确认图标都放回来了（折栏还没退出，或者账本还在），App 原样保留。" "Couldn't confirm that all icons are back (BarDrawer hasn't quit, or its ledger is still there). The app was left as it is." >&2
    say "请打开「系统设置 → 菜单栏」，把没出现的图标手动打开。账本在：$LEDGER" "Open System Settings > Menu Bar and turn on any icon that is missing. The ledger is at: $LEDGER" >&2
    return 1
}

if [[ "${1:-}" == "--uninstall" ]]; then
    stop_old || exit 1
    if [[ -x "$INSTALLED/Contents/MacOS/$APP_NAME" ]]; then
        "$INSTALLED/Contents/MacOS/$APP_NAME" --remove-login-item ||
            say "登录项没能取消，请到「系统设置 → 通用 → 登录项与扩展」里删掉。" "Couldn't remove the login item. Remove it in System Settings > General > Login Items & Extensions."
    fi
    rm -rf "/Applications/BarDrawer.app"
    rm -rf "${HOME:?}/Library/Application Support/BarDrawer"
    defaults delete com.local.BarDrawer >/dev/null 2>&1 || true
    say "==> 卸载完成。" "==> Uninstalled."
    exit 0
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp -R "$PROJECT_DIR"/lang/*.lproj "$RESOURCES_DIR/"

# 测试用额外编译参数（如 SWIFTC_FLAGS="-D FAKE_NOTCH"）；正式打包禁止携带
EXTRA_FLAGS=()
if [[ -n "${SWIFTC_FLAGS:-}" ]]; then
    [[ "${1:-}" != "--package" ]] || { echo "正式打包不能带 SWIFTC_FLAGS" >&2; exit 2; }
    read -r -a EXTRA_FLAGS <<< "$SWIFTC_FLAGS"
fi

say "==> 1. 使用苹果自带 swiftc 编译源码..." "==> 1. Compiling with Apple's swiftc..."
swiftc \
    -O \
    -parse-as-library \
    -target arm64-apple-macosx27.0 \
    ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} \
    -o "$MACOS_DIR/$APP_NAME" \
    "$PROJECT_DIR"/src/*.swift
strip -x "$MACOS_DIR/$APP_NAME"

say "==> 2. 生成应用图标..." "==> 2. Drawing the app icon..."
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

say "==> 3. 写入 Info.plist..." "==> 3. Writing Info.plist..."
# 两种界面语言，别的语言的系统看到英文。显示名「折栏」写在 lang/zh-Hans.lproj/InfoPlist.strings 里。
# 访达只有在这里的名字和文件名一致时才用本地化名字
cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array><string>en</string><string>zh-Hans</string></array>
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
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>27.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

say "==> 4. 签名..." "==> 4. Signing..."
if [[ -n "${SIGN_ID:-}" ]]; then # 有证书的话：SIGN_ID=证书名 ./build.sh
    codesign --force --sign "$SIGN_ID" --identifier "$BUNDLE_ID" "$APP_BUNDLE"
elif [[ "${1:-}" == "--package" ]]; then
    # 给别人下载的，只认这一份程序，别的程序冒充不了。代价是每次更新后要重新允许权限
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"
else
    # 自己编译自己用的，只认标识，重新编译后不用再允许一次权限。代价是本机上别的程序冒用这个标识，也会继承这些权限
    codesign --force --sign - --identifier "$BUNDLE_ID" --requirements "=designated => identifier \"$BUNDLE_ID\"" "$APP_BUNDLE"
fi

say "==> 编译完成: $APP_BUNDLE" "==> Built: $APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    stop_old || exit 1
    say "==> 5. 安装到 $INSTALLED ..." "==> 5. Installing to $INSTALLED ..."
    rm -rf "/Applications/BarDrawer.app"
    ditto "$APP_BUNDLE" "$INSTALLED"
    say "==> 安装完成，在「应用程序」里打开折栏即可。" "==> Installed. Open BarDrawer from Applications."
elif [[ "${1:-}" == "--package" ]]; then
    ZIP="$BUILD_DIR/$APP_NAME-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP"
    say "==> 打好包: $ZIP" "==> Packaged: $ZIP"
fi
