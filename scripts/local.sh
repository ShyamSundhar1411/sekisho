#!/usr/bin/env bash
# Run sekisho's checks on your machine, from the root of your repository:
#
#   git clone https://github.com/ShyamSundhar1411/sekisho ~/.sekisho
#   ~/.sekisho/scripts/local.sh                  # every check that applies
#   ~/.sekisho/scripts/local.sh secrets python   # only these groups
#
# Groups: hygiene secrets dependencies sast workflows pre-commit python go rust
# node java dotnet ruby php elixir swift cmake dart.
# The same SEKISHO_* variables the scripts read in CI apply here, for example
# SEKISHO_EXCLUDE=$'docs\nvendor'. Pinned tools are verified and cached in
# ~/.cache/sekisho. Python checks run on one interpreter (the newest in
# python-versions, or SEKISHO_PYTHON) and create .venv like uv sync does; Go
# and every other language use the toolchains on your PATH, and a group whose
# toolchain is missing is skipped.
set -uo pipefail

checks="$(cd "$(dirname "${BASH_SOURCE[0]}")/checks" && pwd)"
scripts="$(dirname "$checks")"

if ! root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
  echo "Run this inside a git repository." >&2
  exit 2
fi
cd "$root" || exit 2

for tool in python3 uv; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "sekisho needs $tool on PATH." >&2
    exit 2
  fi
done

groups=("$@")
wanted() {
  local group
  if [ "${#groups[@]}" -eq 0 ]; then return 0; fi
  for group in "${groups[@]}"; do
    if [ "$group" = "$1" ]; then return 0; fi
  done
  return 1
}

# One line per step: group, label, directory, script, step, then VAR=value pairs.
plan="$(SEKISHO_PYTHON_LOCAL="${SEKISHO_PYTHON:-}" python3 - "$scripts/detect.py" <<'EOF'
import json, os, runpy, sys
detect = runpy.run_path(sys.argv[1])
workdir = os.environ.get("SEKISHO_WORKDIR") or "."
exclude = [p for p in os.environ.get("SEKISHO_EXCLUDE", "").splitlines() if p.strip()]
versions = json.loads(os.environ.get("SEKISHO_PYTHON_VERSIONS") or '["3.11", "3.12", "3.13", "3.14"]')
found = detect["detect"](workdir, exclude, [str(v) for v in versions])
local_python = os.environ.get("SEKISHO_PYTHON_LOCAL")

def line(group, label, directory, script, step="", **env):
    pairs = " ".join(f"{k}={str(v).lower() if isinstance(v, bool) else v}" for k, v in env.items())
    print("\t".join([group, label, directory, script, step, pairs]))

for check in ("hygiene", "secrets", "dependencies", "sast", "workflows"):
    line(check, check, ".", f"{check}.sh")
if found["pre-commit"]:
    line("pre-commit", "pre-commit", ".", "pre-commit.sh")
built = {p["dir"] for p in found["python-build"]}
for p in found["python-lint"]:
    d = p["dir"]
    env = dict(SEKISHO_PYTHON=local_python or p["python"], SEKISHO_MANAGER=p["manager"],
               SEKISHO_LOCKED=p["locked"], SEKISHO_WORKSPACE=p["workspace"])
    if p["ruff"]:
        line("python", f"ruff ({d})", d, "python.sh", "ruff")
    line("python", f"install ({d})", d, "python.sh", "env", **env)
    if p["mypy"]:
        line("python", f"mypy ({d})", d, "python.sh", "mypy", **env)
    line("python", f"pytest ({d})", d, "python.sh", "test", **env)
    if d in built:
        line("python", f"build ({d})", d, "python.sh", "build", SEKISHO_PYTHON=env["SEKISHO_PYTHON"])
for m in found["go"]:
    for step in ("fmt", "vet", "lint", "vuln", "test", "build"):
        line("go", f"go {step} ({m['dir']})", m["dir"], "go.sh", step)
for c in found["rust"]:
    for step in ("fmt", "clippy", "test", "build"):
        line("rust", f"cargo {step} ({c['dir']})", c["dir"], "rust.sh", step, SEKISHO_LOCKED=c["locked"])
steps = {
    "node": ("install", "lint", "format", "typecheck", "test", "build"),
    "java": ("build",),
    "dotnet": ("restore", "format", "build", "test"),
    "ruby": ("install", "lint", "test"),
    "php": ("install", "syntax", "lint", "analyse", "test"),
    "elixir": ("install", "format", "compile", "lint", "test"),
    "swift": ("format", "build", "test"),
    "cmake": ("format", "build", "test"),
    "dart": ("install", "format", "analyze", "test"),
}
for lang, names in steps.items():
    for p in found[lang]:
        env = {}
        if lang == "node":
            env = dict(SEKISHO_NODE_MANAGER=p["manager"], SEKISHO_LOCKED=p["locked"])
        elif lang == "java":
            env = dict(SEKISHO_JAVA_TOOL=p["tool"])
        elif lang == "dotnet" and p["target"]:
            env = dict(SEKISHO_DOTNET_TARGET=p["target"])
        elif lang == "dart":
            env = dict(SEKISHO_FLUTTER=p["flutter"])
        for step in names:
            line(lang, f"{lang} {step} ({p['dir']})", p["dir"], f"{lang}.sh", step, **env)
EOF
)" || exit 2

results=()
failed=0
while IFS=$'\t' read -r group label dir script step pairs; do
  wanted "$group" || continue
  case "$group" in
    go) tool=go ;;
    rust) tool=cargo ;;
    node) tool=node ;;
    java) if [[ "$pairs" == *gradle* ]]; then tool=gradle; else tool=mvn; fi ;;
    dotnet) tool=dotnet ;;
    ruby) tool=bundle ;;
    php) tool=composer ;;
    elixir) tool=mix ;;
    swift) tool=swift ;;
    cmake) tool=cmake ;;
    dart) if [[ "$pairs" == *SEKISHO_FLUTTER=true* ]]; then tool=flutter; else tool=dart; fi ;;
    *) tool="" ;;
  esac
  # A wrapper script in the project stands in for an installed Gradle or Maven.
  if [ "$tool" = gradle ] && [ -f "$dir/gradlew" ]; then tool=""; fi
  if [ "$tool" = mvn ] && [ -f "$dir/mvnw" ]; then tool=""; fi
  if [ -n "$tool" ] && ! command -v "$tool" >/dev/null 2>&1; then
    results+=("skip  $label ($tool is not installed)")
    continue
  fi
  printf '\n\033[1m=== %s\033[0m\n' "$label"
  read -ra assignments <<<"$pairs"
  if (cd "$dir" && env ${assignments[@]+"${assignments[@]}"} bash "$checks/$script" ${step:+"$step"}); then
    results+=("pass  $label")
  else
    results+=("FAIL  $label")
    failed=1
  fi
done <<<"$plan"

printf '\n\033[1m=== sekisho\033[0m\n'
if [ "${#results[@]}" -eq 0 ]; then
  echo "Nothing to run for: ${groups[*]}"
  exit 2
fi
printf '%s\n' "${results[@]}"
exit "$failed"
