#!/usr/bin/env bash
# Swift checks for the package in the current directory.
#
#   swift.sh format   swift format lint --strict, when the package has a .swift-format
#   swift.sh build    swift build
#   swift.sh test     swift test, when the package has a Tests/ folder
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

case "${1:?usage: swift.sh format|build|test}" in
  format)
    if [ -f .swift-format ]; then
      swift format lint --strict --recursive --parallel .
    else
      echo "No .swift-format configuration; skipped."
    fi
    ;;
  build) swift build ;;
  test)
    if [ -d Tests ]; then
      swift test
    else
      echo "No Tests/ folder; no tests to run."
    fi
    ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
