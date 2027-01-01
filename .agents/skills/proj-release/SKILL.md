---
name: proj-release
description: >
  Use this skill when the owner asks for a release of proj: the version change, its pull request,
  the release workflow, and the check of the result. It needs nothing but gh and curl.
argument-hint: "<version>"
disable-model-invocation: false
user-invocable: true
---
# /proj-release

Releases `<version>` (X.Y.Z, or X.Y.Z-suffix) in the owner's name, using `gh`. Every `gh` command
below needs `--repo webern/proj` (or `GH_REPO=webern/proj`), left out below, except `gh api`, whose
path names the repository. Tags carry a `v`, e.g. `v1.3.1`, while arguments and variables do not:
the same version in `Cargo.toml` is `1.3.1`.

In this skill, `1.3.1` is an example of the current version and `1.4.0` is an example of the version
being released. Actual versions come from the repo and the input.

The workspace has one version, under `[workspace.package]` in the root `Cargo.toml`. Every crate
carries it and they are released together. When one crate of the workspace depends on another,
crates.io takes it only after the one it depends on, so the order matters:
`scripts/publish-crates.sh` leaves it to cargo, and publishes only what is not there yet.

When the owner asks for a release you may run `bump-version`, open the release pull request and
squash merge it once CI is green, and run `release`. Stop and ask when the version skips one, a
workflow refuses the version, CI is red, `verify` or `build` fails, or crates.io authentication
fails.

Do not push, create or move a tag, or run `cargo publish` yourself.

## A run's id

`gh workflow run` may print the run's URL. Either way, take `T` just before the dispatch and keep
its value, and after it list the workflow's runs, newest first, for the run title created after `T`:

```bash
T=$(date -u +%Y-%m-%dT%H:%M:%SZ)
gh run list --workflow <file> --limit 10 --json databaseId,displayTitle,createdAt --jq "[.[] | select(.displayTitle == \"<title>\" and .createdAt >= \"$T\")][0].databaseId // empty"
```

No output means the run is not listed yet: wait a few seconds and repeat until an id prints. Then
`gh run watch <id> --exit-status`.

## 1. Make the version change

First, the version that was released last:

```bash
gh api repos/webern/proj/releases/latest --jq .tag_name
```

A 404 means nothing has been released. If `Cargo.toml` on `main` already holds `<version>`, as it
does for the first release of a new project, there is no change to make: go to step 4 with the SHA
of `main`.

After `v1.3.1`, the versions that do not skip a release are `1.3.2`, `1.4.0` and `2.0.0`. Any other
`<version>` above it skips one: stop and ask whether that is meant, before anything runs. A release
does not go backwards, so a skipped version is gone for good. `scripts/bump-version.sh` refuses a
skip too, so one that gets past this step fails `bump-version` before any branch is pushed.

```bash
gh workflow run bump-version.yml --ref main -f version=1.4.0
```

Find the run titled `bump-version 1.4.0` and watch it. It pushes the branch `release/v1.4.0`. If it
fails tell the owner why. After the cause is gone, dispatch again.

If `release/v1.4.0` exists from an earlier attempt, the run refuses. When its pull request merged,
go to step 3's SHA; otherwise ask the owner to delete the branch.

## 2. Open the pull request

You open it, not the workflow, so that CI runs on it.

```bash
gh pr create --base main --head release/v1.4.0 --title "chore: release 1.4.0" --body "## AI Summary

Sets the version of the workspace to 1.4.0, made by the bump-version workflow.

## Testing

- [x] bump-version: make ci"
gh pr view release/v1.4.0 --json number --jq .number
```

Read `gh pr diff <n>` before the merge. Expect the workspace version in `Cargo.toml`, the version of
any crate of this workspace that `[workspace.dependencies]` names, and the same crates in
`Cargo.lock`; ask about more. A new pull request lists its checks after a few seconds, so repeat
until it does:

```bash
gh pr checks <n> --watch
```

## 3. Merge

Squash with an empty body.

```bash
gh pr merge <n> --squash --subject "chore: release 1.4.0 (#<n>)" --body ""
gh pr view <n> --json mergeCommit --jq .mergeCommit.oid
```

That prints the 40-character SHA to release. Its message holds no `Co-authored-by` line; check with
`gh api repos/webern/proj/commits/<sha> --jq .commit.message`.

## 4. Run the release

```bash
gh workflow run release.yml --ref main -f version=1.4.0 -f sha=<sha>
```

Find the run titled `release 1.4.0` and watch it. It runs `verify`, `build` and `publish`. The last
makes the tag and the GitHub release, then publishes every crate that may be published, through
trusted publishing.

## 5. When a job fails

Read `gh run view <id> --log-failed` and tell the owner.

- `verify` or `build`: nothing was published. After a pull request fixes the cause and merges, run
  step 4 again with the new SHA and the same version.
- `publish`: the tag or release may exist. If "Authenticate with crates.io" failed, an owner action
  is missing (below); do not make a token.
- `publish`, for a cause outside the repo such as a crates.io outage: rerun once it is gone with
  `gh run rerun <id> --failed`.

A rerun of `publish` carries on from where it stopped: it keeps the tag and the release, and
publishes only the crates that are not on crates.io yet. A release that stopped between two crates
leaves one published without the crate that depends on it. That harms no one, but it is not a
finished release, so say so.

A repo defect found after the tag exists ships under the next version: a rerun replays the original
workflow file, and a dispatch of the same version is refused.

## 6. Check the result

```bash
gh run view <id> --json conclusion --jq .conclusion
gh api repos/webern/proj/commits/v1.4.0 --jq .sha
gh release view v1.4.0 --json assets --jq '[.assets[].name]'
curl -s -o /dev/null -w '%{http_code}' -A 'proj-release-skill' https://crates.io/api/v1/crates/<crate>/1.4.0
```

Expect `success`; the tag's SHA equal to the released one (annotated tags too); one archive per
target of the `build` job plus the checksums file; and 200 for each published crate. Do not put an
email address in the User-Agent.

## Owner actions, once

- The environment `release`, with deployment branches limited to `main` and no reviewer.
- On crates.io, for each published crate, a trusted publisher: owner `webern`, repository `proj`,
  workflow `release.yml`, environment `release`.
- crates.io may want a crate's first version published by hand before it accepts a trusted
  publisher for it. If it does, publish a crate after the crates of the workspace it depends on.
