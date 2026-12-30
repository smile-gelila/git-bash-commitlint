# 配置参考

## 优先级

从高到低：

```
命令行参数  >  git config commitlint.*  >  <仓库根>/.commitlintrc  >  内置默认值
```

高优先级的配置**覆盖**低优先级的同名配置；例外是 `skip-patterns`，
它在各级之间**累加**（默认忽略规则 + 配置文件 + git config）。

## 配置项一览

| 配置项 | `.commitlintrc` | `git config` | 命令行 | 默认值 |
|---|---|---|---|---|
| 提示语言 | `lang` | `commitlint.lang` | `--lang` | `zh` |
| 允许的 type | `types` | `commitlint.types` | — | 见下 |
| 标题最大长度 | `header-max-length` | `commitlint.header-max-length` | — | `72` |
| 追加忽略规则 | `skip-patterns` | `commitlint.skip-patterns` | — | 见下 |
| 忽略内置规则 | `ignore-defaults` | `commitlint.ignore-defaults` | — | `false` |
| 警告视为错误 | `strict` | `commitlint.strict` | `--strict` | `false` |
| 彩色输出 | `color` | `commitlint.color` | `--color` / `--no-color` | `auto` |
| 规则级别 | `rules.<id>` | `commitlint.rules.<id>` | — | 见规则表 |
| 配置文件路径 | — | — | `--config` | `<仓库根>/.commitlintrc` |
| 输出格式 | — | — | `--format` | `text` |

**仅 hook 使用**（引擎不读取）：

| 配置项 | 位置 | 作用 |
|---|---|---|
| `commitlint.required` | `git config` / 环境变量 `COMMITLINT_REQUIRED` | 引擎缺失时是否拦截提交 |
| `COMMITLINT_BIN` | 环境变量 | 显式指定引擎路径 |

## 方式一：`.commitlintrc`

仓库根目录下的纯文本文件，格式为 `key = value`，`#` 开头为注释。

```ini
# 提示语言
lang = zh

# 允许的 type（逗号分隔）；设为 * 表示不校验 type
types = feat,fix,docs,style,refactor,perf,test,build,ci,chore,revert

# 标题最大字符数（按字符计）
header-max-length = 72

# 追加忽略规则（ERE 正则，匹配标题即跳过），可写多行
skip-patterns = ^WIP
skip-patterns = ^hotfix/

# 是否忽略内置的合并/回滚/fixup 忽略规则
ignore-defaults = false

# 是否把警告当作错误（拦截提交）
strict = false

# 彩色输出：auto | always | never
color = auto

# 规则级别：error | warning | off
rules.type-enum = error
rules.header-max-length = error
rules.subject-full-stop = off
```

生成带注释的模板：

```bash
sh bin/install.sh --init-config
```

**注意事项**

- 值不需要引号；首尾空格会被自动去除
- 键名大小写不敏感；`header-max-length` 与 `headerMaxLength` 等价
- 未知键会给出**配置提示**（stderr），但不阻止校验
- 格式错误的行会被忽略并提示
- 支持 UTF-8 BOM 与 CRLF

## 方式二：`git config`

适合个人偏好，或不想在仓库里加文件。

```bash
# 仓库级
git config commitlint.lang en
git config commitlint.types 'feat,fix,docs,chore'
git config commitlint.header-max-length 100
git config commitlint.strict true
git config commitlint.rules.type-enum error

# 多值：追加忽略规则（可多次 --add）
git config --add commitlint.skip-patterns '^WIP'
git config --add commitlint.skip-patterns '^hotfix/'

# 全局（所有仓库的默认值）
git config --global commitlint.lang zh
```

查看当前配置：

```bash
git config --get-regexp '^commitlint\.'
```

删除：

```bash
git config --unset commitlint.rules.type-enum
git config --unset-all commitlint.skip-patterns
```

> `git config` 的键名不区分大小写，也不区分 `-` 与 `_`，
> 因此 `commitlint.header-max-length`、`commitlint.headerMaxLength`、
> `commitlint.header_max_length` 都指向同一个键。

## 方式三：环境变量

| 变量 | 作用 | 示例 |
|---|---|---|
| `COMMITLINT_BIN` | hook 优先使用的引擎路径 | `export COMMITLINT_BIN=/opt/cl/commitlint.sh` |
| `COMMITLINT_REQUIRED` | 引擎缺失时是否拦截 | `export COMMITLINT_REQUIRED=true` |
| `NO_COLOR` | 设置后禁用彩色输出 | `export NO_COLOR=1` |

