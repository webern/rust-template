#!/usr/bin/env bash
# Plans a release: given the inputs of the release workflow, it decides whether
# the version may be released, from which branch and commit, and what is left to
# do, or it refuses and says why. It fetches from origin and otherwise only
# reads: the branches, the tags and every server are left as they were. The
# release workflow runs it first and acts on what it prints, and it
# runs the same on a laptop, in any clone whose remote `origin` is the repository.
#
# The version
#
# A version is X.Y.Z, or a candidate of one, X.Y.Z-rcN. A release line is the
# whole version while it is 0.0.N, and the first two numbers after that: 0.0.5,
# 0.1 and 1.0 are lines. The branch of a line is release/0.0.5, release/0.1.x or
# release/1.0.x. Releases are read from the tags of origin that are named v and
# a version.
#
# A new release must directly follow an earlier one. After a.b.c come a.b.(c+1),
# a.(b+1).0 and (a+1).0.0. On main, and for the first release of a line, that
# earlier release is the latest final release of all. On the branch of a line
# that has a final release, it is the latest of that line, and only its next
# patch follows. Candidates count up from -rc1, then comes the final version,
# and a released version takes no more candidates. Before the first final
# release any version is accepted.
#
# The commit must also contain the release it follows. When both are in one
# line, the tag of that release is an ancestor of the commit. When the version
# starts a new line, the earlier release may sit on the branch of its line,
# which main never merges; then the commit must contain the commit of main
# that the earlier release grew from.
#
# The branch and the commit
#
# Only main and the branch of the version's line can be released. With no
# branch named, the one of the two that the version can be released from is
# used, and the plan refuses when that is neither or both. With no sha, the
# commit is the head of the branch. A sha that is the head of the branch names
# the same commit, and guards against a head that moved. A sha that is an older commit of
# main, with main not named as the branch, asks for the branch of the line to
# be created there; that is refused when the branch exists.
#
# A release that is already under way
#
# The release commit of a version is the commit of the branch, following first
# parents, in which the workspace version became that version, and whose subject
# is `chore: release <version>`. When a branch holds it, the plan is to finish
# that release from that commit, whatever has been committed after it. The
# state must then agree: the tag is absent or points at the release commit, and
# each crate that crates.io has at the version was packaged from it, which the
# .cargo_vcs_info.json in the published crate file tells.
#
# Output
#
# Standard output is lines of key=value, fit for $GITHUB_OUTPUT:
#
#   version          the version
#   tag              its tag, v<version>
#   prerelease       true for a candidate
#   branch           the branch that is released
#   create_branch    true when the branch does not exist and is to be created
#   base_sha         the commit the release commit is made on
#   bump_sha         the release commit, when the branch holds it; empty otherwise
#   checkout_sha     bump_sha when there is one, base_sha otherwise
#   mode             fresh, continue (a release under way), or done (nothing is left)
#   push_bump        true when the release commit is still to be made and pushed
#   crates_left      the crates still to be published, separated by spaces
#   push_tag         true when the tag is still to be pushed
#   github_release   true when the GitHub release is still to be published
#   main_pr          true when the branch is not main and main's version is lower
#
# The same plan in words, and every refusal, go to standard error. The exit
# status is 0 for a plan, 1 for a refusal, and 2 when the plan could not be
# worked out, such as when a server did not answer.
#
# Environment, all optional; the tests set the three URLs to directories of files:
#
#   RELEASE_CRATES_API     answers <crate>/<version> when crates.io has that version;
#                          default https://crates.io/api/v1/crates
#   RELEASE_CRATES_STATIC  serves <crate>/<crate>-<version>.crate;
#                          default https://static.crates.io/crates
#   RELEASE_GITHUB_API     default https://api.github.com
#   GITHUB_REPOSITORY      owner/name; default, what the URL of origin says
#   GH_TOKEN               sent to the GitHub API when set, as is GITHUB_TOKEN
#
# usage: scripts/release-plan.sh <version> [--branch <branch>] [--sha <sha>]
#   version is X.Y.Z or X.Y.Z-rcN, with no leading v
#   branch is main or the branch of the version's line; empty is the same as absent
#   sha is a full commit id; empty is the same as absent

set -euo pipefail

