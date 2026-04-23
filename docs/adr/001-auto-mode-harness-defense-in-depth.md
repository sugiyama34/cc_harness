# ADR-001: Auto-mode harness defense-in-depth strategy

## Status

Accepted

## Context

Claude Code 2.1.83 introduced an "auto mode" permission setting that lets
Claude execute tool calls without prompting, with a server-side classifier
reviewing each action. We enabled auto mode to reduce prompt fatigue, but
two risks dominated the upgrade:

1. **Data exfiltration** — secrets (SSH keys, GCP credentials, GitHub
   tokens, `.env` contents) or confidential content from other repos
   reaching GitHub, chat, or external services via Claude's tool calls.
2. **Git / CI corruption** — force pushes, direct pushes to `main`,
   `gh pr merge --admin`, or edits to `.github/workflows/**` that silently
   alter CI.

The auto-mode classifier covers some (force push, push to `main`,
"production deploys," "modifying shared infrastructure") but does not
reliably cover reads of secret files outside the working directory, `.env`
reads (explicitly allowed by default), `gh pr merge --admin`, or
secret-pattern scanning in commit/PR bodies.

## Decision

Adopt a **"never events" + layered defense** model:

1. Identify high-impact, hard-to-reverse events (catalogued as D-rows for
   data exfiltration and G-rows for git/CI corruption in
   `docs/plans/2026-04-21-auto-mode-harness-upgrade.md`).
2. Cover each never-event with at least one mechanism **independent of the
   classifier**.
3. Accept friction on catastrophic actions (zero tolerance) while keeping
   routine operations smooth.

Four layers, from softest to hardest:

| Layer | Mechanism | Role |
|-------|-----------|------|
| 1 | `autoMode.environment` / `soft_deny` (prose) | Tells the classifier what's trusted; reduces false positives. Not enforceable — prompt injection can reframe intent. |
| 2 | `permissions.allow` / `ask` / `deny` | Hard rules on tool calls. `deny` is evaluated before the classifier and cannot be bypassed by conversation. |
| 3 | `sandbox.filesystem` (`denyRead`, `denyWrite`, network allowlist) | OS-level enforcement via Seatbelt / bubblewrap. Applies to all Bash subprocesses, not just Claude's built-in tools. |
| 4 | PreToolUse / PostToolUse / PermissionDenied hooks | Regex-based checks and observability. Runs the full force of shell scripting, can parse argument content that permission-rule globs can't. |

### Specific conventions adopted

- **Never-events for this repo** are tracked in
  `docs/plans/2026-04-21-auto-mode-harness-upgrade.md` and as GitHub issues
  labelled `auto-mode-hardening`. Each row identifies the threat, the
  mechanism(s) covering it, and links to follow-up work.
- **`autoMode` lives in project `.claude/settings.local.json`**, never in
  shared `.claude/settings.json`. Per Claude Code docs, the classifier does
  not read `autoMode` from shared project settings because a checked-in repo
  could otherwise inject its own trust rules.
- **Partial-unlock pattern for locked files.** Every protected file (hook
  scripts, settings.json itself, `.github/workflows/**`) is locked at two
  levels: a directory-wide blanket (`Edit(.claude/hooks/**)`) and individual
  per-file entries. Temporarily unlocking a single file requires commenting
  out the blanket plus that one file's entry; every other file stays locked
  via its own per-file rule.
- **Audit log at `docs/logs/audit/YYYY-MM-DD.jsonl`** (gitignored). The
  `PostToolUse` hook records allowed calls; the `PermissionDenied` hook
  records classifier denials. Both capture tool name + input summary
  (command / file path / URL) but **not** file contents or command output,
  to bound secret leakage into the log.

### What's explicitly deferred (covered by GitHub issues)

Secret-pattern scanning in commit/PR bodies, `gh workflow run` / `gh release
create` deny, `git reset --hard` / `clean -fdx` deny, tag manipulation deny,
mass-mention detection, author override deny, cross-repo `cd` detection,
hook-denial logging (the `PermissionDenied` hook fires only for classifier
denials, not for hook-level blocks).

## Reason

- **Never-events is a proven model.** Aviation, healthcare, and SRE all use
  "what must not happen at any cost" as a framing separate from general
  quality work. It forces asymmetric choices: high friction on catastrophic
  actions, low friction elsewhere.
- **The classifier is best-effort.** Auto mode is a research preview. The
  docs explicitly warn it "does not guarantee safety." The classifier strips
  tool outputs to resist prompt injection, but prompt injection remains
  possible in the user message / CLAUDE.md path. Non-classifier layers are
  the load-bearing defense.
- **Secrets must be stopped at input, not output.** Once a secret enters
  Claude's context, it can leak through any tool call (commit message, PR
  body, advisor transcript forwarded to Anthropic). The only robust defense
  is preventing the initial read, which requires layer 2 (permissions.deny
  on `Read`) and layer 3 (sandbox `denyRead`) — the classifier alone does
  not cover this.
- **Auto mode drops broad allow rules on entry.** `Bash(*)`, wildcarded
  interpreters (`Bash(python*)`), package-manager run commands, and `Agent`
  allow rules are stripped when auto mode activates. Hook-level governance
  (`.claude/hooks/command-allowlist.sh`) is the durable enforcement point.

## Consequences

**Positive:**
- Catastrophic actions are covered by ≥ 2 independent layers. A single
  mechanism failing does not unlock them.
- Friction is concentrated where it matters. Routine edits, reads, and test
  runs remain smooth.
- Audit log gives empirical feedback for tuning the prose layer without
  losing hard enforcement.
- Explicit deferral list in GitHub issues prevents the "did we forget X?"
  question later.

**Negative:**
- Settings file is longer. Inline documentation is intentionally omitted
  because the file must parse as strict JSON (some tooling in the stack
  rejects JSONC-style `//` comments). Section-level rationale lives in
  this ADR and in the planning doc at
  `docs/plans/2026-04-21-auto-mode-harness-upgrade.md` instead of inline.
- Modifying hooks requires a deliberate unlock step (comment out two
  entries, edit, re-lock after merge via `/lock-settings`). Slower than a
  normal edit cycle, intentionally.
- New contributors must read this ADR plus the planning doc to understand
  the layering. Mitigation: CLAUDE.md references both.
- Audit log volume grows over time; no auto-rotation. Prune manually.

**Open questions, revisit when data arrives:**
- Are the four trusted network domains (`api.github.com`, `github.com`,
  `docs.cloud.google.com`) right? Too narrow and we hit sandbox escape
  hatches; too broad and we ship exfil channels. Tracked in issue D9.
- Does the `PermissionDenied` hook actually fire often enough to be useful,
  or is the classifier quiet in practice? Will know after a few weeks of
  real sessions.
