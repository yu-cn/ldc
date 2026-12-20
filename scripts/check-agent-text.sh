#!/usr/bin/env bash
# check-agent-text.sh — 文本面自测：把原 AGENTS.md / 开发规范散文里的可机械执行规则收进检查。
# 散文只保留不可自动化的判断；声明表、脚本口径、清单准入、护栏一律由本脚本与 validate.sh 自测断言。
# 无副作用：只读仓库文件 + 临时目录，不写机器配置。由 validate.sh 的机制自测段调用（CI / pre-commit 同口径）。
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
. "$ROOT/scripts/lib/common.sh"
bad=0

chk() { # chk <检查名> <判定 0/1> <明细>
    if [ "$2" -eq 0 ]; then step "$1" OK "$3"; else step "$1" FAIL "$3"; bad=$((bad + 1)); fi
}

phase '文本面 · 声明/检查账本'

# 账本：claim_id \t class(R|M|J) \t check_id \t tag（短语，用于回归定位）
# R=复述代码/声明→散文必须已删；M=可机械执行→必须有 check_id 且该检查存在于 validate.sh 或本脚本；
# J=不可约判断→check_id 为 judgment，且 tag 必须仍出现在 AGENTS.md 里。
LEDGER="$ROOT/configs/agent-text-claims.tsv"
if [ -f "$LEDGER" ]; then
    ledger_bad='' n=0
    while IFS=$'\t' read -r id class check tag; do
        case "$id" in ''|'#'*) continue ;; esac
        n=$((n + 1))
        case "$class" in
            R) [ "$check" = deleted ] || ledger_bad+=" $id:R 未标 deleted"
               grep -qF -- "$tag" "$ROOT/AGENTS.md" && ledger_bad+=" $id:R 散文仍在 AGENTS.md" ;;
            M) [ -n "$check" ] && { grep -qF "step '$check'" "$ROOT/validate.sh" "$ROOT/scripts/check-agent-text.sh" \
                 || grep -qF "chk '$check'" "$ROOT/scripts/check-agent-text.sh"; } \
                 || ledger_bad+=" $id:M 无对应检查($check)" ;;
            J) [ "$check" = judgment ] && grep -qF -- "$tag" "$ROOT/AGENTS.md" \
                 || ledger_bad+=" $id:J 未留在 AGENTS.md($tag)" ;;
            *) ledger_bad+=" $id:未知类别 $class" ;;
        esac
    done < "$LEDGER"
    [ "$n" -ge 20 ] || ledger_bad+=" 账本条目过少($n)"
    if [ -z "$ledger_bad" ]; then chk '文本面/声明检查账本' 0 "$n 条声明：R 已删 · M 有检查 · J 仍在 AGENTS.md"
    else chk '文本面/声明检查账本' 1 "$ledger_bad"; fi
else
    chk '文本面/声明检查账本' 1 'configs/agent-text-claims.tsv 缺失'
fi

# 注入面预算：AGENTS.md 是唯一进入系统提示的文本；其余文档按需才占上下文
agents_bytes=$(wc -c < "$ROOT/AGENTS.md")
if [ "$agents_bytes" -le 2400 ]; then chk '文本面/注入面预算' 0 "AGENTS.md ${agents_bytes}B ≤ 2400B"
else chk '文本面/注入面预算' 1 "AGENTS.md ${agents_bytes}B 超预算——把可检查项移进 lint"; fi

# 文档清单：每个受检文本都必须在账本里登记类别与上下文（新增文档不登记即红）
doc_bad=''
doc_n=0
while IFS= read -r f; do
    doc_n=$((doc_n + 1))
    grep -qF -- "$f" "$ROOT/configs/agent-text-files.tsv" 2>/dev/null || doc_bad+=" $f 未登记"
done < <(git -C "$ROOT" ls-files '*.md' '*.mdc' '**/SKILL.md' '**/AGENTS.md' '.cursor/rules/*' | sort -u)
if [ -z "$doc_bad" ] && [ "$doc_n" -gt 0 ]; then chk '文本面/文档清单齐备' 0 "$doc_n 份文本已登记"
else chk '文本面/文档清单齐备' 1 "${doc_bad:-未取到文档}"; fi

