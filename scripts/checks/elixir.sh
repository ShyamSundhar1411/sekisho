#!/usr/bin/env bash
# Elixir checks for the Mix project (or umbrella) in the current directory.
#
#   elixir.sh install   mix deps.get
#   elixir.sh format    mix format --check-formatted
#   elixir.sh compile   mix compile --warnings-as-errors
#   elixir.sh lint      mix credo, when Credo is a dependency
#   elixir.sh test      mix test
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# One build, in the test environment, serves compile, Credo and the tests.
export MIX_ENV=test

case "${1:?usage: elixir.sh install|format|compile|lint|test}" in
  install)
    mix local.hex --force --if-missing >/dev/null
    mix local.rebar --force --if-missing >/dev/null
    mix deps.get
    ;;
  format) mix format --check-formatted ;;
  compile) mix compile --warnings-as-errors ;;
  lint)
    if [ -f mix.lock ] && grep -q '"credo"' mix.lock; then
      mix credo
    else
      echo "Credo is not a dependency; skipped."
    fi
    ;;
  test) mix test ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
