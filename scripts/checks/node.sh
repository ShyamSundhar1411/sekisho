#!/usr/bin/env bash
# JavaScript and TypeScript checks for the package in the current directory.
#
#   node.sh install     install from the lock file (npm ci, pnpm/bun --frozen-lockfile, yarn --immutable)
#   node.sh lint        the "lint" script
#   node.sh format      the "format:check" (or "check-format", "prettier:check") script
#   node.sh typecheck   the "typecheck" (or "type-check", "tsc") script, else tsc --noEmit with a tsconfig.json
#   node.sh test        the "test" script
#   node.sh build       the "build" script
#
# A step whose script the package does not define is skipped.
#
#   SEKISHO_NODE_MANAGER   npm, pnpm, yarn or bun (default npm)
#   SEKISHO_LOCKED         true when the package has a lock file
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Node 25 and later no longer bundle corepack, which runs the pnpm or yarn
# version a package pins in its packageManager field.
COREPACK_VERSION=0.37.0
manager="${SEKISHO_NODE_MANAGER:-npm}"
export CI=true COREPACK_ENABLE_DOWNLOAD_PROMPT=0

if ! command -v node >/dev/null 2>&1; then
  echo "node is not installed" >&2
  exit 1
fi

# script NAME...: print the first of the scripts package.json defines.
script() {
  node -e '
    const scripts = require("./package.json").scripts || {};
    const name = process.argv.slice(1).find((n) => typeof scripts[n] === "string");
    // The placeholder "npm init" writes is not a test suite.
    if (name && !/no test specified/.test(scripts[name])) console.log(name);
  ' "$@"
}

run_script() {
  case "$manager" in
    npm) npm run --silent "$1" ;;
    pnpm) pnpm run "$1" ;;
    yarn) yarn run "$1" ;;
    bun) bun run "$1" ;;
  esac
}

exec_bin() {
  case "$manager" in
    npm) npm exec --no -- "$@" ;;
    pnpm) pnpm exec "$@" ;;
    yarn) yarn "$@" ;;
    bun) bun x --no-install "$@" ;;
  esac
}

package_manager() {
  case "$manager" in
    pnpm | yarn)
      if ! command -v corepack >/dev/null 2>&1; then
        npm install --global --no-fund --no-audit "corepack@$COREPACK_VERSION" >/dev/null
      fi
      corepack enable "$manager"
      ;;
    bun)
      if ! command -v bun >/dev/null 2>&1; then
        echo "bun is not installed" >&2
        exit 1
      fi
      ;;
  esac
}

# step TITLE NAME...: run the first defined script among NAME..., or say none is.
step() {
  local title="$1" name
  shift
  name="$(script "$@")"
  if [ -z "$name" ]; then
    echo "No $title script ($*) in package.json; skipped."
    return 0
  fi
  echo "$manager run $name"
  run_script "$name"
}

case "${1:?usage: node.sh install|lint|format|typecheck|test|build}" in
  install)
    package_manager
    locked="${SEKISHO_LOCKED:-false}"
    case "$manager" in
      npm) if [ "$locked" = true ]; then npm ci --no-fund --no-audit; else npm install --no-fund --no-audit; fi ;;
      pnpm) if [ "$locked" = true ]; then pnpm install --frozen-lockfile; else pnpm install; fi ;;
      yarn)
        if [ -f .yarnrc.yml ]; then
          if [ "$locked" = true ]; then yarn install --immutable; else yarn install; fi
        else
          if [ "$locked" = true ]; then yarn install --frozen-lockfile; else yarn install; fi
        fi
        ;;
      bun) if [ "$locked" = true ]; then bun install --frozen-lockfile; else bun install; fi ;;
      *)
        echo "unknown package manager: $manager" >&2
        exit 2
        ;;
    esac
    ;;
  lint) step lint lint ;;
  format) step format format:check check-format prettier:check format-check ;;
  typecheck)
    name="$(script typecheck type-check tsc check-types types)"
    if [ -n "$name" ]; then
      echo "$manager run $name"
      run_script "$name"
    elif [ -f tsconfig.json ] && [ -e node_modules/.bin/tsc ]; then
      echo "tsc --noEmit"
      exec_bin tsc --noEmit
    else
      echo "No typecheck script and no TypeScript project; skipped."
    fi
    ;;
  test) step test test ;;
  build) step build build ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
