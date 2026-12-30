#!/bin/sh
# =============================================================================
#  git-bash-commitlint
#  Conventional Commits v1.0.0 校验引擎（纯 POSIX sh，零第三方依赖）
#
#  设计目标：
#    * 只依赖 Git Bash / POSIX sh 自带的工具（sh、sed、tr、wc、grep、git）
#    * 在 Windows(Git Bash)、macOS、Linux 上行为完全一致
#    * commit-msg hook 收到的是「未清理」的原始文件，本引擎自行复刻 git 的
#      cleanup 语义（剥离注释、截断 scissors、规整空白），避免误拦截
#
#  性能约定（Windows 上每次 fork 约 25ms，故热路径严格限制 fork 次数）：
#    * 全部 git 配置用一次 `git config --get-regexp` 读取，纯 shell 解析
#    * 长度统计对纯 ASCII 走 ${#var} 零 fork，仅多字节时才调用一次 awk
#    * 忽略规则对「字面前缀」走 case 零 fork，仅真正则才调用 grep
#    * 彩色转义序列仅在确实要输出时才初始化
#
#  规范：https://www.conventionalcommits.org/en/v1.0.0/#specification
#  许可：MIT
# =============================================================================

CL_PROG='git-bash-commitlint'
CL_VERSION='1.0.0'
CL_SPEC_URL_ZH='https://www.conventionalcommits.org/zh-hans/v1.0.0/'
CL_SPEC_URL_EN='https://www.conventionalcommits.org/en/v1.0.0/'

# ---- 不可见字符 -----------------------------------------------------------
US=$(printf '\037')                 # 字段分隔符（Unit Separator）
TAB=$(printf '\t')
CR=$(printf '\r')
BOM=$(printf '\357\273\277')        # UTF-8 BOM
NL='
'
# git 的 scissors 标记（verbose diff 的分界线）
SCISSORS='------------------------ >8 ------------------------'

# ---- 内置默认值 -----------------------------------------------------------
# 允许的 type（规范规则 14 允许其它 type，故 type-enum 默认仅为警告）
DEFAULT_TYPES='feat,fix,docs,style,refactor,perf,test,build,ci,chore,revert'
DEFAULT_HEADER_MAX=72
# 默认忽略的标题（合并/回滚/rebase 辅助提交），与 commitlint defaultIgnores 对齐
DEFAULT_SKIP="^Merge branch${US}^Merge pull request${US}^Merge remote-tracking branch${US}^Merge tag${US}^Revert ${US}^Revert:${US}^fixup!${US}^squash!${US}^amend!${US}^Apply patch"

# 全部规则 ID（顺序即文档顺序）
KNOWN_RULES="empty-message${US}header-format${US}type-empty${US}type-charset${US}scope-unbalanced${US}scope-empty${US}scope-charset${US}description-empty${US}body-missing-blank-line${US}footer-token-format${US}breaking-change-case${US}breaking-change-format${US}breaking-change-empty${US}type-enum${US}type-case${US}header-max-length${US}subject-full-stop${US}description-leading-space${US}footer-empty-value"

# ---- 运行期状态 -----------------------------------------------------------
LN_COUNT=0            # 规整后的行数
RAW_COUNT=0
FINDINGS=''           # findings 记录，换行分隔记录、US 分隔字段
CONFIG_WARNINGS=''
ERR_COUNT=0
WARN_COUNT=0
CL_SKIPPED=0
CL_HEADER=''
CL_HEADER_LINE=1
CL_LANG='zh'
CL_STRICT=0
CL_FORMAT='text'
CL_QUIET=0
CL_HOOK=0
CL_COLOR_MODE='auto'
CL_TYPES=''
CL_TYPES_LC=''
CL_TYPES_ALL=0
CL_TYPES_DISPLAY=''
CL_HEADER_MAX=72
CL_SKIP=''
CL_IGNORE_DEFAULTS=0
CL_COMMENT='#'
CL_RULES_GIT=''
CL_RULES_RC=''
CL_EXAMPLES=''
CL_SPEC_URL=''
CL_COLORS_READY=0
CL_RED=''; CL_YEL=''; CL_GRN=''; CL_DIM=''; CL_BOLD=''; CL_RST=''

# ---- 退出码 ---------------------------------------------------------------
# 0 通过（可能含警告） / 1 存在错误（hook 拦截） / 2 用法或运行环境错误

# =============================================================================
#  基础工具
# =============================================================================

die() {
  printf '%s: %s\n' "$CL_PROG" "$1" >&2
  exit "${2:-2}"
}

lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# 把控制字符替换为 ?（同时保证 findings 字段内不会出现分隔符）
sanitize() { printf '%s' "$1" | tr '\001-\037\177' '?'; }

trim_ws() {
  _tw=$1
  while :; do
    case "$_tw" in ' '*|*"$TAB"*) _tw=${_tw#?} ;; *) break ;; esac
  done
  while :; do
    case "$_tw" in *' '|*"$TAB") _tw=${_tw%?} ;; *) break ;; esac
  done
  printf '%s' "$_tw"
}

# 按「字符数」统计长度，结果写入 CL_LEN。
# 纯 ASCII 直接用 ${#var}（零 fork，三种 shell 结果一致）；
# 含多字节时用 awk 统计：字节数 - UTF-8 续字节数。
# 不能一律用 ${#var}：dash 与 bash 对多字节字符的返回结果不一致。
char_len() {
  case "$1" in
    *[!\ -~]*) ;;
    *)
      CL_LEN=${#1}
      return 0
      ;;
  esac
  # 必须强制 C locale：在 UTF-8 locale 下 [\200-\277] 是非法范围（gawk 会报错），
  # 且 length() 会按字符而非字节计数，导致结果随环境变化。
  CL_LEN=$(CL_LEN_S=$1 LC_ALL=C awk 'BEGIN {
    s = ENVIRON["CL_LEN_S"]; t = s
    k = gsub(/[\200-\277]/, "", t)
    printf "%d", length(s) - k
  }')
  [ -n "$CL_LEN" ] || CL_LEN=0
}

parse_bool() {
  case "$1" in
    1 | true | TRUE | True | yes | YES | Yes | on | ON | On | always | ALWAYS | Always)
      printf '1' ;;
    0 | false | FALSE | False | no | NO | No | off | OFF | Off | never | NEVER | Never)
      printf '0' ;;
    *) printf '' ;;
  esac
}

json_esc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }

# =============================================================================
#  多语言文案
# =============================================================================

EXAMPLES_ZH='feat: 允许配置对象继承其它配置
fix(parser): 修复数组解析问题
feat(api)!: 订单发货时发送邮件
docs: 修正 CHANGELOG 拼写
feat: 支持多段落正文与多个 footer

正文第二段。

Reviewed-by: Z
Refs: #123
BREAKING CHANGE: 环境变量现在优先于配置文件
revert: 撤销某次提交

Refs: 676104e, a215868'

EXAMPLES_EN='feat: allow provided config object to extend other configs
fix(parser): fix array parsing issue
feat(api)!: send an email when a product is shipped
docs: correct spelling of CHANGELOG
feat: support multi-paragraph body and multiple footers

Second body paragraph.

Reviewed-by: Z
Refs: #123
BREAKING CHANGE: environment variables now take precedence
revert: let us never again speak of the noodle incident

Refs: 676104e, a215868'

