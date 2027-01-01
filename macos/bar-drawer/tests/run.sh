#!/usr/bin/env bash
# 地基和引擎的测试，约半分钟。只用假名单，不碰真的菜单栏开关。
# 外壳的测试是 tests/app_test.sh；界面截图和检查是 tests/Snapshots.swift，跑法写在它的开头。
set -euo pipefail
cd "$(dirname "$0")/.."
T=build/tests
mkdir -p $T
build() { swiftc -parse-as-library "${@:2}" -o "$T/$1"; }
build core src/{SystemSwitch,Ledger}.swift tests/CoreTests.swift & core=$!
build runs src/{Backdrop,Runs,BarMap}.swift tests/RunsTests.swift & runs=$!
build engine src/{SystemSwitch,Ledger,Model,FoldEngine,AppCatalog,BarProbe,SystemBar,Repair,Reveal,BarReader,Trace}.swift tests/{EngineFakes,WindowFakes,EngineTests,EdgeTests}.swift & engine=$!
build stage $(ls src/*.swift | grep -v /App.swift) tests/{EngineFakes,StageTests,CrowdTests,NotchTests,CurtainTests}.swift & stage=$!
wait $core; wait $engine; wait $runs; wait $stage

# 大部分时间在等系统写盘，所以分几份同时跑
$T/core >$T/core.log 2>&1 & jobs=($!)
$T/runs >$T/runs.log 2>&1 & jobs+=($!)
for part in 1 2 3; do
  $T/stage --part $part >$T/stage-$part.log 2>&1 & jobs+=($!)
  $T/engine --part $part >$T/engine-$part.log 2>&1 & jobs+=($!)
done
code=0
for job in "${jobs[@]}"; do wait "$job" || code=1; done
for log in core runs {stage,engine}-{1,2,3}; do echo "== $log"; cat "$T/$log.log"; done
exit $code
