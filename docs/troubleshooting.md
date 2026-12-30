# 排错指南

## 先跑诊断

```bash
sh bin/install.sh --doctor
```

诊断会检查并报告：

- hook 与引擎是否已安装、是否含管理标记
- 行尾是否为 LF、shebang 是否存在
- 引擎能否执行
- **安装目录是否等于 Git 实际查找 hook 的目录**（最常见的失效原因）
- `core.hooksPath`、`COMMITLINT_BIN`、配置文件与 `commitlint.*` 配置项

全部正常时返回 `0` 并显示「诊断通过」；有问题时返回 `1` 并列出具体问题。

---

## hook 完全不生效

### 症状

提交任何消息都没有反应，不合规的也直接提交成功。

### 原因 1：安装目录与 Git 实际查找的目录不一致

最常见。`git rev-parse --git-path hooks` 才是 Git 真正查找 hook 的地方：

```bash
git rev-parse --git-path hooks          # Git 实际查找的目录
git config --get core.hooksPath         # 若设置了，会覆盖默认的 .git/hooks
```

**修复**：

```bash
# 方案 A：装到 Git 实际查找的目录（安装器默认行为）
sh bin/install.sh

# 方案 B：改用 repo 布局（会正确设置 core.hooksPath）
sh bin/install.sh --layout repo

# 方案 C：显式指定目录
sh bin/install.sh --hooks-dir "$(git rev-parse --git-path hooks)"
```

### 原因 2：`core.hooksPath` 被设为空字符串

```bash
git config --get core.hooksPath     # 输出为空行
```

此时 Git **不运行任何 hook**（既不查仓库根目录，也不回退到 `.git/hooks`）。
安装器会检测到并拒绝安装。

**修复**：

```bash
git config --unset core.hooksPath
sh bin/install.sh
```

### 原因 3：脚本被转成 CRLF 行尾

shebang 变成 `#!/bin/sh\r`，在 Linux / macOS 上直接报 `bad interpreter`。

```bash
# 检查
file .git/hooks/commit-msg
grep -c $'\r' .git/hooks/commit-msg    # 应为 0
```

**修复**：

```bash
# 安装器会自动写 LF，重新安装即可
sh bin/install.sh

# 手工转换
tr -d '\r' < .git/hooks/commit-msg > /tmp/cm && mv /tmp/cm .git/hooks/commit-msg
```

**预防**：仓库的 `.gitattributes` 已强制 LF。接入方建议也加上：

```gitattributes
*.sh text eol=lf
.githooks/commit-msg text eol=lf
```

### 原因 4：在 PowerShell / CMD 中执行了安装

Windows 上安装命令必须在 **Git Bash**（或 WSL）中执行。

```powershell
# ✗ 错误
sh bin/install.sh

# ✓ 正确：打开 Git Bash 后执行
sh bin/install.sh
```

日常提交不受影响 —— Git 提交时会用 Git Bash 执行 hook。

### 原因 5：hook 没有可执行位（Linux / macOS）

```bash
ls -l .git/hooks/commit-msg
# 应为 -rwxr-xr-x
```

**修复**：

```bash
chmod +x .git/hooks/commit-msg
```

> Windows 上 `chmod` 无效，但本工具的 hook 内部用 `sh "$ENGINE"` 显式调用引擎，
> 因此不依赖可执行位。Linux / macOS 上 Git 要求 hook 本身可执行。

### 原因 6：使用了 GUI 客户端

部分 GUI 客户端（SourceTree、部分 IDE）不触发 `commit-msg` hook，或使用内置的提交实现。

**修复**：在客户端设置中确认启用了 Git hooks，或改用命令行提交；
同时在 CI 中补一道校验（见 [CI 集成](ci-integration.md)）。

---

## 合规提交被误拦截

### 症状

明显符合规范的消息被拒绝。

### 排查

```bash
sh bin/commitlint.sh --no-color -m '你的提交信息'
```

输出会指出具体规则 ID 与行号。

### 常见情况

**标题过长**

```
WARN  header-max-length  标题长 85 个字符，超过上限 72
```

按**字符**统计（中文 1 字 = 1 字符）。放宽：

```bash
git config commitlint.header-max-length 100
```

**未知 type**

```
WARN  type-enum  类型（type）"chore" 不在允许列表中
```

`type-enum` 默认只警告。若被拦截，说明设置了 `rules.type-enum = error`
或 `strict = true`。加入白名单：

```bash
git config commitlint.types 'feat,fix,docs,chore,custom'
```

**正文被当成 footer**