# t <key> [arg1] [arg2] —— 取本地化文案；用户数据只作为 %s 参数传入
t() {
  _tk=$1
  shift 2>/dev/null || true
  case "$CL_LANG:$_tk" in
    # ---- 错误 ----
    zh:err-empty-message) printf '提交信息为空（去除注释、空行与 diff 之后没有任何内容）' ;;
    en:err-empty-message) printf 'commit message is empty (nothing left after removing comments, blank lines and diff)' ;;
    zh:err-prefix-missing) printf '缺少类型前缀，必须形如 <type>[(<scope>)][!]: <description>' ;;
    en:err-prefix-missing) printf 'missing type prefix; expected <type>[(<scope>)][!]: <description>' ;;
    zh:err-colon-space) printf '类型/范围之后必须是「冒号 + 一个空格」（": "），描述紧随其后' ;;
    en:err-colon-space) printf 'the type/scope must be followed by a colon and a single space (": "), then the description' ;;
    zh:err-space-before-colon) printf '冒号前不能有空格；「!」与「:」必须紧贴类型/范围' ;;
    en:err-space-before-colon) printf 'no space before the colon; "!" and ":" must be adjacent to the type/scope' ;;
    zh:err-desc-empty) printf '冒号后缺少描述（description）' ;;
    en:err-desc-empty) printf 'missing description after the colon' ;;
    zh:err-type-empty) printf '缺少类型（type），例如 feat、fix、docs' ;;
    en:err-type-empty) printf 'missing type, e.g. feat, fix, docs' ;;
    zh:err-type-charset) printf '类型（type）含非法字符（空白、括号、冒号、感叹号）：%s' "$1" ;;
    en:err-type-charset) printf 'type contains invalid characters (whitespace, parentheses, colon, "!"): %s' "$1" ;;
    zh:err-type-edge) printf '类型（type）不能以标点符号开头或结尾：%s' "$1" ;;
    en:err-type-edge) printf 'type must not start or end with punctuation: %s' "$1" ;;
    zh:err-scope-unbalanced) printf '范围（scope）括号不匹配，应为 type(scope):' ;;
    en:err-scope-unbalanced) printf 'unbalanced parentheses in scope; expected type(scope):' ;;
    zh:err-scope-empty) printf '范围（scope）不能是空括号 ()' ;;
    en:err-scope-empty) printf 'scope must not be an empty pair of parentheses' ;;
    zh:err-scope-charset) printf '范围（scope）含非法字符（空白、括号、冒号、感叹号）：%s' "$1" ;;
    en:err-scope-charset) printf 'scope contains invalid characters (whitespace, parentheses, colon, "!"): %s' "$1" ;;
    zh:err-body-blank) printf '正文（body）必须在描述之后空一行再开始' ;;
    en:err-body-blank) printf 'the body must start one blank line after the description' ;;
    zh:err-footer-token) printf 'footer 的 token 只能由字母、数字和「-」组成，空白请改用「-」：%s' "$1" ;;
    en:err-footer-token) printf 'footer token must use letters, digits and "-" only (use "-" instead of whitespace): %s' "$1" ;;
    zh:err-bc-case) printf '破坏性变更必须写作全大写 BREAKING CHANGE（或 BREAKING-CHANGE）：%s' "$1" ;;
    en:err-bc-case) printf 'a breaking change must be written as uppercase BREAKING CHANGE (or BREAKING-CHANGE): %s' "$1" ;;
    zh:err-bc-format) printf 'BREAKING CHANGE 必须用「冒号 + 空格」分隔并跟随描述：%s' "$1" ;;
    en:err-bc-format) printf 'BREAKING CHANGE must use a colon and a space, followed by a description: %s' "$1" ;;
    zh:err-bc-empty) printf 'BREAKING CHANGE 之后缺少描述' ;;
    en:err-bc-empty) printf 'missing description after BREAKING CHANGE' ;;
    # ---- 警告 ----
    zh:warn-type-enum) printf '类型（type）"%s" 不在允许列表中：%s' "$1" "$2" ;;
    en:warn-type-enum) printf 'type "%s" is not in the allowed list: %s' "$1" "$2" ;;
    zh:warn-type-case) printf '建议类型（type）统一使用小写：%s' "$1" ;;
    en:warn-type-case) printf 'consider a lowercase type for consistency: %s' "$1" ;;
    zh:warn-header-len) printf '标题长 %s 个字符，超过上限 %s' "$1" "$2" ;;
    en:warn-header-len) printf 'header is %s characters long, exceeding the limit of %s' "$1" "$2" ;;
    zh:warn-full-stop) printf '描述（description）不应以句号结尾' ;;
    en:warn-full-stop) printf 'the description should not end with a full stop' ;;
    zh:warn-desc-space) printf '描述（description）前存在多余空格' ;;
    en:warn-desc-space) printf 'extra whitespace before the description' ;;
    zh:warn-footer-empty) printf 'footer "%s" 缺少取值' "$1" ;;
    en:warn-footer-empty) printf 'footer "%s" has no value' "$1" ;;
    # ---- 标签 ----
    zh:lbl-rejected) printf '提交被拦截：提交信息不符合 Conventional Commits v1.0.0 规范' ;;
    en:lbl-rejected) printf 'commit rejected: the message does not follow Conventional Commits v1.0.0' ;;
    zh:lbl-warn-only) printf '提交信息符合规范，但有 %s 个警告' "$1" ;;
    en:lbl-warn-only) printf 'message is valid, with %s warning(s)' "$1" ;;
    zh:lbl-passed) printf '提交信息符合 Conventional Commits v1.0.0 规范' ;;
    en:lbl-passed) printf 'message follows Conventional Commits v1.0.0' ;;
    zh:lbl-header) printf '标题' ;;
    en:lbl-header) printf 'header' ;;
    zh:lbl-line) printf '第 %s 行' "$1" ;;
    en:lbl-line) printf 'line %s' "$1" ;;
    zh:lbl-empty) printf '（空）' ;;
    en:lbl-empty) printf '(empty)' ;;
    zh:lbl-examples) printf '正确示例' ;;
    en:lbl-examples) printf 'valid examples' ;;
    zh:lbl-spec) printf '规范' ;;
    en:lbl-spec) printf 'specification' ;;
    zh:lbl-bypass) printf '临时跳过本次校验' ;;
    en:lbl-bypass) printf 'skip this check once' ;;
    zh:lbl-counts) printf '共 %s 个错误，%s 个警告' "$1" "$2" ;;
    en:lbl-counts) printf '%s error(s), %s warning(s)' "$1" "$2" ;;
    zh:lbl-skipped) printf '已跳过校验（标题匹配忽略规则）' ;;
    en:lbl-skipped) printf 'skipped (header matches an ignore pattern)' ;;
    zh:lbl-config-warn) printf '配置提示：%s' "$1" ;;
    en:lbl-config-warn) printf 'configuration notice: %s' "$1" ;;
    zh:lbl-commit) printf '提交' ;;
    en:lbl-commit) printf 'commit' ;;
    zh:lbl-summary) printf '共检查 %s 个提交：%s 个不合规，%s 个已跳过' "$1" "$2" "$3" ;;
    en:lbl-summary) printf 'checked %s commit(s): %s invalid, %s skipped' "$1" "$2" "$3" ;;
    *) printf '%s' "$_tk" ;;
  esac
}

# =============================================================================
#  配置加载
#  优先级：命令行 > git config commitlint.* > <仓库根>/.commitlintrc > 内置默认
# =============================================================================

add_config_warn() {
  CONFIG_WARNINGS="${CONFIG_WARNINGS:+${CONFIG_WARNINGS}${NL}}$1"
}

rc_set() {
  case "$1" in
    lang) RC_LANG=$2 ;;
    types) RC_TYPES=$2; RC_TYPES_SET=1 ;;
    header-max-length | headerMaxLength) RC_HEADER_MAX=$2 ;;
    skip-patterns | skipPatterns) RC_SKIP="${RC_SKIP:+${RC_SKIP}${US}}$2" ;;
    ignore-defaults | ignoreDefaults) RC_IGNORE_DEFAULTS=$2 ;;
    strict) RC_STRICT=$2 ;;
    color) RC_COLOR=$2 ;;
    rules.*)
      RC_RULES="${RC_RULES:+${RC_RULES}${US}}${1#rules.}${NL}$2"
      ;;
    *) add_config_warn "$3:$4: unknown key '$1'" ;;
  esac
}

