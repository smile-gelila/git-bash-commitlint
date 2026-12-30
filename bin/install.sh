#!/bin/sh
# =============================================================================
#  git-bash-commitlint — 安装器
#
#  把 commit-msg hook 与校验引擎安装到任意 Git 仓库。
#  纯 POSIX sh，仅依赖 Git Bash / POSIX 环境自带工具，兼容 Windows / macOS / Linux。
#
#  用法：
#    sh bin/install.sh [--repo <目录>] [--layout hooks|repo] [选项]
#    sh bin/install.sh --uninstall [--repo <目录>]
#    sh bin/install.sh --doctor    [--repo <目录>]
#
#  许可：MIT
# =============================================================================

CL_PROG='git-bash-commitlint'
CL_VERSION='1.0.0'
MANAGED_MARKER='git-bash-commitlint:managed'
BACKUP_NAME='commit-msg.commitlint-backup'
ENGINE_NAME='commitlint.sh'
HOOK_NAME='commit-msg'
RC_NAME='.commitlintrc'

TAB=$(printf '\t')
CR=$(printf '\r')
NL='
'

C_RED=''; C_GRN=''; C_YEL=''; C_DIM=''; C_BOLD=''; C_RST=''

say()  { printf '%s\n' "$*"; }
ok()   { printf '  %s✓%s %s\n' "$C_GRN" "$C_RST" "$*"; }
warn() { printf '  %s!%s %s\n' "$C_YEL" "$C_RST" "$*" >&2; }
err()  { printf '  %s✗%s %s\n' "$C_RED" "$C_RST" "$*" >&2; }
note() { printf '    %s%s%s\n' "$C_DIM" "$*" "$C_RST"; }
die()  { printf '%s: %s\n' "$CL_PROG" "$1" >&2; exit "${2:-1}"; }

setup_colors() {
  [ -t 1 ] || return 0
  [ -z "${NO_COLOR:-}" ] || return 0
  C_RED=$(printf '\033[31m'); C_GRN=$(printf '\033[32m')
  C_YEL=$(printf '\033[33m'); C_DIM=$(printf '\033[2m')
  C_BOLD=$(printf '\033[1m'); C_RST=$(printf '\033[0m')
}

usage() {
  cat <<USAGE_EOF
$CL_PROG 安装器 $CL_VERSION

用法 / Usage:
  sh bin/install.sh [选项]            安装 hook
  sh bin/install.sh --uninstall       卸载 hook（并恢复原有 hook）
  sh bin/install.sh --doctor          诊断当前安装状态
  sh bin/install.sh --init-config     生成带注释的 .commitlintrc 示例

目标 / Target:
  -r, --repo <目录>      目标仓库目录（默认：当前目录所在仓库）
  -l, --layout <模式>    hooks（默认）引擎与 hook 装入 Git hooks 目录，
                         自包含、适合个人安装
                         repo  引擎与 hook 装入 <仓库>/.githooks（可纳入版本
                         控制），并设置 core.hooksPath，适合团队共享
      --hooks-dir <目录>  显式指定安装目录（覆盖 --layout）

行为 / Behaviour:
  -n, --dry-run          只展示将要执行的操作，不写任何文件
  -f, --force            覆盖已存在的备份文件（默认保留最早的备份）
      --no-color         关闭彩色输出
  -h, --help             显示本帮助
  -V, --version          显示版本

退出码 / Exit codes:
  0 成功 / 1 失败 / 2 用法错误
USAGE_EOF
}

