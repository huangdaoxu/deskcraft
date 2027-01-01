#!/usr/bin/env bash
# 编译 MouseScroll。
#   ./build.sh              编译到 build/MouseScroll.app，只给这台 Mac 的芯片用
#   ./build.sh --install    编译并装到 /Applications
#   ./build.sh --package    编译成 Apple 芯片和 Intel 都能用的一份，打成 build/MouseScroll-版本号.zip，给别人下载用
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="MouseScroll"
BUNDLE_ID="com.local.MouseScroll"
VERSION="1.0.0"
MIN_MACOS="13.0"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
INSTALLED="/Applications/$APP_NAME.app"

# 中文系统说中文，其他说英文
SYSTEM_LANGUAGE="$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2s/[^A-Za-z-]//gp')"
say() { if [[ "$SYSTEM_LANGUAGE" == zh-Hans* ]]; then echo "$1"; else echo "$2"; fi; }

case "${1:-}" in
    "" | --install | --package) ;;
    *) say "用法：./build.sh [--install | --package]" "Usage: ./build.sh [--install | --package]" >&2; exit 2 ;;
esac

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp -R "$PROJECT_DIR"/lang/*.lproj "$RESOURCES_DIR/"

say "==> 1. 使用苹果自带 swiftc 编译源码..." "==> 1. Compiling with Apple's swiftc..."
# 一定要写明最低系统。不写的话，编译器按这台 Mac 的系统来，在老系统上打不开
if [[ "${1:-}" == "--package" ]]; then ARCHS=(arm64 x86_64); else ARCHS=("$(uname -m)"); fi
SLICES=()
for arch in "${ARCHS[@]}"; do
    swiftc -O -target "$arch-apple-macosx$MIN_MACOS" -o "$BUILD_DIR/$APP_NAME-$arch" "$PROJECT_DIR"/src/*.swift
    SLICES+=("$BUILD_DIR/$APP_NAME-$arch")
done
lipo -create "${SLICES[@]}" -output "$MACOS_DIR/$APP_NAME"
strip -x "$MACOS_DIR/$APP_NAME"
rm -f "${SLICES[@]}"

say "==> 2. 生成应用图标..." "==> 2. Drawing the app icon..."
ICONSET_DIR="$BUILD_DIR/$APP_NAME.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
swift -e '
import Cocoa

let iconsetDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (px, name) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let size = CGFloat(px)
    let rect = NSRect(x: size * 0.08, y: size * 0.08, width: size * 0.84, height: size * 0.84)
    let path = NSBezierPath(roundedRect: rect, xRadius: size * 0.2, yRadius: size * 0.2)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.16, green: 0.52, blue: 0.98, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.07, green: 0.31, blue: 0.78, alpha: 1.0)
    )!
    gradient.draw(in: path, angle: -90)

    if let sym = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: nil) {
        let cfg = NSImage.SymbolConfiguration(pointSize: size * 0.44, weight: .regular)
            .applying(.init(paletteColors: [.white]))
        if let styled = sym.withSymbolConfiguration(cfg) {
            let drawRect = NSRect(
                x: (size - styled.size.width) / 2,
                y: (size - styled.size.height) / 2,
                width: styled.size.width,
                height: styled.size.height
            )
            styled.draw(in: drawRect)
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    if let png = rep.representation(using: .png, properties: [:]) {
        try! png.write(to: URL(fileURLWithPath: "\(iconsetDir)/\(name)"))
    }
}
' "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

say "==> 3. 写入 Info.plist..." "==> 3. Writing Info.plist..."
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
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MIN_MACOS</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

say "==> 4. 签名..." "==> 4. Signing..."
if [[ "${1:-}" == "--package" ]]; then
    # 给别人下载的，只认这一份程序，别的程序冒充不了。代价是每次更新后要重新允许权限
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"
else
    # 自己编译自己用的，只认标识，重新编译后不用再允许一次权限。代价是本机上别的程序冒用这个标识，也会继承这个权限
    codesign --force --sign - --identifier "$BUNDLE_ID" --requirements "=designated => identifier \"$BUNDLE_ID\"" "$APP_BUNDLE"
fi

say "==> 编译完成: $APP_BUNDLE" "==> Built: $APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    say "==> 5. 安装到 $INSTALLED ..." "==> 5. Installing to $INSTALLED ..."
    # 先请正在运行的那份退出，最多等 5 秒
    running() { pgrep -x -U "$(id -u)" "$APP_NAME" >/dev/null; }
    if running; then
        for pid in $(pgrep -x -U "$(id -u)" "$APP_NAME"); do kill -TERM "$pid" 2>/dev/null || true; done
        for _ in $(seq 25); do running || break; sleep 0.2; done
    fi
    rm -rf "/Applications/MouseScroll.app"
    ditto "$APP_BUNDLE" "$INSTALLED"
    say "==> 安装完成: $INSTALLED" "==> Installed: $INSTALLED"
elif [[ "${1:-}" == "--package" ]]; then
    ZIP="$BUILD_DIR/$APP_NAME-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP"
    say "==> 打好包: $ZIP" "==> Packaged: $ZIP"
fi