load_rc_file() {
  _f=$1
  [ -r "$_f" ] || { add_config_warn "cannot read config file: $_f"; return 0; }
  _ln=0
  while IFS= read -r _line || [ -n "$_line" ]; do
    _ln=$((_ln + 1))
    case "$_line" in *"$CR") _line=${_line%"$CR"} ;; esac
    if [ "$_ln" = 1 ]; then
      case "$_line" in "$BOM"*) _line=${_line#"$BOM"} ;; esac
    fi
    _t=$(trim_ws "$_line")
    case "$_t" in '' | '#'*) continue ;; esac
    case "$_t" in
      *=*) ;;
      *) add_config_warn "$_f:$_ln: ignored (expected 'key = value')"; continue ;;
    esac
    rc_set "$(trim_ws "${_t%%=*}")" "$(trim_ws "${_t#*=}")" "$_f" "$_ln"
  done < "$_f"
}

# 一次 git config 调用读取全部相关配置（避免逐键 fork）
# 输出格式：`<key> <value>` 每行一条；多值键会重复出现。
load_git_config() {
  GC_LANG=''; GC_TYPES=''; GC_TYPES_SET=0
  GC_HEADER_MAX=''; GC_SKIP=''; GC_IGNORE=''; GC_STRICT=''; GC_COLOR=''
  GC_RULES=''; GC_COMMENT_STRING=''; GC_COMMENT_CHAR=''

  _out=$(git config --get-regexp '^(commitlint\.|core\.comment)' 2>/dev/null) || _out=''
  [ -n "$_out" ] || return 0

  while IFS= read -r _l || [ -n "$_l" ]; do
    [ -n "$_l" ] || continue
    case "$_l" in
      *' '*) ;;
      *)
        add_config_warn "ignored malformed git config entry: $_l"
        continue
        ;;
    esac
    _k=${_l%% *}
    _v=${_l#* }
    case "$_k" in
      commitlint.lang) GC_LANG=$_v ;;
      commitlint.types) GC_TYPES=$_v; GC_TYPES_SET=1 ;;
      commitlint.header-max-length | commitlint.headermaxlength) GC_HEADER_MAX=$_v ;;
      commitlint.skip-patterns | commitlint.skippatterns)
        GC_SKIP="${GC_SKIP:+${GC_SKIP}${US}}$_v" ;;
      commitlint.ignore-defaults | commitlint.ignoredefaults) GC_IGNORE=$_v ;;
      commitlint.strict) GC_STRICT=$_v ;;
      commitlint.color) GC_COLOR=$_v ;;
      commitlint.rules.*)
        GC_RULES="${GC_RULES:+${GC_RULES}${US}}${_k#commitlint.rules.}${NL}$_v" ;;
      core.commentstring) GC_COMMENT_STRING=$_v ;;
      core.commentchar) GC_COMMENT_CHAR=$_v ;;
      *) ;;   # commitlint.required 等由 hook 自行读取，引擎忽略
    esac
  done <<CL_GC_EOF
$_out
CL_GC_EOF
}

default_sev() {
  case "$1" in
    empty-message | header-format | type-empty | type-charset | scope-unbalanced \
      | scope-empty | scope-charset | description-empty | body-missing-blank-line \
      | footer-token-format | breaking-change-case | breaking-change-format \
      | breaking-change-empty)
      printf 'error' ;;
    type-enum | type-case | header-max-length | subject-full-stop \
      | description-leading-space | footer-empty-value)
      printf 'warning' ;;
    *) printf 'unknown' ;;
  esac
}

is_known_rule() {
  _k=$KNOWN_RULES
  while [ -n "$_k" ]; do
    _id=${_k%%"$US"*}
    case "$_k" in *"$US"*) _k=${_k#*"$US"} ;; *) _k='' ;; esac
    [ "$_id" = "$1" ] && return 0
  done
  return 1
}

# 在打包的规则表里查找（记录以 US 分隔，字段以 NL 分隔）
rules_lookup() {
  _rp=$1
  _rid=$2
  while [ -n "$_rp" ]; do
    _rec=${_rp%%"$US"*}
    case "$_rp" in *"$US"*) _rp=${_rp#*"$US"} ;; *) _rp='' ;; esac
    [ -n "$_rec" ] || continue
    _a=${_rec%%"$NL"*}
    _b=${_rec#*"$NL"}
    if [ "$_a" = "$_rid" ]; then
      printf '%s' "$_b"
      return 0
    fi
  done
  return 1
}

# 严重级别归一化。配置阶段调用一次，结果存入规则表，
# 因此校验热路径无需再 fork。
normalize_sev() {
  case "$1" in
    off | 0 | false | no | disable | disabled) printf 'off'; return 0 ;;
    warn | warning | 1) printf 'warning'; return 0 ;;
    error | err | 2 | true | always) printf 'error'; return 0 ;;
  esac
  _ns=$(lower "$1")
  case "$_ns" in
    off | 0 | false | no | disable | disabled) printf 'off' ;;
    warn | warning | 1) printf 'warning' ;;
    error | err | 2 | true | always) printf 'error' ;;
    *)
      add_config_warn "invalid severity '$1' for rule '$2'"
      default_sev "$2"
      ;;
  esac
}

# 把 `<id>NL<sev>` 记录表整体归一化（id 转小写、sev 归一化）
normalize_rule_pack() {
  _np=''
  _src=$1
  while [ -n "$_src" ]; do
    _rec=${_src%%"$US"*}
    case "$_src" in *"$US"*) _src=${_src#*"$US"} ;; *) _src='' ;; esac
    [ -n "$_rec" ] || continue
    _id=$(lower "${_rec%%"$NL"*}")
    _sev=$(normalize_sev "${_rec#*"$NL"}" "$_id")
    is_known_rule "$_id" || add_config_warn "unknown rule id '$_id'"
    _np="${_np:+${_np}${US}}${_id}${NL}${_sev}"
  done
  printf '%s' "$_np"
}

rule_sev() {
  _rs=$(rules_lookup "$CL_RULES_GIT" "$1") && { printf '%s' "$_rs"; return 0; }
  _rs=$(rules_lookup "$CL_RULES_RC" "$1") && { printf '%s' "$_rs"; return 0; }
  default_sev "$1"
}

join_types() {
  _jt=''
  _oifs=$IFS
  IFS=', '
  set -f
  # shellcheck disable=SC2086
  set -- $1
  set +f
  IFS=$_oifs
  for _x in "$@"; do
    [ -n "$_x" ] || continue
    _jt="${_jt:+$_jt, }$_x"
  done
  printf '%s' "$_jt"
}

detect_lang() {
  _l=${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}
  case "$_l" in
    zh* | ZH*) printf 'zh' ;;
    *) printf 'en' ;;
  esac
}

