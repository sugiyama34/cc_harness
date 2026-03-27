#!/usr/bin/env bats
# Tests for .githooks/pre-commit
#
# These tests use BATS_TEST_SECRET as a trigger pattern instead of realistic
# API keys. This avoids publishing fake credentials that could trigger GitHub
# secret scanning or attract automated crawlers.
#
# The pre-commit hook includes BATS_TEST_SECRET in its SECRET_PATTERNS list
# specifically for this purpose. The tests verify the mechanism (scanning,
# blocking, reporting, skip-list) rather than each individual regex.

setup() {
  load helpers/setup
  create_temp_git_repo
}

# Helper: run the pre-commit hook from within the temp repo.
run_hook() {
  run bash -c "cd '$TEMP_REPO' && bash '$GITHOOK_DIR/pre-commit'"
}

# --- Mechanism tests: detection and blocking ---

@test "blocks file containing the test secret pattern" {
  stage_file "config.py" "BATS_TEST_SECRET=placeholder"
  run_hook
  [ "$status" -eq 1 ]
  [[ "$output" == *"Potential secrets detected"* ]]
}

@test "blocks secret pattern appearing on a later line" {
  stage_file "app.py" "$(printf 'line1\nline2\nBATS_TEST_SECRET=value\nline4')"
  run_hook
  [ "$status" -eq 1 ]
}

@test "reports file path and line number in output" {
  stage_file "leak.py" "BATS_TEST_SECRET=value"
  run_hook
  [ "$status" -eq 1 ]
  [[ "$output" == *"leak.py:"* ]]
}

@test "detects secrets in multiple files" {
  stage_file "a.py" "BATS_TEST_SECRET=one"
  stage_file "b.py" "BATS_TEST_SECRET=two"
  run_hook
  [ "$status" -eq 1 ]
  [[ "$output" == *"a.py:"* ]]
  [[ "$output" == *"b.py:"* ]]
}

@test "shows rejection message" {
  stage_file "config.py" "BATS_TEST_SECRET=value"
  run_hook
  [ "$status" -eq 1 ]
  [[ "$output" == *"Commit rejected"* ]]
}

# --- Allowed cases ---

@test "allows clean file with no secrets" {
  stage_file "main.py" 'print("hello world")'
  run_hook
  [ "$status" -eq 0 ]
}

@test "allows when no files are staged" {
  run_hook
  [ "$status" -eq 0 ]
}

# --- Skip-list ---

@test "skips .githooks/pre-commit itself" {
  stage_file ".githooks/pre-commit" "BATS_TEST_SECRET=value"
  run_hook
  [ "$status" -eq 0 ]
}

@test "skips .claude/hooks/ files" {
  stage_file ".claude/hooks/test-hook.sh" "BATS_TEST_SECRET=value"
  run_hook
  [ "$status" -eq 0 ]
}
