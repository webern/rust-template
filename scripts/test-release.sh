#!/usr/bin/env bash
# Tests the scripts of the release workflow: release-plan.sh, set-version.sh,
# push-release-commit.sh and push-release-tag.sh. `make test-release` runs it.
#
# Each case builds a small repository under a temporary directory: a bare
# repository that stands for origin, and a clone of it that holds a cargo
# workspace of three crates, one of which is not published. crates.io and the
# GitHub API are directories of files, which the plan reads through file://
# URLs. Nothing outside the temporary directory is read or changed, and cargo
# is kept off the network.
#
# A case sets the repository up, runs the plan, and says what the plan must
# print or why it must refuse. Every case runs, and the script fails at the end
# if any did.
#
# usage: scripts/test-release.sh

# No -e: a case that fails must not stop the ones after it.
set -uo pipefail

scripts=$(cd "$(dirname "$0")" && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT

# The developer's git configuration, such as commit signing, stays out of the
# repositories made here.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.invalid
export GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.invalid
export CARGO_NET_OFFLINE=true
export GITHUB_REPOSITORY=owner/fixture
export RELEASE_CRATES_API="file://$root/crates-api"
export RELEASE_CRATES_STATIC="file://$root/crates-static"
export RELEASE_GITHUB_API="file://$root/github"
unset GITHUB_ACTIONS GITHUB_STEP_SUMMARY GH_TOKEN GITHUB_TOKEN

work="$root/work"
failed=0
passed=0
name=""

# ---------------------------------------------------------------------------
# Making repositories and releases

# The workspace every repository starts from, at version 0.0.0, made once.
make_template() {
    local crate
    mkdir -p "$root/template"
    cd "$root/template" || exit 2
    cat >Cargo.toml <<'EOF'
[workspace]
members = ["crates/fixture", "crates/fixture-internal", "crates/fixture-storage"]
resolver = "3"

[workspace.package]
version = "0.0.0"
edition = "2024"

[workspace.dependencies]
fixture-storage = { path = "crates/fixture-storage", version = "0.0.0" }
EOF
    for crate in fixture fixture-internal fixture-storage; do
        mkdir -p "crates/$crate/src"
        : >"crates/$crate/src/lib.rs"
        printf '[package]\nname = "%s"\nversion.workspace = true\nedition.workspace = true\n' \
            "$crate" >"crates/$crate/Cargo.toml"
    done
    printf 'publish = false\n' >>crates/fixture-internal/Cargo.toml
    printf '\n[dependencies]\nfixture-storage.workspace = true\n' >>crates/fixture/Cargo.toml
    cargo generate-lockfile --quiet || exit 2
}

# Starts a case from nothing: an origin whose main has one commit, a clone of
# it, and a crates.io and a GitHub that are empty.
new_repo() {
    cd "$root" || exit 2
    rm -rf "$root/origin.git" "$work" "$root/runner" "$root/crates-api" "$root/crates-static" "$root/github"
    git init --quiet --bare -b main "$root/origin.git"
    cp -R "$root/template" "$work"
    cd "$work" || exit 2
    git init --quiet -b main
    git add -A
    git commit --quiet -m "initial"
    git remote add origin "$root/origin.git"
    git push --quiet origin main
}

# Prints the commit at the head of a branch of origin.
head_of() {
    git -C "$work" ls-remote origin "refs/heads/$1" | cut -f1
}

# Adds a commit to a branch of origin, as a merged pull request would.
commit_on() {
    cd "$work" || exit 2
    git fetch --quiet origin
    git checkout --quiet -B "$1" "origin/$1"
    echo "$RANDOM" >>notes
    git add -A
    git commit --quiet -m "${2:-a change}"
    git push --quiet origin "$1"
}

# Creates a branch of origin at a commit.
branch_at() {
    git -C "$work" push --quiet origin "$2:refs/heads/$1"
}

# Puts a crate on the crates.io of the test, as packaged from a commit.
fake_publish() {
    local crate=$1 version=$2 commit=$3 dir="$root/package/$1-$2"
    mkdir -p "$dir" "$root/crates-api/$crate" "$root/crates-static/$crate"
    printf '{"git":{"sha1":"%s"},"path_in_vcs":"crates/%s"}\n' "$commit" "$crate" >"$dir/.cargo_vcs_info.json"
    tar -C "$root/package" -czf "$root/crates-static/$crate/$crate-$version.crate" "$crate-$version"
    : >"$root/crates-api/$crate/$version"
}

# Publishes the GitHub release of a version on the GitHub of the test.
fake_github_release() {
    mkdir -p "$root/github/repos/$GITHUB_REPOSITORY/releases/tags"
    : >"$root/github/repos/$GITHUB_REPOSITORY/releases/tags/v$1"
}

# Writes a version into the tree of the clone without cargo, which is faster
# than set-version.sh, and commits it with the subject given.
write_version() {
    local old
    old=$(sed -n 's/^version = "\(.*\)"$/\1/p' Cargo.toml | head -n 1)
    OLD=$old NEW=$1 perl -pi -e 's/"\Q$ENV{OLD}\E"/"$ENV{NEW}"/' Cargo.toml Cargo.lock
    git add -A
    git commit --quiet -m "$2"
}

# Makes a whole release of a version from the head of a branch, by hand: the
# release commit, the tag, both crates and the GitHub release. It sets up the
# history a case starts from; release_until is the one that runs the scripts.
released() {
    local version=$1 branch=${2:-main} commit
    cd "$work" || exit 2
    git fetch --quiet origin
    git checkout --quiet -B "$branch" "origin/$branch"
    write_version "$version" "chore: release $version"
    commit=$(git rev-parse HEAD)
    git tag --annotate "v$version" --message "v$version"
    git push --quiet origin "$branch" "v$version"
    fake_publish fixture-storage "$version" "$commit"
    fake_publish fixture "$version" "$commit"
    fake_github_release "$version"
}

# Runs the plan in the clone with the arguments given. Leaves its output in
# $root/out, what it said in $root/err and its exit status in $status.
plan() {
    status=0
    (cd "$work" && "$scripts/release-plan.sh" "$@") >"$root/out" 2>"$root/err" || status=$?
}

# Prints the value the last plan gave a key.
value() {
    sed -n "s/^$1=//p" "$root/out"
}

# Does what the privileged job of the workflow does, with the real scripts, in
# a new clone, and stops after the step named: bump, crate1, crates, tag or
# all. The arguments after that go to the plan. Returns 1 when a step fails.
release_until() {
    local version=$1 stop=$2 tree commit
    shift 2
    plan "$version" "$@"
    [ "$status" -eq 0 ] || return 1
    cd "$root" || exit 2
    rm -rf "$root/runner"
    git clone --quiet "$root/origin.git" "$root/runner"
    cd "$root/runner" || exit 2
    git checkout --quiet --detach "$(value checkout_sha)"
    "$scripts/set-version.sh" "$version" >/dev/null || return 1
    git add -A
    tree=$(git write-tree)
    "$scripts/push-release-commit.sh" "$version" "$(value branch)" "$tree" >/dev/null 2>&1 || return 1
    commit=$(git rev-parse HEAD)
    [ "$stop" != bump ] || return 0
    fake_publish fixture-storage "$version" "$commit"
    [ "$stop" != crate1 ] || return 0
    fake_publish fixture "$version" "$commit"
    [ "$stop" != crates ] || return 0
    "$scripts/push-release-tag.sh" "$version" >/dev/null 2>&1 || return 1
    [ "$stop" != tag ] || return 0
    fake_github_release "$version"
}

# ---------------------------------------------------------------------------
# Saying what must be true

# Names the case that the checks after it belong to.
t() {
    name=$1
}

pass() {
    passed=$((passed + 1))
}

fail() {
    failed=$((failed + 1))
    echo "FAILED: $name: $1" >&2
    if [ -s "$root/err" ]; then sed 's/^/    /' "$root/err" >&2; fi
}

# The last plan succeeded and printed each key=value given.
plans() {
    local pair
    if [ "$status" -ne 0 ]; then
        fail "the plan exited $status"
        return
    fi
    for pair in "$@"; do
        if ! grep -qxF -- "$pair" "$root/out"; then
            fail "expected $pair, got ${pair%%=*}=$(value "${pair%%=*}")"
            return
        fi
    done
    pass
}

# The last plan refused, and its reason has the text given.
refuses() {
    if [ "$status" -ne 1 ]; then
        fail "expected a refusal, and the plan exited $status"
    elif ! grep -qF -- "$1" "$root/err"; then
        fail "the refusal does not say: $1"
    else
        pass
    fi
}

# The two values are equal.
same() {
    if [ "$1" = "$2" ]; then pass; else fail "expected $2, got $1"; fi
}

# The command given fails.
fails() {
    if "$@" >/dev/null 2>&1; then fail "expected a failure: $*"; else pass; fi
}

make_template

# ---------------------------------------------------------------------------
# Before the first release

new_repo
main=$(head_of main)

t "no tags: any version is accepted on main"
plan 0.3.7
plans mode=fresh branch=main create_branch=false "base_sha=$main" bump_sha= "checkout_sha=$main" \
    push_bump=true "crates_left=fixture fixture-storage" push_tag=true github_release=true \
    main_pr=false prerelease=false tag=v0.3.7

t "no tags: a first candidate is accepted"
plan 1.0.0-rc1
plans mode=fresh branch=main prerelease=true tag=v1.0.0-rc1

t "no tags: a candidate that is not the first is refused"
plan 1.0.0-rc2
refuses "the first candidate of 1.0.0 is 1.0.0-rc1"

t "a version with a leading v, another suffix, or a leading zero is refused"
plan v1.0.0
refuses "the version must be"
plan 1.0.0-beta1
refuses "the version must be"
plan 1.0.0-rc0
refuses "the version must be"
plan 1.02.0
refuses "the version must be"

t "the version Cargo.toml already holds is refused: no release commit set it"
plan 0.0.0
refuses "already holds 0.0.0"

t "only main and release branches can be released"
branch_at feature "$main"
plan 0.0.1 --branch feature
refuses "only main and release branches"

t "a release branch of another line is refused"
plan 0.1.0 --branch release/0.2.x
refuses "0.1.0 belongs to release/0.1.x"

t "a release branch that does not exist, with no sha, is refused"
plan 0.1.0 --branch release/0.1.x
refuses "release/0.1.x does not exist"

t "a sha that is the head of main is a guard"
plan 0.0.1 --sha "$main"
plans mode=fresh branch=main "base_sha=$main"
plan 0.0.1 --branch main --sha "$main"
plans mode=fresh branch=main "base_sha=$main"

t "a sha that is not a full commit id, or not a commit, is refused"
plan 0.0.1 --sha main
refuses "full commit id"
plan 0.0.1 --sha 0123456789012345678901234567890123456789
refuses "no commit"

t "a sha that is not on main is refused"
commit_on feature
plan 0.0.1 --sha "$(head_of feature)"
refuses "is not an older commit of main"

# ---------------------------------------------------------------------------
# A release on main, with the real scripts, step by step

new_repo
main=$(head_of main)

t "a fresh release on main: the release commit is pushed"
release_until 0.0.1 bump || fail "the release stopped early"
bump=$(head_of main)
same "$(git -C "$root/runner" log -1 --format=%s "$bump")" "chore: release 0.0.1"
same "$(git -C "$root/runner" rev-parse "$bump^")" "$main"
same "$(git -C "$root/runner" show "$bump" --format= --name-only | sort | tr '\n' ' ')" "Cargo.lock Cargo.toml "
same "$(grep -c '"0.0.1"' "$root/runner/Cargo.toml")" 2

t "continuation: the release commit is pushed and nothing is published"
plan 0.0.1
plans mode=continue branch=main "base_sha=$main" "bump_sha=$bump" "checkout_sha=$bump" \
    push_bump=false "crates_left=fixture fixture-storage" push_tag=true github_release=true

t "continuation: the sha of the first run, or of the release commit, is accepted"
plan 0.0.1 --sha "$main"
plans mode=continue "bump_sha=$bump"
plan 0.0.1 --branch main --sha "$bump"
plans mode=continue "bump_sha=$bump"

t "continuation: commits after the release commit change nothing"
commit_on main
commit_on main
plan 0.0.1
plans mode=continue "base_sha=$main" "bump_sha=$bump" "checkout_sha=$bump"
plan 0.0.1 --sha "$main"
plans mode=continue "bump_sha=$bump"

t "continuation: another sha, or another branch, is refused"
plan 0.0.1 --sha "$(head_of main)"
refuses "The sha names neither"
branch_at release/0.0.1 "$(head_of main)"
plan 0.0.1 --branch release/0.0.1
plans mode=continue branch=release/0.0.1 "bump_sha=$bump"
git -C "$work" push --quiet origin :refs/heads/release/0.0.1

t "continuation: one crate is published"
release_until 0.0.1 crate1 || fail "the release stopped early"
same "$(head_of main)" "$(git -C "$work" rev-parse origin/main)"
plan 0.0.1
plans mode=continue "bump_sha=$bump" push_bump=false crates_left=fixture push_tag=true

t "continuation: both crates are published and the tag is missing"
release_until 0.0.1 crates || fail "the release stopped early"
plan 0.0.1
plans mode=continue "bump_sha=$bump" crates_left= push_tag=true github_release=true

t "continuation: the tag is pushed and the GitHub release is missing"
release_until 0.0.1 tag || fail "the release stopped early"
same "$(git -C "$work" ls-remote origin 'refs/tags/v0.0.1^{}' | cut -f1)" "$bump"
plan 0.0.1
plans mode=continue crates_left= push_tag=false github_release=true

t "continuation: everything is done"
release_until 0.0.1 all || fail "the release stopped early"
plan 0.0.1
plans mode=done "bump_sha=$bump" push_bump=false crates_left= push_tag=false github_release=false \
    main_pr=false

t "a tag is not moved"
fails "$scripts/push-release-tag.sh" 0.0.1 "$main"

t "the next release on main follows"
plan 0.0.2
plans mode=fresh branch=main "base_sha=$(head_of main)"

# ---------------------------------------------------------------------------
# The states that do not agree

new_repo
release_until 0.0.1 bump || fail "the release stopped early"
bump=$(head_of main)
commit_on main

t "inconsistent: the tag is on another commit"
git -C "$work" tag --annotate v0.0.1 --message v0.0.1 "$(head_of main)"
git -C "$work" push --quiet origin v0.0.1
plan 0.0.1
refuses "v0.0.1 is tagged at $(head_of main), and the release commit on main is $bump"
git -C "$work" push --quiet origin :refs/tags/v0.0.1
git -C "$work" tag --delete v0.0.1 >/dev/null

t "inconsistent: a crate was published from another commit"
fake_publish fixture-storage 0.0.1 "$(head_of main)"
plan 0.0.1
refuses "crates.io has fixture-storage 0.0.1 packaged from $(head_of main)"

t "inconsistent: a crate is published and no branch holds a release commit"
plan 0.0.2
plans mode=fresh
fake_publish fixture 0.0.2 "$(head_of main)"
plan 0.0.2
refuses "crates.io has fixture 0.0.2"

t "inconsistent: a tag exists and no branch holds its release commit"
new_repo
git -C "$work" tag --annotate v0.0.1 --message v0.0.1
git -C "$work" push --quiet origin v0.0.1
plan 0.0.1
refuses "v0.0.1 is tagged at"

t "the release commit is not pushed over a branch that moved"
new_repo
plan 0.0.1
base=$(value base_sha)
git clone --quiet "$root/origin.git" "$root/runner"
commit_on main
moved=$(head_of main)
cd "$root/runner" || exit 2
git checkout --quiet --detach "$base"
"$scripts/set-version.sh" 0.0.1 >/dev/null
fails "$scripts/push-release-commit.sh" 0.0.1 main
same "$(head_of main)" "$moved"

t "the release commit must have the tree that was checked"
new_repo
git clone --quiet "$root/origin.git" "$root/runner"
cd "$root/runner" || exit 2
"$scripts/set-version.sh" 0.0.1 >/dev/null
fails "$scripts/push-release-commit.sh" 0.0.1 main "$(git rev-parse 'HEAD^{tree}')"
same "$(head_of main)" "$(git rev-parse 'HEAD^')"

t "set-version.sh leaves a tree that is at the version as it is"
"$scripts/set-version.sh" 0.0.1 >/dev/null
same "$(git status --porcelain)" ""
fails "$scripts/set-version.sh" 0.0.1-beta

# ---------------------------------------------------------------------------
# What follows what

new_repo
released 0.0.5

t "after 0.0.5: 0.0.6, 0.1.0 and 1.0.0 follow"
for version in 0.0.6 0.1.0 1.0.0 0.0.6-rc1 0.1.0-rc1; do
    plan "$version"
    plans mode=fresh branch=main
done

t "after 0.0.5: a skip or a step back is refused"
for version in 0.0.7 0.2.0 0.1.1 1.0.1 1.1.0 2.0.0 0.0.4 0.0.7-rc1; do
    plan "$version"
    refuses "does not directly follow 0.0.5"
done

t "after 0.0.5: a candidate of it is refused"
plan 0.0.5-rc1
refuses "a released version takes no more candidates"

new_repo
released 0.1.0

t "after 0.1.0: 0.1.1, 0.2.0 and 1.0.0 follow"
for version in 0.1.1 0.2.0 1.0.0; do
    plan "$version"
    plans mode=fresh branch=main
done

t "after 0.1.0: a skip or a step back is refused"
for version in 0.1.2 0.3.0 2.0.0 0.0.9 0.2.1; do
    plan "$version"
    refuses "does not directly follow 0.1.0"
done

new_repo
released 1.2.3

t "after 1.2.3: 1.2.4, 1.3.0 and 2.0.0 follow"
for version in 1.2.4 1.3.0 2.0.0; do
    plan "$version"
    plans mode=fresh branch=main
done

t "after 1.2.3: a skip or a step back is refused"
for version in 1.2.5 1.4.0 3.0.0 1.2.2 1.1.9 0.9.0 2.0.1 2.1.0; do
    plan "$version"
    refuses "does not directly follow 1.2.3"
done

# ---------------------------------------------------------------------------
# Candidates

new_repo
released 0.1.0
released 0.2.0-rc1

t "after -rc1: -rc2 and the final version follow"
plan 0.2.0-rc2
plans mode=fresh branch=main prerelease=true
plan 0.2.0
plans mode=fresh branch=main prerelease=false

t "after -rc1: -rc3 is refused, and -rc1 again is the release that is done"
plan 0.2.0-rc3
refuses "after 0.2.0-rc1 comes 0.2.0-rc2 or 0.2.0"
plan 0.2.0-rc1
plans mode=done

t "a candidate does not count as the latest release"
plan 0.1.1
plans mode=fresh branch=main
plan 0.3.0-rc1
refuses "does not directly follow 0.1.0"

released 0.2.0-rc2
released 0.2.0

t "after the final version: no more candidates of it"
plan 0.2.0-rc3
refuses "a released version takes no more candidates"
plan 0.2.1-rc1
plans mode=fresh branch=main

# ---------------------------------------------------------------------------
# An older commit of main, which gets a release branch

new_repo
released 0.0.4
old=$(head_of main)
commit_on main
commit_on main
main=$(head_of main)

t "an older commit of main creates release/0.0.5"
plan 0.0.5 --sha "$old"
plans mode=fresh branch=release/0.0.5 create_branch=true "base_sha=$old" "checkout_sha=$old" main_pr=true

t "an older commit of main creates release/0.1.x"
plan 0.1.0 --sha "$old"
plans mode=fresh branch=release/0.1.x create_branch=true "base_sha=$old" main_pr=true

t "an older commit of main creates release/1.0.x"
plan 1.0.0-rc1 --sha "$old"
plans mode=fresh branch=release/1.0.x create_branch=true "base_sha=$old" main_pr=true
plan 1.0.0 --branch release/1.0.x --sha "$old"
plans mode=fresh branch=release/1.0.x create_branch=true "base_sha=$old"

t "an older commit of main, with main named, is refused"
plan 0.1.0 --branch main --sha "$old"
refuses "is not the head of main"

t "an older commit of main must hold a version that follows"
plan 0.2.0 --sha "$old"
refuses "does not directly follow 0.0.4"

t "a commit older than the release the version follows is refused"
plan 0.1.0 --sha "$(git -C "$work" rev-parse v0.0.4~1)"
refuses "is older than v0.0.4"

t "the release branch is created at the release commit, and main stays"
release_until 0.1.0 crate1 --sha "$old" || fail "the release stopped early"
bump=$(head_of release/0.1.x)
same "$(git -C "$root/runner" rev-parse "$bump^")" "$old"
same "$(head_of main)" "$main"

t "continuation on the branch that was created, with the inputs of the first run"
plan 0.1.0 --sha "$old"
plans mode=continue branch=release/0.1.x create_branch=false "base_sha=$old" "bump_sha=$bump" \
    push_bump=false crates_left=fixture main_pr=true
plan 0.1.0
plans mode=continue branch=release/0.1.x "bump_sha=$bump"
plan 0.1.0 --branch release/0.1.x --sha "$old"
plans mode=continue branch=release/0.1.x "bump_sha=$bump"

release_until 0.1.0 all || fail "the release stopped early"

t "the release branch exists: an older commit of main is refused"
plan 0.1.1 --sha "$old"
refuses "release/0.1.x exists"

t "the next patch is released from the branch, and not from main, which lacks the tag"
plan 0.1.1
plans mode=fresh branch=release/0.1.x create_branch=false "base_sha=$bump" main_pr=true
plan 0.1.1 --branch main
refuses "does not contain v0.1.0"

t "main starts the next line, though the latest release is on a release branch"
plan 0.2.0
plans mode=fresh branch=main "base_sha=$main" main_pr=false
plan 1.0.0-rc1
plans mode=fresh branch=main

t "a new line from a commit of main older than the branch of the last release is refused"
plan 0.2.0 --sha "$(git -C "$work" rev-parse "$old~1")"
refuses "is older than v0.1.0"

t "a new line from the commit of main the last release grew from, or a later one"
plan 0.2.0 --sha "$old"
plans mode=fresh branch=release/0.2.x create_branch=true "base_sha=$old"
plan 0.2.0 --sha "$(git -C "$work" rev-parse "$main~1")"
plans mode=fresh branch=release/0.2.x create_branch=true

t "candidates stay on the branch the first one was released from"
release_until 0.2.0-rc1 all --sha "$old" || fail "the release stopped early"
plan 0.2.0-rc2
plans mode=fresh branch=release/0.2.x "base_sha=$(head_of release/0.2.x)" main_pr=true
plan 0.2.0 --branch main
refuses "does not contain v0.2.0-rc1"

t "main is not behind once its version is the released one or higher"
cd "$work" || exit 2
git fetch --quiet origin
git checkout --quiet -B main origin/main
write_version 0.2.0-rc2 "chore: set the version of main to 0.2.0-rc2"
git push --quiet origin main
plan 0.2.0-rc2
plans mode=fresh branch=release/0.2.x main_pr=false
release_until 0.2.0-rc2 all || fail "the release stopped early"
plan 0.2.0
plans mode=fresh branch=release/0.2.x main_pr=true

t "the commit that set the version of main is not a release commit"
plan 0.2.0-rc2
plans mode=done branch=release/0.2.x

# ---------------------------------------------------------------------------
# A fix on a release branch while main is ahead

new_repo
released 0.1.0
branch_at release/0.1.x "$(head_of main)"
commit_on main
released 0.2.0
commit_on release/0.1.x "a fix"

t "a fix on a release branch while main is ahead"
plan 0.1.1
plans mode=fresh branch=release/0.1.x create_branch=false "base_sha=$(head_of release/0.1.x)" main_pr=false
plan 0.1.1 --sha "$(head_of release/0.1.x)"
plans mode=fresh branch=release/0.1.x

t "the fix cannot be released from main"
plan 0.1.1 --branch main
refuses "does not directly follow 0.2.0"

t "a sha that is not the head of the release branch is refused"
plan 0.1.1 --branch release/0.1.x --sha "$(git -C "$work" rev-parse v0.1.0)"
refuses "release/0.1.x exists"

t "the release branch takes only the next patch of its line"
plan 0.1.2
refuses "after 0.1.0, the latest release of the line 0.1, comes 0.1.1"

t "the fix is released and the branch takes the next one"
release_until 0.1.1 all || fail "the release stopped early"
plan 0.1.2
plans mode=fresh branch=release/0.1.x
plan 0.2.1
plans mode=fresh branch=main

# ---------------------------------------------------------------------------
# More than one branch

new_repo
released 0.1.0
branch_at release/0.1.x "$(head_of main)"
commit_on main
commit_on release/0.1.x "a fix"

t "a version that main and a release branch can both release is refused"
plan 0.1.1
refuses "can be released from main and from release/0.1.x"

t "naming the branch, or the head of one, settles it"
plan 0.1.1 --branch main
plans mode=fresh branch=main
plan 0.1.1 --branch release/0.1.x
plans mode=fresh branch=release/0.1.x
plan 0.1.1 --sha "$(head_of release/0.1.x)"
plans mode=fresh branch=release/0.1.x
plan 0.1.1 --sha "$(head_of main)"
plans mode=fresh branch=main

t "a release under way on one branch is not started on the other"
release_until 0.1.1 bump --branch release/0.1.x || fail "the release stopped early"
plan 0.1.1
plans mode=continue branch=release/0.1.x
plan 0.1.1 --branch main
refuses "is under way on release/0.1.x"

t "a release branch made by hand at the head of main: its head is a guard"
new_repo
released 0.1.0
commit_on main
branch_at release/0.2.x "$(head_of main)"
commit_on main
plan 0.2.0 --sha "$(head_of release/0.2.x)"
plans mode=fresh branch=release/0.2.x create_branch=false

echo "$passed checks passed, $failed failed"
[ "$failed" -eq 0 ]