phase '文本面 · 声明单点与脚本口径'

# 钉子单一来源：五个版本钉子的值不得出现在 configs/*-version 之外（脚本里硬编码即红）
pin_bad=''
code_files=$(git -C "$ROOT" ls-files '*.sh' 'ldc' 'bootstrap.sh' '.github/workflows/*.yml' \
             | grep -vE '^(validate\.sh|scripts/check-agent-text\.sh|scripts/check-commit-message\.sh|tests/ablation/)')
for v in "$ROOT"/configs/*-version; do
    vv=$(head -n1 "$v" | tr -d '[:space:]')
    [ -n "$vv" ] || continue
    while IFS= read -r rel; do
        grep -qF -- "$vv" "$ROOT/$rel" && pin_bad+=" $rel"
    done <<< "$code_files"
done
if [ -z "$pin_bad" ]; then chk '文本面/钉子单点' 0 '五钉子的值只存在 configs/*-version'
else chk '文本面/钉子单点' 1 "钉子值散落：$pin_bad"; fi

# 架构适配单点：下载资产段只能经 ldc_arch()；uname -m 只允许出现在 common.sh 与展示行
arch_bad=$(grep -rn 'uname -m' "$ROOT/scripts" "$ROOT/bootstrap.sh" "$ROOT/ldc" --include='*.sh' --include='ldc' 2>/dev/null \
           | grep -vE 'scripts/lib/common\.sh|scripts/check-agent-text\.sh|:[0-9]+:#' \
           | grep -vE 'step .*(操作系统|架构)|pstep .*(操作系统|架构)' || true)
if [ -z "$arch_bad" ]; then chk '文本面/架构单点' 0 'uname -m 不参与资产选择（ldc_arch 单点）'
else chk '文本面/架构单点' 1 "$arch_bad"; fi

# 脚本头：bash 脚本一律 #!/usr/bin/env bash + set -uo pipefail；pre-commit 是有意的 POSIX sh 例外
head_bad=''
while IFS= read -r f; do
    rel=${f#"$ROOT"/}
    case $rel in .githooks/pre-commit|scripts/lib/common.sh) continue ;; esac   # sh 钩子与 source 库是有意例外
    grep -qx '#!/usr/bin/env bash' "$f" || head_bad+=" $rel 缺 shebang"
    grep -qx 'set -uo pipefail' "$f" || head_bad+=" $rel 缺 set -uo pipefail"
done < <(git -C "$ROOT" ls-files '*.sh' 'ldc' 'bootstrap.sh' 'validate.sh' | while IFS= read -r r; do printf '%s/%s\n' "$ROOT" "$r"; done)
if [ -z "$head_bad" ]; then chk '文本面/脚本头' 0 'bash + set -uo pipefail（pre-commit 例外）'
else chk '文本面/脚本头' 1 "$head_bad"; fi

# 输出口径：状态标签只允许由 common.sh 的 step 生成（其它文件出现即另起炉灶）
tag_bad=$(grep -rnE "printf .*\[(OK|FAIL|SKIP|PLAN|INFO|PENDING|CHANGED)\]|echo .*\[(OK|FAIL|SKIP|PLAN|INFO|PENDING|CHANGED)\]" \
          "$ROOT/scripts" "$ROOT" --include='*.sh' --include='ldc' 2>/dev/null \
          | grep -v 'scripts/lib/common.sh' | grep -v 'validate.sh' || true)
if [ -z "$tag_bad" ]; then chk '文本面/输出口径' 0 '状态标签只经 phase/step'
else chk '文本面/输出口径' 1 "$tag_bad"; fi

phase '文本面 · 护栏与清单面'

# 机器自留地：永不入仓库；gitidentity 占位保持注释态，模板经 include 引用
reserve_bad=''
git -C "$ROOT" ls-files | grep -E '(^|/)\.(bashrc\.local|gitconfig\.local|gitidentity)$' && reserve_bad+=' 自留地入仓库'
grep -qE '^\s*path = ~/\.gitidentity' "$ROOT/dotfiles/linux/gitconfig" || reserve_bad+=' 模板缺 gitidentity include'
grep -qE '^\s*path = ~/\.gitconfig\.local' "$ROOT/dotfiles/linux/gitconfig" || reserve_bad+=' 模板缺 local include'
grep -qE '^[^#]*\b(name|email)\s*=' "$ROOT/dotfiles/linux/gitconfig" && reserve_bad+=' 身份占位被填'
if [ -z "$reserve_bad" ]; then chk '文本面/身份与自留地护栏' 0 '占位注释态 · include 引用 · 自留地不入库'
else chk '文本面/身份与自留地护栏' 1 "$reserve_bad"; fi

# 落点覆盖前必备份：render() 的 cp -p 备份必须出现在 install 覆盖之前
bak_line=$(grep -n 'cp -p "\$dst" "\$bak"' "$ROOT/scripts/install-dotfiles.sh" | head -n1 | cut -d: -f1)
inst_line=$(grep -n 'install -m 0644 "\$src" "\$dst"' "$ROOT/scripts/install-dotfiles.sh" | head -n1 | cut -d: -f1)
if [ -n "$bak_line" ] && [ -n "$inst_line" ] && [ "$bak_line" -lt "$inst_line" ]; then
    chk '文本面/落点备份护栏' 0 "render 备份(${bak_line}) 先于覆盖(${inst_line})"
else chk '文本面/落点备份护栏' 1 '备份/覆盖顺序被改'; fi

# 可选包组不进断言面：core_pkgs 只读通用核心两清单；断言/预演/完成度面不提可选组名
opt_names=''
for m in "$ROOT"/configs/*.pkg; do
    b=${m##*/}; b=${b%.pkg}
    case $b in base-linux|cli-tools|desktop-apps) ;; *) opt_names+=" $b" ;; esac
