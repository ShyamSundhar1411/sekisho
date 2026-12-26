#!/usr/bin/env bash
# Rust checks for the crate or workspace in the current directory.
#
#   rust.sh toolchain   install the toolchain and print its name
#   rust.sh fmt         cargo fmt --all --check
#   rust.sh clippy      cargo clippy --workspace --all-targets -- -D warnings
#   rust.sh test        cargo test --workspace
#   rust.sh build       cargo build --workspace
#
#   SEKISHO_RUST_TOOLCHAIN   toolchain to use; empty means rust-toolchain(.toml), else stable
#   SEKISHO_LOCKED           true to pass --locked (a committed Cargo.lock)
#   SEKISHO_CARGO_ARGS       extra arguments for clippy, test and build (default --all-features)
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

toolchain="${SEKISHO_RUST_TOOLCHAIN:-}"
args=()
if [ "${SEKISHO_LOCKED:-false}" = true ]; then args+=(--locked); fi
read -ra extra <<<"${SEKISHO_CARGO_ARGS---all-features}"
args+=(${extra[@]+"${extra[@]}"})

# cargo with the chosen toolchain (the toolchain file's, when none is given).
run_cargo() {
  if [ -n "$toolchain" ]; then cargo "+$toolchain" "$@"; else cargo "$@"; fi
}

case "${1:?usage: rust.sh toolchain|fmt|clippy|test|build}" in
  toolchain)
    if [ -n "$toolchain" ]; then
      rustup toolchain install "$toolchain" --profile minimal --component rustfmt,clippy --no-self-update >&2
    elif [ -f rust-toolchain.toml ] || [ -f rust-toolchain ]; then
      rustup toolchain install >&2
      toolchain="$(rustup show active-toolchain | cut -d' ' -f1)"
      rustup component add rustfmt clippy --toolchain "$toolchain" >&2
    else
      toolchain=stable
      rustup toolchain install stable --profile minimal --component rustfmt,clippy --no-self-update >&2
    fi
    echo "$toolchain"
    ;;
  fmt) run_cargo fmt --all --check ;;
  clippy) run_cargo clippy --workspace --all-targets ${args[@]+"${args[@]}"} -- -D warnings ;;
  test) run_cargo test --workspace ${args[@]+"${args[@]}"} ;;
  build) run_cargo build --workspace ${args[@]+"${args[@]}"} ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
