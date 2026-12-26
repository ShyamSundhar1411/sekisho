#!/usr/bin/env bash
# Run the repository's own .pre-commit-config.yaml over every file.
#   SKIP   comma-separated hook ids to skip (pre-commit's own variable)
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if [ ! -f .pre-commit-config.yaml ]; then
  echo "No .pre-commit-config.yaml; nothing to run."
  exit 0
fi
tools_env
"$SEKISHO_TOOLS/bin/pre-commit" run --all-files --show-diff-on-failure --color=always