usage='usage: scripts/release-plan.sh <version> [--branch <branch>] [--sha <sha>]'

main=main
crates_api=${RELEASE_CRATES_API:-https://crates.io/api/v1/crates}
crates_static=${RELEASE_CRATES_STATIC:-https://static.crates.io/crates}
github_api=${RELEASE_GITHUB_API:-https://api.github.com}

# A refusal: the inputs or the state of the repository do not allow the release.
refuse() {
    if [ "${GITHUB_ACTIONS:-}" = true ]; then echo "::error::$*" >&2; fi
    echo "refused: $*" >&2
    exit 1
}

# The plan could not be worked out, for a reason that is not the release's.
trouble() {
    echo "release-plan.sh: $*" >&2
    exit 2
}

version=${1:?$usage}
shift
branch_in=""
sha_in=""
while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || trouble "$usage"
    case $1 in
        --branch) branch_in=$2 ;;
        --sha) sha_in=$2 ;;
        *) trouble "$usage" ;;
    esac
    shift 2
done

for tool in git curl jq cargo tar; do
    command -v "$tool" >/dev/null 2>&1 || trouble "needs $tool"
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# ---------------------------------------------------------------------------
# Versions and lines

version_re='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-rc([1-9][0-9]*))?$'

# Splits a version into v_major, v_minor, v_patch and v_rc. v_rc is the N of
# -rcN, and empty for a final version.
split() {
    [[ $1 =~ $version_re ]] || return 1
    v_major=${BASH_REMATCH[1]}
    v_minor=${BASH_REMATCH[2]}
    v_patch=${BASH_REMATCH[3]}
    v_rc=${BASH_REMATCH[5]}
}

# Prints the release line of a version.
line_of() {
    split "$1"
    if [ "$v_major" = 0 ] && [ "$v_minor" = 0 ]; then
        echo "0.0.$v_patch"
    else
        echo "$v_major.$v_minor"
    fi
}

# Prints the three versions that directly follow a final version.
nexts() {
    split "$1"
    echo "$v_major.$v_minor.$((v_patch + 1)) $v_major.$((v_minor + 1)).0 $((v_major + 1)).0.0"
}

# Prints a string that sorts as the version does, a final version after its candidates.
rank() {
    split "$1" || trouble "cannot read the version $1"
    printf '%09d%09d%09d%09d\n' "$v_major" "$v_minor" "$v_patch" "${v_rc:-999999999}"
}

split "$version" || refuse "the version must be X.Y.Z or X.Y.Z-rcN, with no leading v: $version"
core="$v_major.$v_minor.$v_patch"
rc=$v_rc
line=$(line_of "$version")
case $line in
    0.0.*) line_branch="release/$line" ;;
    *) line_branch="release/$line.x" ;;
esac

