#!/usr/bin/env bash
# Secret scan with gitleaks over the new commits, or the whole history.
#   SEKISHO_FULL_HISTORY   true to always scan every commit
#   GITHUB_EVENT_NAME, SEKISHO_PR_BASE, SEKISHO_PR_HEAD, SEKISHO_PUSH_BEFORE,
#   SEKISHO_PUSH_AFTER     pick the commit range in CI; outside CI the whole
#                          history is scanned
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need gitleaks
work_dir

range=""
if [ "${SEKISHO_FULL_HISTORY:-false}" != true ]; then
  case "${GITHUB_EVENT_NAME:-}" in
    pull_request | pull_request_target)
      range="$SEKISHO_PR_BASE..$SEKISHO_PR_HEAD"
      ;;
    push)
      # A new branch or a force push has no usable "before": scan everything.
      before="${SEKISHO_PUSH_BEFORE:-}"
      if [ -n "$before" ] && [ -n "${before//0/}" ] && git cat-file -e "$before^{commit}" 2>/dev/null; then
        range="$before..$SEKISHO_PUSH_AFTER"
      fi
      ;;
  esac
fi

report="$SEKISHO_WORK/gitleaks.sarif"
status=0
if [ -n "$range" ]; then
  echo "Scanning commits $range"
  gitleaks git --redact --no-banner --verbose --log-opts="$range" \
    --report-format sarif --report-path "$report" . || status=$?
else
  echo "Scanning the full history"
  gitleaks git --redact --no-banner --verbose \
    --report-format sarif --report-path "$report" . || status=$?
fi

if [ "$status" -ne 0 ] && [ -s "$report" ]; then annotate "$report"; fi
exit "$status"
