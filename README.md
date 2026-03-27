## 🇯🇵 [日本語版 README はこちら](README.ja.md)

# Claude Code Harness

A reusable set of hooks, scripts, and guardrails for running Claude Code safely and autonomously in private repositories.

## Overview

### Features

The following three harness features are currently built in:

1. Secret commit prevention
1. `git commit --no-verify` prevention
1. Command execution via allowlist

### Supporting Skills

The following three skills are configured so that Claude Code can invoke them automatically:

1. `/lock-settings`: Register files that should be locked from modification
1. `/report-hook-block`: Open an Issue when command restrictions are too strict
1. `/report-doc-conflict`: Open an Issue when markdown files contradict each other

### Design Principles

This harness is built on the following design principles:

1. **Development Automation**: Claude Code handles tasks autonomously
2. **Secret Protection**: Secrets must never be pushed
3. **Thorough Reviews**: PR reviews are performed carefully by humans
4. **Private Repository**: Designed for use in private repositories (PRs serve as the last line of defense; the design does not guarantee 100% prevention of secret commits and pushes)

## Features

This harness lets Claude Code use a wide range of shell commands — but strictly on an **allowlist** basis. Nothing runs unless you explicitly permit it, and every permitted command must have its exact usage defined.

The harness provides multiple layers of protection so Claude Code can operate with minimal manual intervention:

- **Enforced command allowlist** — The core design. When you authorize a command in `settings.json`, the test suite (`settings_allowlist_sync.bats`) will fail unless you also define exactly how that command may be used in the allowlist (`command-allowlist.sh`). Permitted usage is filtered with regular expressions, so you can make commands broadly available while strictly controlling their arguments and flags. This prevents the execution of unintended commands or code.
- **Secret leak prevention** — Git pre-commit hooks scan staged diffs for API keys, tokens, and credentials. Claude Code PreToolUse hooks scan staged filenames before commits.
- **Hook bypass prevention** — Blocks `--no-verify` and similar flags that would skip safety checks.
- **File protection** — Security-critical files (hooks, settings, scripts) are locked via permission deny rules and OS-level sandbox enforcement.
- **PR-based review workflow** — All changes go through pull requests with automated Claude Code review.

## Usage

### 1. Clone this template

```bash
git clone https://github.com/<your-org>/cc_harness.git my-project
cd my-project
```

### 2. Rewrite CLAUDE.md for your project

`CLAUDE.md` is the file Claude Code reads to understand your project. Open it and fill in the placeholder sections — project overview, tech stack, and any project-specific conventions. The harness-related sections (hooks, git workflow, error messages) are already set up and can be kept as-is or adjusted to fit your needs.

### 3. Install prerequisites

```bash
# macOS
brew install jq bats-core

# Debian / Ubuntu
sudo apt-get update && sudo apt-get install -y jq bats
```

### 4. Set up git hooks

```bash
./scripts/install-hooks.sh
```

### 5. Verify the setup

```bash
bats tests/hooks/
```

### 6. Start building

Create a feature branch and start working. The harness hooks and CI workflows will protect you from there.

## Directory Structure

```
.claude/
  hooks/                 Claude Code PreToolUse hook scripts
    block-no-verify.sh     Blocks --no-verify flag on git commit
    command-allowlist.sh   Regex-based command allowlist with compound splitting
    prevent-secret-commit.sh  Blocks commits with sensitive filenames staged
  skills/                Claude Code skill definitions
    lock-settings/         Lock security-critical files from modification
    report-doc-conflict/   Report contradictory documentation as GitHub Issues
    report-hook-block/     Report overly restrictive hook blocks as GitHub Issues
  settings.json          Permissions, sandbox rules, and hook registration
.githooks/
  pre-commit             Scans staged diffs for secret patterns
.github/workflows/
  claude.yml             Claude Code agent (responds to @claude mentions)
  claude-code-review.yml Automated PR review via Claude Code
  hook-tests.yml         CI for hook test suite
scripts/
  install-hooks.sh       Configures git core.hooksPath
tests/hooks/             Bats-core test suite for all hooks
docs/adr/                Architecture Decision Records
CLAUDE.md                Project instructions for Claude Code (rewrite for your project)
```

## How It Works

### Command Allowlist: Authorize, Then Define

This is the central mechanism of the harness. The workflow is:

1. **Authorize a command** — Add `Bash(<command>:*)` to `permissions.allow` in `settings.json`. This tells Claude Code it may use the command.
2. **Define allowed usage** — Add the command prefix to `GOVERNED_PREFIXES` and regex patterns for its permitted forms to `ALLOWED_PATTERNS` in `command-allowlist.sh`. This controls *how* the command can be used.
3. **Tests enforce the link** — `settings_allowlist_sync.bats` verifies that every authorized command has a governed prefix and at least one allowed pattern. If you add a permission without defining its usage, **tests fail**.

For example, to allow `gh pr create` but not `gh pr merge --admin`:

```
# settings.json — authorize the "gh pr" command family
"Bash(gh pr:*)"

# command-allowlist.sh — define exactly which forms are allowed
'^gh pr (create|checkout|comment|edit|ready)( |$)'
```

Compound commands (`cmd1 && cmd2 | cmd3`) are automatically split, and each segment is validated independently. This prevents bypassing the allowlist by chaining an approved command with an unapproved one.

### Defense in Depth

| Layer | What it guards | Mechanism |
|-------|---------------|-----------|
| **PreToolUse hooks** | Every Bash command Claude Code runs | Regex allowlist + secret filename scan |
| **Git pre-commit hook** | Every `git commit` (by any user or agent) | Diff content scan for secret patterns |
| **Permission & sandbox rules** | Security-critical files | Edit/Write deny + OS-level denyWrite |

### CI Workflows

- **hook-tests.yml** — Runs `bats tests/hooks/` on PRs that touch hooks, settings, or tests.
- **claude-code-review.yml** — Automated code review on every PR using Claude Code.
- **claude.yml** — Claude Code agent that responds to `@claude` mentions in issues and PRs.

## License

[MIT](LICENSE)