done
opt_bad=''
core_src=$(sed -n '/^core_pkgs()/,/^}/p' "$ROOT/scripts/lib/common.sh")
printf '%s' "$core_src" | grep -q 'pkg_list base-linux.pkg' || opt_bad+=' core_pkgs 缺 base-linux'
printf '%s' "$core_src" | grep -q 'pkg_list cli-tools.pkg' || opt_bad+=' core_pkgs 缺 cli-tools'
printf '%s' "$core_src" | grep -qE 'pkg_list .*(desktop-apps|etckeeper|media-doc|observability)' && opt_bad+=' core_pkgs 混入可选组'
for n in $opt_names; do
    grep -qF -- "$n" "$ROOT/scripts/verify-machine.sh" "$ROOT/scripts/plan-machine.sh" 2>/dev/null \
      && opt_bad+=" 断言/预演面出现 $n"
done
if [ -z "$opt_bad" ]; then chk '文本面/可选组不进断言' 0 "核心清单两件；可选组 ${opt_names# } 只在安装/对账面"
else chk '文本面/可选组不进断言' 1 "$opt_bad"; fi

# 退出码语义：静态 exit 字面量只允许 0/1/2
rc_bad=$(grep -rnE '^[[:space:]]*exit [0-9]+' "$ROOT/scripts" "$ROOT" --include='*.sh' --include='ldc' --include='bootstrap.sh' --include='validate.sh' 2>/dev/null \
         | grep -vE 'exit (0|1|2)[[:space:]]*$' || true)
if [ -z "$rc_bad" ]; then chk '文本面/退出码语义' 0 '静态退出码 ∈ {0,1,2}'
else chk '文本面/退出码语义' 1 "$rc_bad"; fi

# 供应链与本机私有内容：无本机绝对路径、无凭据形态
priv_bad=$(git -C "$ROOT" grep -nE '/home/ubuntu|BEGIN (RSA|OPENSSH|EC) PRIVATE KEY|ghp_[A-Za-z0-9]{20,}' -- . \
           ':(exclude)docs/demo.cast' ':(exclude)scripts/check-agent-text.sh' ':(exclude)tests/ablation/*' 2>/dev/null | head -n 10 || true)
if [ -z "$priv_bad" ]; then chk '文本面/无本机路径与凭据' 0 '仓库无本机绝对路径/凭据'
else chk '文本面/无本机路径与凭据' 1 "$priv_bad"; fi

