# 几套测试共用一份编好的 App 代码。它要编一会儿，所以只编一次：源码没动过，就接着用上次的。
# 别的脚本里这样用：source tests/app.sh，再 link <程序名> <测试文件...>
# 编的时候顺便让编译器列出代码里所有能翻译的字符串，tests/lang.sh 要用。
T=build/tests
SWIFT=(swiftc -parse-as-library -target arm64-apple-macosx27.0 -j "$(sysctl -n hw.ncpu)")
CODE="$T/app-$({ swiftc --version 2>/dev/null; shasum tests/app.sh src/*.swift; } | shasum | cut -c1-12)"
if [[ ! -d $CODE ]]; then
    rm -rf $T/app-*; mkdir -p $T/new.$$/strings
    (cd $T/new.$$ && "${SWIFT[@]}" -enable-batch-mode -module-name BarDrawer -enable-testing -emit-module -emit-localized-strings -emit-localized-strings-path strings -c ../../../src/*.swift)
    rm $T/new.$$/App.o # 程序从哪开始跑，由测试自己定
    mv $T/new.$$ "$CODE"
fi
link() { "${SWIFT[@]}" -I "$CODE" "${@:2}" "$CODE"/*.o -o "$T/$1"; }
