#!/usr/bin/env bash
# Dart and Flutter checks for the package in the current directory.
#
#   dart.sh install   dart pub get (flutter pub get for a Flutter package)
#   dart.sh format    dart format --set-exit-if-changed
#   dart.sh analyze   dart analyze (flutter analyze)
#   dart.sh test      dart test (flutter test), when the package has a test/ folder
#
#   SEKISHO_FLUTTER   true for a Flutter package
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if [ "${SEKISHO_FLUTTER:-false}" = true ]; then tool=flutter; else tool=dart; fi

case "${1:?usage: dart.sh install|format|analyze|test}" in
  install) "$tool" pub get ;;
  format) dart format --output=none --set-exit-if-changed . ;;
  analyze) "$tool" analyze ;;
  test)
    if [ -d test ]; then
      "$tool" test
    else
      echo "No test/ folder; no tests to run."
    fi
    ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
