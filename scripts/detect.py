#!/usr/bin/env python3
"""Find the Python, Go and Rust projects under a directory and print the job
matrices the sekisho workflow runs over.

Projects are found from tracked files (`git ls-files`), so anything ignored by
git (virtualenvs, build output) is never picked up. Configuration comes from
the environment:

    SEKISHO_WORKDIR          directory to search, relative to the repo root (".")
    SEKISHO_EXCLUDE          newline-separated globs of project paths to skip
    SEKISHO_PYTHON_VERSIONS  JSON list of Python versions to test ('["3.12"]')

Results are written to $GITHUB_OUTPUT when set, and always printed.
"""

from __future__ import annotations

import configparser
import fnmatch
import json
import os
import re
import subprocess
import sys
import tomllib
from pathlib import PurePosixPath

SKIP_PARTS = {"testdata", "node_modules", "vendor"}


# --- version specifiers -----------------------------------------------------

_CLAUSE = re.compile(r"^\s*(~=|===|==|!=|<=|>=|<|>)\s*([0-9]+(?:\.[0-9]+)*)(\.\*)?\s*$")


def _parts(version: str) -> tuple[int, ...]:
    return tuple(int(p) for p in version.split("."))


def _pad(version: tuple[int, ...], size: int = 3) -> tuple[int, ...]:
    return version + (0,) * (size - len(version))


def satisfies(minor: str, specifier: str) -> bool:
    """Whether some release of Python `minor` ("3.12") meets `specifier`
    (">=3.11,<4"). A bound like ">=3.11.4" is met by 3.11, since 3.11.4 is a
    release of it; "<3.11.4" is met too, by 3.11.0."""
    major_minor = _parts(minor)[:2]
    lowest = _pad(major_minor + (0,))
    highest = _pad(major_minor + (10_000,))
    for clause in filter(None, (c.strip() for c in specifier.split(","))):
        match = _CLAUSE.match(clause)
        if not match:
            continue  # something we do not understand: do not filter on it
        op, raw, wildcard = match.groups()
        target = _pad(_parts(raw))
        if wildcard or op in {"==", "===", "!="} and len(_parts(raw)) <= 2:
            prefix = _parts(raw)
            inside = major_minor[: len(prefix)] == prefix[:2] if len(prefix) >= 2 else major_minor[0] == prefix[0]
            ok = inside if op in {"==", "==="} else not inside
        elif op in {"==", "==="}:
            ok = lowest <= target <= highest
        elif op == "!=":
            ok = True  # one excluded patch release never rules out a minor
        elif op == ">=":
            ok = highest >= target
        elif op == ">":
            ok = highest > target
        elif op == "<=":
            ok = lowest <= target
        elif op == "<":
            ok = lowest < target
        else:  # ~=
            parts = _parts(raw)
            upper = parts[:-1]
            upper = upper[:-1] + (upper[-1] + 1,)
            ok = highest >= target and lowest < _pad(upper)
        if not ok:
            return False
    return True


def poetry_python(constraint: str) -> str:
    """Translate a poetry python constraint ("^3.10", "~3.11", ">=3.9,<4")."""
    out = []
    for clause in filter(None, (c.strip() for c in constraint.split(","))):
        if clause.startswith("^"):
            parts = _parts(clause[1:])
            out.append(f">={clause[1:]}")
            out.append(f"<{parts[0] + 1}" if parts[0] else f"<0.{parts[1] + 1}")
        elif clause.startswith("~") and not clause.startswith("~="):
            parts = _parts(clause[1:])
            out.append(f">={clause[1:]}")
            out.append(f"<{parts[0]}.{parts[1] + 1}" if len(parts) > 1 else f"<{parts[0] + 1}")
        else:
            out.append(clause)
    return ",".join(out)


# --- project discovery ------------------------------------------------------


def tracked_files(root: str) -> list[str]:
    try:
        out = subprocess.run(
            ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", root],
            check=True,
            capture_output=True,
        ).stdout
        return [f for f in out.decode().split("\0") if f]
    except (OSError, subprocess.CalledProcessError):
        found = []
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if not d.startswith(".")]
            found += [os.path.relpath(os.path.join(dirpath, f)) for f in filenames]
        return found


def excluded(path: str, patterns: list[str]) -> bool:
    for pattern in patterns:
        pattern = pattern.strip().rstrip("/")
        if pattern.startswith("./"):
            pattern = pattern[2:]
        if pattern and (fnmatch.fnmatch(path, pattern) or fnmatch.fnmatch(path, pattern + "/*")):
            return True
    return False


def skipped(path: str) -> bool:
    parts = PurePosixPath(path).parts
    return any(p in SKIP_PARTS or (p.startswith(".") and p not in {".", ".."}) for p in parts)


def load_toml(path: str) -> dict:
    try:
        with open(path, "rb") as fh:
            return tomllib.load(fh)
    except (OSError, tomllib.TOMLDecodeError) as exc:
        print(f"::warning file={path}::could not read: {exc}", file=sys.stderr)
        return {}


def under(path: str, parent: str) -> bool:
    return parent == "." or path == parent or path.startswith(parent + "/")


def mypy_config(directory: str, pyproject: dict) -> dict | None:
    """The project's [mypy] settings, or None when mypy is not configured."""
    if "mypy" in pyproject.get("tool", {}):
        return pyproject["tool"]["mypy"]
    for name in ("mypy.ini", ".mypy.ini", "setup.cfg"):
        path = os.path.join(directory, name)
        if os.path.isfile(path):
            parser = configparser.ConfigParser()
            try:
                parser.read(path, encoding="utf-8")
            except configparser.Error:
                continue
            if parser.has_section("mypy"):
                return dict(parser["mypy"])
    return None


