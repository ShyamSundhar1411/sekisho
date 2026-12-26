#!/usr/bin/env bash
# Create .venv for the Python project in the current directory.
#
#   PYTHON_VERSION  interpreter to use, e.g. 3.12
#   MANAGER         uv (a [project] table: uv sync) or pip (any other PEP 517 project)
#   LOCKED          true to require uv.lock to be up to date (uv sync --locked)
#   WORKSPACE       true for a uv workspace root (sync every member)
#   SYNC_ARGS       extra arguments for uv sync, e.g. --all-extras
set -euo pipefail

if [ "${MANAGER:-uv}" = uv ]; then
  args=(--python "$PYTHON_VERSION")
  if [ "${LOCKED:-false}" = true ]; then args+=(--locked); fi
  if [ "${WORKSPACE:-false}" = true ]; then args+=(--all-packages); fi
  read -ra extra <<<"${SYNC_ARGS:-}"
  uv sync "${args[@]}" ${extra[@]+"${extra[@]}"}
else
  uv venv --python "$PYTHON_VERSION" .venv
  uv pip install --python .venv -e .
  for file in requirements-dev.txt dev-requirements.txt requirements/dev.txt \
    requirements-test.txt test-requirements.txt requirements/test.txt; do
    if [ -f "$file" ]; then uv pip install --python .venv -r "$file"; fi
  done
fi
