# proj

TODO: describe what this project is and who it is for.

## Repository layout

<!-- keep this up-to-date and relevant -->

```
proj/
  AGENTS.md            <- you are here
  Makefile             <- every build, test and check; `make help` lists the targets
  Cargo.toml           <- the workspace: shared dependency versions and lints
  crates/              <- the crates of the workspace
  clippy.toml          <- settings for the lints Cargo.toml turns on
  rustfmt.toml         <- how rustfmt formats the Rust
  sgconfig.yml         <- where ast-grep finds the custom lints
  lints/               <- those lints, one rule a file, and the test cases of each
  deny.toml            <- what cargo-deny allows of the dependencies
  .typos.toml          <- what the spell check leaves alone
  .agents/deslag.toml  <- which prose deslag lints, and its limits
  tomlfmt.toml         <- how cargo-sort formats every Cargo.toml
  scripts/             <- build, lint and utility scripts
  docs/design/         <- design docs
  .agents/skills/      <- agent skills, the source of truth; every name starts with proj-
  .claude/skills       <- symlink to .agents/skills
```

## Build

`make help` lists the targets. `make ci` is the gate CI runs: preflight, check, build, test-fast.
`make preflight` reports what must be installed by hand. `make fix` applies the automatic fixes. The
`/proj-build-doctrine` skill governs the Makefile, `scripts/`, CI and dependencies; read it before
changing any of them.

## Skills

- `/proj-build-doctrine`: the build system, Makefile, scripts, CI, dependencies.
- `/proj-rust-doctrine`: the Rust coding philosophy.
- `/proj-test-doctrine`: which tests to write, keep and run.
- `/proj-release`: releasing a version.
- `/proj-comments`: code comments and doc comments.
- `/proj-gh-pr`, `/proj-gh-pr-comment`, `/proj-gh-pr-review`, `/proj-gh-issue`: writing on GitHub.

## Rules

- Run git as `git -C <path>` and gh with `--repo webern/proj`.
- Commits, PRs, issues and comments should not be tagged and attributed by the AI harness. Claude
  code is the worst about this. I do not want Co-Authored by Claude, or Claude Code harness links in
  my GitHub PRs.

Docs that have `llm-edit: false` in their frontmatter, are not to be edited without explicit user
authorization. Inside the doc, sections may be marked like this to turn it on or off:

```markdown
It may be that llm-edit=false here

<llm-edit value="true">

LLMs should edit this part!

</llm-edit>

Now it's llm-edit=false again!
```

## Initial setup

DELETE THIS SECTION when setup is complete.

You are in a fresh copy of a project template. Nothing is named yet: the crate name in `Cargo.toml`
is the placeholder, and it appears in file contents and file names throughout the tree. Do the
following in order and ask the user about anything you cannot decide.

1. Ask for the crate name if it was not given, then run `scripts/setup.sh <name>`. It replaces the
   placeholder everywhere, renames the skill directories and the crate directory, and stamps the
   license year.
2. If there is no `.git` directory, `git init -b main` now.
3. Fill in `description` in the crate's `Cargo.toml` and the description at the top of `README.md`
   and of this file. Ask if you do not know what the project is for.
4. Settle the crate shape with the user. The template ships a library plus a binary, and a release
   that publishes to crates.io and attaches per-target binaries. Remove what does not apply:
   - No binary: delete `src/main.rs`, `src/cli/` and the `cli` lines of `src/lib.rs` in the crate,
     the dependencies only they use, and the install section of `README.md`. In
     `.github/workflows/release.yml` delete the `build` job and what `publish` takes from it.
   - Not on crates.io: set `publish = false` in the crate's `Cargo.toml`, delete `check-publish`
     from the Makefile, `scripts/publish-crates.sh`, and from `release.yml` the crates.io steps and
     the step that runs `check-publish`.
   - No releases: delete `release.yml`, the scripts only it runs, `scripts/test-release.sh` with
     its Makefile target and its CI job, `check-publish` and the `/proj-release` skill.

   Then search for each thing you removed by name, and delete the references that are left.
5. Run `make fix`, since the new name can change how lines wrap, then `make ci`, and fix whatever
   fails. `make preflight` says what to install.
6. Write the first real code in `crates/<name>/src/` in place of the placeholder in `lib.rs`,
   `main.rs` and `cli/mod.rs`.
7. Commit, then create the GitHub repository (`gh repo create webern/<name> --private --source . --push` or as
   the user prefers).
8. A new repository gets the files of the template and nothing else. When the user agrees, copy
   these from `webern/rust-template` with `gh`, reading what it has now:
   - The labels, with `area/cli` replaced by labels for the areas of the project.
   - The merge settings: squash only, the commit message taken from the title and description of
     the pull request, and branches deleted after the merge.
   - The ruleset for `main` and the release branches. A project without releases needs it too, for
     `main` alone and with no bypass.

   Turn on Dependabot alerts, and ask the user to give the Renovate app access to the repository.
9. If the project releases, set up the rest of what the `/proj-release` skill lists under its owner
   actions. Those on GitHub you can do with `gh`, when the user agrees. crates.io is the user's.
10. Delete `scripts/setup.sh`, delete this section, and open a pull request with that: the ruleset
    now refuses a push to `main`.
