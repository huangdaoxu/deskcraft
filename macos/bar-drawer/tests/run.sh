#!/usr/bin/env bash
# 地基和引擎的测试，约一分钟。只用假名单，不碰真的菜单栏开关。
# 外壳的测试是 tests/app_test.sh；界面截图和检查是 tests/Snapshots.swift，跑法写在它的开头。
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/app.sh
link core tests/CoreTests.swift & core=$!
link runs tests/RunsTests.swift & runs=$!
link stage tests/{EngineFakes,StageTests,CrowdTests,NotchTests,CurtainTests}.swift & stage=$!
# 引擎要配上假窗口，所以连着用到的源码单独编
"${SWIFT[@]}" src/{SystemSwitch,Ledger,Model,FoldEngine,AppCatalog,BarProbe,SystemBar,Repair,Reveal,BarReader,Trace}.swift tests/{EngineFakes,WindowFakes,EngineTests,EdgeTests}.swift -o $T/engine & engine=$!
wait $core; wait $engine; wait $runs; wait $stage

# 大部分时间在等系统写盘，所以分几份同时跑
$T/core >$T/core.log 2>&1 & jobs=($!)
$T/runs >$T/runs.log 2>&1 & jobs+=($!)
# stage 要掐时间。核少的机器（GitHub 的只有 3 个）上一起跑会互相挤慢，就一份接一份跑
stage() { local bad=0; for part in "$@"; do $T/stage --part $part >$T/stage-$part.log 2>&1 || bad=1; done; return $bad; }
if (( $(sysctl -n hw.ncpu) >= 6 )); then for part in 1 2 3; do stage $part & jobs+=($!); done; else stage 1 2 3 & jobs+=($!); fi
for part in 1 2 3; do $T/engine --part $part >$T/engine-$part.log 2>&1 & jobs+=($!); done
code=0
for job in "${jobs[@]}"; do wait "$job" || code=1; done
for log in core runs {stage,engine}-{1,2,3}; do echo "== $log"; cat "$T/$log.log"; done
exit $code
