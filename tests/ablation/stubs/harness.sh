#!/usr/bin/env bash
# 桩化 harness：建临时桩 bin，设 PATH/HOME/LDC_STUB_LOG，带超时执行给定命令。
# 用法：bash tests/ablation/stubs/harness.sh <workspace> <cmd> [args...]
# 绝不提权：不调用 sudo，不以 root 身份启动被检脚本；调用方（probe.py）另查 euid。
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ws=${1:-}
if [ -z "$ws" ]; then printf '用法：bash harness.sh <workspace> <cmd> [args...]\n' >&2; exit 2; fi
shift
[ "$#" -gt 0 ] || { printf '缺少待执行命令\n' >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home"
cp -a "$HERE/bin/." "$tmp/bin/"
printf '%s\n' "$ws" > "$tmp/home/.ldc"
export PATH="$tmp/bin:$PATH"
export HOME="$tmp/home"
export TMPDIR="$tmp"
export LDC_STUB_LOG="${LDC_STUB_LOG:-$tmp/stub.log}"
: > "$LDC_STUB_LOG"
export LDC_SKIP_DOCKER=1
export DEBIAN_FRONTEND=noninteractive
export GIT_TERMINAL_PROMPT=0
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'
timeout 15 "$@"
rc=$?
exit "$rc"
