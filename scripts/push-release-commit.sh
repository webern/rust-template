#!/usr/bin/env bash
# Makes sure the release commit of a version is on its branch on origin. The
# release workflow runs it in its privileged job, after scripts/set-version.sh
# has written the version into the tree, and before anything is published.
#
# When the tree has the version change uncommitted, it commits it as
# `chore: release <version>`, the subject by which scripts/release-plan.sh finds
# the commit again. When HEAD is that commit already, as it is when a release
# is being finished, it does not commit. Either way it then checks the commit
# and pushes it unless the branch has it. The push is never forced: origin
# takes it only when the branch is still where the commit was made, or, for a
# branch that does not exist, creates the branch at the commit.
#
# The commit is made with the identity git is configured with, or the one in
# GIT_AUTHOR_NAME and the like.
#
# usage: scripts/push-release-commit.sh <version> <branch> [tree]
#   version is X.Y.Z or X.Y.Z-rcN, with no leading v
#   branch is the branch of origin to push to, with no refs/heads/
#   tree, when given, is the git tree id the commit must have: the one that
#     the checks of the release ran on

set -euo pipefail

usage='usage: scripts/push-release-commit.sh <version> <branch> [tree]'
version=${1:?$usage}
branch=${2:?$usage}
tree=${3:-}

cd "$(git rev-parse --show-toplevel)"

if [ -n "$(git status --porcelain)" ]; then
    git add -A
    git commit --quiet -F - <<MESSAGE
chore: release $version

Sets the version of the workspace to $version. The release workflow made this commit with
scripts/set-version.sh, and releases from it.
MESSAGE
fi

commit=$(git rev-parse HEAD)

subject=$(git log -1 --format=%s)
if [ "$subject" != "chore: release $version" ]; then
    echo "HEAD is not the release commit of $version: its subject is \`$subject\`" >&2
    exit 1
fi

held=$(awk -F'"' '/^\[/ { in_package = ($0 == "[workspace.package]") }
    in_package && /^version[[:space:]]*=/ { print $2; exit }' Cargo.toml)
if [ "$held" != "$version" ]; then
    echo "the release commit holds the version $held, not $version" >&2
    exit 1
fi

if [ -n "$tree" ] && [ "$(git rev-parse 'HEAD^{tree}')" != "$tree" ]; then
    echo "the release commit does not have the tree that was checked, $tree" >&2
    exit 1
fi

head=$(git ls-remote origin "refs/heads/$branch" | cut -f1)
if [ -n "$head" ] && git cat-file -e "$head^{commit}" 2>/dev/null &&
    git merge-base --is-ancestor "$commit" "$head"; then
    echo "$branch already holds the release commit $commit"
    exit 0
fi

git push origin "$commit:refs/heads/$branch"
echo "pushed the release commit $commit to $branch"
