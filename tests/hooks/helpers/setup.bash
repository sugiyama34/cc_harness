# Shared setup for hook tests.
# Source this file from each .bats file's setup() function.

# Absolute path to the project root (two levels up from tests/hooks/).
PROJECT_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"

# Paths to hook scripts under test.
HOOK_DIR="$PROJECT_ROOT/.claude/hooks"
GITHOOK_DIR="$PROJECT_ROOT/.githooks"

# Build a JSON payload matching the PreToolUse hook input format.
# Uses jq for proper escaping of special characters.
# Usage: make_input "git commit -m 'hello'"
make_input() {
  jq -n --arg cmd "$1" '{"tool_input":{"command":$cmd}}'
}

# Build a JSON payload matching the PostToolUse hook input format for Edit/Write tools.
# Usage: make_post_tool_input "/path/to/file.py"
make_post_tool_input() {
  jq -n --arg fp "$1" '{"tool_input":{"file_path":$fp},"tool_response":{"success":true}}'
}

# Create a temporary git repository for tests that need staged files.
# Sets TEMP_REPO to the path. Caller should cd into it.
create_temp_git_repo() {
  TEMP_REPO="$(mktemp -d "${BATS_TEST_TMPDIR:-/tmp}/repo.XXXXXX")"
  git -C "$TEMP_REPO" init --quiet
  git -C "$TEMP_REPO" config user.email "test@test.com"
  git -C "$TEMP_REPO" config user.name "Test"
  # Disable GPG signing in test repos
  git -C "$TEMP_REPO" config commit.gpgsign false
  # Create an initial commit so HEAD exists
  touch "$TEMP_REPO/.gitkeep"
  git -C "$TEMP_REPO" add .gitkeep
  git -C "$TEMP_REPO" commit --quiet -m "initial"
}

# Stage a file with given content in the temp repo.
# Usage: stage_file "path/to/file" "file contents"
stage_file() {
  local filepath="$1"
  local content="${2:-}"
  local dir
  dir="$(dirname "$TEMP_REPO/$filepath")"
  mkdir -p "$dir"
  printf '%s\n' "$content" > "$TEMP_REPO/$filepath"
  git -C "$TEMP_REPO" add "$filepath"
}
