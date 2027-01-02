---
name: proj-release
description: >
  Use this skill when the owner asks for a release of proj: the one dispatch of the release
  workflow, watching it, finishing a release that stopped, and the check of the result. It needs
  nothing but gh and curl.
argument-hint: "<version>"
disable-model-invocation: false
user-invocable: true
---
# /proj-release

Releases `<version>` in the owner's name, using `gh`. Every `gh` command below needs
`--repo webern/proj` (or `GH_REPO=webern/proj`), left out below, except `gh api`, whose
path names the repository. Tags carry a `v`, e.g. `v1.4.0`, while inputs do not: `1.4.0`.

A release is one dispatch of the `release` workflow. The workflow writes the version, checks and
builds, pushes the release commit, publishes the crates, then tags and publishes the GitHub release.
There is no pull request for the version change. Your part is to dispatch it with the right inputs,
watch it, and check the result.

Only the owner may start the workflow, so `gh` must be signed in as the owner. You may dispatch it,
rerun its failed jobs, and dispatch the same version again to finish it. Do not push, create or move
a tag, or run `cargo publish` yourself, and do not push to `main` or a release branch.

## Versions

The workspace has one version, under `[workspace.package]` in the root `Cargo.toml`. Every crate
carries it and they are released together. A version is `X.Y.Z` or a candidate, `X.Y.Z-rcN`.

A release line is the whole version while it is `0.0.N`, and the first two numbers after that. Its
branch is named for it: `release/0.0.5`, `release/0.1.x`, `release/1.0.x`. Most releases come from
`main`. A release branch holds a line that `main` has moved past, or was cut from an older commit
of `main`.

A version must directly follow an earlier release. After `1.3.1` come `1.3.2`, `1.4.0` and `2.0.0`.
On a release branch, only the next patch of its line follows. Candidates count up from `-rc1`, then
comes the final version. `scripts/release-plan.sh` has the rules in full and the workflow refuses
what breaks them, so a wrong version fails in the first job, before anything changes.

## Dispatch

```bash
gh workflow run release.yml --ref main -f version=1.4.0
```

Always `--ref main`, whatever is released: the ref chooses the workflow file, and the inputs choose
what is released.

| input     | meaning                                                                               |
|-----------|---------------------------------------------------------------------------------------|
| `version` | Required, with no leading `v`.                                                        |
| `branch`  | `main` or a release branch. Empty: the one branch the version can be released from.   |
| `sha`     | A full commit id. Empty: the head of the branch.                                      |
| `dry-run` | `true` stops after the checks and the builds, before the first change.                |

Give `sha` the head of the branch when the owner named a commit: the run then refuses if the branch
has moved. Give it an older commit of `main`, with `branch` empty, when the owner wants to release
that commit and leave out what `main` has since: the workflow creates the release branch of the line
there. Name `branch` when the run says the version could come from two branches.

When the owner's wish leaves the inputs in doubt, use `-f dry-run=true` first and read the plan.

## Watch

`gh workflow run` may print the run's URL. Either way, take `T` just before the dispatch, and after
it list the runs, newest first, for the title created after `T`:

```bash
T=$(date -u +%Y-%m-%dT%H:%M:%SZ)
gh run list --workflow release.yml --limit 10 --json databaseId,displayTitle,createdAt --jq "[.[] | select(.displayTitle == \"release 1.4.0\" and .createdAt >= \"$T\")][0].databaseId // empty"
```

No output means the run is not listed yet: wait a few seconds and repeat. A dry run's title ends in
` (dry run)`. Then `gh run watch <id> --exit-status`.

The jobs, in order:

- `plan` decides the branch and the commit and what is left to do, or refuses. The plan is in the
  run's summary.
- `verify` writes the version into the tree and runs `make ci`, `make check-msrv` and
  `make check-publish`.
- `build` makes one archive for each target.
- `publish` pushes the release commit `chore: release 1.4.0` to the branch, publishes the crates,
  pushes the tag, and publishes the GitHub release.
- `main-pr` runs after a release from a release branch, when `main` holds a lower version. It opens
  a pull request from `main-version/1.4.0` that sets the version of `main`.

## When it stops