load_config() {
  # ---- 1. .commitlintrc ----
  RC_LANG=''; RC_TYPES=''; RC_TYPES_SET=0; RC_HEADER_MAX=''
  RC_SKIP=''; RC_IGNORE_DEFAULTS=''; RC_STRICT=''; RC_COLOR=''; RC_RULES=''

  if [ -n "$OPT_CONFIG" ]; then
    [ -f "$OPT_CONFIG" ] || die "config file not found: $OPT_CONFIG" 2
    load_rc_file "$OPT_CONFIG"
  else
    _root=$(git rev-parse --show-toplevel 2>/dev/null || true)
    if [ -n "$_root" ] && [ -f "$_root/.commitlintrc" ]; then
      load_rc_file "$_root/.commitlintrc"
    fi
  fi

  # ---- 2. git config（单次调用）----
  load_git_config

  # ---- 3. 语言 ----
  _g=$GC_LANG
  [ -n "$RC_LANG" ] && _g=$RC_LANG
  [ -n "$OPT_LANG" ] && _g=$OPT_LANG
  case "$_g" in
    [Zz][Hh]* | [Cc][Nn]) CL_LANG=zh ;;
    [Ee][Nn] | [Ee][Nn]-[Uu][Ss] | [Ee][Nn]_[Uu][Ss]) CL_LANG=en ;;
    [Aa][Uu][Tt][Oo]) CL_LANG=$(detect_lang) ;;
    '') CL_LANG=zh ;;
    *)
      add_config_warn "unknown lang '$_g', falling back to zh"
      CL_LANG=zh
      ;;
  esac
  case "$CL_LANG" in
    en) CL_EXAMPLES=$EXAMPLES_EN; CL_SPEC_URL=$CL_SPEC_URL_EN ;;
    *) CL_EXAMPLES=$EXAMPLES_ZH; CL_SPEC_URL=$CL_SPEC_URL_ZH ;;
  esac

  # ---- 4. 布尔开关 ----
  _g=$GC_IGNORE
  [ -n "$RC_IGNORE_DEFAULTS" ] && _g=$RC_IGNORE_DEFAULTS
  CL_IGNORE_DEFAULTS=0
  _b=$(parse_bool "$_g")
  if [ "$_b" = 1 ]; then
    CL_IGNORE_DEFAULTS=1
  elif [ -z "$_b" ] && [ -n "$_g" ]; then
    add_config_warn "invalid boolean '$_g' for ignore-defaults"
  fi

  _g=$GC_STRICT
  [ -n "$RC_STRICT" ] && _g=$RC_STRICT
  [ -n "$OPT_STRICT" ] && _g=1
  CL_STRICT=0
  [ "$(parse_bool "$_g")" = 1 ] && CL_STRICT=1

  # ---- 5. 类型白名单 ----
  CL_TYPES=$DEFAULT_TYPES
  [ "$GC_TYPES_SET" = 1 ] && CL_TYPES=$GC_TYPES
  [ "$RC_TYPES_SET" = 1 ] && CL_TYPES=$RC_TYPES
  CL_TYPES_ALL=0
  case "$(trim_ws "$CL_TYPES")" in
    '' | '*') CL_TYPES_ALL=1 ;;
  esac
  CL_TYPES_LC=$(lower "$CL_TYPES")
  CL_TYPES_DISPLAY=$(join_types "$CL_TYPES")

  # ---- 6. 标题长度上限 ----
  CL_HEADER_MAX=$DEFAULT_HEADER_MAX
  _g=$GC_HEADER_MAX
  [ -n "$RC_HEADER_MAX" ] && _g=$RC_HEADER_MAX
  if [ -n "$_g" ]; then
    case "$_g" in
      '' | *[!0-9]*)
        add_config_warn "invalid header-max-length '$_g', using $DEFAULT_HEADER_MAX"
        ;;
      *)
        if [ "$_g" -gt 0 ] 2>/dev/null; then
          CL_HEADER_MAX=$_g
        else
          add_config_warn "header-max-length must be > 0, using $DEFAULT_HEADER_MAX"
        fi
        ;;
    esac
  fi

  # ---- 7. 忽略规则（默认 + 配置文件 + git config，累加）----
  CL_SKIP=''
  [ "$CL_IGNORE_DEFAULTS" = 1 ] || CL_SKIP=$DEFAULT_SKIP
  [ -n "$RC_SKIP" ] && CL_SKIP="${CL_SKIP:+${CL_SKIP}${US}}${RC_SKIP}"
  [ -n "$GC_SKIP" ] && CL_SKIP="${CL_SKIP:+${CL_SKIP}${US}}${GC_SKIP}"

  # ---- 8. 颜色 ----
  _g=$GC_COLOR
  [ -n "$RC_COLOR" ] && _g=$RC_COLOR
  [ -n "$OPT_COLOR" ] && _g=$OPT_COLOR
  case "$_g" in
    [Aa][Ll][Ww][Aa][Yy][Ss] | [Yy][Ee][Ss] | [Tt][Rr][Uu][Ee] | 1 | [Ff][Oo][Rr][Cc][Ee])
      CL_COLOR_MODE=always ;;
    [Nn][Ee][Vv][Ee][Rr] | [Nn][Oo] | [Ff][Aa][Ll][Ss][Ee] | 0)
      CL_COLOR_MODE=never ;;
    [Aa][Uu][Tt][Oo] | '') CL_COLOR_MODE=auto ;;
    *)
      add_config_warn "unknown color mode '$_g'"
      CL_COLOR_MODE=auto
      ;;
  esac

  # ---- 9. 规则级别（配置阶段归一化，热路径零 fork）----
  CL_RULES_RC=''
  [ -n "$RC_RULES" ] && CL_RULES_RC=$(normalize_rule_pack "$RC_RULES")
  CL_RULES_GIT=''
  [ -n "$GC_RULES" ] && CL_RULES_GIT=$(normalize_rule_pack "$GC_RULES")

  # ---- 10. 注释前缀（复刻 git 的注释剥离）----
  CL_COMMENT='#'
  if [ -n "$GC_COMMENT_STRING" ] && [ "$GC_COMMENT_STRING" != 'auto' ]; then
    CL_COMMENT=$GC_COMMENT_STRING
  elif [ -n "$GC_COMMENT_CHAR" ] && [ "$GC_COMMENT_CHAR" != 'auto' ]; then
    CL_COMMENT=$GC_COMMENT_CHAR
  fi
}

# 惰性初始化：仅在确实要输出彩色文本时才 fork
setup_colors() {
  [ "$CL_COLORS_READY" = 0 ] || return 0
  CL_COLORS_READY=1
  case "$CL_COLOR_MODE" in
    never) return 0 ;;
    always) ;;
    *)
      [ -t 2 ] || return 0
      [ -z "${NO_COLOR:-}" ] || return 0
      [ "${CLICOLOR:-1}" != 0 ] || return 0
      ;;
  esac
  CL_RED=$(printf '\033[31m')
  CL_YEL=$(printf '\033[33m')
  CL_GRN=$(printf '\033[32m')
  CL_DIM=$(printf '\033[2m')
  CL_BOLD=$(printf '\033[1m')
  CL_RST=$(printf '\033[0m')
}

# =============================================================================
#  消息读取与规整
# =============================================================================

add_raw() {
  _ar=$1
  case "$_ar" in *"$CR") _ar=${_ar%"$CR"} ;; esac
  if [ "$RAW_COUNT" -eq 0 ]; then
    case "$_ar" in "$BOM"*) _ar=${_ar#"$BOM"} ;; esac
  fi
  RAW_COUNT=$((RAW_COUNT + 1))
  eval "RAW_$RAW_COUNT=\"\$_ar\""
  eval "RAWNO_$RAW_COUNT=\"\$2\""
}

load_message_file() {
  RAW_COUNT=0
  _ln=0
  while IFS= read -r _l || [ -n "$_l" ]; do
    _ln=$((_ln + 1))
    add_raw "$_l" "$_ln"
  done < "$1"
}

load_message_stdin() {
  RAW_COUNT=0
  _ln=0
  while IFS= read -r _l || [ -n "$_l" ]; do
    _ln=$((_ln + 1))
    add_raw "$_l" "$_ln"
  done
}

# 用 here-doc 读取字符串：避免管道子 shell 丢失变量，且不会二次展开内容
load_message_string() {
  RAW_COUNT=0
  _ln=0
  while IFS= read -r _l || [ -n "$_l" ]; do
    _ln=$((_ln + 1))
    add_raw "$_l" "$_ln"
  done <<CL_MSG_EOF
$1
CL_MSG_EOF
}

