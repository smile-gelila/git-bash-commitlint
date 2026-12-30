# 贡献指南

感谢参与贡献。本项目目标明确：**零依赖、纯 POSIX sh、跨 Windows / macOS / Linux 行为一致**。
所有改动都应服务于这个目标。

## 开发环境

只需要：

- Git
- POSIX `sh`（建议同时装 `dash` 以验证最严格的 POSIX 合规性）
- 可选：`shellcheck`（静态检查）

```bash
# macOS
brew install dash shellcheck

# Ubuntu / Debian
sudo apt-get install dash shellcheck

# Windows：使用 Git Bash；可在 WSL 中安装 dash
```

## 本地验证

改动后**必须**跑通以下三项：

```bash
# 1. 语法检查（三種 shell）
for s in sh dash bash; do $s -n bin/commitlint.sh && $s -n bin/install.sh && $s -n hooks/commit-msg; done

# 2. 单元测试（可用 --shell 指定 shell）
sh tests/run-tests.sh
sh tests/run-tests.sh --shell dash
sh tests/run-tests.sh --shell bash

# 3. 端到端测试
sh tests/e2e.sh
```

可选的静态检查：

```bash
shellcheck -s sh bin/commitlint.sh bin/install.sh hooks/commit-msg tests/*.sh
```

## 硬性约束

这些约束来自实际踩坑，改动时务必遵守：

### 1. 禁止 bash 扩展

只用 POSIX sh 特性。以下**不可用**：

- 数组 `arr=(a b)`、`${arr[@]}`
- `[[ ... ]]`、`local -a`
- `${var//a/b}`、`${var:0:3}`（部分实现行为不一致）
- `function foo`、`((...))` 算术（用 `$((...))`）
- `echo -e`（用 `printf`）

需要「数组」时，用 `eval "VAR_$n=\"\$value\""` 的伪数组模式（本项目已采用）。

### 2. 方括号模式里必须转义空格

```sh
# 错误：裸空格在 sh/dash/bash 下都是语法错误
case "$x" in *[! -~]*) ;; esac

# 正确
case "$x" in *[!\ -~]*) ;; esac
```

### 3. 取反用 `!` 不用 `^`

`[^abc]` 在 dash 下不生效，必须写 `[!abc]`。

### 4. 不要用 `${#var}` 统计多字节长度

dash 与 bash 对中文返回不同结果（实测 9 vs 5）。必须用「字节数 − UTF-8 续字节数」，
且调用 awk 时强制 `LC_ALL=C`（UTF-8 locale 下 `[\200-\277]` 是非法范围）。

### 5. 行尾必须是 LF

CRLF 会让 shebang 变成 `#!/bin/sh\r`，在 Linux / macOS 上直接报 `bad interpreter`。
仓库的 `.gitattributes` 已强制 LF，提交前请确认：

```bash
grep -c $'\r' bin/*.sh hooks/commit-msg tests/*.sh   # 应全部为 0
```

### 6. 不依赖可执行位

Windows 上 `chmod +x` 无效。调用引擎必须显式写 `sh "$ENGINE"`。

### 7. 用户输入不得被解释执行

提交信息是**不可信输入**。构造字符串时：

- 用 `printf '%s' "$var"`，不要把变量塞进格式串
- 用单引号包裹的字面量做 `case` 模式
- 需要把变量当模式时，务必确认不会被当作命令执行

测试套件中有专门的注入用例，改动解析逻辑后请确认它们仍通过。

### 8. 控制 fork 次数

hook 在每次提交时运行，Windows 上每次 fork 约 25ms。热路径上避免 `$(...)`：

- 全部 git 配置用一次 `git config --get-regexp` 读取
- 纯 ASCII 标题的长度统计走 `${#var}`（零 fork）
- 彩色转义惰性初始化

## 提交约定

本项目自身遵循 Conventional Commits（CI 中有自校验）：

```bash
git commit -m 'fix(engine): correct scope paren balance detection'
git commit -m 'feat: support custom footer separators'
git commit -m 'docs: clarify Windows installation steps'
git commit -m 'perf: avoid fork in header length check'
```

允许的 type：`feat`、`fix`、`docs`、`style`、`refactor`、`perf`、`test`、`build`、`ci`、`chore`、`revert`。

## 改动指引

### 新增规则

1. 在 `KNOWN_RULES` 中登记规则 ID
2. 在 `default_sev()` 中设定默认级别
3. 在 `t()` 中补充中英文文案
4. 在校验函数中调用 `add_finding <rule-id> <line> "$(t <key>)" "<context>"`
5. 在 `tests/run-tests.sh` 中补充正反用例
6. 在 `docs/rules.md` 中记录规范依据与示例

### 修改消息规整逻辑

这是最敏感的部分。改动后必须确认以下场景仍正确：

- 注释行（`#`、`core.commentChar`、`core.commentString`）被剥离
- scissors 标记后的 diff 被截断
- CRLF / BOM 被处理
- 原文行号被保留（报错能指向用户看到的位置）

### 修改安装器

必须保持：幂等、备份并链式调用已有 hook、卸载能恢复原状、
尊重 `core.hooksPath`、`--dry-run` 不写任何文件。

## Pull Request 检查清单

- [ ] 三种 shell 下语法检查通过
- [ ] `tests/run-tests.sh` 在 sh / dash / bash 下全部通过
- [ ] `tests/e2e.sh` 通过
- [ ] 新增/修改的规则有对应测试用例
- [ ] 脚本保持 LF 行尾
- [ ] 无 bash 扩展
- [ ] 提交信息符合 Conventional Commits
- [ ] 涉及用户可见行为时，同步更新文档与 `CHANGELOG.md`

## 报告问题

请附上：

1. 操作系统与 Git 版本（`git --version`）
2. 使用的 shell（`sh --version` 或 `ls -l /bin/sh`）
3. `sh bin/install.sh --doctor` 的输出
4. 复现步骤与实际/期望行为
5. 触发问题的提交信息原文

## 许可

贡献即表示你同意你的贡献以 [MIT 许可](LICENSE) 发布。
