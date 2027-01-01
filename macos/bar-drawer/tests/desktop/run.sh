#!/usr/bin/env bash
# 真桌面测试：装上折栏，放几个假 App 的图标，用真鼠标点一遍，逐帧看菜单栏有没有动。约三分钟。
#   NOTCH=1   假装有刘海、菜单栏挤满：宽图标要别人让位，或者要按系统的「«」，才放得下。约四分钟。
#   MONKEY=1  乱点六分钟，看会不会留下东西
# 会改这台机器的权限和折栏的设置，所以只在 GitHub 的云主机上跑，别在自己电脑上跑。
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "只能在 GitHub 的云主机上跑：它会改系统的权限和折栏的设置。" >&2; exit 2; }
cd "$(dirname "$0")/../.."
T=build/tests/desktop APP=/Applications/BarDrawer.app HOME_DIR="$HOME/Library/Application Support/BarDrawer"
D=tests/desktop
mkdir -p $T/shots
# 同一台机器上连着跑两遍：上一遍留下的先退出。折栏收到后会先把图标都放回去
for pid in $(pgrep -x BarDrawer; pgrep -f "tests/desktop/.*\.app/Contents/MacOS/"); do kill "$pid" 2>/dev/null || true; done
for _ in $(seq 50); do pgrep -x BarDrawer >/dev/null || break; sleep 0.2; done
swiftc -parse-as-library $D/FakeApp.swift -o $T/fake & a=$!
if [[ "${MONKEY:-0}" == 1 ]]; then
    swiftc -parse-as-library $D/{Driver,Monkey}.swift -o $T/monkey & b=$!
elif [[ "${NOTCH:-0}" == 1 ]]; then
    swiftc -parse-as-library $D/{Driver,Notch}.swift -o $T/notch & b=$!
else
    swiftc -parse-as-library $D/{Driver,Check}.swift -o $T/check & b=$!
fi
swiftc -parse-as-library $D/{Driver,Allow}.swift -o $T/allow & c=$!
if [[ "${NOTCH:-0}" == 1 ]]; then
    SWIFTC_FLAGS="-D FAKE_NOTCH" ./build.sh
else
    [[ -d build/BarDrawer.app ]] || ./build.sh
fi
wait $a; wait $b; wait $c

fake() { # fake <名字> <类型> <图案>
    local app="$T/$1.app"; mkdir -p "$app/Contents/MacOS"; cp $T/fake "$app/Contents/MacOS/$1"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>lab.fake.$(tr A-Z a-z <<<"$1")</string><key>CFBundleName</key><string>$1</string>
<key>CFBundleExecutable</key><string>$1</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/><key>Kind</key><string>$2</string><key>Symbol</key><string>$3</string></dict></plist>
PLIST
    codesign --force --sign - "$app" 2>/dev/null
}
fake Stats wide -; fake Boxes menu shippingbox.fill; fake Cloud menu cloud.fill; fake Clips popover doc.on.clipboard; fake Chat menu message.fill; fake Music menu music.note; fake Full full -; fake Plain plain -; fake Notch notch -

# 用户要亲手给的权限，这里直接写进去
for service in Accessibility PostEvent ScreenCapture SystemPolicyAllFiles; do
    sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags, last_modified) VALUES ('kTCCService$service', 'com.local.BarDrawer', 0, 2, 4, 1, 0, strftime('%s','now'));"
done
launchctl kickstart -k "gui/$(id -u)/com.apple.tccd" || true; sleep 1 # 让系统重新读一遍

# 云主机开着「减弱动态效果」，窗口动画就看不出来，幕布有没有跟着缩放也就测不到。改成和平常的 Mac 一样
defaults write com.apple.universalaccess reduceMotion -bool false || true
defaults write -g NSAutomaticWindowAnimationsEnabled -bool true
echo "减弱动态效果：$(defaults read com.apple.universalaccess reduceMotion 2>/dev/null || echo 没设)"
for name in Stats Boxes Cloud Clips Chat Music; do open -g "$T/$name.app"; sleep 0.5; done; sleep 3
if [[ "${NOTCH:-0}" == 1 ]]; then open "$T/Notch.app"; else open -g "$T/Plain.app"; fi; sleep 1
rm -rf $APP; ditto build/BarDrawer.app $APP; mkdir -p "$HOME_DIR"
echo '{"arrangement":{"keep":["lab.fake.chat","lab.fake.music"],"fold":["lab.fake.boxes","lab.fake.cloud","lab.fake.clips","lab.fake.stats"],"never":[]},"enabled":true,"welcomed":true,"autoFold":0,"style":"below"}' > "$HOME_DIR/settings.json"
open -g $APP; sleep 4
# 先打开一次，把第一次截屏的弹框点掉
$APP/Contents/MacOS/BarDrawer unfold; $T/allow; $APP/Contents/MacOS/BarDrawer fold; sleep 3
code=0
if [[ "${MONKEY:-0}" == 1 ]]; then
    $T/monkey "$T" $T/shots "${SEED:-}" "${DURATION:-360}" || code=$?
elif [[ "${NOTCH:-0}" == 1 ]]; then
    $T/notch $T/shots $T/fake || code=$?
else
    $T/check "$T/Full.app" $T/shots || code=$?
fi
/usr/sbin/screencapture -x $T/shots/end.png || true
exit $code
