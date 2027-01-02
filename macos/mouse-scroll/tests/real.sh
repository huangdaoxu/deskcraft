#!/usr/bin/env bash
# 真机测试：打开下载的 dmg，像用户一样装好、打开，真的滚几下鼠标和触控板。约半分钟
#   bash tests/real.sh build/MouseScroll-1.0.1.dmg
# 会给它系统权限、改它的设置，所以只在 GitHub 的云主机上跑，别在自己电脑上跑。
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "只能在 GitHub 的云主机上跑：它会改系统的权限和 MouseScroll 的设置。" >&2; exit 2; }
DMG="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
cd "$(dirname "$0")/.."
APP=/Applications/MouseScroll.app BIN=/Applications/MouseScroll.app/Contents/MacOS/MouseScroll VOLUME=build/tests/volume
mkdir -p build/tests
hdiutil attach "$DMG" -nobrowse -readonly -mountpoint $VOLUME >/dev/null
trap 'hdiutil detach $VOLUME -force -quiet' EXIT
[[ "$(readlink $VOLUME/Applications)" == /Applications && -s $VOLUME/.DS_Store && -s $VOLUME/.background/background.tiff ]] || { echo "失败 安装窗口缺东西" >&2; exit 1; }
rm -rf "$APP"; ditto $VOLUME/MouseScroll.app "$APP"
codesign --verify --strict "$APP"
echo "系统 $(sw_vers -productVersion)（$(uname -m)）。包里有 $(lipo -archs "$BIN")，最低系统 $(vtool -show-build "$BIN" | awk '$1 == "minos" {print $2}' | sort -u | tr '\n' ' ')"
swiftc -parse-as-library tests/Real.swift -o build/tests/real
# 用户要亲手给的权限，这里直接写进去。给的是「这个标识加这张证书」，不是这一份程序，和从上一版更新过来的用户一样：签名不对，权限就不算数
WHO=NULL
if [[ "$DMG" != *-unsigned.dmg ]]; then bash ../release/identity.sh com.local.MouseScroll | csreq -r- -b build/tests/who; WHO="X'$(xxd -p build/tests/who | tr -d '\n')'"; fi
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq, flags, last_modified) VALUES ('kTCCServiceAccessibility', 'com.local.MouseScroll', 0, 2, 4, 1, $WHO, 0, strftime('%s','now'));"
sudo launchctl kickstart -k system/com.apple.tccd || true; launchctl kickstart -k "gui/$(id -u)/com.apple.tccd" || true; sleep 1
code=0; build/tests/real "$BIN" "$PWD/$VOLUME/MouseScroll.app" || code=$?
/usr/sbin/screencapture -x build/tests/end.png || true
exit $code
