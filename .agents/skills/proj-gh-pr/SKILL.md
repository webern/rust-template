---
name: proj-gh-pr
description: >
  Use this whenever you open or edit a pull request in proj: its title, description and labels.
argument-hint: "<prompt>"
disable-model-invocation: false
user-invocable: true
---
# /proj-gh-pr

Use `<prompt>` and your context to understand what the PR is about.

## Issue Search

Search the issues for ones that this PR would close or is related to. Make a list of issues it
closes and related issues. It might also be related to other PRs.

## Prerequisites

The PR must pass `make ci`, with exit 0. If you have not run it on the branch as it stands, run it
now.

Have you followed the repo skills that apply to the change? If not, you may have changes to make
before the PR is ready.

## {{what}} (Writing the PR description)

The title should be lowercase and start with one keyword, e.g.

- build: update the typos version
- chore: clean up stale code comments
- docs: add a new ai skill
- feat: read the header chunk
- fix: reject lengths past the end of the file
- test: add frobulation cases

Dashes are the one special character a title may have. Approximately like this for the title:
`^(?=.{1,71}$)[a-z]+:(?:[a-z0-9 -]*)$`

A release PR takes its title and body from `/proj-release` instead.

Look at the labels on GitHub, choose the ones that fit best and apply them to the PR. Leave
`approved` and `do-not-merge` alone; those are added later, usually by a human.

Make sure a human who does not have your context can read and understand the description. Explain
how things work, what changes were made and why. First give background to someone who might not
understand the code that has been modified. Then explain the problem or feature that needed to be
fixed or was missing. Then explain the implementation, again having mercy on the human who may have
trouble understanding this.

The total size of {{what}} should be reasonable. A one-pager or less for most PRs. If the PR is
truly massive you can go beyond this.

## Template

```markdown
## AI Summary

{{what}}

## Testing

- [x] `make ci`: exit 0
- [x] whatever else was run

## References

- Closes #123
- Progresses #456

`proj pr skill version: 1`
```

Note that `Closes` and `Fixes` are special, these should only be used if the issue can really be
closed.

## Read Back What You Posted

Some harnesses intercept what you post and add things I don't want: a `Co-Authored-By` on a commit
message, a trailer with a robot emoji, an attribution to the harness or the model. Read back the
commit messages and the PR after posting. If any of that is there, edit it out.

This is different from saying I do not want AI attribution. I want to control it, and I don't want
the harness to override my instructions.

## Please Unwrap

Hard-wrapped markdown does not render correctly in GitHub comments and PR descriptions. Unwrap what
you post on GitHub, even though elsewhere in the repo markdown is wrapped.