# ---- 参数 -----------------------------------------------------------------
OPT_REPO=''
OPT_LAYOUT='hooks'
OPT_HOOKS_DIR=''
OPT_DRY=0
OPT_FORCE=0
OPT_ACTION='install'
OPT_NOCOLOR=0

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -r | --repo)
        [ "$#" -ge 2 ] || die "option $1 requires an argument" 2
        OPT_REPO=$2; shift ;;
      --repo=*) OPT_REPO=${1#--repo=} ;;
      -l | --layout)
        [ "$#" -ge 2 ] || die "option $1 requires an argument" 2
        OPT_LAYOUT=$2; shift ;;
      --layout=*) OPT_LAYOUT=${1#--layout=} ;;
      --hooks-dir)
        [ "$#" -ge 2 ] || die "option $1 requires an argument" 2
        OPT_HOOKS_DIR=$2; shift ;;
      --hooks-dir=*) OPT_HOOKS_DIR=${1#--hooks-dir=} ;;
      -n | --dry-run) OPT_DRY=1 ;;
      -f | --force) OPT_FORCE=1 ;;
      --uninstall) OPT_ACTION='uninstall' ;;
      --doctor | --check) OPT_ACTION='doctor' ;;
      --init-config) OPT_ACTION='init-config' ;;
      --no-color) OPT_NOCOLOR=1 ;;
      -h | --help) usage; exit 0 ;;
      -V | --version) printf '%s installer %s\n' "$CL_PROG" "$CL_VERSION"; exit 0 ;;
      *) die "unknown option: $1 (try --help)" 2 ;;
    esac
    shift
  done

  case "$OPT_LAYOUT" in
    hooks | repo) ;;
    *) die "unknown layout: $OPT_LAYOUT (expected hooks or repo)" 2 ;;
  esac
  [ "$OPT_NOCOLOR" = 1 ] && C_RED='' C_GRN='' C_YEL='' C_DIM='' C_BOLD='' C_RST=''
}

# ---- 环境探测 -------------------------------------------------------------
resolve_toolkit() {
  SELF_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" 2>/dev/null && pwd -P) \
    || die 'cannot resolve installer location'
  TOOLKIT_DIR=$(CDPATH='' cd -- "$SELF_DIR/.." 2>/dev/null && pwd -P) \
    || die 'cannot resolve toolkit root'
  SRC_ENGINE="$TOOLKIT_DIR/bin/$ENGINE_NAME"
  SRC_HOOK="$TOOLKIT_DIR/hooks/$HOOK_NAME"
  [ -f "$SRC_ENGINE" ] || die "engine not found: $SRC_ENGINE"
  [ -f "$SRC_HOOK" ] || die "hook template not found: $SRC_HOOK"
}

resolve_repo() {
  command -v git >/dev/null 2>&1 || die 'git not found in PATH' 1
  if [ -n "$OPT_REPO" ]; then
    [ -d "$OPT_REPO" ] || die "not a directory: $OPT_REPO" 1
    REPO_ROOT=$(git -C "$OPT_REPO" rev-parse --show-toplevel 2>/dev/null) \
      || die "not a git repository: $OPT_REPO" 1
  else
    REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) \
      || die 'not inside a git repository (use --repo <目录>)' 1
  fi
  REPO_ROOT=$(CDPATH='' cd -- "$REPO_ROOT" 2>/dev/null && pwd -P) || die 'cannot resolve repository root'
  HOOKS_PATH_CFG=$(git -C "$REPO_ROOT" config --get core.hooksPath 2>/dev/null || true)
  GIT_COMMON=$(git -C "$REPO_ROOT" rev-parse --git-common-dir 2>/dev/null || true)
}