# 复刻 git 的 cleanup 语义：
#   1) 在 scissors 标记处截断（丢弃 verbose diff）
#   2) 丢弃以注释前缀开头的行
#   3) 去掉行尾空白
#   4) 合并连续空行、去掉首尾空行
# 同时保留每行在原文中的行号，便于报错定位。
normalize() {
  LN_COUNT=0
  _started=0
  _pending=0
  _pending_no=0
  _i=1
  while [ "$_i" -le "$RAW_COUNT" ]; do
    eval "_l=\"\$RAW_$_i\""
    eval "_no=\"\$RAWNO_$_i\""
    _i=$((_i + 1))

    case "$_l" in *"$SCISSORS") break ;; esac
    if [ -n "$CL_COMMENT" ]; then
      case "$_l" in "$CL_COMMENT"*) continue ;; esac
    fi
    while :; do
      case "$_l" in *' ' | *"$TAB") _l=${_l%?} ;; *) break ;; esac
    done

    if [ -z "$_l" ]; then
      if [ "$_started" = 1 ]; then
        _pending=1
        _pending_no=$_no
      fi
      continue
    fi
    if [ "$_pending" = 1 ]; then
      LN_COUNT=$((LN_COUNT + 1))
      eval "LN_$LN_COUNT=''"
      eval "LNO_$LN_COUNT=\"\$_pending_no\""
      _pending=0
    fi
    LN_COUNT=$((LN_COUNT + 1))
    eval "LN_$LN_COUNT=\"\$_l\""
    eval "LNO_$LN_COUNT=\"\$_no\""
    _started=1
  done
}

# =============================================================================
#  校验
# =============================================================================

add_finding() {
  _sev=$(rule_sev "$1")
  case "$_sev" in
    off) return 0 ;;
    unknown) _sev=warning ;;
  esac
  if [ "$CL_STRICT" = 1 ] && [ "$_sev" = warning ]; then
    _sev=error
  fi
  _fmsg=$(sanitize "$3")
  _fctx=$(sanitize "${4:-}")
  FINDINGS="${FINDINGS:+${FINDINGS}${NL}}${_sev}${US}$1${US}$2${US}${_fmsg}${US}${_fctx}"
}

# 判断 ERE 是否等价于「字面前缀」（仅 ^ 后跟无元字符），
# 是则可走零 fork 的 case 分支；否则必须交给 grep。
is_literal_ere() {
  case "$1" in
    \^*) ;;
    *) return 1 ;;
  esac
  _le=${1#\^}
  [ -n "$_le" ] || return 1
  case "$_le" in
    *[!A-Za-z0-9\ _!:/,-]*) return 1 ;;
  esac
  return 0
}

# 忽略规则：对标题做匹配
skip_matches() {
  [ -n "$CL_SKIP" ] || return 1
  _s=$CL_SKIP
  while [ -n "$_s" ]; do
    _p=${_s%%"$US"*}
    case "$_s" in *"$US"*) _s=${_s#*"$US"} ;; *) _s='' ;; esac
    [ -n "$_p" ] || continue
    if is_literal_ere "$_p"; then
      _lit=${_p#\^}
      case "$1" in "$_lit"*) return 0 ;; esac
      continue
    fi
    printf '%s\n' "$1" | grep -Eq -- "$_p" >/dev/null 2>&1
    case $? in
      0) return 0 ;;
      2) add_config_warn "invalid skip pattern: $_p" ;;
    esac
  done
  return 1
}

# 忽略大小写地在列表中查找（规范规则 15：不区分大小写）。
# CL_TYPES_LC 已在配置阶段转小写，故此处只需一次 lower。
in_list_ci() {
  _needle=$(lower "$1")
  _oifs=$IFS
  IFS=', '
  set -f
  # shellcheck disable=SC2086
  set -- $CL_TYPES_LC
  set +f
  IFS=$_oifs
  for _tok in "$@"; do
    [ -n "$_tok" ] || continue
    [ "$_tok" = "$_needle" ] && return 0
  done
  return 1
}

is_breaking_token() {
  case "$1" in
    'BREAKING CHANGE' | 'BREAKING-CHANGE' | 'breaking change' | 'breaking-change' \
      | 'Breaking Change' | 'Breaking-Change' | 'BREAKING change' | 'breaking CHANGE')
      return 0 ;;
  esac
  case "$(lower "$1")" in
    'breaking change' | 'breaking-change') return 0 ;;
  esac
  return 1
}

# 解析「破坏性变更声明」行（任意大小写）。命中时返回 0 并写入：
#   BC_TOKEN —— 行首 token 的原始写法（15 或 14 个 ASCII 字符）
#   BC_REST  —— token 之后的部分
# 仅当 token 之后紧跟冒号、空格或行尾才算声明，避免把
# "Breaking changes are hard to get right" 这类正文误判为声明。
bc_parse() {
  BC_TOKEN=''; BC_REST=''
  case "$1" in
    [Bb][Rr][Ee][Aa][Kk][Ii][Nn][Gg]' '[Cc][Hh][Aa][Nn][Gg][Ee]*)
      BC_REST=${1#???????????????}
      BC_TOKEN=${1%"$BC_REST"}
      ;;
    [Bb][Rr][Ee][Aa][Kk][Ii][Nn][Gg]-[Cc][Hh][Aa][Nn][Gg][Ee]*)
      BC_REST=${1#??????????????}
      BC_TOKEN=${1%"$BC_REST"}
      ;;
    *) return 1 ;;
  esac
  case "$BC_REST" in
    '' | ':'* | ' '*) return 0 ;;
  esac
  BC_TOKEN=''; BC_REST=''
  return 1
}

# 判断一行是否「像 footer」。满足其一即为 footer 段落候选：
#   1) 存在分隔符（": " 或 " #"）且 token 部分**不含空白**
#   2) 合法 token + 结尾冒号（有 token 无取值）
#   3) 破坏性变更声明（任意大小写）
#
# 关键区分：规范规则 09 要求 footer 的 token 用 "-" 代替空白，即 token 必须是
# 不含空白的单词。因此 token 含空白的行一律视为正文，不做 footer 校验 —— 这可
# 避免把 "This is a body paragraph that mentions: something" 误判为 footer 而
# 拦截合法提交。
footer_like() {
  split_footer "$1"
  if [ "$FS_HAS" = 1 ]; then
    case "$FS_TOKEN" in
      *' '* | *"$TAB"*) ;;
      *) return 0 ;;
    esac
  fi
  case "$1" in
    *:)
      _fl=${1%:}
      case "$_fl" in
        '' | *[!A-Za-z0-9-]*) ;;
        *) return 0 ;;
      esac
      ;;
  esac
  bc_parse "$1" && return 0
  return 1
}

# 拆分 footer：token + 分隔符（": " 或 " #"，取靠前者）+ value
# 结果写入 FS_HAS / FS_VALID / FS_TOKEN / FS_SEP / FS_VALUE
split_footer() {
  FS_HAS=0; FS_VALID=0; FS_TOKEN=''; FS_SEP=''; FS_VALUE=''
  _sf=$1
  _pc=''; _ph=''; _hc=0; _hh=0
  case "$_sf" in *': '*) _pc=${_sf%%': '*}; _hc=1 ;; esac
  case "$_sf" in *' #'*) _ph=${_sf%%' #'*}; _hh=1 ;; esac
  if [ "$_hc" = 1 ] && [ "$_hh" = 1 ]; then
    if [ "${#_pc}" -le "${#_ph}" ]; then _use=c; else _use=h; fi
  elif [ "$_hc" = 1 ]; then
    _use=c
  elif [ "$_hh" = 1 ]; then
    _use=h
  else
    return 0
  fi
  if [ "$_use" = c ]; then
    FS_TOKEN=$_pc; FS_SEP=': '; FS_VALUE=${_sf#*: }
  else
    FS_TOKEN=$_ph; FS_SEP=' #'; FS_VALUE=${_sf#*' #'}
  fi
  [ -n "$FS_TOKEN" ] || return 0
  FS_HAS=1
  case "$FS_TOKEN" in
    'BREAKING CHANGE' | 'BREAKING-CHANGE') FS_VALID=1 ;;
    *[!A-Za-z0-9-]*) FS_VALID=0 ;;
    *) FS_VALID=1 ;;
  esac
  return 0
}

