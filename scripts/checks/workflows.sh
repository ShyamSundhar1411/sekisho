#!/usr/bin/env bash
# Lint GitHub Actions workflows with actionlint (and shellcheck, when
# installed) and audit them with zizmor.
#   GH_TOKEN   lets zizmor run its online audits (optional)
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if ! compgen -G ".github/workflows/*.y*ml" >/dev/null; then
  echo "No workflows under .github/workflows; nothing to lint."
  exit 0
fi
need actionlint
need zizmor

status=0
group actionlint
if ! actionlint -color; then
  status=1
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    # shellcheck disable=SC2016 # a Go template, not shell
    actionlint -format '{{range $e := .}}::error file={{$e.Filepath}},line={{$e.Line}},col={{$e.Column}},title=actionlint::{{$e.Message}}{{"\n"}}{{end}}' || true
  fi
fi
endgroup

group zizmor
if ! zizmor --persona=regular .; then
  status=1
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    zizmor --persona=regular --format=github . 2>/dev/null || true
  fi
fi
endgroup
exit "$status"