# 决定安装目录：显式指定 > layout=repo > git hooks 目录（尊重 core.hooksPath）
resolve_target_dir() {
  if [ -n "$OPT_HOOKS_DIR" ]; then
    case "$OPT_HOOKS_DIR" in
      /* | [A-Za-z]:[/\\]*) TARGET_DIR=$OPT_HOOKS_DIR ;;
      *) TARGET_DIR="$REPO_ROOT/$OPT_HOOKS_DIR" ;;
    esac
    TARGET_KIND='custom'
    return 0
  fi

  if [ "$OPT_LAYOUT" = repo ]; then
    TARGET_DIR="$REPO_ROOT/.githooks"
    TARGET_KIND='repo'
    return 0
  fi

  _rel=$(git -C "$REPO_ROOT" rev-parse --git-path hooks 2>/dev/null) \
    || die 'cannot resolve git hooks directory'
  [ -n "$_rel" ] || die 'cannot resolve git hooks directory'

  # core.hooksPath 被设为空字符串时，git 既不查仓库根目录、也不回退到
  # .git/hooks —— 实测没有任何 hook 会运行。此时 `rev-parse --git-path hooks`
  # 返回 "./"，若照此安装会写进仓库根目录并静默失效，必须拒绝。
  case "$_rel" in
    . | ./ | ./.) ;;
    *)
      case "$_rel" in
        /* | [A-Za-z]:[/\\]*) TARGET_DIR=$_rel ;;
        *) TARGET_DIR="$REPO_ROOT/$_rel" ;;
      esac
      TARGET_KIND='hooks'
      return 0
      ;;
  esac

  err 'core.hooksPath 被设置为空字符串，Git 不会运行任何 hook'
  note "已设置的值: '${HOOKS_PATH_CFG}'"
  note '请改用以下方式之一：'
  note '  git -C "'"$REPO_ROOT"'" config --unset core.hooksPath'
  note '  sh bin/install.sh --layout repo'
  note '  sh bin/install.sh --hooks-dir <目录>'
  exit 1
}

# 生效的 hooks 目录（git 实际查找 hook 的位置）
effective_hooks_dir() {
  _rel=$(git -C "$REPO_ROOT" rev-parse --git-path hooks 2>/dev/null || true)
  [ -n "$_rel" ] || { printf ''; return 0; }
  case "$_rel" in
    /* | [A-Za-z]:[/\\]*) printf '%s' "$_rel" ;;
    *) printf '%s/%s' "$REPO_ROOT" "$_rel" ;;
  esac
}

is_managed_hook() {
  [ -f "$1" ] || return 1
  grep -q "$MANAGED_MARKER" "$1" 2>/dev/null
}

# 安装文本文件：统一 LF 行尾（Windows autocrlf 可能破坏脚本）
install_file() {
  _src=$1; _dst=$2; _mode=$3
  if [ "$OPT_DRY" = 1 ]; then
    note "would write $_dst"
    return 0
  fi
  tr -d '\r' < "$_src" > "$_dst" || return 1
  case "$_mode" in
    exec) chmod +x "$_dst" 2>/dev/null || true ;;
  esac
  return 0
}

# ---- 安装 -----------------------------------------------------------------
do_install() {
  say ''
  say "${C_BOLD}安装 $CL_PROG $CL_VERSION${C_RST}"
  say ''
  note "仓库:     $REPO_ROOT"
  note "安装目录: $TARGET_DIR  ($TARGET_KIND)"
  [ -n "$HOOKS_PATH_CFG" ] && note "core.hooksPath = $HOOKS_PATH_CFG"

  if [ "$OPT_DRY" = 1 ]; then
    say ''
    warn 'dry-run：未写入任何文件'
  fi

  if [ "$OPT_DRY" = 0 ]; then
    mkdir -p "$TARGET_DIR" || die "cannot create directory: $TARGET_DIR"
  fi

  DST_HOOK="$TARGET_DIR/$HOOK_NAME"
  DST_ENGINE="$TARGET_DIR/$ENGINE_NAME"
  DST_BACKUP="$TARGET_DIR/$BACKUP_NAME"

  # ---- 1. 备份已有的非本工具 hook ----
  say ''
  say "${C_BOLD}1. 处理已有 hook${C_RST}"
  if is_managed_hook "$DST_HOOK"; then
    ok '已存在本工具管理的 hook，将直接升级'
  elif [ -f "$DST_HOOK" ]; then
    if [ -f "$DST_BACKUP" ] && [ "$OPT_FORCE" = 0 ]; then
      warn "已存在备份 $BACKUP_NAME，保留最早版本（--force 可覆盖）"
    else
      if [ "$OPT_DRY" = 1 ]; then
        note "would back up $HOOK_NAME -> $BACKUP_NAME"
      else
        cp "$DST_HOOK" "$DST_BACKUP" || die "cannot back up existing hook: $DST_HOOK"
      fi
      ok "已备份原有 hook -> $BACKUP_NAME（校验通过后会链式调用）"
    fi
  else
    ok '未发现已有 commit-msg hook'
  fi

  # ---- 2. 写入引擎 ----
  say ''
  say "${C_BOLD}2. 安装校验引擎${C_RST}"
  install_file "$SRC_ENGINE" "$DST_ENGINE" exec \
    || die "cannot install engine: $DST_ENGINE"
  ok "$ENGINE_NAME"

  # ---- 3. 写入 hook ----
  say ''
  say "${C_BOLD}3. 安装 commit-msg hook${C_RST}"
  install_file "$SRC_HOOK" "$DST_HOOK" exec \
    || die "cannot install hook: $DST_HOOK"
  ok "$HOOK_NAME"

  # ---- 4. repo 布局：设置 core.hooksPath ----
  if [ "$TARGET_KIND" = repo ]; then
    say ''
    say "${C_BOLD}4. 配置 core.hooksPath${C_RST}"
    if [ "$HOOKS_PATH_CFG" = '.githooks' ]; then
      ok 'core.hooksPath 已为 .githooks'
    elif [ -n "$HOOKS_PATH_CFG" ]; then
      warn "core.hooksPath 当前为 '$HOOKS_PATH_CFG'，将覆盖为 .githooks"
      if [ "$OPT_DRY" = 0 ]; then
        git -C "$REPO_ROOT" config core.hooksPath .githooks \
          || die 'cannot set core.hooksPath'
      fi
      ok 'core.hooksPath = .githooks'
    else
      if [ "$OPT_DRY" = 0 ]; then
        git -C "$REPO_ROOT" config core.hooksPath .githooks \
          || die 'cannot set core.hooksPath'
      fi
      ok 'core.hooksPath = .githooks'
    fi
    note '请把 .githooks/ 纳入版本控制；团队成员各自执行一次本安装器'
  fi

  # ---- 5. 自检 ----
  if [ "$OPT_DRY" = 0 ]; then
    say ''
    say "${C_BOLD}自检${C_RST}"
    if ! is_managed_hook "$DST_HOOK"; then
      err "hook 写入失败或缺少管理标记: $DST_HOOK"
      exit 1
    fi
    ok 'hook 管理标记正常'

    if grep -q "$CR" "$DST_HOOK" 2>/dev/null; then
      err 'hook 含 CRLF 行尾，Git Bash 下可能无法执行'
      exit 1
    fi
    ok '行尾为 LF'

    _ver=$(sh "$DST_ENGINE" --version 2>/dev/null || true)
    if [ -z "$_ver" ]; then
      err "引擎无法执行: $DST_ENGINE"
      exit 1
    fi
    ok "引擎可用（$_ver）"

    if sh "$DST_ENGINE" --hook /dev/null >/dev/null 2>&1; then
      ok '空消息可被识别'
    fi

    _eff=$(effective_hooks_dir)
    if [ -n "$_eff" ] && [ "$_eff" != "$TARGET_DIR" ]; then
      warn "git 实际查找 hook 的目录是 $_eff，与安装目录不一致，hook 不会生效"
      warn '请改用 --layout repo，或用 --hooks-dir 指定该目录'
    fi
  fi

  say ''
  say "${C_GRN}安装完成${C_RST}"
  note "验证:  git commit -m 'bad message'   （应被拦截）"
  note "跳过:  git commit --no-verify"
  note "诊断:  sh bin/install.sh --doctor"
  say ''
}

# ---- 卸载 -----------------------------------------------------------------
do_uninstall() {
  say ''
  say "${C_BOLD}卸载 $CL_PROG${C_RST}"
  say ''
  note "仓库:     $REPO_ROOT"
  note "安装目录: $TARGET_DIR"

  DST_HOOK="$TARGET_DIR/$HOOK_NAME"
  DST_ENGINE="$TARGET_DIR/$ENGINE_NAME"
  DST_BACKUP="$TARGET_DIR/$BACKUP_NAME"
  _changed=0

  if is_managed_hook "$DST_HOOK"; then
    if [ "$OPT_DRY" = 1 ]; then
      note "would remove $DST_HOOK"
    else
      rm -f "$DST_HOOK" || die "cannot remove hook: $DST_HOOK"
    fi
    ok "已移除 $HOOK_NAME"
    _changed=1
  elif [ -f "$DST_HOOK" ]; then
    warn "$HOOK_NAME 不是本工具安装的，未改动"
  else
    note '未发现已安装的 hook'
  fi

  if [ -f "$DST_ENGINE" ]; then
    if [ "$OPT_DRY" = 1 ]; then
      note "would remove $DST_ENGINE"
    else
      rm -f "$DST_ENGINE" || die "cannot remove engine: $DST_ENGINE"
    fi
    ok "已移除 $ENGINE_NAME"
    _changed=1
  fi

  if [ -f "$DST_BACKUP" ]; then
    if [ "$OPT_DRY" = 1 ]; then
      note "would restore $BACKUP_NAME -> $HOOK_NAME"
    else
      cp "$DST_BACKUP" "$DST_HOOK" || die "cannot restore backup: $DST_BACKUP"
      chmod +x "$DST_HOOK" 2>/dev/null || true
      rm -f "$DST_BACKUP" || die "cannot remove backup: $DST_BACKUP"
    fi
    ok "已恢复原有 hook"
    _changed=1
  fi

  # repo 布局：撤销我们设置的 core.hooksPath
  if [ "$HOOKS_PATH_CFG" = '.githooks' ] && [ "$TARGET_KIND" = repo ]; then
    if [ "$OPT_DRY" = 1 ]; then
      note 'would unset core.hooksPath'
    else
      git -C "$REPO_ROOT" config --unset core.hooksPath 2>/dev/null || true
    fi
    ok '已撤销 core.hooksPath'
    _changed=1
  fi

  say ''
  if [ "$_changed" = 1 ]; then
    say "${C_GRN}卸载完成${C_RST}"
  else
    say '没有需要清理的内容'
  fi
  say ''
}

# ---- 诊断 -----------------------------------------------------------------
do_doctor() {
  say ''
  say "${C_BOLD}$CL_PROG 诊断${C_RST}"
  say ''
  _problems=0

  note "仓库根:        $REPO_ROOT"
  note "git 版本:      $(git --version 2>/dev/null || echo unknown)"
  note "core.hooksPath: ${HOOKS_PATH_CFG:-（未设置）}"
  [ -n "$GIT_COMMON" ] && note "git 公共目录:   $GIT_COMMON"

  _eff=$(effective_hooks_dir)
  note "生效 hooks 目录: ${_eff:-（未知）}"
  note "目标安装目录:   $TARGET_DIR ($TARGET_KIND)"
  say ''

  DST_HOOK="$TARGET_DIR/$HOOK_NAME"
  DST_ENGINE="$TARGET_DIR/$ENGINE_NAME"
  DST_BACKUP="$TARGET_DIR/$BACKUP_NAME"

  say "${C_BOLD}文件${C_RST}"
  if [ -f "$DST_HOOK" ]; then
    if is_managed_hook "$DST_HOOK"; then
      ok "hook 已安装: $DST_HOOK"
    else
      warn "hook 存在但不是本工具安装的: $DST_HOOK"
      _problems=$((_problems + 1))
    fi
    if grep -q "$CR" "$DST_HOOK" 2>/dev/null; then
      err 'hook 含 CRLF 行尾（Git Bash 下可能无法执行）'
      _problems=$((_problems + 1))
    else
      ok 'hook 行尾为 LF'
    fi
    _head=$(head -n 1 "$DST_HOOK" 2>/dev/null || true)
    case "$_head" in
      '#!'*) ok "shebang: $_head" ;;
      *) err 'hook 缺少 shebang'; _problems=$((_problems + 1)) ;;
    esac
  else
    err "hook 未安装: $DST_HOOK"
    _problems=$((_problems + 1))
  fi

  if [ -f "$DST_ENGINE" ]; then
    ok "引擎已安装: $DST_ENGINE"
    _ver=$(sh "$DST_ENGINE" --version 2>/dev/null || true)
    if [ -n "$_ver" ]; then
      ok "引擎可执行: $_ver"
    else
      err '引擎无法执行'
      _problems=$((_problems + 1))
    fi
    if grep -q "$CR" "$DST_ENGINE" 2>/dev/null; then
      err '引擎含 CRLF 行尾'
      _problems=$((_problems + 1))
    fi
  else
    err "引擎未安装: $DST_ENGINE"
    _problems=$((_problems + 1))
  fi

  [ -f "$DST_BACKUP" ] && note "存在备份: $BACKUP_NAME（校验通过后会被链式调用）"

  say ''
  say "${C_BOLD}生效性${C_RST}"
  if [ -n "$_eff" ] && [ "$_eff" != "$TARGET_DIR" ]; then
    err "git 实际查找 hook 的目录 ($_eff) 与安装目录 ($TARGET_DIR) 不一致，hook 不会生效"
    _problems=$((_problems + 1))
  else
    ok '安装目录即 git 生效的 hooks 目录'
  fi

  if [ -n "${COMMITLINT_BIN:-}" ]; then
    if [ -f "$COMMITLINT_BIN" ]; then
      ok "COMMITLINT_BIN = $COMMITLINT_BIN"
    else
      err "COMMITLINT_BIN 指向的文件不存在: $COMMITLINT_BIN"
      _problems=$((_problems + 1))
    fi
  fi

  say ''
  say "${C_BOLD}自检${C_RST}"
  if [ -f "$DST_ENGINE" ]; then
    if sh "$DST_ENGINE" -q -m 'feat: doctor self-test' >/dev/null 2>&1; then
      ok '合规消息通过'
    else
      err '合规消息被误判为不合规'
      _problems=$((_problems + 1))
    fi
    if sh "$DST_ENGINE" -q -m 'doctor self-test' >/dev/null 2>&1; then
      err '不合规消息未被拦截'
      _problems=$((_problems + 1))
    else
      ok '不合规消息被拦截'
    fi
  else
    warn '引擎缺失，跳过自检'
  fi

  say ''
  say "${C_BOLD}配置${C_RST}"
  if [ -f "$REPO_ROOT/$RC_NAME" ]; then
    ok "配置文件: $REPO_ROOT/$RC_NAME"
  else
    note "未发现 $RC_NAME（使用内置默认规则）"
  fi
  _cfgs=$(git -C "$REPO_ROOT" config --get-regexp '^commitlint\.' 2>/dev/null || true)
  if [ -n "$_cfgs" ]; then
    printf '%s\n' "$_cfgs" | while IFS= read -r _l || [ -n "$_l" ]; do
      [ -n "$_l" ] && note "git config: $_l"
    done
  else
    note '未设置 commitlint.* 配置项'
  fi

  say ''
  if [ "$_problems" -eq 0 ]; then
    say "${C_GRN}诊断通过：安装正常${C_RST}"
    say ''
    exit 0
  fi
  say "${C_RED}发现 $_problems 个问题${C_RST}"
  note '修复建议：重新运行 sh bin/install.sh'
  say ''
  exit 1
}

# ---- 生成配置示例 ---------------------------------------------------------
do_init_config() {
  _dst="$REPO_ROOT/$RC_NAME"
  say ''
  if [ -f "$_dst" ] && [ "$OPT_FORCE" = 0 ]; then
    warn "$RC_NAME 已存在，未覆盖（--force 可覆盖）"
    say ''
    exit 0
  fi
  if [ "$OPT_DRY" = 1 ]; then
    note "would write $_dst"
    say ''
    exit 0
  fi
  cat > "$_dst" <<RC_EOF
# ============================================================================
#  git-bash-commitlint 配置
#  优先级：命令行 > git config commitlint.* > 本文件 > 内置默认
#  格式：key = value；# 开头为注释
# ============================================================================

# 提示语言：zh | en | auto
lang = zh

# 允许的 type（逗号分隔）。规范允许自定义 type，故默认仅告警不拦截；
# 设为 * 表示不校验。
# types = feat,fix,docs,style,refactor,perf,test,build,ci,chore,revert

# 标题最大字符数（按字符计，非字节）
header-max-length = 72

# 追加的忽略规则（正则，匹配标题即跳过校验），可写多行
# skip-patterns = ^WIP
# skip-patterns = ^hotfix/

# 是否忽略内置的合并/回滚/fixup 忽略规则
ignore-defaults = false

# 是否把警告当作错误（拦截提交）
strict = false

# 彩色输出：auto | always | never
color = auto

# ---------------------------------------------------------------------------
# 规则级别：error（拦截）| warning（仅提示）| off（关闭）
# 全部规则 ID 见：sh bin/commitlint.sh --list-rules
# ---------------------------------------------------------------------------
# rules.type-enum = error
# rules.header-max-length = error
# rules.subject-full-stop = off
RC_EOF
  ok "已生成 $_dst"
  note '按需取消注释并修改；规则 ID 可用 --list-rules 查看'
  say ''
}

# ---- 入口 -----------------------------------------------------------------
main() {
  parse_args "$@"
  setup_colors
  resolve_toolkit
  resolve_repo
  resolve_target_dir

  case "$OPT_ACTION" in
    install) do_install ;;
    uninstall) do_uninstall ;;
    doctor) do_doctor ;;
    init-config) do_init_config ;;
  esac
}

main "$@"