def mypy_targets(directory: str, config: dict) -> list[str]:
    """What to pass mypy: nothing when the config names its files, else src/ or the project."""
    if config.get("files") or config.get("packages") or config.get("modules"):
        return []
    return ["src"] if os.path.isdir(os.path.join(directory, "src")) else ["."]


def detect(workdir: str, exclude: list[str], python_versions: list[str], repo_root: str = ".") -> dict:
    workdir = os.path.normpath(workdir)
    files = tracked_files(workdir)
    manifests: dict[str, list[str]] = {"pyproject.toml": [], "go.mod": [], "Cargo.toml": []}
    for f in files:
        name = PurePosixPath(f).name
        directory = str(PurePosixPath(f).parent) or "."
        if name in manifests and not skipped(directory) and not excluded(directory, exclude):
            manifests[name].append(directory)

    precommit = os.path.isfile(os.path.join(repo_root, ".pre-commit-config.yaml"))

    # Python: a pyproject.toml with a [project] or [tool.poetry] table. Members of
    # a uv workspace are covered by the workspace root.
    python, python_matrix, python_lint, python_build = [], [], [], []
    tables = {d: load_toml(os.path.join(d, "pyproject.toml")) for d in sorted(manifests["pyproject.toml"])}
    workspaces = [d for d, t in tables.items() if "workspace" in t.get("tool", {}).get("uv", {})]
    for directory, table in tables.items():
        project = table.get("project")
        poetry = table.get("tool", {}).get("poetry")
        if project is None and poetry is None:
            continue  # tool configuration only, not a package
        if any(w != directory and under(directory, w) for w in workspaces):
            continue
        if project is not None:
            requires = project.get("requires-python", "")
        else:
            requires = poetry_python(poetry.get("dependencies", {}).get("python", ""))
        versions = [v for v in python_versions if satisfies(v, requires)] if requires else list(python_versions)
        if not versions:
            print(
                f"::warning file={directory}/pyproject.toml::requires-python {requires!r} excludes every "
                f"version in python-versions {python_versions}; testing on {python_versions[-1]}",
                file=sys.stderr,
            )
            versions = python_versions[-1:]
        lock = os.path.isfile(os.path.join(directory, "uv.lock"))
        entry = {
            "dir": directory,
            # uv manages projects with a [project] table; others are installed with pip semantics.
            "manager": "uv" if project is not None else "pip",
            "locked": lock and project is not None,
            "workspace": directory in workspaces,
            # A virtual uv project (tool.uv.package = false) is not built or published.
            "package": project is None or table.get("tool", {}).get("uv", {}).get("package", True) is not False,
            "build-python": versions[-1],
        }
        python.append(entry)
        if entry["package"]:
            python_build.append(entry)
        python_matrix += [{**entry, "python": v} for v in versions]
        ruff = not precommit
        config = mypy_config(directory, table)
        if ruff or config is not None:
            python_lint.append(
                {
                    **entry,
                    "python": versions[-1],
                    "ruff": ruff,
                    "mypy": config is not None,
                    "mypy-targets": " ".join(mypy_targets(directory, config or {})),
                }
            )

    go = [
        {"dir": d, "sum": os.path.isfile(os.path.join(d, "go.sum"))}
        for d in sorted(manifests["go.mod"])
    ]

    # Rust: workspace roots and standalone crates; workspace members are covered by the root.
    cargo = {d: load_toml(os.path.join(d, "Cargo.toml")) for d in sorted(manifests["Cargo.toml"])}
    rust_workspaces = [d for d, t in cargo.items() if "workspace" in t]
    rust = [
        {"dir": d, "locked": os.path.isfile(os.path.join(d, "Cargo.lock"))}
        for d in cargo
        if not any(w != d and under(d, w) for w in rust_workspaces)
    ]

    return {
        "python": python,
        "python-matrix": python_matrix,
        "python-lint": python_lint,
        "python-build": python_build,
        "go": go,
        "rust": rust,
        "pre-commit": precommit,
    }


def main() -> None:
    workdir = os.environ.get("SEKISHO_WORKDIR") or "."
    exclude = [p for p in os.environ.get("SEKISHO_EXCLUDE", "").splitlines() if p.strip()]
    raw_versions = os.environ.get("SEKISHO_PYTHON_VERSIONS") or '["3.11", "3.12", "3.13", "3.14"]'
    try:
        python_versions = [str(v) for v in json.loads(raw_versions)]
    except json.JSONDecodeError:
        sys.exit(f"::error::python-versions must be a JSON list such as [\"3.12\", \"3.13\"], got {raw_versions!r}")
    if not python_versions:
        sys.exit("::error::python-versions is empty")

    result = detect(workdir, exclude, python_versions)
    summary = []
    for key in ("python", "go", "rust"):
        dirs = ", ".join(p["dir"] for p in result[key]) or "none"
        summary.append(f"{key}: {dirs}")
    summary.append(f"pre-commit config: {'yes' if result['pre-commit'] else 'no'}")
    print("\n".join(summary))

    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as fh:
            for key, value in result.items():
                fh.write(f"{key}={json.dumps(value, separators=(',', ':'))}\n")
    else:
        print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
