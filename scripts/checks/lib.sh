# shellcheck shell=bash
# Shared helpers for sekisho's check scripts. Source it; do not run it.
#
# Every check runs from the repository root and reads its settings from
# SEKISHO_* environment variables, so the same script serves the CI workflow,
# scripts/local.sh and the self-test. Written for bash 3.2 (macOS) and up.

SEKISHO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export SEKISHO

if [ -n "${RUNNER_TEMP:-}" ]; then
  SEKISHO_BIN="${SEKISHO_BIN:-$RUNNER_TEMP/sekisho-bin}"
else
  SEKISHO_BIN="${SEKISHO_BIN:-${XDG_CACHE_HOME:-$HOME/.cache}/sekisho/bin}"
fi
export SEKISHO_BIN
case ":$PATH:" in
  *":$SEKISHO_BIN:"*) ;;
  *) PATH="$SEKISHO_BIN:$PATH" ;;
esac

# need TOOL: install a tool pinned in tools.lock unless the pinned version is already there.
need() {
  local version
  version="$(awk -v n="$1" '$1 == n { print $2; exit }' "$SEKISHO/tools.lock")"
  if [ -x "$SEKISHO_BIN/$1" ] && [ -f "$SEKISHO_BIN/.$1-$version" ]; then
    return 0
  fi
  bash "$SEKISHO/scripts/install-tool.sh" "$1" "$SEKISHO_BIN" >/dev/null
  touch "$SEKISHO_BIN/.$1-$version"
}

# lines VALUE: print each non-empty line of a newline-separated input.
lines() {
  printf '%s\n' "$1" | while IFS= read -r line; do
    if [ -n "$line" ]; then printf '%s\n' "$line"; fi
  done
}

# annotate FILE...: turn SARIF findings into GitHub annotations (CI only).
annotate() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    python3 "$SEKISHO/scripts/sarif_annotate.py" "$@" || true
  fi
}

# tools_env: sync sekisho's hash-locked Python tools (ruff, mypy, pre-commit, twine).
tools_env() {
  SEKISHO_TOOLS="${SEKISHO_TOOLS:-$(dirname "$SEKISHO_BIN")/sekisho-tools}"
  export SEKISHO_TOOLS
  UV_PROJECT_ENVIRONMENT="$SEKISHO_TOOLS" uv sync --project "$SEKISHO/tools/python" --locked --quiet
}

# work_dir: a scratch directory removed when the script exits.
work_dir() {
  SEKISHO_WORK="$(mktemp -d)"
  trap 'rm -rf "$SEKISHO_WORK"' EXIT
}

# group TITLE / endgroup: fold output in the GitHub log; a heading elsewhere.
group() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::group::$1"; else printf '\n--- %s\n' "$1"; fi
}
endgroup() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::endgroup::"; fi
}
