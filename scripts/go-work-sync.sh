#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo"

modules=(./qrlb)
if [[ -f dev-tools/goMaker/go.mod ]]; then
    modules+=(./dev-tools/goMaker)
fi
if [[ -f go.work ]]; then
    go work use "${modules[@]}"
else
    go work init "${modules[@]}"
fi