Read `gh run view <id> --log-failed` and tell the owner what it says.

- `plan` refused. Nothing changed. The refusal says why: the version does not follow, the branch is
  in doubt, the commit is not where it should be, or the state does not agree. Do not work around
  it. Ask the owner.
- `verify` or `build` failed. Nothing changed. After a pull request fixes the cause and merges,
  dispatch the same version again.
- `publish` failed. Some of the release exists. Finish it, as below, once the cause is gone. If
  "Authenticate with crates.io" failed, an owner action is missing; do not make a token.
- `main-pr` failed. The release is complete. A new dispatch of the same version opens the pull
  request and does nothing else.

## Finishing a release

A release that stopped part way is finished by running it again: `gh run rerun <id> --failed`, or a
new dispatch of the same version. A new dispatch is not a duplicate. The plan finds the release
commit on the branch and says what is left, and each step does only that. It uses that commit even
when others were merged after it, publishes only the crates crates.io lacks, and keeps a tag that is
on the release commit. When nothing is left the run says so and succeeds.

A rerun replays the workflow file of its run, and a new dispatch uses the one `main` has now. So a
defect in the workflow is fixed by a pull request and then a new dispatch.

The plan refuses to finish when the state does not agree: the tag is on another commit, or a crate
on crates.io was packaged from another commit. That version is then lost; the owner decides, and
the usual answer is to release the next one. A published crate cannot be taken back.

Until it is finished, a stopped release may leave the release commit on the branch with no tag, or,
in a workspace of several crates, one crate published without another that depends on it. That
harms no one, but say so.

## Check the result

```bash
gh run view <id> --json conclusion --jq .conclusion
gh api repos/webern/proj/commits/v1.4.0 --jq '.sha + " " + .commit.message'
gh release view v1.4.0 --json isDraft,isPrerelease,assets --jq '[.isDraft, .isPrerelease, [.assets[].name]]'
curl -s -o /dev/null -w '%{http_code}' -A 'proj-release-skill' https://crates.io/api/v1/crates/<crate>/1.4.0
```

Expect `success`; the tag on a commit whose message starts `chore: release 1.4.0`; a release that is
not a draft, is a prerelease only for a candidate, and has one archive per target of the `build` job
plus the checksums file; and 200 for each published crate. Do not put an email address in the
User-Agent.

When `main-pr` ran, tell the owner the pull request is open: `gh pr list --head main-version/1.4.0`.
Its CI may wait for the owner's approval, and the owner merges it.

## Owner actions, once

- The environment `release`, with deployment branches limited to `main` and no reviewer.
- A deploy key with write access, whose private half is the secret `RELEASE_DEPLOY_KEY` of that
  environment. The workflow pushes the release commit, a new release branch and the tag with it.
- A branch ruleset on `main` and `release/*` that requires a pull request and blocks force pushes
  and deletion, with deploy keys on its bypass list. If it restricts creations, the bypass covers
  those too.
- A tag ruleset on `v[0-9]*` that restricts creations, updates and deletions, with deploy keys on
  its bypass list.
- No ruleset on `main-version/*`: the workflow token pushes the branch of the `main-pr` pull
  request.
- Under Settings, Actions, General: allow GitHub Actions to create pull requests.
- On crates.io, for each published crate, a trusted publisher: owner `webern`, repository
  `proj`, workflow `release.yml`, environment `release`.

An agent that sets these up makes the deploy key so that the only copy of its private half is
the secret of the environment: it is kept out of files and off the screen. It then tries the
rulesets with a scratch branch and tag. The owner's push should be refused and the deploy key's
accepted. Only the deploy key can delete the two, so that is done before its private half is let go.

## The first release

crates.io takes a trusted publisher only for a crate that exists, so the first version of a crate
is published by hand:

1. Dispatch the first release as any other. It stops at "Authenticate with crates.io", with the
   release commit on `main` and nothing published.
2. The owner runs `cargo publish` in a clean checkout of exactly that commit, or asks you to. A
   crate is published after the crates of the workspace it depends on.
3. Dispatch the same version again. The plan finds the crates were packaged from the release
   commit, and the run pushes the tag and publishes the GitHub release.
4. The owner adds the trusted publishers, for the releases after it.