# 逐行归类 footer 段落中的每一行
classify_footer_line() {
  _cl=$1
  _cn=$2

  # ---- 破坏性变更声明（任意大小写）优先判定 ----
  if bc_parse "$_cl"; then
    if [ "$BC_TOKEN" != 'BREAKING CHANGE' ] && [ "$BC_TOKEN" != 'BREAKING-CHANGE' ]; then
      add_finding breaking-change-case "$_cn" "$(t err-bc-case)" "$BC_TOKEN"
      return 0
    fi
    case "$BC_REST" in
      '')
        add_finding breaking-change-empty "$_cn" "$(t err-bc-empty)" "$_cl"
        ;;
      ':')
        add_finding breaking-change-empty "$_cn" "$(t err-bc-empty)" "$_cl"
        ;;
      ': '*)
        if [ -z "${BC_REST#': '}" ]; then
          add_finding breaking-change-empty "$_cn" "$(t err-bc-empty)" "$_cl"
        fi
        ;;
      *)
        add_finding breaking-change-format "$_cn" "$(t err-bc-format)" "$_cl"
        ;;
    esac
    return 0
  fi

  # ---- 形如 "Token:" —— 有 token 无取值 ----
  case "$_cl" in
    *:)
      _t=${_cl%:}
      case "$_t" in
        '' | *[!A-Za-z0-9-]*) ;;
        *) add_finding footer-empty-value "$_cn" "$(t warn-footer-empty)" "$_t"; return 0 ;;
      esac
      ;;
  esac

  split_footer "$_cl"
  [ "$FS_HAS" = 1 ] || return 0   # 续行：规则 10 允许 footer 取值包含换行

  if [ "$FS_VALID" = 1 ]; then
    return 0
  fi

  # ---- token 非法 ----
  add_finding footer-token-format "$_cn" "$(t err-footer-token)" "$FS_TOKEN"
  return 0
}

prefix_plausible() {
  [ -n "$1" ] || return 1
  case "$1" in *' '* | *"$TAB"* | *':'*) return 1 ;; esac
  return 0
}

check_header() {
  _h=$CL_HEADER

  # ---- 1. 必须存在 ": " 分隔符 ----
  case "$_h" in
    *': '*) ;;
    *)
      case "$_h" in
        *:*)
          _pre=${_h%%:*}
          case "$_pre" in
            *' ' | *"$TAB")
              add_finding header-format "$CL_HEADER_LINE" "$(t err-space-before-colon)" "$_h"
              return 0
              ;;
          esac
          if prefix_plausible "$_pre"; then
            case "$_h" in
              *:) add_finding description-empty "$CL_HEADER_LINE" "$(t err-desc-empty)" "$_h" ;;
              *) add_finding header-format "$CL_HEADER_LINE" "$(t err-colon-space)" "$_h" ;;
            esac
          else
            add_finding header-format "$CL_HEADER_LINE" "$(t err-prefix-missing)" "$_h"
          fi
          ;;
        *) add_finding header-format "$CL_HEADER_LINE" "$(t err-prefix-missing)" "$_h" ;;
      esac
      return 0
      ;;
  esac

  _prefix=${_h%%': '*}
  _desc=${_h#*: }

  # ---- 2. 冒号前不允许空白 ----
  case "$_prefix" in
    *' ' | *"$TAB")
      add_finding header-format "$CL_HEADER_LINE" "$(t err-space-before-colon)" "$_h"
      return 0
      ;;
  esac

  # ---- 3. 结尾的 "!"（规则 13）----
  case "$_prefix" in
    *'!') _prefix=${_prefix%!} ;;
  esac

  # ---- 4. 拆分 type / scope ----
  # 合法形态：type 后紧跟「(scope)」，scope 内部不得再含括号。
  # 其余形态（开括号无闭括号、闭括号无开括号、嵌套括号、括号出现在
  # type 之前）一律报 scope-unbalanced。
  _type=$_prefix
  _scope=''
  _has_scope=0
  case "$_prefix" in
    *'('*)
      _before=${_prefix%%'('*}          # 第一个 ( 之前的部分
      _after=${_prefix#*'('}            # 第一个 ( 之后的部分
      case "$_after" in
        *')'*)
          _inner=${_after%%')'*}        # 第一个 ( 与第一个 ) 之间
          _tail=${_after#*')'}          # 第一个 ) 之后
          case "$_inner$_tail" in
            *'('* | *')'*)
              # 括号嵌套或多余（如 feat(a(b))、feat(a)(b)）
              add_finding scope-unbalanced "$CL_HEADER_LINE" "$(t err-scope-unbalanced)" "$_h"
              ;;
            *)
              if [ -n "$_tail" ]; then
                # 闭括号之后还有内容（如 feat(api)x）
                add_finding scope-unbalanced "$CL_HEADER_LINE" "$(t err-scope-unbalanced)" "$_h"
              else
                _type=$_before
                _scope=$_inner
                _has_scope=1
              fi
              ;;
          esac
          ;;
        *)
          # 只有开括号（如 feat(parser:）
          add_finding scope-unbalanced "$CL_HEADER_LINE" "$(t err-scope-unbalanced)" "$_h"
          ;;
      esac
      ;;
    *')'*)
      # 只有闭括号（如 feat parser)）
      add_finding scope-unbalanced "$CL_HEADER_LINE" "$(t err-scope-unbalanced)" "$_h"
      ;;
  esac

  # ---- 5. type ----
  if [ -z "$_type" ]; then
    add_finding type-empty "$CL_HEADER_LINE" "$(t err-type-empty)" "$_h"
  else
    case "$_type" in
      *' '* | *"$TAB"* | *'('* | *')'* | *':'* | *'!'*)
        add_finding type-charset "$CL_HEADER_LINE" "$(t err-type-charset)" "$_type"
        ;;
    esac
    case "$_type" in
      [-._/]* | *[-._/])
        add_finding type-charset "$CL_HEADER_LINE" "$(t err-type-edge)" "$_type"
        ;;
    esac
    if [ "$CL_TYPES_ALL" = 0 ]; then
      in_list_ci "$_type" \
        || add_finding type-enum "$CL_HEADER_LINE" \
          "$(t warn-type-enum "$_type" "$CL_TYPES_DISPLAY")" "$_h"
    fi
    case "$_type" in
      *[A-Z]*)
        add_finding type-case "$CL_HEADER_LINE" "$(t warn-type-case "$_type")" "$_h"
        ;;
    esac
  fi

  # ---- 6. scope ----
  if [ "$_has_scope" = 1 ]; then
    if [ -z "$_scope" ]; then
      add_finding scope-empty "$CL_HEADER_LINE" "$(t err-scope-empty)" "$_h"
    else
      case "$_scope" in
        *' '* | *"$TAB"* | *'('* | *')'* | *':'* | *'!'*)
          add_finding scope-charset "$CL_HEADER_LINE" "$(t err-scope-charset)" "$_scope"
          ;;
      esac
    fi
  fi

  # ---- 7. description ----
  case "$_desc" in
    ' '* | *"$TAB"*)
      add_finding description-leading-space "$CL_HEADER_LINE" "$(t warn-desc-space)" "$_h"
      ;;
  esac
  case "$_desc" in
    *. | *。)
      add_finding subject-full-stop "$CL_HEADER_LINE" "$(t warn-full-stop)" "$_h"
      ;;
  esac

  # ---- 8. 标题长度（按字符计）----
  char_len "$_h"
  if [ "$CL_LEN" -gt "$CL_HEADER_MAX" ] 2>/dev/null; then
    add_finding header-max-length "$CL_HEADER_LINE" \
      "$(t warn-header-len "$CL_LEN" "$CL_HEADER_MAX")" "$_h"
  fi
}

