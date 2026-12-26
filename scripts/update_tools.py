#!/usr/bin/env python3
"""Regenerate tools.lock: the pinned versions and SHA-256 checksums of the
binary tools sekisho downloads.

    scripts/update_tools.py                  # move every tool to its latest release
    scripts/update_tools.py gitleaks=8.30.1  # pin one tool to a given version

Checksums come from the SHA-256 digest GitHub records for each release asset.
Where the project also publishes a checksums file, the two must agree.
Set GITHUB_TOKEN (or GH_TOKEN) to avoid the anonymous API rate limit.
"""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.request
from pathlib import Path

LOCK = Path(__file__).resolve().parent.parent / "tools.lock"

PLATFORMS = ("linux-x64", "linux-arm64", "darwin-x64", "darwin-arm64")

# name -> (GitHub repo, asset name per platform, checksums file or None).
# {v} is the version without the leading "v".
BINARIES: dict[str, tuple[str, dict[str, str], str | None]] = {
    "actionlint": (
        "rhysd/actionlint",
        {
            "linux-x64": "actionlint_{v}_linux_amd64.tar.gz",
            "linux-arm64": "actionlint_{v}_linux_arm64.tar.gz",
            "darwin-x64": "actionlint_{v}_darwin_amd64.tar.gz",
            "darwin-arm64": "actionlint_{v}_darwin_arm64.tar.gz",
        },
        "actionlint_{v}_checksums.txt",
    ),
    "gitleaks": (
        "gitleaks/gitleaks",
        {
            "linux-x64": "gitleaks_{v}_linux_x64.tar.gz",
            "linux-arm64": "gitleaks_{v}_linux_arm64.tar.gz",
            "darwin-x64": "gitleaks_{v}_darwin_x64.tar.gz",
            "darwin-arm64": "gitleaks_{v}_darwin_arm64.tar.gz",
        },
        "gitleaks_{v}_checksums.txt",
    ),
    "golangci-lint": (
        "golangci/golangci-lint",
        {
            "linux-x64": "golangci-lint-{v}-linux-amd64.tar.gz",
            "linux-arm64": "golangci-lint-{v}-linux-arm64.tar.gz",
            "darwin-x64": "golangci-lint-{v}-darwin-amd64.tar.gz",
            "darwin-arm64": "golangci-lint-{v}-darwin-arm64.tar.gz",
        },
        "golangci-lint-{v}-checksums.txt",
    ),
    "osv-scanner": (
        "google/osv-scanner",
        {
            "linux-x64": "osv-scanner_linux_amd64",
            "linux-arm64": "osv-scanner_linux_arm64",
            "darwin-x64": "osv-scanner_darwin_amd64",
            "darwin-arm64": "osv-scanner_darwin_arm64",
        },
        "osv-scanner_SHA256SUMS",
    ),
    "zizmor": (
        "zizmorcore/zizmor",
        {
            "linux-x64": "zizmor-x86_64-unknown-linux-gnu.tar.gz",
            "linux-arm64": "zizmor-aarch64-unknown-linux-gnu.tar.gz",
            "darwin-x64": "zizmor-x86_64-apple-darwin.tar.gz",
            "darwin-arm64": "zizmor-aarch64-apple-darwin.tar.gz",
        },
        None,
    ),
}

# name -> (Go module, package). `go install` checks these against the Go
# checksum database, so the lock records only the version.
GO_TOOLS: dict[str, tuple[str, str]] = {
    "govulncheck": ("golang.org/x/vuln", "golang.org/x/vuln/cmd/govulncheck"),
}


def fetch(url: str) -> bytes:
    if not url.startswith("https://"):
        sys.exit(f"refusing to fetch a non-HTTPS URL: {url}")
    request = urllib.request.Request(url, headers={"User-Agent": "sekisho-update-tools"})
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token and url.startswith("https://api.github.com/"):
        request.add_header("Authorization", f"Bearer {token}")
    # Only https:// URLs reach here (checked above), so file:// cannot be used.
    with urllib.request.urlopen(request, timeout=60) as response:  # nosemgrep: dynamic-urllib-use-detected
        return response.read()


def release(repo: str, version: str | None) -> dict:
    path = f"tags/v{version}" if version else "latest"
    return json.loads(fetch(f"https://api.github.com/repos/{repo}/releases/{path}"))


def latest_go_version(module: str) -> str:
    data = json.loads(fetch(f"https://proxy.golang.org/{module}/@latest"))
    return data["Version"].lstrip("v")


def current_lock() -> dict[str, str]:
    versions: dict[str, str] = {}
    if LOCK.exists():
        for line in LOCK.read_text().splitlines():
            fields = line.split()
            if fields and not fields[0].startswith("#"):
                versions[fields[0]] = fields[1]
    return versions


def binary_lines(name: str, version: str | None) -> list[str]:
    repo, assets, sums_name = BINARIES[name]
    data = release(repo, version)
    v = data["tag_name"].lstrip("v")
    by_name = {asset["name"]: asset for asset in data["assets"]}

    published: dict[str, str] = {}
    if sums_name:
        sums = fetch(by_name[sums_name.format(v=v)]["browser_download_url"]).decode()
        for line in sums.splitlines():
            parts = line.split()
            if len(parts) == 2:
                published[parts[1].lstrip("*")] = parts[0]

    lines = []
    for platform in PLATFORMS:
        asset = by_name[assets[platform].format(v=v)]
        digest = (asset.get("digest") or "").removeprefix("sha256:")
        if not re.fullmatch(r"[0-9a-f]{64}", digest):
            sys.exit(f"{name}: no SHA-256 digest recorded for {asset['name']}")
        if published and published.get(asset["name"]) != digest:
            sys.exit(f"{name}: checksums file disagrees with GitHub for {asset['name']}")
        lines.append(f"{name} {v} {platform} {asset['browser_download_url']} {digest}")
    return lines


def main(argv: list[str]) -> None:
    wanted = dict(arg.split("=", 1) for arg in argv)
    unknown = set(wanted) - set(BINARIES) - set(GO_TOOLS)
    if unknown:
        sys.exit(f"unknown tools: {', '.join(sorted(unknown))}")
    # With explicit pins, keep the other tools where they are.
    keep = current_lock() if wanted else {}

    out = [
        "# Tools sekisho downloads, with their SHA-256 checksums.",
        "# Regenerate with scripts/update_tools.py; do not edit by hand.",
        "# name version platform url sha256",
    ]
    for name in sorted(BINARIES):
        out += binary_lines(name, wanted.get(name) or keep.get(name))
    out.append("# Go tools: `go install` verifies them against the Go checksum database.")
    for name, (module, package) in sorted(GO_TOOLS.items()):
        version = wanted.get(name) or keep.get(name) or latest_go_version(module)
        out.append(f"{name} {version} go {package} -")
    LOCK.write_text("\n".join(out) + "\n")
    print(f"wrote {LOCK}")


if __name__ == "__main__":
    main(sys.argv[1:])
