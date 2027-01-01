#!/usr/bin/env bash
# Makes sure the tag of a version is on origin and points at the release commit.
# The release workflow runs it in its privileged job, once every crate of the
# version is on crates.io, so that a tag stands for a release that is published.
#
# The tag is v<version>, annotated. When origin does not have it, this makes it and
# pushes it. When origin has it at the commit given, this leaves it. When origin
# has it at another commit, this fails: a tag is never moved.
#
# usage: scripts/push-release-tag.sh <version> [commit]
#   version is X.Y.Z or X.Y.Z-rcN, with no leading v
#   commit is the release commit; HEAD when left out

set -euo pipefail

version=${1:?usage: scripts/push-release-tag.sh <version> [commit]}
commit=$(git rev-parse --verify "${2:-HEAD}^{commit}")
tag="v$version"

# An annotated tag is listed twice, and the line that ends in ^{} has the commit.
tagged=$(git ls-remote origin "refs/tags/$tag" "refs/tags/$tag^{}" | tail -n 1 | cut -f1)
if [ "$tagged" = "$commit" ]; then
    echo "$tag is already on origin, at $commit"
    exit 0
fi
if [ -n "$tagged" ]; then
    echo "$tag is on origin at $tagged, which is not the release commit $commit" >&2
    exit 1
fi

# A tag of that name in this clone is one origin does not have, so it is replaced.
git tag --force --annotate "$tag" --message "$tag" "$commit" >/dev/null
git push origin "refs/tags/$tag"
echo "pushed $tag, at $commit"