check_body_and_footers() {
  [ "$LN_COUNT" -ge 2 ] || return 0

  # 规则 06：正文必须在描述后空一行
  eval "_l2=\"\$LN_2\""
  eval "_n2=\"\$LNO_2\""
  if [ -n "$_l2" ]; then
    add_finding body-missing-blank-line "$_n2" "$(t err-body-blank)" "$_l2"
    return 0
  fi
  [ "$LN_COUNT" -ge 3 ] || return 0

  # 定位最后一个段落（footer 只能出现在最后一段）
  _ps=$LN_COUNT
  while [ "$_ps" -ge 3 ]; do
    eval "_l=\"\$LN_$_ps\""
    [ -n "$_l" ] || break
    _ps=$((_ps - 1))
  done
  _ps=$((_ps + 1))

  eval "_first=\"\$LN_$_ps\""
  footer_like "$_first" || return 0   # 最后一段不是 footer → 全部视为正文

  _i=$_ps
  while [ "$_i" -le "$LN_COUNT" ]; do
    eval "_l=\"\$LN_$_i\""
    eval "_n=\"\$LNO_$_i\""
    classify_footer_line "$_l" "$_n"
    _i=$((_i + 1))
  done
}

validate_message() {
  FINDINGS=''
  CL_SKIPPED=0
  CL_HEADER=''
  CL_HEADER_LINE=1

  if [ "$LN_COUNT" -eq 0 ]; then
    add_finding empty-message 1 "$(t err-empty-message)" ''
    return 0
  fi

  eval "CL_HEADER=\"\$LN_1\""
  eval "CL_HEADER_LINE=\"\$LNO_1\""

  if skip_matches "$CL_HEADER"; then
    CL_SKIPPED=1
    return 0
  fi

  check_header
  check_body_and_footers
}

count_findings() {
  ERR_COUNT=0
  WARN_COUNT=0
  _f=$FINDINGS
  while [ -n "$_f" ]; do
    _rec=${_f%%"$NL"*}
    case "$_f" in *"$NL"*) _f=${_f#*"$NL"} ;; *) _f='' ;; esac
    [ -n "$_rec" ] || continue
    case "$_rec" in
      error*) ERR_COUNT=$((ERR_COUNT + 1)) ;;
      *) WARN_COUNT=$((WARN_COUNT + 1)) ;;
    esac
  done
}

# =============================================================================
#  输出
# =============================================================================

print_config_warnings() {
  [ -n "$CONFIG_WARNINGS" ] || return 0
  [ "$CL_FORMAT" = json ] && return 0
  setup_colors
  _w=$CONFIG_WARNINGS
  while [ -n "$_w" ]; do
    _rec=${_w%%"$NL"*}
    case "$_w" in *"$NL"*) _w=${_w#*"$NL"} ;; *) _w='' ;; esac
    [ -n "$_rec" ] || continue
    printf '%s%s%s\n' "$CL_YEL" "$(t lbl-config-warn "$_rec")" "$CL_RST" >&2
  done
}

