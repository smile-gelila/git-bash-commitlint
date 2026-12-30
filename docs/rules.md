# 规则清单

本引擎实现 [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/#specification)
的全部 16 条规范规则，并补充若干社区惯例规则（长度、标点等）。

查看当前生效的级别：

```bash
sh bin/commitlint.sh --list-rules
```

## 级别说明

| 级别 | 行为 |
|---|---|
| `error` | **拦截提交**（hook 返回非 0） |
| `warning` | 只输出提示，**不拦截** |
| `off` | 完全关闭 |

可通过 `rules.<id>` 单独调整，或用 `strict = true` 把所有 `warning` 升级为 `error`。

---

## 格式总览

```
<type>[(<scope>)][!]: <description>

[可选正文]

[可选 footer]
```

- `type` 与 `scope` 之间、`scope` 与 `!` 之间、`!` 与 `:` 之间**都不能有空格**
- `:` 之后必须**恰好一个空格**，然后紧跟描述
- 正文必须在描述后**空一行**
- footer 必须在正文后**空一行**，且只能出现在最后一段

---

## 错误级规则（默认拦截）

### `empty-message`

去除注释行、空行与 verbose diff 之后没有任何内容。

> 规范未直接规定，属于必要的健壮性检查。

| 消息 | 结果 |
|---|---|
| （空文件） | ✗ |
| `   `（只有空格） | ✗ |
| `# 只有注释` | ✗ |
| 只有 diff（scissors 之前无内容） | ✗ |

### `header-format`

标题缺少合法的 `<type>[(<scope>)][!]: ` 前缀结构。**规范规则 01、05**。

| 消息 | 原因 |
|---|---|
| `added a new feature` | 缺少类型前缀 |
| `feat add thing` | 没有冒号 |
| `feat:add thing` | 冒号后缺空格 |
| `feat : add thing` | 冒号前有空格 |
| `feat：中文冒号` | 用了全角冒号 |
| `feat` | 只有 type，无冒号无描述 |

### `type-empty`

缺少 type。**规范规则 01**。

| 消息 | 结果 |
|---|---|
| `: no type` | ✗ |
| `(scope): desc` | ✗ |

### `type-charset`

type 含非法字符，或以标点开头/结尾。**规范规则 01**（type 必须是名词）。

非法字符：空白、括号 `()`、冒号 `:`、感叹号 `!`。
不允许以 `-`、`.`、`_`、`/` 开头或结尾。

| 消息 | 原因 |
|---|---|
| `fe at: x` | 含空格 |
| `-feat: x` | 以 `-` 开头 |
| `feat.: x` | 以 `.` 结尾 |
| `feat!: x` | —— 合法（`!` 是破坏性变更标记，会被单独解析） |

合法示例：`feat`、`fix`、`hot-fix`、`my_type`、`feat.core`、`feat2`。

### `scope-unbalanced`

scope 括号不匹配。**规范规则 04**。

| 消息 | 原因 |
|---|---|
| `feat(parser: x` | 只有开括号 |
| `feat parser): x` | 只有闭括号 |
| `feat(a(b)): x` | 括号嵌套 |
| `feat(a)(b): x` | 两组括号 |
| `feat(api)x: x` | 闭括号后还有内容 |

### `scope-empty`

scope 是空括号。**规范规则 04**（scope 必须是描述代码某部分的名词）。

| 消息 | 结果 |
|---|---|
| `feat(): x` | ✗ |

### `scope-charset`

scope 含非法字符：空白、括号、冒号、感叹号。**规范规则 04**。

| 消息 | 结果 |
|---|---|
| `feat(my scope): x` | ✗ |
| `feat(a:b): x` | ✗ |

合法示例：`(parser)`、`(api/v2)`、`(user-auth)`、`(core.io)`、`(my_module)`。

### `description-empty`

冒号后没有描述。**规范规则 05**（描述必须紧跟冒号和空格）。

| 消息 | 结果 |
|---|---|
| `feat:` | ✗ |
| `feat: ` | ✗ |

### `body-missing-blank-line`

正文没有在描述后空一行。**规范规则 06**。

```
✗ feat: add thing
  body starts immediately

✓ feat: add thing

  body starts after blank line
```

### `footer-token-format`

footer 的 token 含非法字符。**规范规则 08、09**。

> 规则 09：footer 的 token 必须用 `-` 代替空白字符。

| footer 行 | 结果 |
|---|---|
| `Signed-off-by: A` | ✓ |
| `Reviewed_by: Z` | ✗ token 含下划线 |
| `Issue-123: fixed` | ✓ |
| `Refs #123` | ✓ |
| `Refs: #123` | ✓ |

> **注意**：token 含**空白**的行（如 `Reviewed by: Z`）被视为**正文**而非 footer，
> 因此不会报错 —— 这符合规则 09 的要求（token 不应含空白，正确的做法是写
> `Reviewed-by`），同时避免误拦含冒号的正文段落。
> 需要严格拦截时，请把这类写法纳入团队 Code Review。

### `breaking-change-case`

破坏性变更未写成全大写。**规范规则 12、15**（`BREAKING CHANGE` 是唯一必须区分大小写的部分）。

| footer 行 | 结果 |
|---|---|
| `BREAKING CHANGE: x` | ✓ |
| `BREAKING-CHANGE: x` | ✓（规则 16：同义词） |
| `breaking change: x` | ✗ |
| `Breaking Change: x` | ✗ |

### `breaking-change-format`

`BREAKING CHANGE` 之后不是「冒号 + 空格」。**规范规则 12**。

```
✗ BREAKING CHANGE api v1 removed
✓ BREAKING CHANGE: api v1 removed
```

### `breaking-change-empty`

`BREAKING CHANGE` 之后缺少描述。**规范规则 12**。

| footer 行 | 结果 |
|---|---|
| `BREAKING CHANGE` | ✗ |
| `BREAKING CHANGE:` | ✗ |
| `BREAKING CHANGE: ` | ✗ |

---

## 警告级规则（默认只提示）

### `type-enum`

type 不在允许列表中。**规范规则 14**。

> 规范明确允许 `feat` / `fix` 之外的 type，因此默认**只警告不拦截**。
> 需要强制白名单时设置 `rules.type-enum = error`。

默认允许列表：

```
feat, fix, docs, style, refactor, perf, test, build, ci, chore, revert
```

比较**不区分大小写**（规则 15）。

### `type-case`

type 含大写字母。**规范规则 15** 要求实现者不区分大小写，因此只提示一致性。

| 消息 | 结果 |
|---|---|
| `FEAT: x` | ⚠ 警告，但通过 |
| `feat: x` | ✓ |

### `header-max-length`

标题超过上限（默认 72）。**按字符计，非字节数** —— 中文 1 个字算 1 个字符。

```bash
git config commitlint.header-max-length 100
```

### `subject-full-stop`

描述以句号结尾（含中文句号 `。`）。社区惯例，非规范要求。

| 消息 | 结果 |
|---|---|
| `feat: add thing.` | ⚠ |
| `feat: 添加功能。` | ⚠ |
| `feat: add thing` | ✓ |

### `description-leading-space`

描述前有多余空格。**规范规则 05**（描述必须紧跟冒号和**一个**空格）。

| 消息 | 结果 |
|---|---|
| `feat:  two spaces` | ⚠ |
| `feat: one space` | ✓ |

### `footer-empty-value`

footer 有 token 但没有取值。**规范规则 08**。

| footer 行 | 结果 |
|---|---|
| `Refs:` | ⚠ |
| `Refs: #123` | ✓ |

---

## 自动跳过的提交

以下提交**不校验**（与 commitlint 的 `defaultIgnores` 对齐）：

| 模式 | 示例 |
|---|---|
| `^Merge branch` | `Merge branch main into feature` |
| `^Merge pull request` | `Merge pull request #42 from user/branch` |
| `^Merge remote-tracking branch` | `Merge remote-tracking branch origin/main` |
| `^Merge tag` | `Merge tag v1.0.0` |
| `^Revert` / `^Revert:` | `Revert "feat: add thing"` |
| `^fixup!` | `fixup! feat: add thing` |
| `^squash!` | `squash! feat: add thing` |
| `^amend!` | `amend! feat: add thing` |
| `^Apply patch` | `Apply patch from mailing list` |

关闭自动跳过：

```ini
ignore-defaults = true
```

追加自定义忽略规则：

```ini
skip-patterns = ^WIP
skip-patterns = ^hotfix/
```

---

## 规范规则与本引擎的对应关系

| 规范规则 | 本引擎规则 |
|---|---|
| 01 前缀结构 | `header-format`、`type-empty`、`type-charset` |
| 02 `feat` 用途 | `type-enum`（默认列表含 `feat`） |
| 03 `fix` 用途 | `type-enum`（默认列表含 `fix`） |
| 04 scope | `scope-unbalanced`、`scope-empty`、`scope-charset` |
| 05 描述 | `description-empty`、`description-leading-space` |
| 06 正文空行 | `body-missing-blank-line` |
| 07 正文自由格式 | ——（不限制） |
| 08 footer 结构 | `footer-token-format`、`footer-empty-value` |
| 09 token 用 `-` | `footer-token-format` |
| 10 footer 取值可含换行 | ——（支持多行取值） |
| 11 破坏性变更标识 | `breaking-change-*` |
| 12 `BREAKING CHANGE` 格式 | `breaking-change-case` / `-format` / `-empty` |
| 13 `!` 标记 | `header-format`（解析 `!`） |
| 14 允许其它 type | `type-enum`（默认仅警告） |
| 15 大小写不敏感 | `type-enum`（忽略大小写比较）、`type-case`（仅提示） |
| 16 `BREAKING-CHANGE` 同义 | `breaking-change-*`（两者都接受） |

---

## 消息规整（不产生规则）

在校验前，引擎会复刻 Git 的 cleanup 语义：

1. **截断 scissors**：在 `------------------------ >8 ------------------------` 处截断，丢弃 verbose diff
2. **剥离注释**：丢弃以 `core.commentChar` / `core.commentString` 开头的行（默认 `#`）
3. **规整空白**：去掉行尾空白、合并连续空行、去掉首尾空行
4. **处理编码**：剥离 UTF-8 BOM、转换 CRLF

同时**保留原文行号**，因此报错指向的是用户在编辑器里看到的位置。

这也是 `git commit -F file`（默认 `cleanup=whitespace`，注释会真的进入历史）
仍能正确校验的原因。

---

## 调整规则级别

```ini
# .commitlintrc
rules.type-enum = error            # 未知 type 直接拦截
rules.header-max-length = error    # 超长标题直接拦截
rules.subject-full-stop = off      # 关闭句号检查
rules.type-case = off              # 关闭大小写提示
```

```bash
# git config
git config commitlint.rules.type-enum error
git config commitlint.rules.subject-full-stop off
```

```bash
# 全部警告升级为错误
git config commitlint.strict true
```
