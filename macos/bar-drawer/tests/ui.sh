#!/usr/bin/env bash
# 界面测试，约一分钟。窗口不会显示到屏幕上。
# 中文版截图在 build/shots/，还要检查点击、拖动、键盘这些行为；英文版只截图，在 build/shots-en/，用来看排版。
set -euo pipefail
cd "$(dirname "$0")/.."
T=build/tests
mkdir -p $T/en
swiftc -parse-as-library $(ls src/*.swift | grep -v '/App\.swift$') tests/{Snapshots,ShelfShots,StripShots,MenuShots}.swift -o $T/snapshots
# 英文表放在程序旁边，它就说英文
cp $T/snapshots $T/en/; rm -rf $T/en/en.lproj; cp -R lang/en.lproj $T/en/
$T/en/snapshots --shots build/shots-en >$T/en/log 2>&1 & english=$!
$T/snapshots
wait $english && tail -1 $T/en/log
