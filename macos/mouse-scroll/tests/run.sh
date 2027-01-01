#!/usr/bin/env bash
# 反转的规则对不对，几秒钟。不碰真的鼠标，不用权限
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/tests
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" src/ScrollEngine.swift tests/FlipTests.swift -o build/tests/flip
build/tests/flip
