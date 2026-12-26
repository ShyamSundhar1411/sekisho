#!/usr/bin/env python3
"""Decide a gate from the results of the jobs it depends on.

Reads the `needs` context as JSON from SEKISHO_NEEDS (pass
`${{ toJSON(needs) }}`). The gate fails when a job failed or was cancelled,
unless it is listed in SEKISHO_ALLOWED_FAILURES, and when a job listed in
SEKISHO_MUST_RUN was skipped. Other skipped jobs pass: checks that do not
apply (no Go code, say) are skipped by design.

Lists are separated by commas, spaces or newlines. A table of the results
goes to the log and, in GitHub Actions, to the run's summary page.
"""

from __future__ import annotations

import json
import os
import re
import sys

ICONS = {"success": "✅", "failure": "❌", "cancelled": "⛔", "skipped": "⏭️"}


def names(value: str) -> set[str]:
    return {n for n in re.split(r"[\s,]+", value) if n}


def decide(needs: dict, allowed_failures: set[str], must_run: set[str]) -> tuple[bool, list[tuple[str, str, str]]]:
    """Return whether the gate passes, and (job, result, verdict) rows."""
    rows = []
    passed = True
    for job in sorted(needs):
        result = needs[job].get("result", "unknown")
        if result in {"failure", "cancelled"}:
            if job in allowed_failures:
                verdict = "allowed to fail"
            else:
                verdict = "blocks"
                passed = False
        elif result == "skipped" and job in must_run:
            verdict = "blocks: must run"
            passed = False
        elif result in {"success", "skipped"}:
            verdict = "ok"
        else:
            verdict = "blocks: unknown result"
            passed = False
        rows.append((job, result, verdict))
    unknown = (allowed_failures | must_run) - set(needs)
    for job in sorted(unknown):
        rows.append((job, "not a dependency", "check the gate's needs list"))
        passed = False
    return passed, rows


def main() -> int:
    try:
        needs = json.loads(os.environ.get("SEKISHO_NEEDS") or "{}")
    except json.JSONDecodeError as exc:
        print(f"::error::SEKISHO_NEEDS is not JSON: {exc}")
        return 1
    if not needs:
        print("::error::The gate has no jobs to check. Pass needs: ${{ toJSON(needs) }}.")
        return 1

    passed, rows = decide(
        needs,
        names(os.environ.get("SEKISHO_ALLOWED_FAILURES", "")),
        names(os.environ.get("SEKISHO_MUST_RUN", "")),
    )

    width = max(len(job) for job, _, _ in rows)
    for job, result, verdict in rows:
        print(f"{job:<{width}}  {result:<16}  {verdict}")

    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        title = os.environ.get("SEKISHO_GATE_TITLE", "gate")
        lines = [
            f"### {title}: {'passed' if passed else 'failed'}",
            "",
            "| Job | Result | |",
            "| --- | --- | --- |",
        ]
        lines += [f"| {job} | {ICONS.get(result, '❔')} {result} | {verdict} |" for job, result, verdict in rows]
        with open(summary, "a", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")

    if not passed:
        print("::error::The gate failed: see the table above.")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
