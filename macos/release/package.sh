#!/usr/bin/env bash
# 给编好的 App 签名，打成给别人下载的 dmg。各个工具的 build.sh --package 都调用它。
#   package.sh <App> <标识> <版本号>     放在 App 旁边，最后一行打印 dmg 的位置
#
# 每一版都用同一张证书（certificate.pem）签，macOS 才认得新旧版本是同一个 App，更新后权限还在。
# 证书是自己做的，不是苹果发的，所以第一次打开还是要用户放行。
# 私钥在 GitHub 的 Secrets 里，叫 SIGNING_KEY。没有它就只能临时签名，文件名带上 unsigned，发布时找不到要发的文件，会停下。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$1" ID="$2" VERSION="$3"
NAME="$(basename "$APP" .app)"
DMG="$(cd "$(dirname "$APP")" && pwd)/$NAME-$VERSION"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/package.XXXXXX")" KEYCHAIN="" VOLUME=""
cleanup() {
    [[ -z "$VOLUME" ]] || hdiutil detach "$VOLUME" -force -quiet || true
    [[ -z "$KEYCHAIN" ]] || security delete-keychain "$KEYCHAIN" || true
    rm -rf "$WORK"
}
trap cleanup EXIT

if [[ -n "${SIGNING_KEY:-}" ]]; then
    # 私钥放进一个临时的钥匙串，签完就删。partition-list 那句是让 codesign 用它时不弹框
    pass="$(uuidgen)" KEYCHAIN="$WORK/signing.keychain-db"
    /usr/bin/openssl pkcs12 -export -inkey /dev/stdin -in "$HERE/certificate.pem" -name DeskCraft -out "$WORK/identity.p12" -passout "pass:$pass" <<<"$SIGNING_KEY"
    unset SIGNING_KEY
    security create-keychain -p "$pass" "$KEYCHAIN"
    security set-keychain-settings "$KEYCHAIN"
    security unlock-keychain -p "$pass" "$KEYCHAIN"
    security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$pass" -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$KEYCHAIN" >/dev/null
    # 老一点的 macOS 只在搜索列表里找证书，先加进去。删掉钥匙串时，它会自己从列表里消失
    security list-keychains -d user | xargs security list-keychains -d user -s "$KEYCHAIN"
    codesign --force --sign DeskCraft --keychain "$KEYCHAIN" --identifier "$ID" --timestamp=none "$APP"
    codesign --verify --strict -R "=$(bash "$HERE/identity.sh" "$ID")" "$APP"
else
    codesign --force --sign - --identifier "$ID" "$APP"
    DMG+="-unsigned"
fi
DMG+=".dmg"

# 先做一个能写的，把东西摆好，再压缩成只读的
swiftc "$HERE/layout.swift" -o "$WORK/layout"
hdiutil create -size "$(($(du -sm "$APP" | cut -f1) + 20))m" -fs HFS+ -volname "$NAME" -quiet "$WORK/draft.dmg"
VOLUME="$(hdiutil attach "$WORK/draft.dmg" -nobrowse -noautoopen 2>/dev/null | sed -n 's#^.*\(/Volumes/.*\)$#\1#p')"
ditto "$APP" "$VOLUME/$NAME.app"
ln -s /Applications "$VOLUME/Applications"
"$WORK/layout" "$VOLUME" "$NAME.app"
# 系统可能正在看这个卷，推不出去就等一下再试
for _ in 1 2 3 4 5; do hdiutil detach "$VOLUME" -quiet && { VOLUME=""; break; }; sleep 1; done
[[ -z "$VOLUME" ]] || { hdiutil detach "$VOLUME" -force -quiet; VOLUME=""; }
rm -f "$DMG"
hdiutil convert "$WORK/draft.dmg" -format ULMO -quiet -o "$DMG"
echo "$DMG"
