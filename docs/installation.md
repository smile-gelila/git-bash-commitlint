# 安装指南

## 前置要求

| 项目 | 要求 |
|---|---|
| Git | 1.8+（任意较新版本均可） |
| Shell | POSIX `sh`；Windows 上使用 Git 自带的 **Git Bash** |
| 其它 | **无** —— 不需要 Node.js / Python / npm / 任何包管理器 |

> **Windows 用户注意**：安装命令必须在 **Git Bash**（或 WSL）中执行。
> PowerShell 和 CMD 不支持 POSIX shell 脚本。

## 三种安装方式

### 方式一：安装到当前仓库（最常用）

在目标工程目录下执行：

```bash
sh /path/to/git-bash-commitlint/bin/install.sh
```

安装器会自动完成：

1. 定位 Git hooks 目录（尊重 `core.hooksPath`）
2. 备份已存在的 `commit-msg` hook（若有）
3. 写入校验引擎与 hook（强制 LF 行尾）
4. 自检：管理标记、行尾、引擎可执行性、目录一致性

### 方式二：安装到指定仓库

```bash
sh /path/to/git-bash-commitlint/bin/install.sh --repo /path/to/your/project
```

适合从工具仓库一次性给多个工程接入：

```bash
for repo in ~/projects/*/; do
  [ -d "$repo/.git" ] && sh bin/install.sh --repo "$repo"
done
```

### 方式三：团队共享（hook 纳入版本控制）

```bash
sh /path/to/git-bash-commitlint/bin/install.sh --layout repo
git add .githooks/
git commit -m 'chore: add commit message lint hook'
```

这会装入 `.githooks/` 并设置 `core.hooksPath = .githooks`。

> **重要**：`core.hooksPath` 是**本地配置**，不会随 `git clone` 分发。
> 每位成员克隆后仍需执行一次安装器。建议在 `CONTRIBUTING.md` 中写明：
>
> ```bash
> # 克隆后执行一次
> sh /path/to/git-bash-commitlint/bin/install.sh --layout repo
> ```

## 两种布局对比

| | `--layout hooks`（默认） | `--layout repo` |
|---|---|---|
| 安装位置 | `.git/hooks/` | `.githooks/` |
| 纳入版本控制 | 否 | 是 |
| 团队共享 | 每人都要装 | hook 随仓库分发，只需装一次 |
| 升级方式 | 每人重跑安装器 | 更新 `.githooks/` 后推送 |
| 适用场景 | 个人使用、临时接入 | 团队规范、长期维护 |

## 常用选项

```bash
# 预览将要执行的操作，不写任何文件
sh bin/install.sh --dry-run

# 覆盖已存在的备份（默认保留最早的备份）
sh bin/install.sh --force

# 显式指定安装目录
sh bin/install.sh --hooks-dir /custom/path

# 生成带注释的 .commitlintrc 模板
sh bin/install.sh --init-config

# 诊断安装状态
sh bin/install.sh --doctor

# 卸载（并恢复原有 hook）
sh bin/install.sh --uninstall

# 关闭彩色输出（适合 CI 日志）
sh bin/install.sh --no-color
```

## 验证安装

```bash
# 诊断（应报告"安装正常"）
sh bin/install.sh --doctor

# 实际测试
git commit -m 'bad message'        # 应被拦截并给出提示
git commit -m 'feat: good message' # 应通过
```

## 卸载

```bash
sh bin/install.sh --uninstall
```

卸载会：

- 移除 hook 与引擎
- **恢复**安装前已存在的 `commit-msg` hook
- 清理备份文件
- 撤销由 `--layout repo` 设置的 `core.hooksPath`

对**非本工具安装**的 hook，卸载器不会改动它。

## 升级

直接重跑安装器即可（幂等，重复执行安全）：

```bash
sh /path/to/git-bash-commitlint/bin/install.sh
```

安装器会覆盖已安装的 hook 与引擎，但**保留**最早的原 hook 备份。
若想同时更新备份，用 `--force`。

## 与其它 Git hooks 工具共存

### 已有 `commit-msg` hook

安装器会把它备份为 `commit-msg.commitlint-backup`，并在**本工具校验通过后**链式调用。
因此：

- 本工具校验失败 → 拦截，不再调用原 hook
- 本工具校验通过 → 调用原 hook，其返回值作为最终结果

### 使用 husky / pre-commit 等框架

若项目已用 husky，请把本工具的 hook 集成进 husky 的配置，而不是直接安装：

```bash
# .husky/commit-msg
sh /path/to/git-bash-commitlint/bin/commitlint.sh --hook "$1"
```

或者在 husky 配置中直接调用引擎。

### `core.hooksPath` 已指向别处

安装器默认装入 `core.hooksPath` 指向的目录，因此会自动生效。
若想装到别处，用 `--hooks-dir`，但**必须**确保该目录就是 Git 实际查找的目录，
否则 hook 不会运行。`--doctor` 会检查这一点。

## CI 中安装

CI 通常不需要安装 hook —— 直接调用引擎校验提交信息即可：

```bash
sh bin/commitlint.sh --check-range origin/main..HEAD
```

若确实需要在 CI 中安装 hook（例如验证 hook 本身）：

```bash
sh bin/install.sh --no-color
git commit -m 'test: verify hook works'
```

详见 [CI 集成](ci-integration.md)。

## 目录结构

安装后目标仓库中会出现：

```
<目标仓库>/
├── .git/hooks/                        # --layout hooks（默认）
│   ├── commit-msg                     # 本工具的 hook
│   ├── commitlint.sh                  # 校验引擎
│   └── commit-msg.commitlint-backup   # 原有 hook 的备份（若有）
│
└── .githooks/                         # --layout repo
    ├── commit-msg
    └── commitlint.sh
```

## 常见问题

**Q：安装后提交没有任何反应？**

先跑 `sh bin/install.sh --doctor`。最常见的原因是：

1. 安装目录与 Git 实际查找 hook 的目录不一致（`core.hooksPath`）
2. 脚本被转成 CRLF 行尾（Windows 上 `autocrlf` 导致）
3. 在 PowerShell / CMD 中执行了安装命令

**Q：能在 Windows 的 PowerShell 里用吗？**

不能直接执行安装脚本，但 hook 本身在 Git 提交时会由 Git Bash 执行，因此**日常使用不受影响**。
只有安装/卸载/诊断这几个命令需要在 Git Bash 中执行。

**Q：多个仓库要装多次吗？**

是的，hook 是仓库级配置。若想全局启用，可以用 `git config --global core.hooksPath`，
但这会影响所有仓库，通常不推荐。更好的做法是把本工具放到固定位置，
然后用脚本批量安装（见方式二）。

**Q：`.githooks/` 应该提交吗？**

`--layout repo` 的目的就是纳入版本控制，建议提交。
但请注意 `.githooks/commitlint.sh` 是引擎副本，升级工具后需要重新安装并提交。
