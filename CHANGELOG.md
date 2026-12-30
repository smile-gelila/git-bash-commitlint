# 更新日志

本项目遵循 [Semantic Versioning](https://semver.org/)，变更记录遵循
[Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/)。

## [1.0.0] - 2026-12-30

首个正式版本。

### 新增

**校验引擎**（`bin/commitlint.sh`）

- 完整实现 Conventional Commits v1.0.0 全部 16 条规范规则
- 19 条可独立配置级别的规则（13 条默认拦截、6 条默认警告）
- 精确复刻 Git 的消息清理语义：注释行剥离（支持 `core.commentChar` /
  `core.commentString`）、scissors 截断 verbose diff、行尾空白规整、
  UTF-8 BOM 与 CRLF 处理
- 标题长度按**字符**统计（中文计 1 字符），而非字节
- 保留原文行号，报错可精确定位
- 默认跳过合并、回滚、`fixup!` / `squash!` / `amend!` 等辅助提交
- 三级配置：命令行 > `git config commitlint.*` > `.commitlintrc`
- 中英双语提示，`--lang` / `lang` 可切换
- `text` / `json` 两种输出格式
- `--check-range` 批量校验历史提交（CI 用）
- `--strict` 将警告升级为错误

**安装器**（`bin/install.sh`）

- 一条命令安装到任意 Git 仓库
- 自动定位 hooks 目录，尊重 `core.hooksPath`
- 备份并链式调用已存在的 `commit-msg` hook
- 两种布局：`hooks`（自包含）与 `repo`（纳入版本控制，团队共享）
- 强制 LF 行尾，避免 Windows `autocrlf` 破坏脚本
- 幂等安装、完整卸载（恢复原有 hook）
- `--doctor` 诊断安装状态与生效性
- `--init-config` 生成带注释的配置模板
- `--dry-run` 预览操作

**跨平台**

- 纯 POSIX sh，无第三方依赖，兼容 `sh` / `dash` / `bash` / `busybox ash`
- 不依赖可执行位（Windows 上 `chmod` 无效），统一用 `sh <engine>` 调用
- 强制 C locale 处理多字节，避免 locale 差异导致结果不一致

**测试**

- `tests/run-tests.sh`：覆盖规范原文全部示例、每条规则、消息规整边界、
  Unicode、配置、安全性，共 140+ 用例
- `tests/e2e.sh`：真实 Git 仓库中的安装、拦截、链式 hook、布局、卸载、
  幂等性、子目录提交等端到端场景
- CI 矩阵：ubuntu / macOS / windows × sh / dash / bash / busybox

**文档**

- 中英双语 README
- 安装、配置、规则、CI 集成、排错、设计说明等专题文档

### 性能

- 单次校验从约 4.0 秒优化至约 0.9 秒（Windows Git Bash，实测）
- 全部 git 配置合并为单次 `git config --get-regexp` 调用
- 纯 ASCII 标题长度统计、字面前缀忽略规则均零 fork
- 彩色转义序列惰性初始化

[1.0.0]: https://github.com/your-org/git-bash-commitlint/releases/tag/v1.0.0
