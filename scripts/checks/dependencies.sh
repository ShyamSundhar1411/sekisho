#!/usr/bin/env bash
# Known-vulnerability scan of every lock file with osv-scanner.
#   SEKISHO_WORKDIR   directory to scan (default .)
#   SEKISHO_EXCLUDE   newline-separated globs to skip
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need osv-scanner
work_dir

workdir="${SEKISHO_WORKDIR:-.}"
args=(scan source --recursive)
while IFS= read -r pattern; do
  args+=(--x-exclude "g:$pattern")
done < <(lines "${SEKISHO_EXCLUDE:-}")

status=0
osv-scanner "${args[@]}" "$workdir" || status=$?
if [ "$status" -eq 128 ]; then
  echo "No lock files found under $workdir; nothing to scan."
  exit 0
fi
if [ "$status" -ne 0 ] && [ -n "${GITHUB_ACTIONS:-}" ]; then
  # The table above is for people; a second pass in SARIF feeds the annotations.
  osv-scanner "${args[@]}" --format sarif --output-file "$SEKISHO_WORK/osv.sarif" "$workdir" >/dev/null 2>&1 || true
  annotate "$SEKISHO_WORK/osv.sarif"
fi
exit "$status"
