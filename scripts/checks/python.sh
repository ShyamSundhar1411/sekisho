#!/usr/bin/env bash
# Python checks for the project in the current directory.
#
#   python.sh ruff     ruff check and ruff format --check
#   python.sh env      create .venv (uv sync, or pip semantics without a [project] table)
#   python.sh mypy     mypy against .venv
#   python.sh test     pytest in .venv
#   python.sh build    sdist and wheel, twine check, clean-virtualenv import
#
#   SEKISHO_PYTHON           interpreter version, e.g. 3.12
#   SEKISHO_MANAGER          uv or pip
#   SEKISHO_LOCKED           true to require an up-to-date uv.lock
#   SEKISHO_WORKSPACE        true for a uv workspace root
#   SEKISHO_SYNC_ARGS        extra uv sync arguments (default --all-extras)
#   SEKISHO_MYPY_TARGETS     what to pass mypy (empty: the config's files)
#   SEKISHO_PYTEST_ARGS      extra pytest arguments
#   SEKISHO_IMPORT_NAMES     modules to import from the wheel (default: all)
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

python="${SEKISHO_PYTHON:-3.12}"

case "${1:?usage: python.sh ruff|env|mypy|test|build}" in
  ruff)
    tools_env
    format=full
    if [ -n "${GITHUB_ACTIONS:-}" ]; then format=github; fi
    status=0
    "$SEKISHO_TOOLS/bin/ruff" check --output-format="$format" . || status=$?
    "$SEKISHO_TOOLS/bin/ruff" format --check --diff . || status=$?
    exit "$status"
    ;;

  env)
    if [ "${SEKISHO_MANAGER:-uv}" = uv ]; then
      args=(--python "$python")
      if [ "${SEKISHO_LOCKED:-false}" = true ]; then args+=(--locked); fi
      if [ "${SEKISHO_WORKSPACE:-false}" = true ]; then args+=(--all-packages); fi
      read -ra extra <<<"${SEKISHO_SYNC_ARGS---all-extras}"
      uv sync "${args[@]}" ${extra[@]+"${extra[@]}"}
    else
      uv venv --python "$python" .venv
      uv pip install --python .venv -e .
      for file in requirements-dev.txt dev-requirements.txt requirements/dev.txt \
        requirements-test.txt test-requirements.txt requirements/test.txt; do
        if [ -f "$file" ]; then uv pip install --python .venv -r "$file"; fi
      done
    fi
    ;;

  mypy)
    read -ra targets <<<"${SEKISHO_MYPY_TARGETS:-}"
    # The project's own mypy when it depends on one, else sekisho's pinned mypy.
    if [ -x .venv/bin/mypy ]; then
      .venv/bin/mypy ${targets[@]+"${targets[@]}"}
    else
      tools_env
      "$SEKISHO_TOOLS/bin/mypy" --python-executable .venv/bin/python --exclude '(^|/)\.venv/' ${targets[@]+"${targets[@]}"}
    fi
    ;;

  test)
    if [ ! -x .venv/bin/pytest ]; then
      echo "pytest is not a dependency of ${PWD##*/}; no tests to run."
      exit 0
    fi
    read -ra args <<<"${SEKISHO_PYTEST_ARGS:-}"
    status=0
    .venv/bin/python -m pytest ${args[@]+"${args[@]}"} || status=$?
    if [ "$status" -eq 5 ]; then
      echo "pytest collected no tests."
      exit 0
    fi
    exit "$status"
    ;;

  build)
    tools_env
    work_dir
    uv build --python "$python" --out-dir "$SEKISHO_WORK/dist"
    "$SEKISHO_TOOLS/bin/twine" check "$SEKISHO_WORK"/dist/*
    wheel="$(find "$SEKISHO_WORK/dist" -name '*.whl' | head -n 1)"
    if [ -z "$wheel" ]; then
      echo "uv build produced no wheel" >&2
      exit 1
    fi
    uv venv --quiet --python "$python" "$SEKISHO_WORK/clean"
    uv pip install --quiet --python "$SEKISHO_WORK/clean" "$wheel"
    names=()
    if [ -n "${SEKISHO_IMPORT_NAMES:-}" ]; then
      read -ra names <<<"$SEKISHO_IMPORT_NAMES"
    else
      while IFS= read -r name; do
        if [ -n "$name" ]; then names+=("$name"); fi
      done < <(python3 "$SEKISHO/scripts/wheel_modules.py" "$wheel")
    fi
    if [ "${#names[@]}" -eq 0 ]; then
      echo "No importable top-level module in ${wheel##*/}."
    fi
    # -I keeps the source tree off sys.path, so only the installed wheel is imported.
    for name in ${names[@]+"${names[@]}"}; do
      echo "import $name"
      (cd "$SEKISHO_WORK" && "$SEKISHO_WORK/clean/bin/python" -I -c \
        'import importlib, sys; importlib.import_module(sys.argv[1])' "$name")
    done
    ;;

  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
