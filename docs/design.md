# 设计说明

本文记录架构决策与实现细节，解释「为什么这样做」。开发前建议先读
[CONTRIBUTING.md](../CONTRIBUTING.md) 中的硬性约束。

## 目标与取舍

| 目标 | 做法 | 代价 |
|---|---|---|
| 零依赖 | 纯 POSIX sh，只用 `sh`/`sed`/`tr`/`wc`/`grep`/`git` | 无法使用 awk 之外的高级文本处理 |
| 真跨平台 | 不依赖 exec 位、强制 C locale、强制 LF 行尾 | 需要绕过大量 shell 差异 |
| 不误拦 | 精确复刻 Git 的 cleanup 语义 | 消息规整逻辑较复杂 |
| 规范兼容 | 规范允许的写法默认只警告 | 默认不强制 type 白名单 |
| 快速 | 热路径严格控制 fork 次数 | 代码需手工优化 |

## 架构

```
bin/commitlint.sh   校验引擎（单文件，自包含）
bin/install.sh      安装器
hooks/commit-msg    hook 模板
tests/              单元测试 + 端到端测试
```

引擎是**单文件**，因此可以脱离本仓库单独复制到任何工程使用。

### 数据流

```
commit-msg hook
  │ $1 = 消息文件路径（未清理的原文）
  ↓
load_message_*()   读入 RAW_n / RAWNO_n（保留原文行号）
  ↓
normalize()        截断 scissors → 剥离注释 → 规整空白 → LN_n / LNO_n
  ↓
validate_message() 跳过判断 → check_header() → check_body_and_footers()
  ↓                   ↓
  │                 add_finding() → FINDINGS（US 分隔字段）
  ↓
render()           text 或 json；错误数 > 0 则返回 1
```

`FINDINGS` 是紧凑的记录表：记录以换行分隔，字段以 `US`（`\037`）分隔。
这样可以在**纯 shell** 中用 `while` + `case` 遍历，无需数组。

---

## 关键决策

### 1. 复刻 Git 的 cleanup 语义

**问题**：`commit-msg` hook 收到的文件是**未清理的原文**。实测确认：

```
$ git commit -F msg.txt    # 默认 cleanup=whitespace
```

hook 收到的内容包含注释行和 scissors 之后的 diff。而 `git log --format=%B`
显示的最终提交里，注释**确实被保留**了（`whitespace` 模式只去空白，不去注释）。

若直接校验原文，会把 Git 本会丢弃的内容当成提交信息而误拦截。

**做法**：`normalize()` 按 Git 的语义处理：

1. 在 `------------------------ >8 ------------------------` 处截断
2. 丢弃以 `core.commentChar` / `core.commentString` 开头的行
3. 去掉行尾空白、合并连续空行、去掉首尾空行
4. 剥离 UTF-8 BOM、转换 CRLF

**行号保留**：规整后每行仍记录原文行号，报错指向用户实际看到的位置。

### 2. 字符数而非字节数

**问题**：`${#var}` 在不同 shell 下对多字节字符返回不同结果。实测：

| shell | `${#x}`（`x="中文abc"`） |
|---|---|
| `sh`（bash 兼容模式） | 9 |
| `dash` | 5 |
| `bash` | 9 |

若依赖它，中文标题的长度判定会随 shell 变化 —— 这是必须避免的行为差异。

**做法**：

```sh
char_len() {
  case "$1" in
    *[!\ -~]*) ;;          # 含非 ASCII → 走 awk
    *) CL_LEN=${#1}; return 0 ;;   # 纯 ASCII → 零 fork
  esac
  # 字节数 - UTF-8 续字节数 = 字符数
  CL_LEN=$(CL_LEN_S=$1 LC_ALL=C awk 'BEGIN {
    s = ENVIRON["CL_LEN_S"]; t = s
    k = gsub(/[\200-\277]/, "", t)
    printf "%d", length(s) - k
  }')
}
```

**两个要点**：

- **纯 ASCII 走 `${#var}`**（零 fork，三种 shell 结果一致）
- **必须 `LC_ALL=C`**：在 UTF-8 locale 下 `[\200-\277]` 是**非法范围**
  （gawk 报 `invalid range endpoint`），且 `length()` 按字符而非字节计数

### 3. 不依赖可执行位

**问题**：Windows 上 `chmod +x` 无效。

**做法**：hook 始终用 `sh "$ENGINE"` 显式调用：

```sh
if [ -x "$CL_ENGINE" ]; then
  "$CL_ENGINE" --hook "$CL_MSG_FILE"
else
  sh "$CL_ENGINE" --hook "$CL_MSG_FILE"
fi
```

### 4. 引擎缺失时放行而非拦截

**取舍**：若引擎文件丢失（安装不完整、路径变化），拦截提交会**阻塞整个团队**；
放行则只是暂时失去保护。

**做法**：默认放行 + 醒目警告；需要严格保证时设 `commitlint.required = true`。

### 5. 链式调用已有 hook

**问题**：目标仓库可能已有 `commit-msg` hook，直接覆盖会破坏它。

**做法**：

- 安装时备份为 `commit-msg.commitlint-backup`
- 本工具校验**失败** → 拦截，不调用原 hook（避免错误信息互相干扰）
- 本工具校验**通过** → 调用原 hook，其返回值作为最终结果

### 6. footer 段落识别

**问题**：footer 与正文段落都以「行 + 空行 + 行」的形式出现，需区分。

