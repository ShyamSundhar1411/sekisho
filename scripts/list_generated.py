#!/usr/bin/env python3
"""Print the tracked files .gitattributes marks linguist-generated or
linguist-vendored, one per line. Checks skip these files.

    scripts/list_generated.py [paths ...]
"""

from __future__ import annotations

import subprocess
import sys


def git(*args: str, data: bytes | None = None) -> bytes:
    return subprocess.run(["git", *args], input=data, check=True, capture_output=True).stdout


def generated(files: list[str]) -> set[str]:
    """The subset of `files` whose linguist-generated or linguist-vendored attribute is set."""
    if not files:
        return set()
    out = git("check-attr", "-z", "--stdin", "linguist-generated", "linguist-vendored", data="\0".join(files).encode())
    fields = out.decode().split("\0")
    marked = set()
    for i in range(0, len(fields) - 2, 3):
        path, _attribute, value = fields[i : i + 3]
        if value not in {"unspecified", "unset", "false"}:
            marked.add(path)
    return marked


def tracked(paths: list[str]) -> list[str]:
    return [p for p in git("ls-files", "-z", "--", *paths).decode().split("\0") if p]


if __name__ == "__main__":
    print("\n".join(sorted(generated(tracked(sys.argv[1:] or ["."])))))
