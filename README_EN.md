<div align="center">

# git-bash-commitlint

**Zero-dependency Conventional Commits linter — Git hooks only, works on Windows / macOS / Linux**

[![Conventional Commits](https://img.shields.io/badge/Conventional%20Commits-1.0.0-yellow.svg)](https://www.conventionalcommits.org/en/v1.0.0/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Shell](https://img.shields.io/badge/shell-POSIX%20sh-green.svg)]()
[![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-lightgrey.svg)]()

[中文](README.md) · [Install](#quick-start) · [Rules](#rules) · [Configuration](#configuration) · [Troubleshooting](docs/troubleshooting.md)

</div>

---

## What it is

A **single-file, zero-dependency** Git `commit-msg` hook that validates every commit message
against [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/#specification),
**blocking** non-conforming commits with a specific reason and valid examples.

Designed for fast adoption across any Git-based project:

- **Zero dependencies** — no Node.js, Python, npm, or any package manager. Just `git` and POSIX `sh`.
- **Truly cross-platform** — identical behavior on Windows (Git Bash), macOS, and Linux; CI covers 3 OSes × multiple shells.
- **One-minute setup** — a single command, no config file required.
- **No false positives** — faithfully replicates Git's own message cleanup (comments, scissors diff, CRLF, BOM).
- **Spec-compliant leniency** — what the spec explicitly permits (custom types, case-insensitivity) warns instead of blocking.

### Why not commitlint (Node.js)?

| | git-bash-commitlint | @commitlint/cli |
|---|---|---|
| Runtime deps | None (`git` + `sh`) | Node.js + npm + hundreds of packages |
| Install time | ~1 second | Minutes (`npm install`) |
| Setup cost | Copy one file | package.json, husky, etc. |
| Non-Node projects | Works natively | Pulls in a whole toolchain |
| CI image | Any image with git | Needs a Node image |

If your team already lives in Node, commitlint is the more mature choice. If you want
**zero dependencies and adoption in any language**, or don't want a Node image in CI, use this.

---

## Quick start

### Prerequisites

- Git (any reasonably recent version, 1.8+)
- POSIX `sh` (on Windows: the Git Bash bundled with Git)

> Windows users: run the install command in **Git Bash** (or WSL). PowerShell and CMD won't work.

### Install

From inside the **target** repository:

```bash
sh /path/to/git-bash-commitlint/bin/install.sh
```

The installer locates the Git hooks directory, backs up any existing hook, writes the engine
and hook, then self-checks.

```bash
# Install into a specific repository
sh /path/to/git-bash-commitlint/bin/install.sh --repo /path/to/your/project

# Preview without writing anything
sh /path/to/git-bash-commitlint/bin/install.sh --dry-run

# Team sharing: commit the hook (installs into .githooks/ and sets core.hooksPath)
sh /path/to/git-bash-commitlint/bin/install.sh --layout repo
```

### Verify

```bash
git commit -m 'added a new feature'     # blocked, with reason and examples
git commit -m 'feat: add a new feature' # passes
```

Example output on rejection:

```
commit rejected: the message does not follow Conventional Commits v1.0.0
  header: "added a new feature"

  ERROR  header-format              missing type prefix; expected <type>[(<scope>)][!]: <description>
         -> line 1: "added a new feature"

  1 error(s), 0 warning(s)

  valid examples:
    feat: allow provided config object to extend other configs
    fix(parser): fix array parsing issue
    feat(api)!: send an email when a product is shipped
    docs: correct spelling of CHANGELOG
    ...

  specification: https://www.conventionalcommits.org/en/v1.0.0/
  skip this check once: git commit --no-verify
```

### Uninstall

```bash
sh /path/to/git-bash-commitlint/bin/install.sh --uninstall
```

Removes the hook and engine and **restores any pre-existing hook**.

---

## Format

```
<type>[(<scope>)][!]: <description>

[optional body]

[optional footer(s)]
```

| Part | Description | Example |
|---|---|---|
| `type` | Kind of change (a noun) | `feat`, `fix`, `docs`, `refactor` |
| `scope` | Optional, parenthesized area of impact | `(parser)`, `(api/v2)` |
| `!` | Optional, marks a breaking change | `feat!:`, `feat(api)!:` |
| `description` | Short summary, immediately after colon + **one space** | `add ability to parse arrays` |

See [the rules](#rules) or [the specification](https://www.conventionalcommits.org/en/v1.0.0/#specification).

### Examples

```bash
# Basics
git commit -m 'feat: allow config object to extend other configs'
git commit -m 'fix(parser): fix array parsing issue'
git commit -m 'docs: correct spelling of CHANGELOG'

# Breaking changes — either form (spec rules 11–13)
git commit -m 'feat!: drop support for Node 6'
git commit -m 'feat(api)!: send email when product is shipped'

# Full form (multi-paragraph body + multiple footers)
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

## Rules

`error` = blocks the commit; `warning` = advisory only; `off` = disabled.
List current levels:

```bash
sh bin/commitlint.sh --list-rules
```

### Error-level (blocking by default)

| Rule ID | Spec | Description |
|---|---|---|
| `empty-message` | — | Nothing left after removing comments, blank lines and diff |
| `header-format` | 01, 05 | Missing `<type>:` prefix, colon not followed by space, space before colon |
| `type-empty` | 01 | Missing type (e.g. `: no type`) |
| `type-charset` | 01 | Type contains whitespace, parens, colon, `!`, or starts/ends with punctuation |
| `scope-unbalanced` | 04 | Unbalanced/nested parentheses in scope |
| `scope-empty` | 04 | Empty parentheses `()` |
| `scope-charset` | 04 | Scope contains whitespace, parens, colon, `!` |
| `description-empty` | 05 | No description after the colon |
| `body-missing-blank-line` | 06 | Body does not start one blank line after the description |
| `footer-token-format` | 08, 09 | Footer token contains invalid characters (use `-` instead of whitespace) |
| `breaking-change-case` | 12, 15 | `BREAKING CHANGE` must be uppercase |
| `breaking-change-format` | 12 | `BREAKING CHANGE` must use colon + space |
| `breaking-change-empty` | 12 | `BREAKING CHANGE` has no description |

### Warning-level (advisory by default)

| Rule ID | Spec | Description |
|---|---|---|
| `type-enum` | 14 | Type not in the allowed list. **The spec permits custom types**, so this only warns |
| `type-case` | 15 | Type contains uppercase. The spec requires case-insensitivity, so this only advises consistency |
| `header-max-length` | — | Header exceeds the limit (default 72, **counted in characters, not bytes**) |
| `subject-full-stop` | — | Description ends with a full stop |
| `description-leading-space` | 05 | Extra whitespace before the description |
| `footer-empty-value` | 08 | Footer has a token but no value |

### Automatically skipped commits

- Merges: `Merge branch …`, `Merge pull request …`, `Merge remote-tracking branch …`, `Merge tag …`
- Reverts: `Revert "…"`, `revert: …`
- Rebase helpers: `fixup! …`, `squash! …`, `amend! …`
- `Apply patch`

Disable with `ignore-defaults = true`.

---

## Configuration

Precedence (high → low): **CLI flags** > `git config commitlint.*` > `<repo-root>/.commitlintrc` > built-in defaults

### Option 1: `.commitlintrc` (recommended, version-controlled)

```ini
# Message language: zh | en | auto
lang = en

# Allowed types (comma separated); * disables the check
types = feat,fix,docs,style,refactor,perf,test,build,ci,chore,revert

# Max header length in characters
header-max-length = 72

# Extra skip patterns (regex against the header); repeatable
skip-patterns = ^WIP
skip-patterns = ^hotfix/

# Treat warnings as errors
strict = false

# Rule levels: error | warning | off
rules.type-enum = error
rules.header-max-length = error
```

Generate a commented template: `sh bin/install.sh --init-config`

### Option 2: `git config` (personal preference)

```bash
git config commitlint.types 'feat,fix,docs,chore'
git config commitlint.header-max-length 100
git config commitlint.lang en
git config commitlint.strict true
git config --add commitlint.skip-patterns '^WIP'
git config commitlint.rules.type-enum error
```

### Option 3: environment variables

| Variable | Purpose |
|---|---|
| `COMMITLINT_BIN` | Explicit engine path (used first by the hook) |
| `COMMITLINT_REQUIRED` | Block when the engine is missing (`true` = block) |
| `NO_COLOR` | Disable colored output |

See [configuration reference](docs/configuration.md).

---

## CLI usage

The engine also works standalone (CI, auditing history):

```bash
sh bin/commitlint.sh -m 'feat: add thing'
sh bin/commitlint.sh path/to/message.txt
echo 'feat: add thing' | sh bin/commitlint.sh --stdin

sh bin/commitlint.sh --format json -m 'bad message'
sh bin/commitlint.sh --strict -m 'feat: ends with full stop.'
sh bin/commitlint.sh --lang en -m 'bad message'
sh bin/commitlint.sh --list-rules

# Validate every commit in a range (for CI)
sh bin/commitlint.sh --check-range origin/main..HEAD
```

**Exit codes**: `0` pass (possibly with warnings) · `1` errors found · `2` usage/environment error

---

## CI integration

Hooks can be bypassed with `--no-verify`, so add a CI check:

```yaml
# GitHub Actions
- name: Lint commit messages
  run: sh bin/commitlint.sh --check-range "${{ github.event.before }}..${{ github.event.after }}"
```

See [CI integration](docs/ci-integration.md) for other platforms.

---

## Team sharing: version-controlled hook

```bash
sh /path/to/git-bash-commitlint/bin/install.sh --layout repo
git add .githooks/
git commit -m 'chore: add commit message lint hook'
```

This installs into `.githooks/` and sets `core.hooksPath = .githooks`.
Each member still runs the installer once after cloning (`core.hooksPath` is local config
and is not distributed by `git clone`). Document this step in your contributing guide.

---

## Diagnostics

```bash
sh bin/install.sh --doctor
```

Checks: hook/engine presence, LF line endings, shebang, engine executability,
**whether the install directory matches where Git actually looks for hooks**,
config files and `commitlint.*` settings.

See [troubleshooting](docs/troubleshooting.md). Most common causes:

- **Hook does nothing** — `core.hooksPath` points elsewhere, or scripts got CRLF endings
- **No reaction on Windows** — install must run in Git Bash, not PowerShell/CMD
- **Merge commits blocked** — they're skipped by default; blocked means `ignore-defaults` was customized

---

## Design notes

### Replicating Git's message cleanup

The `commit-msg` hook receives the **uncleaned** file, which may contain comment lines and
verbose diff. Validating it directly would block commits over content Git itself discards.
The engine therefore reproduces Git's behavior:

1. Truncate at the scissors marker (`------------------------ >8 ------------------------`)
2. Drop lines starting with `core.commentChar` / `core.commentString`
3. Strip trailing whitespace, collapse blank lines, trim leading/trailing blank lines
4. Handle UTF-8 BOM and CRLF

Original line numbers are preserved so errors point at what the user actually sees.

### Characters, not bytes

Header length counts **characters** (one CJK glyph = one character). `${#var}` cannot be
used — dash and bash return different values for multibyte strings. The engine uses
"bytes − UTF-8 continuation bytes" with `LC_ALL=C` forced, avoiding locale variance.

### No reliance on the exec bit

`chmod +x` is a no-op on Windows, so the hook always invokes the engine as `sh "$ENGINE"`.

### Performance

The hook runs on every commit, so the hot path strictly limits forks: all git config is read
with a single `git config --get-regexp`, ASCII header lengths are zero-fork, literal skip
prefixes are zero-fork, and color escapes initialize lazily. ~0.9s per validation on Windows
Git Bash (down from ~4s).

---

## Testing

```bash
sh tests/run-tests.sh                # unit tests (spec examples + all rules + edge cases)
sh tests/run-tests.sh --shell dash   # pick a shell
sh tests/run-tests.sh --verbose      # print each case
sh tests/e2e.sh                      # end-to-end (real git repositories)
```

CI runs on ubuntu / macos / windows × sh / dash / bash / busybox.

---

## Documentation

| Document | Contents |
|---|---|
| [Installation](docs/installation.md) | Install methods, layouts, team sharing, upgrades |
| [Configuration](docs/configuration.md) | All options, rule levels, precedence |
| [Rules](docs/rules.md) | Spec basis, examples and configuration for every rule |
| [CI integration](docs/ci-integration.md) | GitHub Actions / GitLab CI / Jenkins and more |
| [Troubleshooting](docs/troubleshooting.md) | Common problems and diagnostics |
| [Design](docs/design.md) | Architecture decisions and cross-platform details |
| [Contributing](CONTRIBUTING.md) | Dev environment, test requirements, conventions |
| [Changelog](CHANGELOG.md) | Release history |

---

## License

[MIT](LICENSE) © git-bash-commitlint contributors

---

## References

- [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/#specification)
- [Semantic Versioning](https://semver.org/)
- [Git Hooks documentation](https://git-scm.com/docs/githooks)