if [ -n "$branch_in" ] && [ "$branch_in" != "$main" ] && [ "$branch_in" != "$line_branch" ]; then
    case $branch_in in
        release/*) refuse "$version belongs to $line_branch, not to $branch_in" ;;
        *) refuse "only $main and release branches can be released, and $branch_in is neither" ;;
    esac
fi

# ---------------------------------------------------------------------------
# The branches and tags of origin

git rev-parse --git-dir >/dev/null 2>&1 || trouble "run it inside a clone of the repository"
if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
    trouble "the clone is shallow, and the plan reads the whole history"
fi

# The fetch brings the commits. The branch heads and tags themselves are read
# from origin, so a stale or local branch or tag of this clone is not counted.
git fetch --quiet --tags origin || trouble "could not fetch from origin"
git ls-remote origin >"$tmp/refs" || trouble "could not list the branches and tags of origin"

# Prints the commit at the head of a branch of origin, or nothing.
head_of() {
    awk -F'\t' -v ref="refs/heads/$1" '$2 == ref { print $1 }' "$tmp/refs"
}

# One line for each release tag: the version, then the commit. An annotated tag
# is listed twice, and the line that ends in ^{} has the commit.
awk -F'\t' '
    $2 ~ /^refs\/tags\/v/ {
        name = substr($2, 12)
        if (name ~ /\^\{\}$/) { sub(/\^\{\}$/, "", name); peeled[name] = $1 }
        else plain[name] = $1
    }
    END { for (name in plain) print name, (name in peeled ? peeled[name] : plain[name]) }
' "$tmp/refs" | grep -E "^${version_re:1:${#version_re}-2} [0-9a-f]+\$" >"$tmp/tags" || true

# The final releases, oldest first.
grep -v -- '-rc' "$tmp/tags" | cut -d' ' -f1 | sort -t. -k1,1n -k2,2n -k3,3n >"$tmp/finals" || true

# Prints the commit a version is tagged at, or nothing.
tag_commit() {
    awk -v v="$1" '$1 == v { print $2 }' "$tmp/tags"
}

# Prints the latest final release of the line of the version being planned, or nothing.
latest_in_line() {
    local final found=""
    while read -r final; do
        if [ "$(line_of "$final")" = "$line" ]; then found=$final; fi
    done <"$tmp/finals"
    echo "$found"
}

# Prints the highest N for which the version being planned has a candidate -rcN tagged.
max_rc() {
    awk -v prefix="$core-rc" '
        index($1, prefix) == 1 { n = substr($1, length(prefix) + 1) + 0; if (n > max) max = n }
        END { if (max) print max }
    ' "$tmp/tags"
}

# Prints the workspace version that Cargo.toml holds in a commit, or nothing.
version_at() {
    git show "$1:Cargo.toml" 2>/dev/null | awk -F'"' '
        /^\[/ { in_package = ($0 == "[workspace.package]") }
        in_package && /^version[[:space:]]*=/ { print $2; exit }
    ' || true
}

# Prints the newest commit, following first parents from the commit given, in
# which the workspace version became the version being planned. Does not print
# anything when there is no such commit.
#
# Only the commits that changed a line of Cargo.toml starting with `version`
# are looked at, which leaves out the many that change a dependency.
find_bump() {
    local commit parent
    for commit in $(git log --no-patch --first-parent --diff-merges=first-parent --format=%H \
        -G '^version[[:space:]]*=' "$1" -- Cargo.toml); do
        [ "$(version_at "$commit")" = "$version" ] || continue
        parent=$(git rev-parse --verify --quiet "$commit^" || true)
        if [ -z "$parent" ] || [ "$(version_at "$parent")" != "$version" ]; then
            echo "$commit"
            return
        fi
    done
}

# ---------------------------------------------------------------------------
# The rules

# Says whether the version may be released as a new release from a commit.
# The first argument is true for main and false for the branch of the line.
# Returns 0 when it may. Otherwise returns 1 and leaves the reason in `why`.
may_follow() {
    local on_main=$1 commit=$2 latest in_line max tagged want pred="" pred_commit fork
    why=""

    if [ "$(version_at "$commit")" = "$version" ]; then
        why="Cargo.toml there already holds $version, set by a commit that is not a release commit"
        return 1
    fi

    tagged=$(tag_commit "$core")
    if [ -n "$tagged" ] && [ -n "$rc" ]; then
        why="$core is released, and a released version takes no more candidates"
        return 1
    fi
    if [ -z "$tagged" ]; then tagged=$(tag_commit "$version"); fi
    if [ -n "$tagged" ]; then
        why="v$version is tagged at $tagged, and that is not a release commit of this branch"
        return 1
    fi

    max=$(max_rc)
    if [ -n "$rc" ] && [ -z "$max" ] && [ "$rc" != 1 ]; then
        why="the first candidate of $core is $core-rc1"
        return 1
    fi
    if [ -n "$rc" ] && [ -n "$max" ] && [ "$rc" != "$((max + 1))" ]; then
        why="after $core-rc$max comes $core-rc$((max + 1)) or $core"
        return 1
    fi

    latest=$(tail -n 1 "$tmp/finals")
    if [ -n "$latest" ]; then
        in_line=$(latest_in_line)
        if [ "$on_main" = true ] || [ -z "$in_line" ]; then
            case " $(nexts "$latest") " in
                *" $core "*) ;;
                *)
                    why="$core does not directly follow $latest, the latest release: what follows is $(nexts "$latest")"
                    return 1
                    ;;
            esac
            pred=$latest
        else
            split "$in_line"
            want="$v_major.$v_minor.$((v_patch + 1))"
            if [ "$core" != "$want" ]; then
                why="after $in_line, the latest release of the line $line, comes $want"
                return 1
            fi
            pred=$in_line
        fi
    fi
    if [ -n "$max" ]; then pred="$core-rc$max"; fi

    if [ -n "$pred" ]; then
        pred_commit=$(tag_commit "$pred")
        if [ "$(line_of "$pred")" = "$line" ]; then
            if ! git merge-base --is-ancestor "$pred_commit" "$commit"; then
                why="the commit does not contain v$pred, the release that $version follows"
                return 1
            fi
        else
            fork=$(git merge-base "$pred_commit" "$main_head" || true)
            if [ -z "$fork" ] || ! git merge-base --is-ancestor "$fork" "$commit"; then
                why="the commit is older than v$pred, the release that $version follows"
                return 1
            fi
        fi
    fi
    return 0
}

# Looks at one branch: its name, then the commit at its head. Sets ev_kind to
# `continue` when the branch holds the release commit, which it leaves in
# ev_bump; to `fresh` when the version may be released from the head; and to
# `invalid` otherwise, with the reason in ev_why.
evaluate() {
    local on_main=false commit
    if [ "$1" = "$main" ]; then on_main=true; fi
    ev_bump=""
    ev_why=""
    commit=$(find_bump "$2")
    if [ -n "$commit" ] && [ "$(git log -1 --format=%s "$commit")" = "chore: release $version" ]; then
        ev_kind="continue"
        ev_bump=$commit
    elif may_follow "$on_main" "$2"; then
        ev_kind=fresh
    else
        ev_kind=invalid
        ev_why=$why
    fi
}

# ---------------------------------------------------------------------------
# The branch and the commit

main_head=$(head_of "$main")
[ -n "$main_head" ] || trouble "origin has no branch $main"
line_head=$(head_of "$line_branch")

if [ -n "$sha_in" ]; then
    [[ $sha_in =~ ^[0-9a-f]{40}$ ]] || refuse "the sha must be a full commit id, 40 characters: $sha_in"
    git cat-file -e "$sha_in^{commit}" 2>/dev/null || refuse "the repository has no commit $sha_in"
fi

evaluate "$main" "$main_head"
main_kind=$ev_kind main_bump=$ev_bump main_why=$ev_why
line_kind=absent line_bump="" line_why=""
if [ -n "$line_head" ]; then
    evaluate "$line_branch" "$line_head"
    line_kind=$ev_kind line_bump=$ev_bump line_why=$ev_why
fi

branch=""
bump=""
base=""
create_branch=false

# A branch that holds the release commit comes first: the release is under way there.
if [ "$main_kind" = continue ] && [ "$line_kind" = continue ] && [ "$main_bump" != "$line_bump" ]; then
    refuse "$main and $line_branch each hold a release commit of $version, $main_bump and $line_bump." \
        "One of them must go before this version can be released."
fi
if [ "$line_kind" = continue ] && { [ "$main_kind" != continue ] || [ "$branch_in" = "$line_branch" ]; }; then
    branch=$line_branch bump=$line_bump
elif [ "$main_kind" = continue ]; then
    branch=$main bump=$main_bump
fi

if [ -n "$bump" ]; then
    base=$(git rev-parse --verify --quiet "$bump^") || trouble "the release commit $bump has no parent"
    if [ -n "$branch_in" ] && [ "$branch_in" != "$branch" ]; then
        refuse "the release of $version is under way on $branch, at $bump." \
            "Name that branch, or leave branch empty."
    fi
    if [ -n "$sha_in" ] && [ "$sha_in" != "$bump" ] && [ "$sha_in" != "$base" ]; then
        refuse "the release of $version is under way on $branch: its release commit is $bump, made on $base." \
            "The sha names neither. Leave it empty to finish that release."
    fi
else
    # Whether the sha asks for a new release branch: an older commit of main,
    # when main is not the branch named and the commit is not the head of the
    # branch of the line.
    new_branch=false
    if [ -n "$sha_in" ] && [ "$sha_in" != "$main_head" ] && [ "$branch_in" != "$main" ] &&
        [ "$sha_in" != "$line_head" ] && git merge-base --is-ancestor "$sha_in" "$main_head"; then
        new_branch=true
    fi

    if [ "$new_branch" = true ]; then
        if [ -n "$line_head" ]; then
            refuse "$line_branch exists, so $version is released from it and not from an older commit of $main." \
                "Leave sha empty to release its head, $line_head."
        fi
        may_follow false "$sha_in" ||
            refuse "$version cannot be released from $sha_in on a new $line_branch: $why"
        branch=$line_branch base=$sha_in create_branch=true
    else
        if [ "$branch_in" = "$line_branch" ] && [ -z "$line_head" ]; then
            refuse "$line_branch does not exist. The release creates it when sha names an older commit of $main;" \
                "the head of $main is released from $main."
        fi
        use_main=false
        use_line=false
        if [ "$branch_in" != "$line_branch" ]; then use_main=true; fi
        if [ -n "$line_head" ] && [ "$branch_in" != "$main" ]; then use_line=true; fi
        if [ -n "$sha_in" ]; then
            if [ "$sha_in" != "$main_head" ]; then use_main=false; fi
            if [ "$sha_in" != "$line_head" ]; then use_line=false; fi
            if [ "$use_main" = false ] && [ "$use_line" = false ]; then
                if [ "$branch_in" = "$main" ]; then
                    refuse "$sha_in is not the head of $main, which is $main_head." \
                        "To release an older commit of $main, leave branch empty: the release then creates $line_branch there."
                fi
                refuse "$sha_in is not the head of the branch to release, and is not an older commit of $main"
            fi
        fi

        main_ok=false
        line_ok=false
        if [ "$use_main" = true ] && [ "$main_kind" = fresh ]; then main_ok=true; fi
        if [ "$use_line" = true ] && [ "$line_kind" = fresh ]; then line_ok=true; fi
        if [ "$main_ok" = true ] && [ "$line_ok" = true ]; then
            refuse "$version can be released from $main and from $line_branch. Name one of them as branch."
        fi
        if [ "$main_ok" = true ]; then
            branch=$main base=$main_head
        elif [ "$line_ok" = true ]; then
            branch=$line_branch base=$line_head
        else
            reasons=""
            if [ "$use_main" = true ]; then reasons="from $main, $main_why"; fi
            if [ "$use_line" = true ]; then reasons="${reasons:+$reasons; }from $line_branch, $line_why"; fi
            refuse "$version cannot be released: $reasons"
        fi
    fi
fi

checkout=${bump:-$base}

# ---------------------------------------------------------------------------
# What crates.io, the tags and GitHub already have

# Asks a server for a URL, writes the answer to a file, and prints the status:
# the HTTP status, `000` for a file:// URL that was read, or `curl-N` when curl
# failed with exit status N, which is 37 for a file:// URL with no file. Lines
# of curl configuration are read from standard input.
ask() {
    local status
    status=$(curl -sL -K - -o "$2" -w '%{http_code}' -A release-workflow "$1") || status="curl-$?"
    echo "$status"
}

# The crates of the release, from the manifests of the commit: every crate of
# the workspace that may be published. `publish = false` shows as an empty list.
mkdir "$tmp/tree"
git archive "$checkout" | tar -x -C "$tmp/tree"
crates=$(cd "$tmp/tree" && cargo metadata --no-deps --format-version=1 --locked |
    jq -r '.packages[] | select(.publish == null or (.publish | length) > 0) | .name') ||
    trouble "could not list the crates of $checkout"

crates_left=""
for crate in $crates; do
    status=$(ask "$crates_api/$crate/$version" "$tmp/answer" </dev/null)
    case $status in
        200 | 000) ;;
        404 | curl-37)
            crates_left="${crates_left:+$crates_left }$crate"
            continue
            ;;
        *) trouble "crates.io answered $status when asked for $crate $version" ;;
    esac

    # Published. The crate file says which commit it was packaged from.
    url="$crates_static/$crate/$crate-$version.crate"
    status=$(ask "$url" "$tmp/$crate.crate" </dev/null)
    case $status in
        200 | 000) ;;
        *) trouble "$url answered $status, though crates.io has $crate $version" ;;
    esac
    from=$(tar -xzOf "$tmp/$crate.crate" "$crate-$version/.cargo_vcs_info.json" 2>/dev/null |
        jq -r '.git.sha1 // empty' 2>/dev/null || true)
    if [ -z "$bump" ]; then
        refuse "crates.io has $crate $version, packaged from ${from:-an unknown commit}," \
            "but $branch holds no release commit of $version. This version cannot be released."
    fi
    if [ "$from" != "$bump" ]; then
        refuse "crates.io has $crate $version packaged from ${from:-an unknown commit}," \
            "and the release commit on $branch is $bump. This version cannot be finished; release the next one."
    fi
done

tagged=$(tag_commit "$version")
if [ -n "$tagged" ] && [ "$tagged" != "$bump" ]; then
    refuse "v$version is tagged at $tagged, and the release commit on $branch is $bump."
fi

# GitHub answers for a release that is published, and 404 for a draft, which
# is how the workflow leaves a release whose files are not all uploaded.
github_release=true
if [ -n "$tagged" ]; then
    repository=${GITHUB_REPOSITORY:-}
    if [ -z "$repository" ]; then
        repository=$(git remote get-url origin |
            sed -n -E 's#^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([^/]+/[^/]+)$#\2#p')
        repository=${repository%.git}
        [ -n "$repository" ] || trouble "set GITHUB_REPOSITORY to owner/name: the URL of origin does not say"
    fi
    token=${GH_TOKEN:-${GITHUB_TOKEN:-}}
    url="$github_api/repos/$repository/releases/tags/v$version"
    if [ -n "$token" ]; then
        status=$(ask "$url" "$tmp/answer" <<<"header = \"Authorization: Bearer $token\"")
    else
        status=$(ask "$url" "$tmp/answer" </dev/null)
    fi
    case $status in
        200 | 000) github_release=false ;;
        404 | curl-37) ;;
        *) trouble "GitHub answered $status when asked for the release v$version" ;;
    esac
fi

push_bump=false
push_tag=false
if [ -z "$bump" ]; then push_bump=true; fi
if [ -z "$tagged" ]; then push_tag=true; fi

if [ -z "$bump" ]; then
    mode=fresh
elif [ -z "$crates_left" ] && [ "$push_tag" = false ] && [ "$github_release" = false ]; then
    mode="done"
else
    mode="continue"
fi

prerelease=false
if [ -n "$rc" ]; then prerelease=true; fi

# A release from a branch of a line leaves main behind when main's version is lower.
main_pr=false
main_version=$(version_at "$main_head")
version_rank=$(rank "$version")
main_rank=$(rank "$main_version")
if [ "$branch" != "$main" ] && [[ $version_rank > $main_rank ]]; then
    main_pr=true
fi

# ---------------------------------------------------------------------------
# The plan

{
    case $mode in
        fresh) echo "Release $version from $branch." ;;
        continue) echo "Finish the release of $version on $branch." ;;
        done) echo "$version is released from $branch. Nothing is left to do." ;;
    esac
    if [ "$push_bump" = true ] && [ "$create_branch" = true ]; then
        echo "- To do: make the release commit on $base, a commit of $main, and create $branch at it."
    elif [ "$push_bump" = true ]; then
        echo "- To do: make the release commit on $base and push it to $branch."
    else
        echo "- Done: the release commit $bump is on $branch."
    fi
    if [ "$mode" != "done" ]; then
        if [ -n "$crates_left" ]; then
            echo "- To do: publish on crates.io: $crates_left."
        else
            echo "- Done: every crate is on crates.io."
        fi
        if [ "$push_tag" = true ]; then
            echo "- To do: push the tag v$version."
        else
            echo "- Done: the tag v$version is on the release commit."
        fi
        if [ "$github_release" = true ]; then
            echo "- To do: publish the GitHub release."
        else
            echo "- Done: the GitHub release is published."
        fi
    fi
    if [ "$main_pr" = true ]; then
        echo "- To do: $main is at $main_version, so open a pull request that sets it to $version, unless there is one."
    fi
} >"$tmp/plan"
cat "$tmp/plan" >&2
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$tmp/plan" >>"$GITHUB_STEP_SUMMARY"; fi

cat <<EOF
version=$version
tag=v$version
prerelease=$prerelease
branch=$branch
create_branch=$create_branch
base_sha=$base
bump_sha=$bump
checkout_sha=$checkout
mode=$mode
push_bump=$push_bump
crates_left=$crates_left
push_tag=$push_tag
github_release=$github_release
main_pr=$main_pr
EOF
