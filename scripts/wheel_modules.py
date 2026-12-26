#!/usr/bin/env python3
"""Print the top-level modules a wheel installs, one per line.

    scripts/wheel_modules.py dist/example-1.0-py3-none-any.whl

A module is a top-level package directory or a top-level .py / extension
file. Private modules (leading underscore) and metadata directories are
left out.
"""

from __future__ import annotations

import sys
import zipfile
from pathlib import PurePosixPath

EXTENSIONS = (".py", ".so", ".pyd")


def modules(wheel: str) -> list[str]:
    names = set()
    with zipfile.ZipFile(wheel) as archive:
        for entry in archive.namelist():
            parts = PurePosixPath(entry).parts
            top = parts[0]
            if top.endswith((".dist-info", ".data")):
                continue
            if len(parts) > 1:
                if parts[-1] in {"__init__.py"} or len(parts) == 2 and parts[-1].endswith(EXTENSIONS):
                    names.add(top)
                elif len(parts) > 2:
                    names.add(top)  # namespace package without __init__.py
            elif top.endswith(EXTENSIONS):
                names.add(top.split(".", 1)[0])
    return sorted(n for n in names if n.isidentifier() and not n.startswith("_"))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: wheel_modules.py <wheel>")
    for name in modules(sys.argv[1]):
        print(name)
