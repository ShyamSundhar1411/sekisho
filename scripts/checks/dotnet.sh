#!/usr/bin/env bash
# .NET checks for the solution or project in the current directory.
#
#   dotnet.sh restore   dotnet restore
#   dotnet.sh format    dotnet format --verify-no-changes (style from .editorconfig)
#   dotnet.sh build     dotnet build -c Release
#   dotnet.sh test      dotnet test -c Release
#
#   SEKISHO_DOTNET_TARGET   the .sln, .slnx or project file (empty: let dotnet find it)
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

export DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
target=()
if [ -n "${SEKISHO_DOTNET_TARGET:-}" ]; then target=("$SEKISHO_DOTNET_TARGET"); fi

case "${1:?usage: dotnet.sh restore|format|build|test}" in
  restore) dotnet restore ${target[@]+"${target[@]}"} ;;
  format) dotnet format ${target[@]+"${target[@]}"} --verify-no-changes --no-restore --verbosity minimal ;;
  build) dotnet build ${target[@]+"${target[@]}"} --no-restore --configuration Release ;;
  test) dotnet test ${target[@]+"${target[@]}"} --no-restore --configuration Release ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
