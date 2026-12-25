#!/usr/bin/env python3
"""File hygiene for every tracked text file in the repository.

Checks: merge conflict markers, trailing whitespace, a missing final newline,
mixed line endings, files above a size limit, paths that differ only in case,
and JSON / TOML files that do not parse.

Files git marks `linguist-generated` or `linguist-vendored` in .gitattributes
are skipped, as are paths matching --exclude globs.

    scripts/hygiene.py [--exclude GLOB ...] [--max-kb 1024] [paths ...]
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import subprocess
import sys
import tomllib
from collections import defaultdict
from pathlib import PurePosixPath

LOCKFILES = {
    "Cargo.lock",
    "Gemfile.lock",
    "bun.lock",
    "composer.lock",
    "go.sum",
    "package-lock.json",
    "pdm.lock",
    "pnpm-lock.yaml",
    "poetry.lock",
    "uv.lock",
    "yarn.lock",
}
# JSON with comments, which json.loads rejects.
JSONC = ("tsconfig*.json", "jsconfig*.json", ".vscode/*.json", "*devcontainer.json", ".devcontainer/*.json")
WHITESPACE_EXEMPT = (".patch", ".diff")


def git(*args: str, data: bytes | None = None) -> bytes:
    return subprocess.run(["git", *args], input=data, check=True, capture_output=True).stdout


def tracked(paths: list[str]) -> list[str]:
    return [p for p in git("ls-files", "-z", "--", *paths).decode().split("\0") if p]


def generated(files: list[str]) -> set[str]:
    """Files whose linguist-generated or linguist-vendored attribute is set."""
    if not files:
        return set()
    out = git("check-attr", "-z", "--stdin", "linguist-generated", "linguist-vendored", data="\0".join(files).encode())
    fields = out.decode().split("\0")
    marked = set()
    for i in range(0, len(fields) - 2, 3):
        path, _attr, value = fields[i : i + 3]
        if value not in {"unspecified", "unset", "false"}:
            marked.add(path)
    return marked


def matches(path: str, patterns: list[str]) -> bool:
    for pattern in patterns:
        pattern = pattern.strip().removeprefix("./").rstrip("/")
        if pattern and (fnmatch.fnmatch(path, pattern) or fnmatch.fnmatch(path, pattern + "/*")):
            return True
    return False


class Report:
    def __init__(self) -> None:
        self.count = 0

    def error(self, path: str, message: str, line: int | None = None) -> None:
        self.count += 1
        where = f"file={path}" + (f",line={line}" if line else "")
        print(f"::error {where}::{message}")


def check_text(path: str, data: bytes, report: Report) -> None:
    lines = data.split(b"\n")
    markdown = path.endswith((".md", ".markdown"))
    whitespace = not path.endswith(WHITESPACE_EXEMPT)
    trailing = []
    for number, raw in enumerate(lines, start=1):
        line = raw.removesuffix(b"\r")
        if line.startswith((b"<<<<<<< ", b">>>>>>> ")) or line in {b"<<<<<<<", b">>>>>>>"}:
            report.error(path, "merge conflict marker", number)
        if whitespace and line != line.rstrip(b" \t"):
            stripped = line.rstrip(b" \t")
            # Markdown uses exactly two trailing spaces as a line break.
            if not (markdown and line == stripped + b"  " and stripped):
                trailing.append(number)
    if trailing:
        shown = ", ".join(map(str, trailing[:10])) + (" ..." if len(trailing) > 10 else "")
        report.error(path, f"trailing whitespace on line(s) {shown}", trailing[0])
    if data and not data.endswith(b"\n"):
        report.error(path, "no newline at end of file", len(lines))
    crlf = data.count(b"\r\n")
    if crlf and crlf != data.count(b"\n"):
        report.error(path, "mixed line endings (CRLF and LF)")

    name = PurePosixPath(path).name
    if path.endswith(".json") and not any(fnmatch.fnmatch(path, p) or fnmatch.fnmatch(name, p) for p in JSONC):
        try:
            json.loads(data.decode("utf-8-sig"))
        except (ValueError, UnicodeDecodeError) as exc:
            report.error(path, f"invalid JSON: {exc}")
    if path.endswith(".toml"):
        try:
            tomllib.loads(data.decode("utf-8"))
        except (tomllib.TOMLDecodeError, UnicodeDecodeError) as exc:
            report.error(path, f"invalid TOML: {exc}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="*", default=["."])
    parser.add_argument("--exclude", action="append", default=[], help="glob of paths to skip (repeatable)")
    parser.add_argument("--max-kb", type=int, default=1024, help="largest allowed file in KiB (lock files exempt)")
    args = parser.parse_args(argv)

    files = tracked(args.paths)
    skip = generated(files)
    report = Report()

    by_case: dict[str, set[str]] = defaultdict(set)
    for path in files:
        parts = PurePosixPath(path).parts
        for depth in range(1, len(parts) + 1):
            sub = "/".join(parts[:depth])
            by_case[sub.lower()].add(sub)
    for variants in by_case.values():
        if len(variants) > 1:
            names = sorted(variants)
            report.error(names[0], "paths differ only in case: " + ", ".join(names))

    checked = 0
    for path in files:
        if path in skip or matches(path, args.exclude) or os.path.islink(path) or not os.path.isfile(path):
            continue
        size = os.path.getsize(path)
        if size > args.max_kb * 1024 and PurePosixPath(path).name not in LOCKFILES:
            report.error(path, f"file is {size // 1024} KiB, above the {args.max_kb} KiB limit")
            continue
        with open(path, "rb") as fh:
            data = fh.read()
        if b"\0" in data[:8192]:
            continue  # binary
        checked += 1
        check_text(path, data, report)

    print(f"hygiene: {checked} text files checked, {report.count} problem(s)")
    return 1 if report.count else 0


if __name__ == "__main__":
    sys.exit(main())
