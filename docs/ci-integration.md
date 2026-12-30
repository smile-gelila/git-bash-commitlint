# CI 集成

## 为什么 CI 还需要校验

`commit-msg` hook 可以被 `--no-verify` 绕过，也可能因为以下原因未生效：

- 开发者克隆后忘记执行安装器
- `core.hooksPath` 配置差异
- 脚本被转成 CRLF 行尾
- 使用 GUI 客户端（部分客户端不触发 hook）

因此建议在 CI 中补一道校验，**不依赖 hook**。

## 核心命令

```bash
sh bin/commitlint.sh --check-range <revision-range>
```

- 校验范围内**每个提交**的完整消息
- 自动跳过合并/回滚/`fixup!` 等辅助提交
- 全部合规返回 `0`；存在不合规返回 `1`

---

## GitHub Actions

### 校验本次推送的提交

```yaml
name: Commit Lint

on:
  push:
    branches: [main, master]
  pull_request:

jobs:
  commitlint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0        # 必须：需要完整历史以计算范围

      - name: 校验提交信息
        run: |
          if [ "${{ github.event_name }}" = "pull_request" ]; then
            RANGE="${{ github.event.pull_request.base.sha }}..${{ github.event.pull_request.head.sha }}"
          elif [ "${{ github.event.before }}" = "0000000000000000000000000000000000000000" ]; then
            RANGE="${{ github.event.after }}"          # 新分支的首个推送
          else
            RANGE="${{ github.event.before }}..${{ github.event.after }}"
          fi
          echo "校验范围: $RANGE"
          sh bin/commitlint.sh --check-range "$RANGE"
```

### 校验 PR 的所有提交

```yaml
- name: 校验 PR 提交
  run: |
    sh bin/commitlint.sh --check-range \
      "${{ github.event.pull_request.base.sha }}..${{ github.event.pull_request.head.sha }}"
```

### 严格模式（警告也失败）

```yaml
- name: 严格校验
  run: sh bin/commitlint.sh --strict --check-range "$RANGE"
```

### 英文日志

```yaml
- name: 校验提交信息
  run: sh bin/commitlint.sh --lang en --no-color --check-range "$RANGE"
```

---

## GitLab CI

```yaml
commitlint:
  image: alpine:latest
  stage: lint
  before_script:
    - apk add --no-cache git bash
  script:
    - git fetch --depth=0 origin "$CI_MERGE_REQUEST_TARGET_BRANCH_NAME" || true
    - |
      if [ -n "$CI_MERGE_REQUEST_DIFF_BASE_SHA" ]; then
        RANGE="$CI_MERGE_REQUEST_DIFF_BASE_SHA..HEAD"
      else
        RANGE="HEAD~10..HEAD"
      fi
      sh bin/commitlint.sh --no-color --check-range "$RANGE"
  only:
    - merge_requests
    - pushes
```

> Alpine 的 `/bin/sh` 是 busybox ash，本工具已验证兼容。

---

## Jenkins

```groovy
stage('Commit Lint') {
  steps {
    sh '''
      RANGE="${env.CHANGE_TARGET ? env.CHANGE_TARGET + "..HEAD" : "HEAD~10..HEAD"}"
      sh bin/commitlint.sh --no-color --check-range "$RANGE"
    '''
  }
}
```

---

## Azure Pipelines

```yaml
steps:
  - checkout: self
    fetchDepth: 0

  - script: |
      if [ -n "$(Build.SourceBranch)" ]; then
        RANGE="origin/main..HEAD"
      else
        RANGE="HEAD~10..HEAD"
      fi
      sh bin/commitlint.sh --no-color --check-range "$RANGE"
    displayName: 校验提交信息
```

---

## CircleCI

```yaml
jobs:
  commitlint:
    docker:
      - image: cimg/base:stable
    steps:
      - checkout
      - run:
          name: 校验提交信息
          command: |
            sh bin/commitlint.sh --no-color --check-range "origin/main..HEAD"
```

---

## 校验范围怎么选

| 场景 | 推荐范围 |
|---|---|
| PR / MR | `<base-sha>..<head-sha>` |
| 推送到分支 | `<before>..<after>` |
| 新分支首个推送 | `<after>`（单个提交） |
| 定时全量校验 | `HEAD`（全部历史） |
| 抽样校验 | `HEAD~20..HEAD` |

**注意**：CI 需要完整历史才能解析范围。`actions/checkout` 默认 `fetch-depth: 1`，
必须设为 `fetch-depth: 0`（或至少足够深）。

---

## 在 CI 中验证 hook 本身

若想确认 hook 能正常工作（例如测试本工具的改动）：

```yaml
- name: 验证 hook 生效
  run: |
    sh bin/install.sh --no-color
    git config user.email "ci@example.com"
    git config user.name "CI"
    echo test > test.txt
    git add test.txt
    # 应被拦截
    if git commit -m "bad message"; then
      echo "::error::hook 未拦截不合规提交"
      exit 1
    fi
    # 应通过
    git commit -m "feat: verify hook works"
    echo "hook 工作正常"
```

---

## JSON 输出便于程序处理

```bash
sh bin/commitlint.sh --format json -m "$MSG"
```

输出：

```json
{
  "valid": false,
  "skipped": false,
  "lang": "zh",
  "header": "bad message",
  "errors": [
    {
      "rule": "header-format",
      "line": 1,
      "message": "缺少类型前缀，必须形如 <type>[(<scope>)][!]: <description>",
      "context": "bad message"
    }
  ],
  "warnings": []
}
```

**注意**：`--format json` 仅支持单条消息（`-m` / 文件 / `--stdin`）。
`--check-range` 会逐条以文本形式输出不合规的提交。

---

## 常见问题

**Q：`--check-range` 报 `cannot resolve revision range`？**

历史太浅。checkout 时加 `fetch-depth: 0`。

**Q：合并提交被标记为不合规？**

默认会跳过。若被校验，说明设置了 `ignore-defaults = true`，
或该提交标题不匹配内置忽略模式（如 `Merge branch`）。

**Q：CI 里报 `commitlint.sh: not found`？**

脚本需要可执行权限，或显式用 `sh` 调用：
```bash
sh bin/commitlint.sh --check-range "$RANGE"   # 推荐
```

**Q：可以在 CI 里不检出本工具吗？**

可以，把 `bin/commitlint.sh` 单独复制到目标仓库（它是自包含的单文件）：

```bash
mkdir -p tools/commitlint
cp /path/to/git-bash-commitlint/bin/commitlint.sh tools/commitlint/
```

**Q：Windows CI（`windows-latest`）能用吗？**

能。`run:` 默认用 PowerShell，需要显式指定 shell：

```yaml
- name: 校验提交信息
  run: sh bin/commitlint.sh --no-color --check-range "$RANGE"
  shell: bash
```
