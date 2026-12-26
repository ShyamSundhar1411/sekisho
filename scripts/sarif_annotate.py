#!/usr/bin/env python3
"""Print SARIF findings as GitHub Actions annotations, so they appear on the
pull request diff without any extra permissions.

    scripts/sarif_annotate.py report.sarif [more.sarif ...]

Paths are made relative to the repository (GITHUB_WORKSPACE or the current
directory). GitHub shows at most 10 error annotations per step, so the first
ones are emitted and the total is reported.
"""

from __future__ import annotations

import json
import os
import sys
from urllib.parse import unquote, urlparse

LIMIT = 50


def relative(uri: str, root: str) -> str:
    path = unquote(urlparse(uri).path) if uri.startswith("file:") else uri
    if os.path.isabs(path):
        path = os.path.relpath(path, root)
    return path.removeprefix("./")


def escape(text: str) -> str:
    """Escape a message for a workflow command."""
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def findings(report: dict, root: str) -> list[tuple[str, int, str, str]]:
    out = []
    for run in report.get("runs", []):
        for result in run.get("results", []):
            rule = result.get("ruleId", "finding")
            message = result.get("message", {}).get("text", rule)
            locations = result.get("locations") or [{}]
            physical = locations[0].get("physicalLocation", {})
            uri = physical.get("artifactLocation", {}).get("uri", "")
            line = physical.get("region", {}).get("startLine", 1)
            out.append((relative(uri, root), int(line), rule, message))
    return out


def main(paths: list[str]) -> int:
    root = os.environ.get("GITHUB_WORKSPACE") or os.getcwd()
    total = 0
    for path in paths:
        try:
            with open(path, encoding="utf-8") as fh:
                report = json.load(fh)
        except (OSError, ValueError) as exc:
            print(f"::warning::could not read SARIF report {path}: {exc}")
            continue
        for file, line, rule, message in findings(report, root):
            total += 1
            if total <= LIMIT:
                props = [f"file={file}", f"line={line}"] if file else []
                props.append(f"title={escape(rule).replace(',', '%2C').replace(':', '%3A')}")
                print(f"::error {','.join(props)}::{escape(message)}")
    if total > LIMIT:
        print(f"::notice::{total} findings; only the first {LIMIT} are annotated.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