规范规则 09 要求 footer 的 token **用 `-` 代替空白**，即 token 必须是不含空白的单词。
因此 `footer_like()` 判定：

| 行 | 判定 |
|---|---|
| `Signed-off-by: A` | footer（token 合法） |
| `Refs: #123` | footer |
| `Refs #123` | footer |
| `Reviewed by: Z` | **正文**（token 含空白） |
| `This is a body paragraph that mentions: x` | **正文** |

**取舍**：把 token 含空白的行视为正文，**不报错**。理由：

- 规范要求 token 不含空白，写了空白的本就不是合法 footer
- 强行报错会误拦「含冒号的正文段落」——**误拦合法提交比漏报更严重**

`BREAKING CHANGE` 是唯一例外：它是规范明确允许含空格的 token，
因此用 `bc_parse()` 单独识别（任意大小写），写错格式时**必须报错**。

### 7. 性能：控制 fork 次数

**问题**：Windows Git Bash 上每次 fork 约 25ms。初版引擎每次调用 fork 约 60 次，
实测单次校验 **3.98 秒** —— 对 commit hook 不可接受。

**优化**：

| 手段 | 效果 |
|---|---|
| 全部 git 配置用一次 `git config --get-regexp` 读取，纯 shell 解析 | 20 次 fork → 1 次 |
| 纯 ASCII 标题长度走 `${#var}` | 省 1 次 fork |
| 字面前缀的忽略规则走 `case` | 每条省 1 次 fork |
| 彩色转义惰性初始化（仅在要输出时） | 通过路径省 6 次 fork |
| `$(...)` 仅在必要时使用 | —— |

**结果**：3.98s → **0.88s**（4.5 倍）。

### 8. 伪数组模式

POSIX sh 没有数组。用 `eval` 实现：

```sh
n=$((n + 1))
eval "LN_$n=\"\$_l\""
eval "_l=\"\$LN_$i\""
```

配合 `set -f` 防止 glob 展开。**关键**：值必须经过 `eval "VAR=\"\$value\""`
双层引用，否则含 `$`、反引号、反斜杠的内容会被解释执行。

### 9. 安全性

提交信息是**不可信输入**。防护措施：

- 用户数据只作为 `printf '%s'` 的参数传入，不进格式串
- `case` 模式用单引号字面量
- `eval` 只用于固定变量名（`LN_$n`），值始终双层引用
- 测试套件有专门的注入用例（`$(touch …)`、反引号、引号、反斜杠）

### 10. 规则级别在配置阶段归一化

`add_finding()` 在热路径上被频繁调用，若每次都 `lower` + 查表会很慢。
因此配置阶段就把规则表归一化（小写 ID + 标准级别）存入 `CL_RULES_GIT` / `CL_RULES_RC`，
热路径只做字符串查找。

---

## Shell 差异与规避

这些是实测发现的坑，改动时务必注意：

| 陷阱 | 现象 | 规避 |
|---|---|---|
| 方括号内裸空格 | `*[! -~]*` 在 sh/dash/bash 下**全部语法错误** | 用 `*[!\ -~]*` |
| `[^abc]` | dash 下不生效 | 用 `[!abc]` |
| `${#var}` 多字节 | dash 与 bash 结果不同 | 字节数 − 续字节数 |
| `${#var%%pat}` | 三种 shell 都报 bad substitution | 先赋值再取长度 |
| awk `[\200-\277]` | UTF-8 locale 下非法范围 | 强制 `LC_ALL=C` |
| `[[ ... ]]`、数组、`${var//a/b}` | bash 扩展，dash 不支持 | 不用 |
| `echo -e` | 行为不一致 | 用 `printf` |
| CRLF 行尾 | `bad interpreter` | 安装时 `tr -d '\r'` |
| `local` | POSIX 未强制（但三种 shell 都支持） | 本项目使用，CI 覆盖 sh/dash/bash/busybox |

---

## 测试策略

### 单元测试（`tests/run-tests.sh`）

- 规范原文的**全部示例**必须通过
- 每条规则的正反用例
- 消息规整边界：注释、scissors、CRLF、BOM、无结尾换行、空行
- Unicode：CJK 长度边界、emoji、全角冒号
- 配置：git config / `.commitlintrc` / 命令行 / 优先级 / 非法配置容错
- 输出：JSON、语言、静默模式、退出码
- 安全性：命令注入

可在 sh / dash / bash 下运行，验证行为一致。

### 端到端（`tests/e2e.sh`）

在真实 Git 仓库中验证：安装、拦截、修正后提交、链式 hook、
合并/回滚/fixup、配置生效、两种布局、`core.hooksPath`、
引擎缺失、诊断、卸载、幂等、子目录提交、CLI、`--check-range`。

### CI 矩阵

`ubuntu` / `macos` / `windows` × `sh` / `dash` / `bash` / `busybox ash`，
加上行尾检查与本项目自身的提交信息自校验。

---

## 与 commitlint（Node.js）的差异

| | 本项目 | @commitlint/cli |
|---|---|---|
| 依赖 | 无 | Node.js + npm + 数百包 |
| 接入 | 复制单文件 | package.json + husky |
| 规则数量 | 19（覆盖规范全部 16 条） | 数十条，含 preset 生态 |
| 配置 | INI / git config | JS/JSON/YAML，支持 extends |
| 插件生态 | 无 | 丰富 |
| 适用 | 任意语言项目、零依赖诉求 | Node 生态项目 |

若项目已在用 Node，commitlint 更成熟；若需要零依赖或不想给 CI 加 Node 镜像，本项目更合适。
