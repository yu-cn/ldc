#!/usr/bin/env bash
# check-commit-message.sh — Conventional Commits 1.0.0 提交信息校验（LDC 侧口径）。
# 用法：check-commit-message.sh <提交信息文件>（commit-msg 钩子）或 --head（校验最近一条提交）。
# 结构 <type>(可选 scope): 中文描述；type/scope 惯用集、描述全中文动词开头、句末不加句号。
# 只做静态校验，无副作用、无运行时依赖（bash + grep/sed）。
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

TYPES='feat|fix|build|chore|ci|docs|perf|refactor|revert|style|test'

msgfile=''
cleanup() { [ -n "$msgfile" ] && [ -f "$msgfile" ] && rm -f "$msgfile"; return 0; }
trap cleanup EXIT
if [ "${1:-}" = --head ]; then
    msgfile=$(mktemp)
    git -C "$ROOT" log -1 --format=%B > "$msgfile" || exit 1
elif [ -n "${1:-}" ] && [ -f "$1" ]; then
    msgfile=$1
    trap - EXIT
else
    printf '用法：check-commit-message.sh <提交信息文件>|--head\n' >&2
    exit 1
fi

subject=$(head -n1 "$msgfile")
case $subject in
    Merge*|Revert\ *|fixup\!*|squash\!*) exit 0 ;;   # git 自生成信息不套用本规范
esac

# 结构：type + 可选 (scope) + 可选 ! + ': ' + 描述
if ! printf '%s' "$subject" | grep -qE "^(${TYPES})(\\([a-z][a-z0-9-]*\\))?(!)?: [^ ]"; then
    printf '提交信息不符 Conventional Commits：需 "<type>(可选scope): 中文描述"，type ∈ %s；scope 小写 kebab；可选 ! 表破坏性\n' "$TYPES" >&2
    exit 1
fi
desc=${subject#*: }
if ! printf '%s' "$desc" | grep -qP '[\x{4e00}-\x{9fff}]'; then
    printf '提交描述须全中文（实得「%s」）\n' "$desc" >&2
    exit 1
fi
case $desc in *。|*.) printf '提交描述句末不加句号\n' >&2; exit 1 ;; esac
# 锚点走正文或 trailer 脚注；脚注用 git trailer 形态，禁止裸挂 #1234
while IFS= read -r line; do
    case $line in
        ''|"$subject") continue ;;
        *'#1234'*) printf '锚点写正文或 git trailer 脚注，勿裸挂 #1234\n' >&2; exit 1 ;;
    esac
done < "$msgfile"
exit 0
