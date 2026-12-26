#!/usr/bin/env bash
# shellcheck disable=SC2329 # cases are called by name, through case_"$name"
# Prove the checks fail: each case builds a throwaway repository with one
# known defect, runs the check script CI runs, and passes only when that
# script exits non-zero and its output names the defect.
#
#   tests/negative.sh            run every case
#   tests/negative.sh go-fmt     run the named cases
#
# Defects are written at run time, so sekisho's own scans never see a fake
# secret or a vulnerable lock file. Needs git, python3, uv, go and cargo;
# osv-scanner and Semgrep need network access.
set -uo pipefail

checks="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts/checks" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
results=()
failed=0

# repo NAME: create and enter a fresh repository for a case.
repo() {
  mkdir "$work/$1"
  cd "$work/$1" || exit 1
  git init -q
  git config user.email negative@sekisho.invalid
  git config user.name "sekisho negative test"
  git config commit.gpgsign false
}

commit() {
  git add -A
  git commit -q -m defect
}

# expect_failure MARKER SCRIPT [ARG...]: run a check outside GitHub's
# environment (no annotations, whole-history scans) and require it to fail
# with MARKER in its output.
expect_failure() {
  local marker="$1" output status=0
  shift
  output="$(env -u GITHUB_ACTIONS -u GITHUB_EVENT_NAME -u GITHUB_STEP_SUMMARY \
    bash "$checks/$1" "${@:2}" 2>&1)" || status=$?
  if [ "$status" -eq 0 ]; then
    echo "$output"
    echo "expected $1 to fail, but it passed"
    return 1
  fi
  if ! grep -qF -- "$marker" <<<"$output"; then
    echo "$output"
    echo "$1 failed, but its output does not mention '$marker'"
    return 1
  fi
}

case_hygiene() {
  repo hygiene
  printf 'trailing  \n' >notes.txt
  commit
  expect_failure "trailing whitespace" hygiene.sh
}

case_secrets() {
  repo secrets
  # A token in GitHub's format, random so no real or reused value is committed.
  token="ghp_$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 36)"
  printf 'token = "%s"\n' "$token" >config.py
  commit
  expect_failure "github-pat" secrets.sh
}

case_dependencies() {
  repo dependencies
  printf 'jinja2==2.4.1\n' >requirements.txt
  commit
  expect_failure "jinja2" dependencies.sh
}

case_sast() {
  repo sast
  printf 'import subprocess\n\nsubprocess.run(input(), shell=True)\n' >run.py
  commit
  expect_failure "subprocess-shell-true" sast.sh
}

case_workflows() {
  repo workflows
  mkdir -p .github/workflows
  # shellcheck disable=SC2016 # the expression is the defect under test
  printf '%s\n' \
    'on: issues' \
    'permissions: {}' \
    'jobs:' \
    '  greet:' \
    '    runs-on: ubuntu-latest' \
    '    steps:' \
    '      - run: echo "${{ github.event.issue.title }}"' >.github/workflows/greet.yml
  commit
  expect_failure "github.event.issue.title" workflows.sh
}

case_pre_commit() {
  repo pre-commit
  printf '%s\n' \
    'repos:' \
    '  - repo: local' \
    '    hooks:' \
    '      - id: no-todo-files' \
    '        name: no TODO files' \
    '        language: fail' \
    '        entry: TODO files are not allowed' \
    '        files: ^TODO$' >.pre-commit-config.yaml
  printf 'later\n' >TODO
  commit
  expect_failure "TODO files are not allowed" pre-commit.sh
}

case_ruff() {
  repo ruff
  printf 'import os\n' >unused.py
  commit
  expect_failure "F401" python.sh ruff
}

case_pytest() {
  repo pytest
  printf '%s\n' \
    '[project]' \
    'name = "negative"' \
    'version = "0"' \
    'requires-python = ">=3.10"' \
    '[dependency-groups]' \
    'dev = ["pytest"]' >pyproject.toml
  mkdir tests
  printf 'def test_fails():\n    assert 1 + 1 == 3\n' >tests/test_math.py
  commit
  bash "$checks/python.sh" env >/dev/null 2>&1 || {
    echo "could not install the project"
    return 1
  }
  expect_failure "FAILED tests/test_math.py::test_fails" python.sh test
}

case_go_fmt() {
  repo go-fmt
  printf 'module example.com/negative\n\ngo 1.22\n' >go.mod
  printf 'package main\nfunc main(){}\n' >main.go
  commit
  expect_failure "main.go" go.sh fmt
}

case_go_vet() {
  repo go-vet
  printf 'module example.com/negative\n\ngo 1.22\n' >go.mod
  printf 'package main\n\nimport "fmt"\n\nfunc main() {\n\tfmt.Printf("%%d\\n", "text")\n}\n' >main.go
  commit
  expect_failure "Printf format %d" go.sh vet
}

case_rust_fmt() {
  repo rust-fmt
  printf '[package]\nname = "negative"\nversion = "0.0.0"\nedition = "2021"\n' >Cargo.toml
  mkdir src
  printf 'fn main(){println!("x");}\n' >src/main.rs
  commit
  expect_failure "Diff in" rust.sh fmt
}

case_rust_clippy() {
  repo rust-clippy
  printf '[package]\nname = "negative"\nversion = "0.0.0"\nedition = "2021"\n' >Cargo.toml
  mkdir src
  printf 'fn main() {\n    let s = String::from("x");\n    println!("{}", s.len() == 0);\n}\n' >src/main.rs
  commit
  expect_failure "is_empty" rust.sh clippy
}

all=(hygiene secrets dependencies sast workflows pre-commit ruff pytest go-fmt go-vet rust-fmt rust-clippy)
selected=("$@")
if [ "${#selected[@]}" -eq 0 ]; then selected=("${all[@]}"); fi

for name in "${selected[@]}"; do
  log="$work/$name.log"
  echo "::group::$name"
  if (case_"${name//-/_}") >"$log" 2>&1; then
    results+=("pass  $name")
  else
    results+=("FAIL  $name")
    failed=1
    cat "$log"
  fi
  echo "::endgroup::"
done

printf '\n'
printf '%s\n' "${results[@]}"
exit "$failed"
