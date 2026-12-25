#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/bench
bin=build/bench/WorkspaceBench
if [[ ! -x "$bin" || scripts/benchmarks/WorkspaceBench.swift -nt "$bin" ]]; then
    xcrun swiftc -parse-as-library -module-cache-path "$PWD/build/verification/edge-swift-cache" -O scripts/benchmarks/WorkspaceBench.swift -o "$bin"
fi
"$bin" "$1" "${2:-100}" "${3:-scripts/benchmarks/workspace.js}"