## 配置项详解

### `lang`

提示语言。

| 值 | 效果 |
|---|---|
| `zh`（默认） | 中文提示 |
| `en` | 英文提示 |
| `auto` | 依 `LC_ALL` / `LC_MESSAGES` / `LANG` 判断 |

```ini
lang = en
```

### `types`

允许的 type 列表，逗号分隔。**规范规则 14 明确允许自定义 type**，
因此默认只对不在列表中的 type 给出**警告**，不拦截。

```ini
# 严格白名单
types = feat,fix,docs

# 不校验 type
types = *
```

想让未知 type 直接拦截，单独升级规则级别：

```ini
rules.type-enum = error
```

类型比较**不区分大小写**（规范规则 15），`FEAT` 与 `feat` 视为相同。

### `header-max-length`

标题最大**字符数**（非字节数）。中文 1 个字算 1 个字符。

```ini
header-max-length = 72
```

默认 `72`（Git 社区惯例）。设为更大的值可放宽。

### `skip-patterns`

追加的忽略规则，**ERE 正则**，匹配**标题**即跳过整个提交的校验。
可写多行（累加）。

```ini
skip-patterns = ^WIP
skip-patterns = ^hotfix/
skip-patterns = ^chore\(release\):
```

**内置的默认忽略规则**（与 commitlint 的 `defaultIgnores` 对齐）：

```
^Merge branch
^Merge pull request
^Merge remote-tracking branch
^Merge tag
^Revert
^Revert:
^fixup!
^squash!
^amend!
^Apply patch
```

正则语法错误会给出配置提示，且该条规则被忽略（不会阻止其它规则）。

### `ignore-defaults`

设为 `true` 时**不加载**内置默认忽略规则，合并/回滚等提交也会被校验。

```ini
ignore-defaults = true
```

### `strict`

设为 `true` 时，所有 `warning` 级规则升级为 `error`，会拦截提交。

```ini
strict = true
```

### `color`

| 值 | 效果 |
|---|---|
| `auto`（默认） | stderr 是终端时启用 |
| `always` | 强制启用 |
| `never` | 禁用 |

`NO_COLOR` 环境变量存在时会强制禁用。

### `rules.<id>`

单独设置某条规则的级别：`error`（拦截）/ `warning`（提示）/ `off`（关闭）。

```ini
rules.type-enum = error
rules.header-max-length = error
rules.subject-full-stop = off
rules.type-case = off
```

全部规则 ID 见 [规则清单](rules.md) 或：

```bash
sh bin/commitlint.sh --list-rules
```

**级别别名**：

| 效果 | 可用写法 |
|---|---|
| 关闭 | `off`、`0`、`false`、`no`、`disable`、`disabled` |
| 警告 | `warn`、`warning`、`1` |
| 错误 | `error`、`err`、`2`、`true`、`always` |

非法值会给出配置提示，并回退到该规则的默认级别。

## 常见配置场景

### 严格模式：所有警告都拦截

```ini
strict = true
```

### 强制 type 白名单

```ini
types = feat,fix,docs,style,refactor,perf,test,build,ci,chore,revert
rules.type-enum = error
```

### 放宽标题长度

```ini
header-max-length = 100
```

### 允许 WIP 提交

```ini
skip-patterns = ^WIP
```

### 关闭所有风格类提示

```ini
rules.subject-full-stop = off
rules.type-case = off
rules.description-leading-space = off
rules.footer-empty-value = off
```

### 英文提示 + 强制彩色（CI 日志）

```bash
git config commitlint.lang en
git config commitlint.color always
```

## 配置提示

配置有问题时，引擎会在 stderr 输出**配置提示**（不阻止校验）：

```
配置提示：.commitlintrc:5: unknown key 'typos'
配置提示：invalid severity 'fatal' for rule 'type-enum'
配置提示：unknown rule id 'no-such-rule'
配置提示：invalid header-max-length 'abc', using 72
```

JSON 输出模式下不显示配置提示（避免污染输出）。

## 在 CI 中使用配置

CI 通常直接调用引擎，会自动读取仓库里的 `.commitlintrc` 与 `git config`：

```bash
sh bin/commitlint.sh --check-range origin/main..HEAD
```

若 CI 环境需要临时覆盖：

```bash
sh bin/commitlint.sh --strict --lang en --check-range origin/main..HEAD
```
