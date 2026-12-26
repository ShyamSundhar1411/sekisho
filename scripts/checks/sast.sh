#!/usr/bin/env bash
# Static analysis with Semgrep CE: the pinned image when Docker is available,
# otherwise the same Semgrep version through uvx.
#   SEKISHO_WORKDIR          directory to scan (default .)
#   SEKISHO_SEMGREP_CONFIG   space-separated configs (default p/default)
#   SEKISHO_EXCLUDE          newline-separated globs to skip
# Files .gitattributes marks linguist-generated or linguist-vendored are skipped.
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

image="$(awk '/^FROM / { print $2; exit }' "$SEKISHO/tools/semgrep/Dockerfile")"
version="${image#*:}"
version="${version%@*}"
workdir="${SEKISHO_WORKDIR:-.}"
report=".sekisho-semgrep.sarif"
trap 'rm -f "$report"' EXIT

args=(scan --error --metrics=off --disable-version-check --sarif-output="$report")
read -ra configs <<<"${SEKISHO_SEMGREP_CONFIG:-p/default}"
for config in "${configs[@]}"; do args+=(--config "$config"); done
while IFS= read -r pattern; do
  args+=(--exclude "$pattern")
done < <(lines "${SEKISHO_EXCLUDE:-}"; python3 "$SEKISHO/scripts/list_generated.py")
args+=(--exclude "$report")

status=0
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  docker run --rm \
    --volume "$PWD:/src" --workdir /src \
    --env SEMGREP_SEND_METRICS=off --env SEMGREP_ENABLE_VERSION_CHECK=0 \
    "$image" semgrep "${args[@]}" "$workdir" || status=$?
else
  echo "Docker is not running; using semgrep $version through uvx."
  SEMGREP_SEND_METRICS=off SEMGREP_ENABLE_VERSION_CHECK=0 \
    uvx --quiet "semgrep==$version" "${args[@]}" "$workdir" || status=$?
fi

if [ "$status" -ne 0 ] && [ -s "$report" ]; then annotate "$report"; fi
exit "$status"
