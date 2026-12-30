# 配置示例

三份可直接复制的 `.commitlintrc` 模板，按严格程度区分。

| 文件 | 严格度 | 适用场景 |
|---|---|---|
| `commitlintrc.strict` | 高 | 正式发布分支、对外开源项目 |
| `commitlintrc.team` | 中 | 多数多人协作项目（推荐） |
| `commitlintrc.lenient` | 低 | 快速迭代的内部项目、迁移期团队 |

## 使用

```bash
# 复制到目标仓库根目录（去掉前缀改名）
cp examples/commitlintrc.team /path/to/your/project/.commitlintrc

# 或生成带完整注释的模板再按需修改
sh bin/install.sh --init-config
```

## 严格度对照

| 项目 | lenient | team | strict |
|---|---|---|---|
| 未知 type | 不校验 | 警告 | **拦截** |
| 标题超长 | 关闭 | 警告 | **拦截** |
| 描述以句号结尾 | 关闭 | 警告 | **拦截** |
| type 大小写 | 关闭 | 警告 | **拦截** |
| 结构性错误 | 拦截 | 拦截 | 拦截 |
| 合并/回滚跳过 | 跳过 | 跳过 | **不跳过** |
| WIP 提交 | 跳过 | 跳过 | 不跳过 |

## 选型建议

- **新项目从 `team` 开始** —— 结构错误立刻拦截，风格问题先提示，等团队适应后再逐步收紧
- **对外项目用 `strict`** —— 提交历史是项目的公共文档，一致性很重要
- **迁移期用 `lenient`** —— 避免大量历史提交不合规时阻塞开发，配合 CI 逐步收紧

## 从宽松迁移到严格

不要一次收紧所有规则，建议分批：

```bash
# 第一批：先让团队适应警告
git config commitlint.rules.type-enum warning

# 一周后：升级为拦截
git config commitlint.rules.type-enum error
```

或在 `.commitlintrc` 中逐条调整 `rules.<id>` 的级别。

## 相关文档

- [配置参考](../docs/configuration.md) —— 全部配置项说明
- [规则清单](../docs/rules.md) —— 每条规则的规范依据与示例