# 把关接线：钩子与 CI 必须跑同一份无副作用校验
wire_bad=''
grep -qF 'validate.sh' "$ROOT/.githooks/pre-commit" || wire_bad+=' pre-commit 未接 validate'
grep -qF './validate.sh' "$ROOT/.github/workflows/validate.yml" || wire_bad+=' CI 未接 validate'
grep -qF 'shellcheck --severity=warning' "$ROOT/validate.sh" || wire_bad+=' validate 未硬把关 shellcheck'
if [ -z "$wire_bad" ]; then chk '文本面/把关接线' 0 'pre-commit + CI 同跑 validate.sh'
else chk '文本面/把关接线' 1 "$wire_bad"; fi

phase '文本面 · 提交、发布与档案面'

# 散文全中文：非档案类 .md 的散文行须含中文（标识符/命令/节名除外）
lang_bad=''
while IFS= read -r rel; do
    total=0 cjk=0
    while IFS= read -r line; do
        case $line in
            ''|'#'*|'|'*|'```'*|'    '*|'<'*|'['*|'  '*) continue ;;
        esac
        total=$((total + 1))
        printf '%s\n' "$line" | grep -qP '[\x{4e00}-\x{9fff}]' && cjk=$((cjk + 1))
    done < "$ROOT/$rel"
    [ "$total" -ge 5 ] || continue
    ratio=$((cjk * 100 / total))
    [ "$ratio" -ge 65 ] || lang_bad+=" $rel(${ratio}%)"
done < <(git -C "$ROOT" ls-files '*.md' | grep -v '^\.scratch/')
if [ -z "$lang_bad" ]; then chk '文本面/散文中文' 0 '非档案 .md 散文行中文占比 ≥65%'
else chk '文本面/散文中文' 1 "$lang_bad"; fi

# 提交信息：Conventional Commits 结构、中文描述、句末无句号、scope 小写 kebab
msg_out=$(bash "$ROOT/scripts/check-commit-message.sh" --head 2>&1)
if [ $? -eq 0 ]; then chk '文本面/提交信息' 0 'HEAD 提交信息合规'
else chk '文本面/提交信息' 1 "$msg_out"; fi
hook_bad=''
grep -qF 'check-commit-message.sh' "$ROOT/.githooks/commit-msg" 2>/dev/null || hook_bad+=' commit-msg 钩子未接线'
[ -x "$ROOT/.githooks/commit-msg" ] 2>/dev/null || hook_bad+=' commit-msg 钩子不可执行'
if [ -z "$hook_bad" ]; then chk '文本面/提交信息接线' 0 'commit-msg 钩子接线且可执行'
else chk '文本面/提交信息接线' 1 "$hook_bad"; fi

