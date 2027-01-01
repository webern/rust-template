#!/usr/bin/env bash
# Publishes to crates.io every crate of the workspace that may be published and
# is not there yet at the version given. The release workflow runs it once the
# release commit is on its branch, and before the tag is pushed.
#
# A crate can be published only after the crates of this workspace that it
# depends on. cargo works that order out and waits for each crate to be in the
# index before it publishes the next. What cargo does not do is carry on from a
# release that stopped part way: it refuses a crate that is already published.
# So this script leaves those out, and a second run publishes what is left.
#
# usage: scripts/publish-crates.sh <version> [argument for cargo publish]...
#   version is the one every crate carries, with no leading v
#   --dry-run as an argument packages and builds without uploading

set -euo pipefail

version=${1:?usage: scripts/publish-crates.sh <version> [argument for cargo publish]...}
shift

command -v jq >/dev/null 2>&1 || { echo "publish-crates.sh needs jq" >&2; exit 2; }

# The repository of the current directory, and not the one this file is in: the
# release workflow runs the copy of this script that main has on the tree of
# the commit being released.
cd "$(git rev-parse --show-toplevel)"

# `publish = false` shows in the metadata as an empty list.
crates=$(cargo metadata --no-deps --format-version=1 --locked |
    jq -r '.packages[] | select(.publish == null or (.publish | length) > 0) | .name')

excluded=()
left=0
for crate in $crates; do
    # crates.io wants a User-Agent. It answers 200 for a version it has and 404
    # for one it does not. Any other answer says nothing about the crate.
    status=$(curl -s -o /dev/null -w '%{http_code}' -A "release-workflow" \
        "https://crates.io/api/v1/crates/$crate/$version")
    case "$status" in
        200)
            echo "$crate $version is already on crates.io"
            excluded+=(--exclude "$crate")
            ;;
        404)
            left=$((left + 1))
            ;;
        *)
            echo "crates.io answered $status when asked for $crate $version" >&2
            exit 1
            ;;
    esac
done

if [ "$left" -eq 0 ]; then
    echo "every crate is already on crates.io at $version"
    exit 0
fi

# ${excluded[@]+...} because an empty array is unset to the bash of macOS.
cargo publish --workspace --locked ${excluded[@]+"${excluded[@]}"} "$@"