render_text() {
  # 通过且无需输出：直接返回（零 fork）
  if [ "$ERR_COUNT" -eq 0 ] && [ "$WARN_COUNT" -eq 0 ]; then
    if [ "$CL_SKIPPED" = 1 ]; then
      if [ "$CL_QUIET" = 0 ] && [ "$CL_HOOK" = 0 ]; then
        setup_colors
        printf '%s\n' "$(t lbl-skipped)" >&2
      fi
      return 0
    fi
    if [ "$CL_QUIET" = 0 ] && [ "$CL_HOOK" = 0 ]; then
      setup_colors
      printf '%s%s%s\n' "$CL_GRN" "$(t lbl-passed)" "$CL_RST" >&2
    fi
    return 0
  fi

  setup_colors

  if [ "$ERR_COUNT" -gt 0 ]; then
    printf '\n%s%s%s\n' "$CL_RED$CL_BOLD" "$(t lbl-rejected)" "$CL_RST" >&2
  else
    printf '\n%s%s%s\n' "$CL_YEL$CL_BOLD" "$(t lbl-warn-only "$WARN_COUNT")" "$CL_RST" >&2
  fi

  if [ "$LN_COUNT" -eq 0 ]; then
    printf '  %s: %s\n' "$(t lbl-header)" "$(t lbl-empty)" >&2
  else
    printf '  %s: "%s"\n' "$(t lbl-header)" "$(sanitize "$CL_HEADER")" >&2
  fi
  printf '\n' >&2

  _f=$FINDINGS
  while [ -n "$_f" ]; do
    _rec=${_f%%"$NL"*}
    case "$_f" in *"$NL"*) _f=${_f#*"$NL"} ;; *) _f='' ;; esac
    [ -n "$_rec" ] || continue
    _sev=${_rec%%"$US"*}; _r=${_rec#*"$US"}
    _rule=${_r%%"$US"*}; _r=${_r#*"$US"}
    _line=${_r%%"$US"*}; _r=${_r#*"$US"}
    _msg=${_r%%"$US"*}; _ctx=${_r#*"$US"}
    if [ "$_sev" = error ]; then
      _col=$CL_RED; _tag=ERROR
    else
      _col=$CL_YEL; _tag=WARN
    fi
    printf '  %s%s%s  %s%-26s%s %s\n' "$_col" "$_tag" "$CL_RST" "$CL_DIM" "$_rule" "$CL_RST" "$_msg" >&2
    if [ -n "$_ctx" ]; then
      printf '         %s-> %s: "%s"%s\n' "$CL_DIM" "$(t lbl-line "$_line")" "$_ctx" "$CL_RST" >&2
    fi
  done

  printf '\n  %s\n' "$(t lbl-counts "$ERR_COUNT" "$WARN_COUNT")" >&2
  printf '\n  %s:\n' "$(t lbl-examples)" >&2
  printf '%s\n' "$CL_EXAMPLES" | sed 's/^/    /' >&2
  printf '\n  %s: %s\n' "$(t lbl-spec)" "$CL_SPEC_URL" >&2
  if [ "$ERR_COUNT" -gt 0 ]; then
    printf '  %s: git commit --no-verify\n' "$(t lbl-bypass)" >&2
  fi
  printf '\n' >&2
}

render_json() {
  _je=''
  _jw=''
  _f=$FINDINGS
  while [ -n "$_f" ]; do
    _rec=${_f%%"$NL"*}
    case "$_f" in *"$NL"*) _f=${_f#*"$NL"} ;; *) _f='' ;; esac
    [ -n "$_rec" ] || continue
    _sev=${_rec%%"$US"*}; _r=${_rec#*"$US"}
    _rule=${_r%%"$US"*}; _r=${_r#*"$US"}
    _line=${_r%%"$US"*}; _r=${_r#*"$US"}
    _msg=${_r%%"$US"*}; _ctx=${_r#*"$US"}
    [ -n "$_line" ] || _line=0
    _item=$(printf '{"rule":"%s","line":%s,"message":"%s","context":"%s"}' \
      "$(json_esc "$_rule")" "$_line" "$(json_esc "$_msg")" "$(json_esc "$_ctx")")
    if [ "$_sev" = error ]; then
      _je="${_je:+$_je,}$_item"
    else
      _jw="${_jw:+$_jw,}$_item"
    fi
  done
  _valid=true
  [ "$ERR_COUNT" -gt 0 ] && _valid=false
  _skip=false
  [ "$CL_SKIPPED" = 1 ] && _skip=true
  printf '{"valid":%s,"skipped":%s,"lang":"%s","header":"%s","errors":[%s],"warnings":[%s]}\n' \
    "$_valid" "$_skip" "$CL_LANG" "$(json_esc "$(sanitize "$CL_HEADER")")" "$_je" "$_jw"
}

render() {
  count_findings
  print_config_warnings
  if [ "$CL_FORMAT" = json ]; then
    render_json
  else
    render_text
  fi
  [ "$ERR_COUNT" -gt 0 ] && return 1
  return 0
}

list_rules() {
  _k=$KNOWN_RULES
  while [ -n "$_k" ]; do
    _id=${_k%%"$US"*}
    case "$_k" in *"$US"*) _k=${_k#*"$US"} ;; *) _k='' ;; esac
    [ -n "$_id" ] || continue
    printf '%-28s %s\n' "$_id" "$(rule_sev "$_id")"
  done
}

# =============================================================================
#  批量校验（CI 用）：--check-range
# =============================================================================

check_range() {
  _range=$1
  _shas=$(git rev-list "$_range" 2>/dev/null) || die "cannot resolve revision range: $_range"
  _total=0
  _bad=0
  _skipped=0
  CL_QUIET=1
  for _sha in $_shas; do
    _total=$((_total + 1))
    _msg=$(git log -1 --format=%B "$_sha" 2>/dev/null) || continue
    load_message_string "$_msg"
    normalize
    validate_message
    count_findings
    if [ "$CL_SKIPPED" = 1 ]; then
      _skipped=$((_skipped + 1))
      continue
    fi
    if [ "$ERR_COUNT" -gt 0 ]; then
      _bad=$((_bad + 1))
      setup_colors
      printf '%s%s %s %s%s\n' "$CL_BOLD" "$(t lbl-commit)" \
        "$(git rev-parse --short "$_sha" 2>/dev/null || printf '%s' "$_sha")" \
        "$(sanitize "$CL_HEADER")" "$CL_RST" >&2
      render_text
    fi
  done
  printf '\n%s\n' "$(t lbl-summary "$_total" "$_bad" "$_skipped")" >&2
  [ "$_bad" -gt 0 ] && return 1
  return 0
}

# =============================================================================
#  CLI
# =============================================================================

usage() {
  cat <<USAGE_EOF
$CL_PROG $CL_VERSION — Conventional Commits v1.0.0 校验器

用法 / Usage:
  commitlint.sh [选项] [<消息文件>]

输入 / Input:
  <消息文件>               校验该文件中的提交信息（commit-msg hook 传入的路径）
  -m, --message <文本>     直接校验一段提交信息
      --stdin              从标准输入读取提交信息
      --hook <文件>        hook 模式（成功时不输出）
      --check-range <范围> 校验某个 revision 范围内的全部提交（CI 用）

输出 / Output:
  -F, --format <text|json> 输出格式（默认 text）
      --lang <zh|en|auto>  提示语言（默认 zh）
      --color, --no-color  强制开启/关闭彩色输出
  -q, --quiet              校验通过时不输出
      --strict             把警告当作错误（拦截提交）
      --list-rules         列出全部规则及当前生效的级别

其它 / Misc:
  -C, --config <文件>      指定配置文件（默认 <仓库根>/.commitlintrc）
  -V, --version            显示版本
  -h, --help               显示本帮助

退出码 / Exit codes:
  0  通过（可能含警告）
  1  存在错误（hook 会拦截提交）
  2  用法或运行环境错误

规范 / Specification:
  $CL_SPEC_URL_EN
USAGE_EOF
}

usage_die() {
  printf '%s: %s\n' "$CL_PROG" "$1" >&2
  printf "Try '%s --help' for more information.\n" "$CL_PROG" >&2
  exit 2
}

main() {
  OPT_FILE=''
  OPT_MESSAGE=''
  OPT_STDIN=0
  OPT_HOOK=0
  OPT_FORMAT=''
  OPT_LANG=''
  OPT_STRICT=''
  OPT_COLOR=''
  OPT_CONFIG=''
  OPT_RANGE=''
  OPT_QUIET=0
  OPT_LIST_RULES=0
  OPT_HELP=0
  OPT_VERSION=0
  _no_more_opts=0

  while [ "$#" -gt 0 ]; do
    if [ "$_no_more_opts" = 1 ]; then
      OPT_FILE=$1
      shift
      continue
    fi
    case "$1" in
      -h | --help) OPT_HELP=1 ;;
      -V | --version) OPT_VERSION=1 ;;
      -q | --quiet) OPT_QUIET=1 ;;
      --strict) OPT_STRICT=1 ;;
      --stdin) OPT_STDIN=1 ;;
      --list-rules) OPT_LIST_RULES=1 ;;
      --color) OPT_COLOR=always ;;
      --no-color) OPT_COLOR=never ;;
      -m | --message)
        [ "$#" -ge 2 ] || usage_die "option $1 requires an argument"
        OPT_MESSAGE=$2
        shift
        ;;
      --message=*) OPT_MESSAGE=${1#--message=} ;;
      -F | --format)
        [ "$#" -ge 2 ] || usage_die "option $1 requires an argument"
        OPT_FORMAT=$2
        shift
        ;;
      --format=*) OPT_FORMAT=${1#--format=} ;;
      --lang)
        [ "$#" -ge 2 ] || usage_die "option $1 requires an argument"
        OPT_LANG=$2
        shift
        ;;
      --lang=*) OPT_LANG=${1#--lang=} ;;
      -C | --config)
        [ "$#" -ge 2 ] || usage_die "option $1 requires an argument"
        OPT_CONFIG=$2
        shift
        ;;
      --config=*) OPT_CONFIG=${1#--config=} ;;
      --hook)
        [ "$#" -ge 2 ] || usage_die "option $1 requires an argument"
        OPT_HOOK=1
        OPT_FILE=$2
        shift
        ;;
      --check-range)
        [ "$#" -ge 2 ] || usage_die "option $1 requires an argument"
        OPT_RANGE=$2
        shift
        ;;
      --check-range=*) OPT_RANGE=${1#--check-range=} ;;
      --) _no_more_opts=1 ;;
      -*) usage_die "unknown option: $1" ;;
      *) OPT_FILE=$1 ;;
    esac
    shift
  done

  [ "$OPT_HELP" = 1 ] && { usage; exit 0; }
  [ "$OPT_VERSION" = 1 ] && { printf '%s %s\n' "$CL_PROG" "$CL_VERSION"; exit 0; }

  case "$OPT_FORMAT" in
    '' | text) CL_FORMAT=text ;;
    json) CL_FORMAT=json ;;
    *) usage_die "unknown format: $OPT_FORMAT (expected text or json)" ;;
  esac
  CL_QUIET=$OPT_QUIET
  CL_HOOK=$OPT_HOOK

  command -v git >/dev/null 2>&1 || die 'git not found in PATH' 2
  load_config
  setup_colors

  if [ "$OPT_LIST_RULES" = 1 ]; then
    print_config_warnings
    list_rules
    exit 0
  fi

  if [ -n "$OPT_RANGE" ]; then
    check_range "$OPT_RANGE"
    exit $?
  fi

  if [ -n "$OPT_MESSAGE" ]; then
    load_message_string "$OPT_MESSAGE"
  elif [ -n "$OPT_FILE" ]; then
    [ -f "$OPT_FILE" ] || die "cannot read message file: $OPT_FILE" 2
    load_message_file "$OPT_FILE"
  elif [ "$OPT_STDIN" = 1 ] || [ ! -t 0 ]; then
    load_message_stdin
  else
    usage_die 'no input: pass a message file, --message or --stdin'
  fi

  normalize
  validate_message
  render
  exit $?
}

main "$@"
