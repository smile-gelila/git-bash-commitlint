#!/bin/sh
# =============================================================================
#  git-bash-commitlint — 端到端测试
#
#  在真实 git 仓库中验证：安装 -> 拦截 -> 修正 -> 提交 -> 链式 hook -> 卸载。
#  纯 POSIX sh，兼容 Windows(Git Bash) / macOS / Linux。
#
#  用法：sh tests/e2e.sh
# =============================================================================

ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd -P)
INSTALLER="$ROOT_DIR/bin/install.sh"
ENGINE="$ROOT_DIR/bin/commitlint.sh"
HOOK_TPL="$ROOT_DIR/hooks/commit-msg"

PASS=0
FAIL=0
FAILED=''

C_RED=''; C_GRN=''; C_YEL=''; C_RST=''; C_BOLD=''
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RED=$(printf '\033[31m'); C_GRN=$(printf '\033[32m')
  C_YEL=$(printf '\033[33m'); C_BOLD=$(printf '\033[1m'); C_RST=$(printf '\033[0m')
fi

ok()   { PASS=$((PASS + 1)); printf '  %sok%s   %s\n' "$C_GRN" "$C_RST" "$1"; }
bad()  { FAIL=$((FAIL + 1)); FAILED="${FAILED}
  - $1"; printf '  %sFAIL%s %s\n' "$C_RED" "$C_RST" "$1"; }
note() { printf '       %s\n' "$1"; }
head_() { printf '\n%s%s%s\n' "$C_BOLD" "$1" "$C_RST"; }

# check <name> <expected_rc> <command...>
check() {
  _n=$1; _want=$2; shift 2
  "$@" >"$WORK/out" 2>"$WORK/err"
  _got=$?
  if [ "$_got" = "$_want" ]; then
    ok "$_n"
  else
    bad "$_n (期望 rc=$_want, 实际 rc=$_got)"
    note "stdout: $(head -c 400 "$WORK/out" 2>/dev/null)"
    note "stderr: $(head -c 400 "$WORK/err" 2>/dev/null)"
  fi
}

# check_out <name> <pattern> <command...>  —— 输出中应包含 pattern
check_out() {
  _n=$1; _pat=$2; shift 2
  "$@" >"$WORK/out" 2>"$WORK/err"
  if grep -q -- "$_pat" "$WORK/out" 2>/dev/null || grep -q -- "$_pat" "$WORK/err" 2>/dev/null; then
    ok "$_n"
  else
    bad "$_n (输出中未找到 '$_pat')"
    note "stderr: $(head -c 400 "$WORK/err" 2>/dev/null)"
  fi
}

# check_no_out <name> <pattern> <command...> —— 输出中不应包含 pattern
check_no_out() {
  _n=$1; _pat=$2; shift 2
  "$@" >"$WORK/out" 2>"$WORK/err"
  if grep -q -- "$_pat" "$WORK/out" 2>/dev/null || grep -q -- "$_pat" "$WORK/err" 2>/dev/null; then
    bad "$_n (输出中意外出现 '$_pat')"
  else
    ok "$_n"
  fi
}

command -v git >/dev/null 2>&1 || { printf 'e2e: 需要 git\n' >&2; exit 2; }

WORK=$(mktemp -d 2>/dev/null || printf '%s' "${TMPDIR:-/tmp}/cl-e2e.$$")
mkdir -p "$WORK" 2>/dev/null || true
cleanup() { rm -rf "$WORK" 2>/dev/null || true; }
trap cleanup EXIT INT TERM

# 新建测试仓库
new_repo() {
  _r="$WORK/$1"
  rm -rf "$_r" 2>/dev/null || true
  mkdir -p "$_r"
  ( cd "$_r" || exit 1
    git init -q .
    git config user.email 'e2e@example.com'
    git config user.name 'E2E Tester'
    git config commit.gpgsign false
    git config core.autocrlf false
    # 确保不受全局 core.hooksPath 影响（用 --unset 而非设为空字符串：
    # 空字符串会让 git 不运行任何 hook）
    git config --unset core.hooksPath 2>/dev/null || true
    echo 'seed' > seed.txt
    git add seed.txt
    git commit -q --no-verify -m 'feat: seed commit'
  ) || return 1
  printf '%s' "$_r"
}

printf '%sgit-bash-commitlint 端到端测试%s\n' "$C_BOLD" "$C_RST"
printf '  git: %s\n' "$(git --version)"

# =============================================================================
head_ '[1] 安装与基本拦截'
# =============================================================================
REPO=$(new_repo basic)
check '安装成功' 0 sh "$INSTALLER" --repo "$REPO" --no-color

HOOK_PATH="$REPO/.git/hooks/commit-msg"
[ -f "$HOOK_PATH" ] && ok 'hook 文件已创建' || bad 'hook 文件未创建'
[ -f "$REPO/.git/hooks/commitlint.sh" ] && ok '引擎文件已创建' || bad '引擎文件未创建'
grep -q 'git-bash-commitlint:managed' "$HOOK_PATH" 2>/dev/null \
  && ok 'hook 含管理标记' || bad 'hook 缺少管理标记'

# 引擎应可执行
( cd "$REPO" && sh .git/hooks/commitlint.sh --version >/dev/null 2>&1 ) \
  && ok '引擎可执行' || bad '引擎无法执行'

# 不合规提交被拦截
cd "$REPO" || exit 1
echo 'a' > a.txt && git add a.txt
check '不合规提交被拦截' 1 git commit -m 'added a new feature'
check_out '拦截时给出规则提示' 'header-format' git commit -m 'added a new feature'
check_out '拦截时给出示例' 'feat:' git commit -m 'added a new feature'
git log --oneline 2>/dev/null | grep -q 'added a new feature' \
  && bad '不合规提交不应进入历史' || ok '不合规提交未进入历史'

# 合规提交放行
check '合规提交放行' 0 git commit -m 'feat: add a new feature'
git log --oneline 2>/dev/null | grep -q 'feat: add a new feature' \
  && ok '合规提交已进入历史' || bad '合规提交未进入历史'

# 警告级别不拦截
echo 'b' > b.txt && git add b.txt
check '警告级别不拦截（未知 type）' 0 git commit -m 'feet: typo in type'
check_out '警告仍然输出' 'type-enum' git commit -m 'feet: another typo' --allow-empty

# --no-verify 绕过
echo 'c' > c.txt && git add c.txt
check '--no-verify 可绕过' 0 git commit --no-verify -m 'this bypasses the hook'
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[2] 消息规整 —— hook 收到的是未清理的原文'
# =============================================================================
REPO=$(new_repo cleanup)
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
cd "$REPO" || exit 1

# 编辑器写入注释行（git 实际传给 hook 的形态）
printf '#!/bin/sh\nprintf "feat: from editor\\n\\n# Please enter the commit message\\n# On branch main\\n" > "$1"\n' > ed.sh
chmod +x ed.sh 2>/dev/null || true
echo 'x' > x.txt && git add x.txt
check '编辑器模式：注释行被正确忽略' 0 env GIT_EDITOR=./ed.sh git commit
git log -1 --format=%s 2>/dev/null | grep -q 'feat: from editor' \
  && ok '提交标题正确' || bad '提交标题不正确'

# -F 文件模式（默认 cleanup=whitespace，注释会真的进入历史）
printf 'feat: from file\n\n# comment line\nbody text\n' > msg.txt
echo 'y' > y.txt && git add y.txt
check '-F 模式：注释行不影响校验' 0 git commit -F msg.txt

# verbose diff（scissors）
git config commit.verbose true
printf '#!/bin/sh\nprintf "feat: with diff\\n\\n# ------------------------ >8 ------------------------\\ndiff --git a/x b/x\\n+new\\n" > "$1"\n' > ed2.sh
chmod +x ed2.sh 2>/dev/null || true
echo 'z' > z.txt && git add z.txt
check 'verbose 模式：scissors 后的 diff 被截断' 0 env GIT_EDITOR=./ed2.sh git commit
git config commit.verbose false

# CRLF 消息文件
printf 'feat: crlf message\r\n\r\nbody\r\n' > crlf.txt
echo 'w' > w.txt && git add w.txt
check 'CRLF 消息文件通过' 0 git commit -F crlf.txt

# 空消息
printf '#!/bin/sh\nprintf "" > "$1"\n' > ed3.sh
chmod +x ed3.sh 2>/dev/null || true
echo 'v' > v.txt && git add v.txt
check '空消息被拦截' 1 env GIT_EDITOR=./ed3.sh git commit --allow-empty-message
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[3] 链式 hook —— 保留已有 hook'
# =============================================================================
REPO=$(new_repo chain)
cd "$REPO" || exit 1

# 预先放置一个自定义 hook
mkdir -p .git/hooks
cat > .git/hooks/commit-msg <<'PRE_HOOK'
#!/bin/sh
# 自定义 hook：给提交信息追加标记
printf '%s\n' '' 'Custom-Hook: yes' >> "$1"
exit 0
PRE_HOOK
chmod +x .git/hooks/commit-msg 2>/dev/null || true

sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
[ -f "$REPO/.git/hooks/commit-msg.commitlint-backup" ] \
  && ok '原有 hook 已备份' || bad '原有 hook 未备份'

echo 'a' > a.txt && git add a.txt
check '链式：合规提交放行' 0 git commit -m 'feat: chained commit'
git log -1 --format=%B 2>/dev/null | grep -q 'Custom-Hook: yes' \
  && ok '原有 hook 仍被调用' || bad '原有 hook 未被调用'

echo 'b' > b.txt && git add b.txt
check '链式：不合规提交仍被拦截' 1 git commit -m 'bad chained commit'
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[4] 合并 / 回滚 / rebase 辅助提交'
# =============================================================================
REPO=$(new_repo special)
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
cd "$REPO" || exit 1

git checkout -q -b feature
echo 'f' > f.txt && git add f.txt
check '分支上合规提交' 0 git commit -m 'feat: on feature branch'
git checkout -q -
echo 'm' > m.txt && git add m.txt
git commit -q --no-verify -m 'feat: on main'

check '合并提交（默认消息）放行' 0 git merge --no-ff feature
git log -1 --format=%s 2>/dev/null | grep -q '^Merge' \
  && ok '合并提交已进入历史' || bad '合并提交未进入历史'

check 'git revert 放行' 0 git revert --no-edit HEAD~1

echo 's' > s.txt && git add s.txt
check 'fixup! 提交放行' 0 git commit --fixup=HEAD
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[5] 配置文件与 git config'
# =============================================================================
REPO=$(new_repo config)
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
cd "$REPO" || exit 1

# type-enum 升级为 error。注意 chore 属于默认允许列表，
# 因此必须用真正未知的 type 才能验证拦截。
git config commitlint.rules.type-enum error
echo 'a' > a.txt && git add a.txt
check 'rules.type-enum=error 拦截未知 type' 1 git commit -m 'nope: unknown type'
check 'rules.type-enum=error 放行已知 type' 0 git commit -m 'feat: known type'
check 'rules.type-enum=error 放行默认列表中的 chore' 0 git commit -m 'chore: default allowed' --allow-empty
git config --unset commitlint.rules.type-enum

# strict
git config commitlint.strict true
echo 'b' > b.txt && git add b.txt
check 'strict=true 把警告变错误' 1 git commit -m 'feat: ends with a full stop.'
git config --unset commitlint.strict

# .commitlintrc
printf 'types = feat,fix,custom\nrules.type-enum = error\n' > .commitlintrc
echo 'c' > c.txt && git add c.txt
check 'rc 自定义 type 放行' 0 git commit -m 'custom: allowed by rc'
echo 'd' > d.txt && git add d.txt
check 'rc 未列出 type 拦截' 1 git commit -m 'nope: not in rc list'
rm -f .commitlintrc

# skip-patterns
git config --add commitlint.skip-patterns '^WIP'
echo 'e' > e.txt && git add e.txt
check 'skip-patterns 放行 WIP' 0 git commit -m 'WIP: work in progress'
git config --unset-all commitlint.skip-patterns
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[6] repo 布局（core.hooksPath）'
# =============================================================================
REPO=$(new_repo repolayout)
check 'repo 布局安装成功' 0 sh "$INSTALLER" --repo "$REPO" --layout repo --no-color
[ -f "$REPO/.githooks/commit-msg" ] && ok '.githooks/commit-msg 已创建' || bad '.githooks/commit-msg 未创建'
[ -f "$REPO/.githooks/commitlint.sh" ] && ok '.githooks/commitlint.sh 已创建' || bad '.githooks/commitlint.sh 未创建'
( cd "$REPO" && git config --get core.hooksPath ) | grep -q '^\.githooks$' \
  && ok 'core.hooksPath 已设置' || bad 'core.hooksPath 未设置'

cd "$REPO" || exit 1
echo 'a' > a.txt && git add a.txt
check 'repo 布局：不合规提交被拦截' 1 git commit -m 'bad message'
check 'repo 布局：合规提交放行' 0 git commit -m 'feat: good message'
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[7] 尊重已存在的 core.hooksPath'
# =============================================================================
REPO=$(new_repo hookspath)
cd "$REPO" || exit 1
mkdir -p my-hooks
git config core.hooksPath my-hooks
check '安装到自定义 hooksPath' 0 sh "$INSTALLER" --repo "$REPO" --no-color
[ -f "$REPO/my-hooks/commit-msg" ] && ok 'hook 装入 my-hooks' || bad 'hook 未装入 my-hooks'
echo 'a' > a.txt && git add a.txt
check '自定义 hooksPath 下拦截生效' 1 git commit -m 'bad message'
check '自定义 hooksPath 下放行生效' 0 git commit -m 'feat: good message'
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[8] 引擎缺失时的行为'
# =============================================================================
REPO=$(new_repo missing)
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
cd "$REPO" || exit 1
rm -f .git/hooks/commitlint.sh
echo 'a' > a.txt && git add a.txt
check '引擎缺失：默认放行（不阻塞开发）' 0 git commit -m 'bad message'
check_out '引擎缺失：给出警告' '找不到校验引擎' git commit -m 'another bad one' --allow-empty

# required=true 时拦截
git config commitlint.required true
check '引擎缺失 + required=true：拦截' 1 git commit -m 'bad again' --allow-empty
git config --unset commitlint.required
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[9] 诊断与卸载'
# =============================================================================
REPO=$(new_repo doctor)
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
check 'doctor：安装正常时返回 0' 0 sh "$INSTALLER" --repo "$REPO" --doctor --no-color
check_out 'doctor：报告 hook 已安装' 'hook 已安装' sh "$INSTALLER" --repo "$REPO" --doctor --no-color

# 破坏安装后 doctor 应报错（用 mv 移走，避免依赖 rm 行为）
mv "$REPO/.git/hooks/commit-msg" "$REPO/.git/hooks/commit-msg.disabled"
check 'doctor：hook 缺失时返回 1' 1 sh "$INSTALLER" --repo "$REPO" --doctor --no-color
check_out 'doctor：报告 hook 未安装' 'hook 未安装' sh "$INSTALLER" --repo "$REPO" --doctor --no-color
mv "$REPO/.git/hooks/commit-msg.disabled" "$REPO/.git/hooks/commit-msg"

# 重新安装后卸载
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
check '卸载成功' 0 sh "$INSTALLER" --repo "$REPO" --uninstall --no-color
[ ! -f "$REPO/.git/hooks/commit-msg" ] && ok 'hook 已移除' || bad 'hook 未移除'
[ ! -f "$REPO/.git/hooks/commitlint.sh" ] && ok '引擎已移除' || bad '引擎未移除'

# 卸载后提交不再被拦截
cd "$REPO" || exit 1
echo 'a' > a.txt && git add a.txt
check '卸载后不合规提交可提交' 0 git commit -m 'bad message after uninstall'
cd "$ROOT_DIR" || exit 1

# 卸载恢复原有 hook
REPO=$(new_repo restore)
cd "$REPO" || exit 1
cat > .git/hooks/commit-msg <<'PRE_HOOK'
#!/bin/sh
printf '%s\n' '' 'Restored-Hook: yes' >> "$1"
exit 0
PRE_HOOK
chmod +x .git/hooks/commit-msg 2>/dev/null || true
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
sh "$INSTALLER" --repo "$REPO" --uninstall --no-color >/dev/null 2>&1
grep -q 'Restored-Hook' "$REPO/.git/hooks/commit-msg" 2>/dev/null \
  && ok '卸载后原有 hook 已恢复' || bad '卸载后原有 hook 未恢复'
[ ! -f "$REPO/.git/hooks/commit-msg.commitlint-backup" ] \
  && ok '备份文件已清理' || bad '备份文件未清理'
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[10] 幂等性与升级'
# =============================================================================
REPO=$(new_repo idempotent)
check '首次安装' 0 sh "$INSTALLER" --repo "$REPO" --no-color
check '重复安装（幂等）' 0 sh "$INSTALLER" --repo "$REPO" --no-color
check '第三次安装（幂等）' 0 sh "$INSTALLER" --repo "$REPO" --no-color
[ ! -f "$REPO/.git/hooks/commit-msg.commitlint-backup" ] \
  && ok '重复安装未产生多余备份' || bad '重复安装产生了多余备份'

cd "$REPO" || exit 1
echo 'a' > a.txt && git add a.txt
check '多次安装后仍能拦截' 1 git commit -m 'bad message'
check '多次安装后仍能放行' 0 git commit -m 'feat: good message'
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[11] 从子目录提交'
# =============================================================================
REPO=$(new_repo subdir)
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
mkdir -p "$REPO/deep/nested"
cd "$REPO/deep/nested" || exit 1
echo 'a' > a.txt && git add a.txt
check '从子目录提交：拦截生效' 1 git commit -m 'bad message from subdir'
check '从子目录提交：放行生效' 0 git commit -m 'feat: good message from subdir'
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[12] CLI 独立使用（CI 场景）'
# =============================================================================
check 'CLI：合规消息' 0 sh "$ENGINE" -q -m 'feat: cli test'
check 'CLI：不合规消息' 1 sh "$ENGINE" -q -m 'bad cli message'
check_out 'CLI：JSON 输出 valid' '"valid":true' sh "$ENGINE" --format json -m 'feat: json test'
check_out 'CLI：JSON 输出 invalid' '"valid":false' sh "$ENGINE" --format json -m 'bad json'
check_out 'CLI：英文输出' 'missing type prefix' sh "$ENGINE" --lang en -m 'bad message'
check_out 'CLI：列出规则' 'header-format' sh "$ENGINE" --list-rules
check 'CLI：--strict 把警告变错误' 1 sh "$ENGINE" -q --strict -m 'feat: ends with full stop.'
check 'CLI：--stdin' 0 sh -c "printf 'feat: stdin test\n' | sh '$ENGINE' -q --stdin"

# --check-range
REPO=$(new_repo range)
cd "$REPO" || exit 1
git commit -q --allow-empty --no-verify -m 'feat: one'
git commit -q --allow-empty --no-verify -m 'bad two'
git commit -q --allow-empty --no-verify -m 'fix: three'
check '--check-range：含不合规提交时返回 1' 1 sh "$ENGINE" --check-range HEAD~3..HEAD
check '--check-range：全部合规时返回 0' 0 sh "$ENGINE" --check-range HEAD~1..HEAD
cd "$ROOT_DIR" || exit 1

# =============================================================================
head_ '[13] 安全性'
# =============================================================================
REPO=$(new_repo security)
sh "$INSTALLER" --repo "$REPO" --no-color >/dev/null 2>&1
cd "$REPO" || exit 1
echo 'a' > a.txt && git add a.txt
PWN="$WORK/pwned"
rm -f "$PWN"
# 消息含命令替换但结构合法（type=feat），不会被拦截；
# 关键验证点是其中的命令【未被执行】。另加一条无前缀的注入消息确认会被拦截。
check '命令注入消息（无前缀）被拦截' 1 git commit -m "\$(touch '$PWN') \`touch '$PWN'\`"
if [ -e "$PWN" ]; then
  bad '命令注入被执行（严重）'
  rm -f "$PWN"
else
  ok '命令注入未被执行'
fi
check '含引号与反斜杠的消息（无前缀）被拦截' 1 git commit -m 'has "quotes" and \back\slash'
check '含引号与反斜杠的合规消息放行' 0 git commit -m 'feat: has "quotes" and \back\slash'
cd "$ROOT_DIR" || exit 1

# =============================================================================
printf '\n============================================\n'
printf '通过: %s   失败: %s   合计: %s\n' "$PASS" "$FAIL" "$((PASS + FAIL))"
if [ "$FAIL" -gt 0 ]; then
  printf '\n失败用例:%s\n' "$FAILED"
  printf '============================================\n'
  exit 1
fi
printf '============================================\n'
printf '端到端测试全部通过\n'
exit 0
