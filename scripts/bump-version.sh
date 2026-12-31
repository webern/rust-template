#!/usr/bin/env bash
# Sets the version of the workspace, which every crate in it carries, to the
# one given: in Cargo.toml and in Cargo.lock. The bump-version workflow runs it
# to make the change that a release is cut from.
#
# The version must be the next one. After v1.3.1 that is 1.3.2, 1.4.0 or 2.0.0;
# anything else skips a release or goes backwards, and is refused. The last
# release is the highest v tag without a suffix, so the clone needs its tags.
# Before the first tag any version is accepted.
#
# A version may carry a suffix, 1.4.0-rc1 say, for a prerelease or any other
# reason. Its X.Y.Z is held to the same rule, and the suffix is not compared
# with anything, so 1.4.0-rc1, 1.4.0-rc2 and then 1.4.0 all follow v1.3.1.
#
# usage: scripts/bump-version.sh <version>
#   version is X.Y.Z or X.Y.Z-suffix, with no leading v

set -euo pipefail

version=${1:?usage: scripts/bump-version.sh <version>}

if ! [[ $version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "version must be X.Y.Z or X.Y.Z-suffix, with no leading v: $version" >&2
    exit 1
fi

command -v jq >/dev/null 2>&1 || { echo "bump-version.sh needs jq" >&2; exit 2; }

cd "$(dirname "$0")/.."

last=$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | grep -Ev -- '-' | head -n 1 || true)
if [ -n "$last" ]; then
    IFS=. read -r major minor patch <<<"${last#v}"
    case "${version%%-*}" in
        "$major.$minor.$((patch + 1))" | "$major.$((minor + 1)).0" | "$((major + 1)).0.0") ;;
        *)
            echo "$version does not follow $last: the next version is" \
                "$major.$minor.$((patch + 1)), $major.$((minor + 1)).0 or $((major + 1)).0.0," \
                "with or without a suffix" >&2
            exit 1
            ;;
    esac
fi

current=$(awk -F'"' '/^\[/ { in_package = ($0 == "[workspace.package]") }
    in_package && /^version[[:space:]]*=/ { print $2; exit }' Cargo.toml)
[ -n "$current" ] || { echo "no version under [workspace.package] in Cargo.toml" >&2; exit 2; }

if [ "$current" = "$version" ]; then
    echo "the workspace is already at $version" >&2
    exit 1
fi

# The workspace version, and the version of each crate of this workspace that
# [workspace.dependencies] names by path, which must match it to be published.
CURRENT=$current VERSION=$version perl -pi -e '
    $section = $1 if /^\[(.*)\]\s*$/;
    if ($section eq "workspace.package") {
        s/^version(\s*)=(\s*)"\Q$ENV{CURRENT}\E"/version$1=$2"$ENV{VERSION}"/;
    }
    if ($section eq "workspace.dependencies" && /\bpath\s*=/) {
        s/\bversion(\s*)=(\s*)"\Q$ENV{CURRENT}\E"/version$1=$2"$ENV{VERSION}"/;
    }
' Cargo.toml

# Cargo.lock records the version of each crate of the workspace.
cargo update --workspace --quiet

# Every crate must have moved. One that sets a version of its own did not.
stale=$(cargo metadata --no-deps --format-version=1 --locked |
    jq -r --arg v "$version" '.packages[] | select(.version != $v) | "\(.name) \(.version)"')
if [ -n "$stale" ]; then
    echo "these crates are not at $version; give each \`version.workspace = true\`:" >&2
    echo "$stale" >&2
    exit 1
fi

echo "the workspace is at $version"
