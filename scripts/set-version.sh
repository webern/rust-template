#!/usr/bin/env bash
# Writes a version into the workspace of the git repository it is run in: the
# version under [workspace.package] in Cargo.toml, which every crate carries,
# the version of each crate of this workspace that [workspace.dependencies]
# names by path, and the same crates in Cargo.lock.
#
# It only writes. Whether the version may be released is for
# scripts/release-plan.sh to say. A tree that is already at the version is left
# as it is, so the jobs of the release workflow can each run this on the commit
# the plan names and end with the same tree.
#
# usage: scripts/set-version.sh <version>
#   version is X.Y.Z or X.Y.Z-rcN, with no leading v

set -euo pipefail

version=${1:?usage: scripts/set-version.sh <version>}

if ! [[ $version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-rc[1-9][0-9]*)?$ ]]; then
    echo "version must be X.Y.Z or X.Y.Z-rcN, with no leading v: $version" >&2
    exit 1
fi

command -v jq >/dev/null 2>&1 || { echo "set-version.sh needs jq" >&2; exit 2; }

# The repository of the current directory, and not the one this file is in: the
# release workflow runs the copy of this script that main has on the tree of
# another commit.
cd "$(git rev-parse --show-toplevel)"

grep -q '^\[workspace\.package\]' Cargo.toml ||
    { echo "no [workspace.package] in Cargo.toml" >&2; exit 2; }

VERSION=$version perl -pi -e '
    $section = $1 if /^\[(.*)\]\s*$/;
    if ($section eq "workspace.package") {
        s/^version(\s*)=(\s*)"[^"]*"/version$1=$2"$ENV{VERSION}"/;
    }
    if ($section eq "workspace.dependencies" && /\bpath\s*=/) {
        s/\bversion(\s*)=(\s*)"[^"]*"/version$1=$2"$ENV{VERSION}"/;
    }
' Cargo.toml

# Cargo.lock records the version of each crate of the workspace.
cargo update --workspace --quiet

# Every crate must be at the version now. One that sets a version of its own is not.
stale=$(cargo metadata --no-deps --format-version=1 --locked |
    jq -r --arg v "$version" '.packages[] | select(.version != $v) | "\(.name) \(.version)"')
if [ -n "$stale" ]; then
    echo "these crates are not at $version; give each \`version.workspace = true\`:" >&2
    echo "$stale" >&2
    exit 1
fi

echo "the workspace is at $version"
