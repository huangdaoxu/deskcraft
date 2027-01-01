#!/usr/bin/env bash
# 真机测试：解开下载包，像用户一样打开，真的滚几下鼠标和触控板。约半分钟
#   bash tests/real.sh build/MouseScroll-1.0.0.zip
# 会给它系统权限、改它的设置，所以只在 GitHub 的云主机上跑，别在自己电脑上跑。
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "只能在 GitHub 的云主机上跑：它会改系统的权限和 MouseScroll 的设置。" >&2; exit 2; }
ZIP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
cd "$(dirname "$0")/.."
APP=/Applications/MouseScroll.app BIN=/Applications/MouseScroll.app/Contents/MacOS/MouseScroll
mkdir -p build/tests
rm -rf "$APP"; ditto -x -k "$ZIP" /Applications
codesign --verify --strict "$APP"
echo "系统 $(sw_vers -productVersion)（$(uname -m)）。包里有 $(lipo -archs "$BIN")，最低系统 $(vtool -show-build "$BIN" | awk '/minos|version 1/ {print $2}' | sort -u | tr '\n' ' ')"
swiftc -parse-as-library tests/Real.swift -o build/tests/real
# 用户要亲手给的权限，这里直接写进去
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags, last_modified) VALUES ('kTCCServiceAccessibility', 'com.local.MouseScroll', 0, 2, 4, 1, 0, strftime('%s','now'));"
sudo launchctl kickstart -k system/com.apple.tccd || true; launchctl kickstart -k "gui/$(id -u)/com.apple.tccd" || true; sleep 1
code=0; build/tests/real "$BIN" || code=$?
/usr/sbin/screencapture -x build/tests/end.png || true
exit $code
