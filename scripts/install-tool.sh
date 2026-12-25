#!/usr/bin/env bash
# Install a tool pinned in tools.lock and check its SHA-256 before use.
#
#   scripts/install-tool.sh <name> [bin-dir]
#
# The binary goes to bin-dir (default: $RUNNER_TEMP/sekisho-bin), which is
# added to $GITHUB_PATH when running in GitHub Actions.
set -euo pipefail

name="${1:?usage: install-tool.sh <name> [bin-dir]}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
lock="$root/tools.lock"
bin="${2:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sekisho-bin}"
mkdir -p "$bin"

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) platform=linux-x64 ;;
  Linux-aarch64 | Linux-arm64) platform=linux-arm64 ;;
  Darwin-x86_64) platform=darwin-x64 ;;
  Darwin-arm64) platform=darwin-arm64 ;;
  *)
    echo "::error::sekisho has no tool pins for $(uname -sm)"
    exit 1
    ;;
esac

entry() { awk -v n="$1" -v p="$2" '$1 == n && $3 == p { print; exit }' "$lock"; }

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

line="$(entry "$name" go)"
if [ -n "$line" ]; then
  read -r _ version _ package _ <<<"$line"
  GOBIN="$bin" go install "$package@v$version"
else
  line="$(entry "$name" "$platform")"
  if [ -z "$line" ]; then
    echo "::error::$name has no pin for $platform in tools.lock"
    exit 1
  fi
  read -r _ version _ url expected <<<"$line"

  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  file="$work/${url##*/}"
  curl --fail --silent --show-error --location --retry 3 --output "$file" "$url"

  actual="$(sha256 "$file")"
  if [ "$actual" != "$expected" ]; then
    echo "::error::$name $version: checksum mismatch (expected $expected, got $actual)"
    exit 1
  fi

  case "$file" in
    *.tar.gz | *.tgz)
      mkdir "$work/x"
      tar -xzf "$file" -C "$work/x"
      src="$(find "$work/x" -type f -name "$name" | head -n 1)"
      ;;
    *) src="$file" ;;
  esac
  if [ -z "$src" ]; then
    echo "::error::$name not found inside ${url##*/}"
    exit 1
  fi
  install -m 0755 "$src" "$bin/$name"
fi

if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$bin" >>"$GITHUB_PATH"
fi
echo "installed $name $version to $bin"
