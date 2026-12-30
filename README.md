<div align="center">

# git-bash-commitlint

**零依赖的 Conventional Commits 提交信息校验器 —— 只用 Git hooks，跨 Windows / macOS / Linux**

[![Conventional Commits](https://img.shields.io/badge/Conventional%20Commits-1.0.0-yellow.svg)](https://www.conventionalcommits.org/en/v1.0.0/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Shell](https://img.shields.io/badge/shell-POSIX%20sh-green.svg)]()
[![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-lightgrey.svg)]()

[English](README_EN.md) · [安装](#快速开始) · [规则](#规则清单) · [配置](#配置) · [排错](docs/troubleshooting.md)

</div>

---

## 这是什么

一个**单文件、零依赖**的 Git `commit-msg` hook：每次 `git commit` 时校验提交信息是否符合
[Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/#specification) 规范，
不合规就**拦截提交**并给出具体原因和正确示例。

为「给其它基于 Git 的工程快速接入」而设计：

- **零依赖** —— 不需要 Node.js / Python / npm / 任何包管理器。只需 `git` 和 POSIX `sh`。
- **真跨平台** —— Windows(Git Bash)、macOS、Linux 上行为完全一致，CI 里有 3 系统 × 多种 shell 的测试矩阵。
- **一分钟接入** —— 一条命令安装，无配置文件即可用。
- **不误拦** —— 精确复刻 Git 自身的消息清理逻辑（注释行、scissors 后的 diff、CRLF、BOM 都能正确处理）。
- **规范之外不强制** —— 规范明确允许的写法（自定义 type、大小写不敏感）默认只警告不拦截。

### 为什么不用 commitlint（Node.js 版）？

| | git-bash-commitlint | @commitlint/cli |
|---|---|---|
| 运行时依赖 | 无（只要 `git` + `sh`） | Node.js + npm + 数百个包 |
| 安装耗时 | 约 1 秒 | 数分钟（含 `npm install`） |
| 接入成本 | 复制一个文件 | 需要 package.json、husky 等 |
| 非 Node 项目 | 原生可用 | 需额外引入整套工具链 |
| CI 镜像要求 | 任意含 git 的镜像 | 需要 Node 镜像 |

如果你的团队已经在用 Node 生态，commitlint 是更成熟的选择；如果你想要**零依赖、任意语言项目都能接入**，
或者不想给 CI 加 Node 镜像，本项目更合适。

---

## 快速开始

### 前置要求

- Git（任意较新版本，1.8+ 即可）
- POSIX `sh`（Windows 上使用 Git 自带的 Git Bash）

> Windows 用户注意：需要在 **Git Bash**（或 WSL）中执行安装命令，PowerShell / CMD 不支持。

### 安装

在**目标工程**的仓库里执行（把路径换成本工具所在位置）：

```bash
sh /path/to/git-bash-commitlint/bin/install.sh
```

安装器会自动完成：定位 Git hooks 目录、备份已有 hook、写入引擎与 hook、自检。

```bash
# 安装到指定仓库
sh /path/to/git-bash-commitlint/bin/install.sh --repo /path/to/your/project

# 先看看会做什么，不实际写入
sh /path/to/git-bash-commitlint/bin/install.sh --dry-run

# 团队共享：hook 纳入版本控制（装入 .githooks/ 并设置 core.hooksPath）
sh /path/to/git-bash-commitlint/bin/install.sh --layout repo
```

### 验证

```bash
git commit -m 'added a new feature'    # 被拦截，并提示原因与示例
git commit -m 'feat: add a new feature'  # 通过
```

拦截时的输出示例：

```
提交被拦截：提交信息不符合 Conventional Commits v1.0.0 规范
  标题: "added a new feature"

  ERROR  header-format              缺少类型前缀，必须形如 <type>[(<scope>)][!]: <description>
         -> 第 1 行: "added a new feature"

  共 1 个错误，0 个警告

  正确示例:
    feat: 允许配置对象继承其它配置
    fix(parser): 修复数组解析问题
    feat(api)!: 订单发货时发送邮件
    docs: 修正 CHANGELOG 拼写
    ...

  规范: https://www.conventionalcommits.org/zh-hans/v1.0.0/
  临时跳过本次校验: git commit --no-verify
```

### 卸载

```bash
sh /path/to/git-bash-commitlint/bin/install.sh --uninstall
```

卸载会移除 hook 与引擎，并**恢复安装前已存在的 hook**。

---

## 规范格式

```
<type>[(<scope>)][!]: <description>

[可选正文]

[可选 footer]
```

| 部分 | 说明 | 示例 |
|---|---|---|
| `type` | 变更类型（名词） | `feat`、`fix`、`docs`、`refactor` |
| `scope` | 可选，括号内的影响范围 | `(parser)`、`(api/v2)` |
| `!` | 可选，标记破坏性变更 | `feat!:`、`feat(api)!:` |
| `description` | 简短描述，紧跟冒号和**一个空格** | `add ability to parse arrays` |

完整规则见 [规则清单](#规则清单) 或 [规范原文](https://www.conventionalcommits.org/en/v1.0.0/#specification)。

### 常用示例

```bash
# 基础
git commit -m 'feat: allow config object to extend other configs'
git commit -m 'fix(parser): fix array parsing issue'
git commit -m 'docs: correct spelling of CHANGELOG'

# 破坏性变更 —— 两种方式任选（规范规则 11–13）
git commit -m 'feat!: drop support for Node 6'
git commit -m 'feat(api)!: send email when product is shipped'

# 完整格式（多段落正文 + 多个 footer）
git commit -F - <<'MSG'
fix: prevent racing of requests

Introduce a request id and a reference to latest request. Dismiss
incoming responses other than from latest request.

Reviewed-by: Z
Refs: #123
BREAKING CHANGE: environment variables now take precedence
MSG
```

---

## 规则清单

`error` = 拦截提交；`warning` = 只提示不拦截；`off` = 关闭。查看当前生效级别：

```bash
sh bin/commitlint.sh --list-rules
```

### 错误级（默认拦截）

| 规则 ID | 规范依据 | 说明 |
|---|---|---|
| `empty-message` | — | 去除注释、空行、diff 后没有任何内容 |
| `header-format` | 01, 05 | 缺少 `<type>:` 前缀、冒号后非「冒号+空格」、冒号前有空格 |
| `type-empty` | 01 | 缺少 type（如 `: no type`） |
| `type-charset` | 01 | type 含空白、括号、冒号、感叹号，或以标点开头/结尾 |
| `scope-unbalanced` | 04 | scope 括号不匹配 |
| `scope-empty` | 04 | scope 是空括号 `()` |
| `scope-charset` | 04 | scope 含空白、括号、冒号、感叹号 |
| `description-empty` | 05 | 冒号后没有描述 |
| `body-missing-blank-line` | 06 | 正文没有在描述后空一行 |
| `footer-token-format` | 08, 09 | footer token 含空白等非法字符（应使用 `-` 代替空白） |
| `breaking-change-case` | 12, 15 | `BREAKING CHANGE` 必须全大写 |
| `breaking-change-format` | 12 | `BREAKING CHANGE` 必须用「冒号+空格」分隔 |
| `breaking-change-empty` | 12 | `BREAKING CHANGE` 之后缺少描述 |

### 警告级（默认只提示）

| 规则 ID | 规范依据 | 说明 |
|---|---|---|
| `type-enum` | 14 | type 不在允许列表中。**规范允许自定义 type**，故默认不拦截 |
| `type-case` | 15 | type 含大写字母。规范要求不区分大小写，故只提示一致性 |
| `header-max-length` | — | 标题超过上限（默认 72，**按字符计而非字节**） |
| `subject-full-stop` | — | 描述以句号（含中文句号）结尾 |
| `description-leading-space` | 05 | 描述前有多余空格 |
| `footer-empty-value` | 08 | footer 有 token 但没有取值 |

### 自动跳过的提交

以下提交**不校验**（与 commitlint 的 `defaultIgnores` 对齐）：

- 合并提交：`Merge branch …`、`Merge pull request …`、`Merge remote-tracking branch …`、`Merge tag …`
- 回滚提交：`Revert "…"`、`revert: …`
- rebase 辅助：`fixup! …`、`squash! …`、`amend! …`
- `Apply patch`

可用 `ignore-defaults = true` 关闭自动跳过。

---

## 配置

配置优先级（从高到低）：**命令行参数** > `git config commitlint.*` > `<仓库根>/.commitlintrc` > 内置默认值

### 方式一：`.commitlintrc`（推荐，可纳入版本控制）

在仓库根目录创建 `.commitlintrc`：

```ini
# 提示语言：zh | en | auto
lang = zh

# 允许的 type（逗号分隔）；设为 * 表示不校验
types = feat,fix,docs,style,refactor,perf,test,build,ci,chore,revert

# 标题最大字符数
header-max-length = 72

# 追加忽略规则（正则，匹配标题即跳过），可写多行
skip-patterns = ^WIP
skip-patterns = ^hotfix/

# 是否把警告当作错误
strict = false

# 规则级别：error | warning | off
rules.type-enum = error
rules.header-max-length = error
```

生成带注释的模板：`sh bin/install.sh --init-config`

### 方式二：`git config`（适合个人偏好）

```bash
git config commitlint.types 'feat,fix,docs,chore'
git config commitlint.header-max-length 100
git config commitlint.lang en
git config commitlint.strict true
git config --add commitlint.skip-patterns '^WIP'
git config commitlint.rules.type-enum error     # 把未知 type 升级为拦截
```

加 `--global` 可设为全局默认。

### 方式三：环境变量

| 变量 | 作用 |
|---|---|
| `COMMITLINT_BIN` | 显式指定引擎路径（hook 优先使用） |
| `COMMITLINT_REQUIRED` | 引擎缺失时是否拦截（`true` = 拦截） |
| `NO_COLOR` | 设置后禁用彩色输出 |

### 常用配置场景

```bash
# 严格模式：所有警告都拦截提交
git config commitlint.strict true

# 团队强制白名单：不在列表中的 type 直接拦截
git config commitlint.rules.type-enum error

# 放宽标题长度
git config commitlint.header-max-length 100

# 英文提示
git config commitlint.lang en

# 关闭某条规则
git config commitlint.rules.subject-full-stop off
```

详见 [配置文档](docs/configuration.md)。

---

## 命令行用法

引擎也可以脱离 hook 单独使用（CI、检查历史提交等）：

```bash
# 校验一段消息
sh bin/commitlint.sh -m 'feat: add thing'

# 校验文件 / 标准输入
sh bin/commitlint.sh path/to/message.txt
echo 'feat: add thing' | sh bin/commitlint.sh --stdin

# JSON 输出（便于程序处理）
sh bin/commitlint.sh --format json -m 'bad message'

# 把警告当作错误
sh bin/commitlint.sh --strict -m 'feat: ends with full stop.'

# 英文提示
sh bin/commitlint.sh --lang en -m 'bad message'

# 列出全部规则及当前级别
sh bin/commitlint.sh --list-rules

# 校验一个范围内的所有提交（CI 用）
sh bin/commitlint.sh --check-range origin/main..HEAD
```

**退出码**：`0` 通过（含警告） · `1` 存在错误 · `2` 用法或环境错误

---

## CI 集成

hook 可以被 `--no-verify` 绕过，所以建议在 CI 中补一道校验：

```yaml
# GitHub Actions
- name: 校验提交信息
  run: sh bin/commitlint.sh --check-range "${{ github.event.before }}..${{ github.event.after }}"
```

其它 CI 平台的配置见 [CI 集成文档](docs/ci-integration.md)。

---

## 团队共享：把 hook 纳入版本控制

```bash
sh /path/to/git-bash-commitlint/bin/install.sh --layout repo
git add .githooks/
git commit -m 'chore: add commit message lint hook'
```

这会装入 `.githooks/` 并设置 `core.hooksPath = .githooks`。
每位成员克隆后执行一次安装器即可（`core.hooksPath` 是本地配置，不会随仓库分发）。

> 提示：`git config core.hooksPath` **不会**被 clone 自动带上，务必在贡献指南中写明这一步。

---

## 诊断与排错

```bash
sh bin/install.sh --doctor
```

诊断会检查：hook 与引擎是否安装、行尾是否为 LF、shebang、引擎可执行性、
**安装目录是否等于 Git 实际查找 hook 的目录**、配置文件与 `commitlint.*` 配置项。

常见问题见 [排错文档](docs/troubleshooting.md)，其中最典型的是：

- **hook 不生效** —— 多为 `core.hooksPath` 指向别处，或脚本被转成 CRLF 行尾
- **Windows 上没反应** —— 安装命令须在 Git Bash 中执行，不能用 PowerShell / CMD
- **合并提交被拦** —— 已默认跳过；若被拦说明自定义了 `ignore-defaults`

---

## 设计要点

### 复刻 Git 的消息清理语义

`commit-msg` hook 收到的文件是**未清理的原文**，可能包含注释行和 verbose diff。
若直接校验，会把 git 本会丢弃的内容当成提交信息而误拦截。本引擎因此精确复刻 Git 的行为：

1. 在 scissors 标记（`------------------------ >8 ------------------------`）处截断，丢弃 diff
2. 丢弃以 `core.commentChar` / `core.commentString` 开头的注释行
3. 去掉行尾空白、合并连续空行、去掉首尾空行
4. 处理 UTF-8 BOM 与 CRLF

同时保留每行在**原文中的行号**，报错能准确指向用户看到的位置。

### 字符数而非字节数

标题长度按**字符**统计（中文 1 个字算 1 个字符），不是字节数。
实现上不能用 `${#var}` —— 它在 dash 与 bash 下对多字节字符返回不同结果；
本引擎统一用「字节数 − UTF-8 续字节数」，并强制 `LC_ALL=C` 以避免 locale 差异。

### 不依赖可执行位

Windows 上 `chmod +x` 无效。本工具的 hook 始终通过 `sh <engine>` 显式调用引擎，
因此在 Windows 上无需任何特殊处理。

### 性能

hook 在每次提交时运行，因此热路径严格控制 fork 次数：
全部 git 配置用一次 `git config --get-regexp` 读取、纯 ASCII 标题的长度统计零 fork、
字面前缀的忽略规则零 fork、彩色转义惰性初始化。
Windows(Git Bash) 上单次校验约 0.9 秒（优化前约 4 秒）。

---

## 测试

```bash
sh tests/run-tests.sh                # 单元测试（规范示例 + 全部规则 + 边界）
sh tests/run-tests.sh --shell dash   # 指定 shell
sh tests/run-tests.sh --verbose      # 打印每条用例
sh tests/e2e.sh                      # 端到端（真实 git 仓库）
```

CI 在 ubuntu / macOS / windows × sh / dash / bash / busybox 矩阵上运行。

---

## 文档

| 文档 | 内容 |
|---|---|
| [安装指南](docs/installation.md) | 安装方式、布局选择、团队共享、升级 |
| [配置](docs/configuration.md) | 全部配置项、规则级别、优先级 |
| [规则清单](docs/rules.md) | 每条规则的规范依据、示例、配置方法 |
| [CI 集成](docs/ci-integration.md) | GitHub Actions / GitLab CI / Jenkins 等 |
| [排错](docs/troubleshooting.md) | 常见问题与诊断方法 |
| [设计说明](docs/design.md) | 架构决策与跨平台实现细节 |
| [贡献指南](CONTRIBUTING.md) | 开发环境、测试要求、提交约定 |
| [更新日志](CHANGELOG.md) | 版本变更 |

---

## 贡献

欢迎贡献。请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。

本项目自身的提交信息也遵循 Conventional Commits（CI 中有自校验）。

---

## 许可

[MIT](LICENSE) © git-bash-commitlint contributors

---

## 参考

- [Conventional Commits v1.0.0 规范](https://www.conventionalcommits.org/en/v1.0.0/#specification)
- [Semantic Versioning](https://semver.org/)
- [Git Hooks 文档](https://git-scm.com/docs/githooks)