若正文段落中有一行形如 `Token: value`（token 不含空格），会被识别为 footer。
把该行改写得不以「单词 + 冒号 + 空格」开头，或在正文中避免这种写法。

**描述以句号结尾**

```
WARN  subject-full-stop  描述（description）不应以句号结尾
```

默认只警告。关闭：

```bash
git config commitlint.rules.subject-full-stop off
```

---

## 不合规提交没被拦截

### 原因 1：使用了 `--no-verify`

```bash
git commit --no-verify -m 'anything'   # 绕过所有 hook
```

### 原因 2：消息匹配忽略规则

内置规则会跳过 `Merge branch …`、`Revert "…"`、`fixup! …` 等。
检查是否被自定义规则跳过：

```bash
git config --get-all commitlint.skip-patterns
cat .commitlintrc | grep skip-patterns
```

### 原因 3：只有警告级问题

`type-enum`、`header-max-length`、`subject-full-stop` 等默认是 `warning`，不拦截。
需要拦截：

```bash
git config commitlint.strict true
# 或单独升级
git config commitlint.rules.type-enum error
```

### 原因 4：引擎缺失（降级放行）

若找不到引擎，hook 默认**放行并警告**（避免因安装问题阻塞开发）。

```bash
# 确认
ls .git/hooks/commitlint.sh

# 修复
sh bin/install.sh

# 若希望引擎缺失时拦截
git config commitlint.required true
```

---

## 提示「找不到校验引擎」

引擎文件不在 hook 能找到的位置。

**排查**：

```bash
ls .git/hooks/commitlint.sh
echo "$COMMITLINT_BIN"
```

**修复**：

```bash
# 重新安装
sh bin/install.sh

# 或显式指定引擎路径
export COMMITLINT_BIN=/path/to/commitlint.sh
git config commitlint.required true    # 缺失时拦截而非放行
```

---

## 提示「配置提示」

```
配置提示：.commitlintrc:5: unknown key 'typos'
配置提示：invalid severity 'fatal' for rule 'type-enum'
配置提示：unknown rule id 'no-such-rule'
配置提示：invalid header-max-length 'abc', using 72
```

这些是**警告**，不阻止校验。逐条修正配置即可：

- 未知键：检查拼写，参考 [配置文档](configuration.md)
- 非法级别：只能用 `error` / `warning` / `off`（及其别名）
- 未知规则 ID：用 `sh bin/commitlint.sh --list-rules` 查看全部合法 ID
- 非法长度：必须是正整数

---

## 中文相关问题

### 标题长度按字节计算了

不应该。本引擎按**字符**统计。若发现异常，确认没有被环境变量影响：

```bash
LC_ALL=C sh bin/commitlint.sh -m 'feat: 中文标题'
```

### 中文乱码

```bash
# 检查终端编码
echo $LANG                    # 应为 *.UTF-8
git config --get core.quotepath
```

Windows 上建议在 Git Bash 中操作，并确认终端为 UTF-8。

### 中文冒号被拒绝

```
ERROR  header-format  缺少类型前缀
```

全角冒号 `：` 不是规范要求的分隔符，必须用半角 `: `（冒号 + 空格）。

---

## 性能问题

### hook 执行慢

正常应在 1 秒内（Windows Git Bash 约 0.9 秒）。若明显更慢：

```bash
# 测量
time sh bin/commitlint.sh -q -m 'feat: x'

# 检查是否配置了大量 skip-patterns
git config --get-all commitlint.skip-patterns | wc -l
```

正则类的 `skip-patterns` 每条都要调用一次 `grep`（fork）。
纯字面前缀（如 `^WIP`）走零 fork 快速路径。

---

## Windows 专项

### `install.sh: command not found`

用 Git Bash 打开终端，或显式用 `sh`：

```bash
sh bin/install.sh
```

### 路径含空格

安装器会正确处理带空格的路径。若手工指定 `--hooks-dir`，注意加引号：

```bash
sh bin/install.sh --hooks-dir "C:/Program Files/myrepo/.git/hooks"
```

### `autocrlf` 导致脚本失效

```bash
git config --get core.autocrlf    # 若为 true，checkout 时会转 CRLF
```

安装器写入时**强制 LF**，不受影响。但手工复制文件可能出问题 ——
重新运行安装器即可。

---

## 获取帮助

向项目报告问题时请附上：

```bash
# 1. 环境信息
uname -a
git --version
ls -l /bin/sh

# 2. 诊断输出
sh bin/install.sh --doctor

# 3. 复现
sh bin/commitlint.sh --no-color -m '你的提交信息'
```
