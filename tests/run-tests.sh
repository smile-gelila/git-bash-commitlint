#!/bin/sh
# =============================================================================
#  git-bash-commitlint — 测试套件
#
#  用法：
#    sh tests/run-tests.sh              运行全部测试
#    sh tests/run-tests.sh --shell dash 用指定 shell 运行
#    sh tests/run-tests.sh --verbose    打印每条用例的判定
#
#  纯 POSIX sh；不依赖 bash 扩展。退出码 0 = 全部通过。
# =============================================================================

TAB=$(printf '\t')
CR=$(printf '\r')
NL='
'

TEST_SHELL=${TEST_SHELL:-sh}
VERBOSE=0
ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd -P)
ENGINE="$ROOT_DIR/bin/commitlint.sh"

PASS=0
FAIL=0
FAILED_NAMES=''
CURRENT=''

# ---- 参数 -----------------------------------------------------------------
while [ "$#" -gt 0 ]; do
  case "$1" in
    --shell)
      [ "$#" -ge 2 ] || { printf 'run-tests: --shell requires an argument\n' >&2; exit 2; }
      TEST_SHELL=$2; shift ;;
    --shell=*) TEST_SHELL=${1#--shell=} ;;
    -v | --verbose) VERBOSE=1 ;;
    -h | --help)
      printf '用法: sh tests/run-tests.sh [--shell <sh|dash|bash>] [--verbose]\n'
      exit 0 ;;
    *) printf 'run-tests: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

command -v "$TEST_SHELL" >/dev/null 2>&1 \
  || { printf 'run-tests: shell not found: %s\n' "$TEST_SHELL" >&2; exit 2; }

TMPDIR_T=$(mktemp -d 2>/dev/null || printf '%s' "${TMPDIR:-/tmp}/cl-tests.$$")
mkdir -p "$TMPDIR_T" 2>/dev/null || true
cleanup() { rm -rf "$TMPDIR_T" 2>/dev/null || true; }
trap cleanup EXIT INT TERM

# 在指定 shell 下运行引擎；stdout/stderr 丢弃，只取退出码
run_engine() {
  "$TEST_SHELL" "$ENGINE" "$@" >"$TMPDIR_T/out" 2>"$TMPDIR_T/err"
}

