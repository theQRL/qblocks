#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo/qrlb"
go test ./... -run '^Test(QRL|GetAppearancesQRLAddress|NormalizeQRLLegacyTransferTopics|ConfigFilePreference)'
