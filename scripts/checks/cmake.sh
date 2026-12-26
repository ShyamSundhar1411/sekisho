#!/usr/bin/env bash
# C and C++ checks for the CMake project in the current directory.
#
#   cmake.sh format   clang-format --dry-run --Werror, when the project has a .clang-format
#   cmake.sh build    configure and build (Release) outside the source tree
#   cmake.sh test     ctest over that build
#
#   SEKISHO_CMAKE_ARGS   extra arguments for the configure step, e.g. -DBUILD_TESTING=ON
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Outside the source tree, and the same folder for every step of a run.
slug="$(printf '%s' "$PWD" | cksum | cut -d' ' -f1)"
build="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sekisho-cmake-$slug"

case "${1:?usage: cmake.sh format|build|test}" in
  format)
    if [ ! -f .clang-format ]; then
      echo "No .clang-format configuration; skipped."
      exit 0
    fi
    files=()
    while IFS= read -r -d '' file; do files+=("$file"); done < <(
      git ls-files -z -- '*.c' '*.h' '*.cc' '*.cpp' '*.cxx' '*.hh' '*.hpp' '*.hxx' ':!:third_party/**' ':!:vendor/**'
    )
    if [ "${#files[@]}" -eq 0 ]; then exit 0; fi
    clang-format --dry-run --Werror "${files[@]}"
    ;;
  build)
    read -ra extra <<<"${SEKISHO_CMAKE_ARGS:-}"
    cmake -S . -B "$build" -DCMAKE_BUILD_TYPE=Release ${extra[@]+"${extra[@]}"}
    cmake --build "$build" --parallel
    ;;
  test)
    if [ ! -d "$build" ]; then
      echo "Nothing was built; run the build step first." >&2
      exit 1
    fi
    ctest --test-dir "$build" --output-on-failure
    ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
