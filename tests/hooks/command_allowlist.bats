#!/usr/bin/env bats
# Tests for .claude/hooks/command-allowlist.sh
#
# Focus areas:
# 1. Compound command splitting (|, ||, &&, ;, &)
# 2. Redirection handling (2>&1, >&2, 2>/dev/null and & disambiguation)
# 3. Segment normalization (whitespace trimming, redirection stripping)
# 4. Governed vs non-governed boundary (pass-through logic)
# 5. Quote-aware splitting (single quotes protect operators)
#
# Individual allowlist patterns are NOT exhaustively tested here —
# they are project-specific and may change. The tests below verify
# the mechanism, not the policy.

setup() {
  load helpers/setup
}

run_hook() {
  run bash "$HOOK_DIR/command-allowlist.sh" <<< "$(make_input "$1")"
}

# ============================================================
# Governed vs non-governed boundary
# ============================================================

@test "passes through non-governed commands unchanged" {
  run_hook "echo hello"
  [ "$status" -eq 0 ]
}

@test "passes through git commands that are not governed" {
  run_hook "git status"
  [ "$status" -eq 0 ]
}

@test "passes through empty command" {
  run bash "$HOOK_DIR/command-allowlist.sh" <<< '{"tool_input":{"command":""}}'
  [ "$status" -eq 0 ]
}

@test "governed command matching allowlist is permitted" {
  # gh pr list is a universally expected allowlist entry
  run_hook "gh pr list"
  [ "$status" -eq 0 ]
}

@test "governed command not in allowlist is blocked" {
  run_hook "gh api repos/owner/repo/unknown-endpoint"
  [ "$status" -eq 2 ]
  [[ "$output" == *"BLOCKED"* ]]
}

@test "blocked output includes the offending command segment" {
  run_hook "gh pr merge 42"
  [ "$status" -eq 2 ]
  [[ "$output" == *"gh pr merge 42"* ]]
}

# ============================================================
# Compound command splitting — pipe |
# ============================================================

@test "splits on pipe: governed | non-governed" {
  run_hook "gh pr list | head -5"
  [ "$status" -eq 0 ]
}

@test "splits on pipe: non-governed | governed" {
  run_hook "echo test | gh pr list"
  [ "$status" -eq 0 ]
}

@test "splits on pipe: blocked segment in pipeline" {
  run_hook "gh pr list | gh pr merge 42"
  [ "$status" -eq 2 ]
}

# ============================================================
# Compound command splitting — logical AND &&
# ============================================================

@test "splits on &&: governed && non-governed" {
  run_hook "gh pr list && echo done"
  [ "$status" -eq 0 ]
}

@test "splits on &&: blocked segment after &&" {
  run_hook "gh pr list && gh pr merge 42"
  [ "$status" -eq 2 ]
}

@test "splits on &&: blocked segment before &&" {
  run_hook "gh pr merge 42 && gh pr list"
  [ "$status" -eq 2 ]
}

# ============================================================
# Compound command splitting — logical OR ||
# ============================================================

@test "splits on ||: governed || non-governed" {
  run_hook "gh pr list || echo failed"
  [ "$status" -eq 0 ]
}

@test "splits on ||: blocked segment after ||" {
  run_hook "gh pr list || gh pr merge 42"
  [ "$status" -eq 2 ]
}

# ============================================================
# Compound command splitting — semicolon ;
# ============================================================

@test "splits on semicolon: governed; non-governed" {
  run_hook "gh pr list; echo done"
  [ "$status" -eq 0 ]
}

@test "splits on semicolon: blocked segment after ;" {
  run_hook "gh pr list; gh pr merge 42"
  [ "$status" -eq 2 ]
}

# ============================================================
# Compound command splitting — background &
# ============================================================

@test "splits on background &" {
  run_hook "gh pr list & echo done"
  [ "$status" -eq 0 ]
}

