#!/usr/bin/env bash
# File hygiene over every tracked text file.
#   SEKISHO_EXCLUDE       newline-separated globs to skip
#   SEKISHO_MAX_FILE_KB   largest file allowed, in KiB (default 1024)
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

args=(--max-kb "${SEKISHO_MAX_FILE_KB:-1024}")
while IFS= read -r pattern; do
  args+=(--exclude "$pattern")
done < <(lines "${SEKISHO_EXCLUDE:-}")
python3 "$SEKISHO/scripts/hygiene.py" "${args[@]}"