# CHANGELOG 格式：Unreleased 常置、版本节标题规范、六类型按 canonical 序、compare 链接续写
cl_bad=''
grep -q '^## \[Unreleased\]' "$ROOT/CHANGELOG.md" || cl_bad+=' 缺 [Unreleased]'
grep -q '^\[Unreleased\]: .*compare/v[0-9.]*\.\.\.HEAD' "$ROOT/CHANGELOG.md" || cl_bad+=' Unreleased compare 链断裂'
cl_head=$(awk '
    /^## \[/ { if ($0 !~ /^## \[[0-9]+\.[0-9]+\.[0-9]+\]( - [0-9]{4}-[0-9]{2}-[0-9]{2})?( *\[YANKED\])?$/ && $0 !~ /^## \[Unreleased\]$/) { print "非法版本节:" $0; bad=1 } next }
    END { exit bad }
' "$ROOT/CHANGELOG.md")
[ -z "$cl_head" ] || cl_bad+=" $cl_head"
type_out=$(awk 'BEGIN { split("Added Changed Deprecated Removed Fixed Security", c, " "); for (i = 1; i <= 6; i++) rank[c[i]] = i }
    /^## \[/ { prev = 0; next }
    /^### / { t = substr($0, 5); if (!(t in rank)) { print "未知类型:" t; bad = 1 } else { if (rank[t] <= prev) { print "顺序错:" t; bad = 1 }; prev = rank[t] } }
    END { exit bad }' "$ROOT/CHANGELOG.md")
[ -z "$type_out" ] || cl_bad+=" $type_out"
if [ -z "$cl_bad" ]; then chk '文本面/CHANGELOG 格式' 0 'Unreleased + 版本节 + 六类型序 + compare 链'
else chk '文本面/CHANGELOG 格式' 1 "$cl_bad"; fi

# ADR 编号与引用：文件名规范、重复编号不新增、正文中文、引用不悬空、篇幅短
adr_bad=''
adr_n=0
for f in "$ROOT"/docs/adr/*.md; do
    rel=${f#"$ROOT"/}; b=${rel##*/}
    [[ $b =~ ^[0-9]{4}-[a-z0-9-]+\.md$ ]] || adr_bad+=" 文件名不合规 $b"
    [ "$(wc -c < "$f")" -le 8000 ] || adr_bad+=" 篇幅超 8000B $b"
    adr_n=$((adr_n + 1))
done
dup=$(ls "$ROOT"/docs/adr/*.md | sed -E 's/.*\/([0-9]{4})-.*/\1/' | sort | uniq -d | wc -l)
[ "$dup" -le 1 ] || adr_bad+=" 重复编号增至 $dup"
while IFS= read -r ref; do
    n=${ref#ADR-}
    ls "$ROOT"/docs/adr/"$n"-*.md >/dev/null 2>&1 || adr_bad+=" 悬空引用 $ref"
done < <(grep -rhoE 'ADR-[0-9]{4}' "$ROOT" --exclude-dir=.git | sort -u)
if [ -z "$adr_bad" ] && [ "$adr_n" -gt 0 ]; then chk '文本面/ADR 编号与引用' 0 "$adr_n 篇 · 重复编号不超过已登记的 0021 一对"
else chk '文本面/ADR 编号与引用' 1 "$adr_bad"; fi

# 绝不自动重启 docker（声明叶键胜出、机器自有键保留由 daemon 合并自测守）
restart_bad=$(grep -rnE 'systemctl[[:space:]]+restart[[:space:]]+docker|service[[:space:]]+docker[[:space:]]+restart' \
              "$ROOT/scripts" "$ROOT/bootstrap.sh" 2>/dev/null | grep -vE "step '" || true)
if [ -z "$restart_bad" ]; then chk '文本面/绝不重启 docker' 0 '仓内无 docker 重启动作'
else chk '文本面/绝不重启 docker' 1 "$restart_bad"; fi

# install-packages.sh 可独立运行：从别处 cwd 启动，须自定位仓库并以中文交接命令拒绝非 root
ip_out=$(cd /tmp && bash "$ROOT/scripts/install-packages.sh" 2>&1); ip_rc=$?
if [ "$ip_rc" -eq 1 ] && printf '%s' "$ip_out" | grep -q '交接命令'; then
    chk '文本面/独立 sudo 运行' 0 '异地 cwd 自定位 + 非 root 中文交接（exit 1）'
else chk '文本面/独立 sudo 运行' 1 "rc=$ip_rc out=$ip_out"; fi

# 执行位：根入口与钩子必须 100755（UNC 写剥执行位会让钩子静默跳过）
mode_bad=''
for rel in bootstrap.sh ldc validate.sh .githooks/pre-commit .githooks/commit-msg; do
    m=$(git -C "$ROOT" ls-files -s "$rel" | awk '{print $1}')
    [ "$m" = 100755 ] || mode_bad+=" $rel($m)"
done
if [ -z "$mode_bad" ]; then chk '文本面/执行位护栏' 0 '入口与钩子均 100755'
else chk '文本面/执行位护栏' 1 "$mode_bad"; fi

# 仓名一律小写
case_bad=$(git -C "$ROOT" grep -nE 'yu-cn/(LDC|WDC)|YU-CN/(ldc|wdc)' -- . 2>/dev/null | head -n 5 || true)
if [ -z "$case_bad" ]; then chk '文本面/仓名小写' 0 'yu-cn/ldc / yu-cn/wdc 全小写'
else chk '文本面/仓名小写' 1 "$case_bad"; fi

phase '文本面 · 汇总'
if [ "$bad" -eq 0 ]; then step '文本面自测' OK '全部通过'; exit 0; fi
step '文本面自测' FAIL "$bad 项未通过"
exit 1