@test "splits on background &: blocked segment" {
  run_hook "gh pr list & gh pr merge 42"
  [ "$status" -eq 2 ]
}

# ============================================================
# & disambiguation: redirections vs background operator
# ============================================================

@test "does NOT split on & inside 2>&1 redirection" {
  run_hook "gh pr list 2>&1"
  [ "$status" -eq 0 ]
}

@test "does NOT split on & inside >&2 redirection" {
  run_hook "gh pr list >&2"
  [ "$status" -eq 0 ]
}

@test "does NOT split on & inside 2>/dev/null" {
  # 2>/dev/null doesn't contain &, but verify it doesn't confuse the parser
  run_hook "gh pr list 2>/dev/null"
  [ "$status" -eq 0 ]
}

@test "background & after redirection is still split" {
  run_hook "gh pr list 2>&1 & echo done"
  [ "$status" -eq 0 ]
}

# ============================================================
# Normalization — whitespace trimming
# ============================================================

@test "trims leading whitespace from segments" {
  run_hook "  gh pr list"
  [ "$status" -eq 0 ]
}

@test "trims trailing whitespace from segments" {
  run_hook "gh pr list  "
  [ "$status" -eq 0 ]
}

@test "trims whitespace from both ends" {
  run_hook "  gh pr list  "
  [ "$status" -eq 0 ]
}

@test "trims whitespace in piped segments" {
  run_hook "  gh pr list  |  head -5  "
  [ "$status" -eq 0 ]
}

# ============================================================
# Normalization — trailing redirection stripping
# ============================================================

@test "strips trailing 2>&1 before matching" {
  run_hook "gh pr list 2>&1"
  [ "$status" -eq 0 ]
}

@test "strips trailing >&2 before matching" {
  run_hook "gh pr list >&2"
  [ "$status" -eq 0 ]
}

@test "strips trailing 2>/dev/null before matching" {
  run_hook "gh pr list 2>/dev/null"
  [ "$status" -eq 0 ]
}

# ============================================================
# Quote-aware splitting — single quotes protect operators
# ============================================================

@test "does not split on pipe inside single quotes" {
  run_hook "gh api repos/owner/repo/pulls/1/comments --jq '.[].body | length'"
  [ "$status" -eq 0 ]
}

@test "does not split on semicolon inside single quotes" {
  run_hook "gh api repos/owner/repo/pulls/1/comments --jq '.[] ; .body'"
  [ "$status" -eq 0 ]
}

@test "does not split on && inside single quotes" {
  run_hook "gh api repos/owner/repo/pulls/1/comments --jq '.[] && .body'"
  [ "$status" -eq 0 ]
}

@test "does not split on || inside single quotes" {
  run_hook "gh api repos/owner/repo/pulls/1/comments --jq '.[] || .body'"
  [ "$status" -eq 0 ]
}

@test "handles apostrophe escape in single-quoted body" {
  # Shell: -f body='it'\''s great'  →  the '\'' sequence ends quote, adds literal ', reopens quote
  local input
  input=$(jq -n --arg cmd "gh api repos/owner/repo/pulls/1/comments/99/replies -f body='it'\\''s great'" '{tool_input:{command:$cmd}}')
  run bash "$HOOK_DIR/command-allowlist.sh" <<< "$input"
  [ "$status" -eq 0 ]
}

# ============================================================
# Multiple governed segments
# ============================================================

@test "allows when all governed segments match allowlist" {
  run_hook "gh pr list && gh pr status"
  [ "$status" -eq 0 ]
}

@test "blocks when any governed segment is not allowed" {
  run_hook "gh pr list && gh pr merge 42 && gh pr status"
  [ "$status" -eq 2 ]
}

# ============================================================
# Error handling
# ============================================================

@test "handles invalid JSON gracefully" {
  run bash "$HOOK_DIR/command-allowlist.sh" <<< "not json"
  [ "$status" -eq 2 ]
  [[ "$output" == *"failed to parse"* ]]
}