# 断言退出码。expect_rc: 0 = 通过，1 = 拦截
assert_rc() {
  _name=$1; _expect=$2; shift 2
  CURRENT=$_name
  run_engine "$@"
  _rc=$?
  if [ "$_rc" = "$_expect" ]; then
    PASS=$((PASS + 1))
    [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' "$_name"
  else
    FAIL=$((FAIL + 1))
    FAILED_NAMES="${FAILED_NAMES}${NL}  - $_name (expected rc=$_expect, got rc=$_rc)"
    printf '  FAIL %s (expected rc=%s, got rc=%s)\n' "$_name" "$_expect" "$_rc"
  fi
  return 0
}

# 断言某规则出现在输出中（用于确认拦截原因正确，而非偶然拦截）
assert_rule() {
  _name=$1; _rule=$2; shift 2
  CURRENT=$_name
  run_engine "$@"
  if grep -q "$_rule" "$TMPDIR_T/err" 2>/dev/null || grep -q "$_rule" "$TMPDIR_T/out" 2>/dev/null; then
    PASS=$((PASS + 1))
    [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' "$_name"
  else
    FAIL=$((FAIL + 1))
    FAILED_NAMES="${FAILED_NAMES}${NL}  - $_name (rule '$_rule' not reported)"
    printf '  FAIL %s (rule %s not reported)\n' "$_name" "$_rule"
  fi
  return 0
}

# 断言不出现某规则
assert_no_rule() {
  _name=$1; _rule=$2; shift 2
  CURRENT=$_name
  run_engine "$@"
  if grep -q "$_rule" "$TMPDIR_T/err" 2>/dev/null || grep -q "$_rule" "$TMPDIR_T/out" 2>/dev/null; then
    FAIL=$((FAIL + 1))
    FAILED_NAMES="${FAILED_NAMES}${NL}  - $_name (rule '$_rule' unexpectedly reported)"
    printf '  FAIL %s (rule %s unexpectedly reported)\n' "$_name" "$_rule"
  else
    PASS=$((PASS + 1))
    [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' "$_name"
  fi
  return 0
}

section() { printf '\n%s\n' "$1"; }

# =============================================================================
printf 'git-bash-commitlint 测试套件\n'
printf '  引擎: %s\n' "$ENGINE"
printf '  shell: %s\n' "$TEST_SHELL"
command -v git >/dev/null 2>&1 && printf '  git: %s\n' "$(git --version)"

# =============================================================================
section '[1] 规范原文示例 —— 必须全部通过'
# =============================================================================
assert_rc 'spec: description + BREAKING CHANGE footer' 0 -m \
'feat: allow provided config object to extend other configs

BREAKING CHANGE: `extends` key in config file is now used for extending other config files'

assert_rc 'spec: feat! breaking change' 0 -m \
'feat!: send an email to the customer when a product is shipped'

assert_rc 'spec: feat(api)! breaking change' 0 -m \
'feat(api)!: send an email to the customer when a product is shipped'

assert_rc 'spec: both ! and BREAKING CHANGE footer' 0 -m \
'feat!: drop support for Node 6

BREAKING CHANGE: use JavaScript features not available in Node 6.'

assert_rc 'spec: no body (docs)' 0 -m 'docs: correct spelling of CHANGELOG'

assert_rc 'spec: with scope' 0 -m 'feat(lang): add Polish language'

assert_rc 'spec: multi-paragraph body + multiple footers' 0 -m \
'fix: prevent racing of requests

Introduce a request id and a reference to latest request. Dismiss
incoming responses other than from latest request.

Remove timeouts which were used to mitigate the racing issue but are
obsolete now.

Reviewed-by: Z
Refs: #123'

assert_rc 'spec: revert with Refs footer' 0 -m \
'revert: let us never again speak of the noodle incident

Refs: 676104e, a215868'

# =============================================================================
section '[2] 规则 01/05 —— 前缀与描述'
# =============================================================================
assert_rule 'missing prefix' header-format -m 'added a new feature'
assert_rule 'no colon at all' header-format -m 'feat add thing'
assert_rule 'colon without space' header-format -m 'feat:add thing'
assert_rule 'space before colon' header-format -m 'feat : add thing'
assert_rule 'empty description' description-empty -m 'feat:'
assert_rule 'empty description with space' description-empty -m 'feat: '
assert_rule 'type only, no colon' header-format -m 'feat'
assert_rc 'minimal valid' 0 -m 'feat: x'
assert_rc 'single char description' 0 -m 'fix: x'

# =============================================================================
section '[3] 规则 02/03/14/15 —— type'
# =============================================================================
assert_rule 'unknown type warns (rule 14 allows it)' type-enum -m 'feet: typo type'
assert_rc 'unknown type does not block by default' 0 -m 'feet: typo type'
assert_rule 'uppercase type is accepted but warns' type-case -m 'FEAT: uppercase type'
assert_rc 'uppercase type passes (rule 15: case-insensitive)' 0 -m 'FEAT: uppercase type'
assert_rule 'empty type' type-empty -m ': no type'
assert_rule 'type with space' type-charset -m 'fe at: bad type'
# fe(at) 结构合法（type=fe + scope=at），规范未禁止短 type；仅 type-enum 警告
assert_rule 'short type with scope warns enum' type-enum -m 'fe(at): short type'
assert_rc 'short type with scope is structurally valid' 0 -m 'fe(at): short type'
assert_rule 'type starting with dash' type-charset -m '-feat: bad type'
assert_rule 'type ending with dot' type-charset -m 'feat.: bad type'
assert_rc 'type with digits' 0 -m 'feat2: numeric type'
assert_rc 'type with hyphen' 0 -m 'hot-fix: hyphenated type'
assert_rc 'type with underscore' 0 -m 'my_type: underscored type'
assert_rc 'type with dot' 0 -m 'feat.core: dotted type'

# =============================================================================
section '[4] 规则 04 —— scope'
# =============================================================================
assert_rc 'simple scope' 0 -m 'feat(parser): add arrays'
assert_rc 'scope with slash' 0 -m 'feat(api/v2): new endpoint'
assert_rc 'scope with hyphen' 0 -m 'feat(user-auth): login'
assert_rc 'scope with dots' 0 -m 'feat(core.io): refactor'
assert_rc 'scope with underscore' 0 -m 'feat(my_module): tweak'
assert_rule 'empty scope' scope-empty -m 'feat(): no scope'
assert_rule 'unbalanced open paren' scope-unbalanced -m 'feat(parser: unbalanced'
assert_rule 'unbalanced close paren' scope-unbalanced -m 'feat parser): unbalanced'
assert_rule 'scope with space' scope-charset -m 'feat(my scope): spaced scope'
assert_rule 'scope with colon' scope-charset -m 'feat(a:b): colon in scope'
assert_rule 'nested parens in scope' scope-unbalanced -m 'feat(a(b)): nested'
assert_rule 'text after closing paren' scope-unbalanced -m 'feat(api)x: trailing text'
assert_rule 'two scope groups' scope-unbalanced -m 'feat(a)(b): two groups'

# =============================================================================
section '[5] 规则 11/12/13/16 —— 破坏性变更'
# =============================================================================
assert_rc 'BREAKING CHANGE footer' 0 -m \
'feat: change api

BREAKING CHANGE: api v1 removed'
assert_rc 'BREAKING-CHANGE synonym (rule 16)' 0 -m \
'feat: change api

BREAKING-CHANGE: api v1 removed'
assert_rule 'lowercase breaking change' breaking-change-case -m \
'feat: change api

breaking change: api v1 removed'
assert_rule 'mixed case Breaking Change' breaking-change-case -m \
'feat: change api

Breaking Change: api v1 removed'
assert_rule 'BREAKING CHANGE without colon' breaking-change-format -m \
'feat: change api

BREAKING CHANGE api v1 removed'
assert_rule 'BREAKING CHANGE with empty value' breaking-change-empty -m \
'feat: change api

BREAKING CHANGE: '
assert_rule 'BREAKING CHANGE token only' breaking-change-empty -m \
'feat: change api

BREAKING CHANGE:'
assert_rc 'BREAKING CHANGE value with colons' 0 -m \
'feat: change api

BREAKING CHANGE: use config key "a: b" instead'
assert_rc '! without footer is enough (rule 13)' 0 -m 'refactor!: drop old api'

# =============================================================================
section '[6] 规则 06/07 —— 正文'
# =============================================================================
assert_rule 'body without blank line' body-missing-blank-line -m \
'feat: add thing
body starts immediately'
assert_rc 'body after blank line' 0 -m \
'feat: add thing

body starts after blank line'
assert_rc 'multiple blank lines before body' 0 -m \
'feat: add thing


body after two blank lines'
assert_rc 'multi-paragraph body' 0 -m \
'feat: add thing

paragraph one

paragraph two'
assert_rc 'body with continuation lines' 0 -m \
'fix: prevent racing

Introduce a request id. Dismiss
incoming responses other than from latest request.'

# =============================================================================
section '[7] 规则 08/09/10 —— footer'
# =============================================================================
assert_rc 'Reviewed-by footer' 0 -m 'feat: x

Reviewed-by: Z'
assert_rc 'Refs with # separator' 0 -m 'feat: x

Refs #123'
assert_rc 'Refs with colon separator' 0 -m 'feat: x

Refs: #123'
# 规范规则 09：footer token 必须用 "-" 代替空白。token 含空白即视为正文，
# 而非 footer，因此不报错（避免误拦合法提交）。正确写法见下一条。
assert_rc 'footer token with space is body, not error' 0 -m \
'feat: x

Reviewed by: Z'
assert_no_rule 'footer token with space reports nothing' footer-token-format -m \
'feat: x

Reviewed by: Z'
assert_rc 'correct hyphenated token passes' 0 -m \
'feat: x

Reviewed-by: Z'
# token 含下划线但无空白 -> 识别为 footer，token 非法 -> 报错
assert_rule 'footer token with underscore' footer-token-format -m \
'feat: x

Reviewed_by: Z'
assert_rc 'footer token with digits' 0 -m 'feat: x

Issue-123: fixed'
assert_rc 'multiple footers' 0 -m \
'feat: x

Reviewed-by: Z
Refs: #123
Closes: #456'
assert_rc 'footer value with spaces' 0 -m \
'feat: x

Signed-off-by: A B C'
assert_rc 'footer value with colon' 0 -m \
'feat: x

See: http://example.com:8080/x'
assert_rc 'footer multi-line value (rule 10)' 0 -m \
'feat: x

Refs: #123
  continued on next line'
assert_rc 'body paragraph not mistaken for footer' 0 -m \
'feat: x

This is a normal body paragraph that mentions: something'
assert_no_rule 'body paragraph reports no footer error' footer-token-format -m \
'feat: x

This is a normal body paragraph that mentions: something'
assert_rc 'body starting with Breaking changes is body' 0 -m \
'feat: x

Breaking changes are hard to get right'
assert_rc 'body with one space before colon is body' 0 -m \
'feat: x

Note this: it is body text'
assert_rule 'footer empty value warns' footer-empty-value -m \
'feat: x

Refs:'
assert_no_rule 'valid footer has no empty-value warning' footer-empty-value -m \
'feat: x

Refs: #123'

# =============================================================================
section '[8] 消息规整 —— 注释 / scissors / 空白 / BOM / CRLF'
# =============================================================================
assert_rc 'git comment lines stripped' 0 -m \
'feat: add thing

# Please enter the commit message for your changes.
# Lines starting with # are ignored.'

assert_rc 'scissors + verbose diff truncated' 0 -m \
'feat: add thing

# ------------------------ >8 ------------------------
diff --git a/x b/x
--- a/x
+++ b/x
@@ -1 +1 @@
-old
+new'

assert_rc 'CRLF line endings' 0 -m "$(printf 'feat: crlf message\r\n\r\nbody\r\n')"
assert_rc 'trailing whitespace on header' 0 -m 'feat: trailing spaces   '
assert_rc 'trailing whitespace on body' 0 -m "$(printf 'feat: x\n\nbody   \n')"
assert_rc 'leading blank lines' 0 -m "$(printf '\n\nfeat: leading blanks\n')"
assert_rc 'trailing blank lines' 0 -m "$(printf 'feat: trailing blanks\n\n\n')"
assert_rc 'UTF-8 BOM stripped' 0 -m "$(printf '\357\273\277feat: bom message')"
assert_rc 'no trailing newline' 0 -m "$(printf 'feat: no newline')"
assert_rule 'empty message' empty-message -m ''
assert_rule 'whitespace-only message' empty-message -m '    '
assert_rule 'comments-only message' empty-message -m '# only a comment'
# scissors 之前没有任何内容 -> 规整后为空 -> 应报 empty-message
assert_rule 'diff-only message is empty' empty-message -m \
'# ------------------------ >8 ------------------------
diff --git a/x b/x
+new'

# =============================================================================
section '[9] 标题长度与风格警告'
# =============================================================================
LONG_DESC='this description is intentionally very long so that the total header exceeds the default limit of seventy two characters'
assert_rule 'long header warns' header-max-length -m "feat: $LONG_DESC"
assert_rc 'long header passes by default' 0 -m "feat: $LONG_DESC"
assert_rule 'long header blocks with --strict' header-max-length --strict -m "feat: $LONG_DESC"
assert_rc 'exactly 72 chars passes' 0 -m \
"$(printf 'feat: %s' 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx')"
assert_rule 'full stop at end warns' subject-full-stop -m 'feat: add thing.'
assert_rc 'full stop does not block by default' 0 -m 'feat: add thing.'
assert_rule 'full stop blocks with --strict' subject-full-stop --strict -m 'feat: add thing.'
assert_rule 'chinese full stop warns' subject-full-stop -m 'feat: 添加功能。'
assert_rule 'extra space before description warns' description-leading-space -m 'feat:  two spaces'

# =============================================================================
section '[10] Unicode —— 字符数而非字节数'
# =============================================================================
# 68 个中文字符 = 68 字符、204 字节；字节计数会误判为超限，字符计数不会
_CJK68='中文标题测试中文标题测试中文标题测试中文标题测试中文标题测试中文标题测试中文标题测试中文标题测试'
assert_rc 'CJK header counted by chars, not bytes' 0 -m "feat: $_CJK68"
assert_no_rule 'CJK header does not trigger length rule' header-max-length -m "feat: $_CJK68"
assert_rc 'emoji in description' 0 -m 'feat: add 🎉 celebration'
assert_rc 'CJK description' 0 -m 'feat: 支持多段落正文与多个 footer'
assert_rule 'CJK full-width colon is rejected' header-format -m 'feat：中文冒号'

# =============================================================================
section '[11] 忽略规则 —— merge / revert / fixup / squash / amend'
# =============================================================================
assert_rc 'Merge branch' 0 -m 'Merge branch main into feature'
assert_rc 'Merge pull request' 0 -m 'Merge pull request #42 from user/branch'
assert_rc 'Merge remote-tracking branch' 0 -m 'Merge remote-tracking branch origin/main'
assert_rc 'Merge tag' 0 -m 'Merge tag v1.0.0'
assert_rc 'Revert with quotes' 0 -m 'Revert "feat: add thing"'
assert_rc 'revert: prefix' 0 -m 'revert: undo the thing'
assert_rc 'fixup!' 0 -m 'fixup! feat: add thing'
assert_rc 'squash!' 0 -m 'squash! feat: add thing'
assert_rc 'amend!' 0 -m 'amend! feat: add thing'
assert_no_rule 'skipped message reports no rule' header-format -m 'Merge branch main'

# =============================================================================
section '[12] 配置 —— git config / .commitlintrc / 命令行'
# =============================================================================
CFG_REPO="$TMPDIR_T/cfg"
mkdir -p "$CFG_REPO"
(
  cd "$CFG_REPO" || exit 1
  git init -q . 2>/dev/null
  git config user.email t@example.com
  git config user.name Tester
  git config commitlint.types 'feat,fix,docs'
) || true

run_in_repo() {
  ( cd "$CFG_REPO" && "$TEST_SHELL" "$ENGINE" "$@" ) >"$TMPDIR_T/out" 2>"$TMPDIR_T/err"
}

assert_rc_repo() {
  _name=$1; _expect=$2; shift 2
  CURRENT=$_name
  run_in_repo "$@"
  _rc=$?
  if [ "$_rc" = "$_expect" ]; then
    PASS=$((PASS + 1))
    [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' "$_name"
  else
    FAIL=$((FAIL + 1))
    FAILED_NAMES="${FAILED_NAMES}${NL}  - $_name (expected rc=$_expect, got rc=$_rc)"
    printf '  FAIL %s (expected rc=%s, got rc=%s)\n' "$_name" "$_expect" "$_rc"
  fi
}

assert_rule_repo() {
  _name=$1; _rule=$2; shift 2
  CURRENT=$_name
  run_in_repo "$@"
  if grep -q "$_rule" "$TMPDIR_T/err" 2>/dev/null || grep -q "$_rule" "$TMPDIR_T/out" 2>/dev/null; then
    PASS=$((PASS + 1))
    [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' "$_name"
  else
    FAIL=$((FAIL + 1))
    FAILED_NAMES="${FAILED_NAMES}${NL}  - $_name (rule '$_rule' not reported)"
    printf '  FAIL %s (rule %s not reported)\n' "$_name" "$_rule"
  fi
}

assert_rc_repo 'git config types: allowed type passes' 0 -m 'feat: x'
assert_rc_repo 'git config types: unknown type still warns' 0 -m 'chore: x'
assert_rule_repo 'git config types: unknown type reports enum' type-enum -m 'chore: x'

# 把 type-enum 升级为 error
( cd "$CFG_REPO" && git config commitlint.rules.type-enum error ) 2>/dev/null || true
assert_rc_repo 'rules.type-enum=error blocks unknown type' 1 -m 'chore: x'
assert_rc_repo 'rules.type-enum=error allows known type' 0 -m 'feat: x'
( cd "$CFG_REPO" && git config --unset commitlint.rules.type-enum ) 2>/dev/null || true

# header-max-length
( cd "$CFG_REPO" && git config commitlint.header-max-length 20 ) 2>/dev/null || true
assert_rule_repo 'git config header-max-length=20 triggers' header-max-length \
  -m 'feat: a description longer than twenty characters'
( cd "$CFG_REPO" && git config --unset commitlint.header-max-length ) 2>/dev/null || true

# skip-patterns
( cd "$CFG_REPO" && git config --add commitlint.skip-patterns '^WIP' ) 2>/dev/null || true
assert_rc_repo 'skip-patterns ^WIP skips validation' 0 -m 'WIP: not ready yet'
# skip-patterns 只放行 ^WIP；其它消息照常校验。
# 注意：'nope: xxx' 结构合法（type=nope），仅 type-enum 警告、不拦截；
# 因此这里用真正缺少前缀的消息来验证「未被跳过时仍会拦截」。
assert_rc_repo 'skip-patterns does not match other' 1 -m 'not a valid message at all'
assert_rule_repo 'non-skipped message reports header-format' header-format -m 'not a valid message at all'
assert_rc_repo 'skip-patterns still validates valid messages' 0 -m 'feat: proper message'
assert_rc_repo 'structurally valid unknown type only warns' 0 -m 'nope: structurally fine'
( cd "$CFG_REPO" && git config --unset-all commitlint.skip-patterns ) 2>/dev/null || true

# ignore-defaults
( cd "$CFG_REPO" && git config commitlint.ignore-defaults true ) 2>/dev/null || true
assert_rc_repo 'ignore-defaults=true makes Merge branch invalid' 1 -m 'Merge branch main'
( cd "$CFG_REPO" && git config --unset commitlint.ignore-defaults ) 2>/dev/null || true
assert_rc_repo 'default ignores restored after unset' 0 -m 'Merge branch main'

# strict
( cd "$CFG_REPO" && git config commitlint.strict true ) 2>/dev/null || true
assert_rc_repo 'strict=true blocks warning-level rules' 1 -m 'feat: ends with full stop.'
( cd "$CFG_REPO" && git config --unset commitlint.strict ) 2>/dev/null || true

# .commitlintrc
printf 'types = feat,fix,docs,custom\nheader-max-length = 30\nrules.type-enum = error\n' \
  > "$CFG_REPO/.commitlintrc"
assert_rc_repo 'rc: custom type allowed' 0 -m 'custom: x'
assert_rc_repo 'rc: unlisted type blocked (rules.type-enum=error)' 1 -m 'chore: x'
assert_rule_repo 'rc: header-max-length=30 enforced' header-max-length \
  -m 'feat: a description longer than thirty chars'
printf 'unknown-key = 1\nbroken line without equals\n' > "$CFG_REPO/.commitlintrc"
assert_rc_repo 'rc: unknown keys tolerated' 0 -m 'feat: x'
rm -f "$CFG_REPO/.commitlintrc"

# =============================================================================
section '[13] 输出格式 —— JSON / 语言 / 退出码'
# =============================================================================
run_engine --format json -m 'feat: valid'
if grep -q '"valid":true' "$TMPDIR_T/out" 2>/dev/null; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'json: valid message'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - json: valid message"
  printf '  FAIL %s\n' 'json: valid message'
fi

run_engine --format json -m 'no prefix here'
if grep -q '"valid":false' "$TMPDIR_T/out" 2>/dev/null \
   && grep -q '"rule":"header-format"' "$TMPDIR_T/out" 2>/dev/null; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'json: invalid message'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - json: invalid message"
  printf '  FAIL %s\n' 'json: invalid message'
fi

run_engine --format json -m 'Merge branch main'
if grep -q '"skipped":true' "$TMPDIR_T/out" 2>/dev/null; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'json: skipped message'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - json: skipped message"
  printf '  FAIL %s\n' 'json: skipped message'
fi

run_engine --lang en -m 'no prefix here'
if grep -q 'missing type prefix' "$TMPDIR_T/err" 2>/dev/null; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'lang en: english output'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - lang en: english output"
  printf '  FAIL %s\n' 'lang en: english output'
fi

run_engine --lang zh -m 'no prefix here'
if grep -q '缺少类型前缀' "$TMPDIR_T/err" 2>/dev/null; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'lang zh: chinese output'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - lang zh: chinese output"
  printf '  FAIL %s\n' 'lang zh: chinese output'
fi

# --hook 模式：成功时静默（先用合法消息建文件）
printf 'feat: hook silent test\n' > "$TMPDIR_T/hook_silent"
run_engine --hook "$TMPDIR_T/hook_silent"
if [ ! -s "$TMPDIR_T/err" ] && [ ! -s "$TMPDIR_T/out" ]; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'hook mode silent on success'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - hook mode silent on success"
  printf '  FAIL %s\n' 'hook mode silent on success'
fi

# --quiet：成功时静默
run_engine --quiet -m 'feat: valid'
if [ ! -s "$TMPDIR_T/err" ] && [ ! -s "$TMPDIR_T/out" ]; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'quiet mode silent on success'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - quiet mode silent on success"
  printf '  FAIL %s\n' 'quiet mode silent on success'
fi

# --list-rules
run_engine --list-rules
if grep -q 'header-format' "$TMPDIR_T/out" 2>/dev/null \
   && grep -q 'type-enum' "$TMPDIR_T/out" 2>/dev/null; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'list-rules output'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - list-rules output"
  printf '  FAIL %s\n' 'list-rules output'
fi

# 文件输入
printf 'feat: from file\n' > "$TMPDIR_T/msg_ok"
assert_rc 'file input: valid' 0 "$TMPDIR_T/msg_ok"
printf 'bad message\n' > "$TMPDIR_T/msg_bad"
assert_rc 'file input: invalid' 1 "$TMPDIR_T/msg_bad"

# stdin 输入
CURRENT='stdin input'
printf 'feat: from stdin\n' | "$TEST_SHELL" "$ENGINE" >"$TMPDIR_T/out" 2>"$TMPDIR_T/err"
if [ $? = 0 ]; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'stdin input'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - stdin input"
  printf '  FAIL %s\n' 'stdin input'
fi

# 不存在的文件 → 退出码 2
CURRENT='missing file'
run_engine "$TMPDIR_T/does-not-exist"
if [ $? = 2 ]; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'missing file -> rc 2'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - missing file -> rc 2"
  printf '  FAIL %s\n' 'missing file -> rc 2'
fi

# 未知选项 → 退出码 2
CURRENT='unknown option'
run_engine --nope
if [ $? = 2 ]; then
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'unknown option -> rc 2'
else
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - unknown option -> rc 2"
  printf '  FAIL %s\n' 'unknown option -> rc 2'
fi

# =============================================================================
section '[14] 安全性 —— 消息内容不得被解释执行'
# =============================================================================
# 消息无 type 前缀 -> 被拦截；同时确认其中的命令未被执行
assert_rc 'command substitution in message is inert' 1 -m '$(touch /tmp/cl-pwned-1) `touch /tmp/cl-pwned-2`'
if [ -e /tmp/cl-pwned-1 ] || [ -e /tmp/cl-pwned-2 ]; then
  FAIL=$((FAIL + 1)); FAILED_NAMES="${FAILED_NAMES}${NL}  - command injection"
  printf '  FAIL command injection: file was created\n'
  rm -f /tmp/cl-pwned-1 /tmp/cl-pwned-2
else
  PASS=$((PASS + 1)); [ "$VERBOSE" = 1 ] && printf '  ok   %s\n' 'command injection blocked'
fi
assert_rc 'quotes and backslashes in header' 1 -m 'has "quotes" and \back\slash no prefix'
assert_rc 'quotes in valid message' 0 -m 'feat: has "quotes" and \back\slash'
assert_rc 'percent signs in message' 0 -m 'feat: 100% done %s %d'
assert_rc 'here-doc delimiter in message' 0 -m 'feat: contains CL_MSG_EOF text'
assert_rc 'very long body does not hang' 0 -m \
"$(printf 'feat: long body\n\n'; i=0; while [ $i -lt 300 ]; do printf 'line %s of body text\n' "$i"; i=$((i+1)); done)"

# =============================================================================
section '[15] 消息规整边界 —— 真实 commit-msg 文件'
# =============================================================================
# 模拟 git 传给 hook 的原始文件（含注释与 verbose diff）
printf 'feat: hook file test\n\n# Please enter the commit message\n# On branch main\n' \
  > "$TMPDIR_T/hook_raw"
assert_rc 'hook file with git comments' 0 "$TMPDIR_T/hook_raw"

printf 'feat: hook file with diff\n\n# ------------------------ >8 ------------------------\ndiff --git a/x b/x\n+new\n' \
  > "$TMPDIR_T/hook_diff"
assert_rc 'hook file with scissors diff' 0 "$TMPDIR_T/hook_diff"

printf 'bad hook message\n\n# comment\n' > "$TMPDIR_T/hook_bad"
assert_rc 'hook file invalid' 1 "$TMPDIR_T/hook_bad"

printf '' > "$TMPDIR_T/hook_empty"
assert_rule 'hook file empty' empty-message "$TMPDIR_T/hook_empty"

# =============================================================================
# 汇总
# =============================================================================
printf '\n============================================\n'
printf '通过: %s   失败: %s   合计: %s\n' "$PASS" "$FAIL" "$((PASS + FAIL))"
if [ "$FAIL" -gt 0 ]; then
  printf '\n失败用例:%s\n' "$FAILED_NAMES"
  printf '============================================\n'
  exit 1
fi
printf '============================================\n'
printf '全部通过\n'
exit 0
