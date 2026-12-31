#!/usr/bin/env bash
# Checks that the workspace builds on the Rust release that rust-version in
# Cargo.toml names, so the oldest Rust the crates say they support is one they
# build on. rustup installs that release, minimal profile, if this machine
# lacks it. Run by `make check-msrv` and by the msrv job in CI.

set -euo pipefail

cd "$(dirname "$0")/.."

version=$(awk -F'"' '/^rust-version[[:space:]]*=/ { print $2; exit }' Cargo.toml)
[ -n "$version" ] || { echo "check-msrv.sh: no rust-version in Cargo.toml" >&2; exit 2; }

if ! rustup which --toolchain "$version" cargo >/dev/null 2>&1; then
    echo "installing Rust $version"
    rustup toolchain install "$version" --profile minimal
fi

echo "checking on Rust $version"
cargo "+$version" check --locked --workspace --all-features --all-targets
