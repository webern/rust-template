---
name: proj-test-doctrine
description: >
  Read this skill before adding, changing or deleting tests, and before deciding which tests to run.
argument-hint: "<prompt>"
disable-model-invocation: false
user-invocable: true
---
# /proj-test-doctrine

## The Problem

In a repo where agents write most of the code, tests grow until they take too long. Then every
agent is slowed down by every test cycle, and the project slows down with them. I need agents to
iterate rapidly, and I need to trust the tests that remain.

## Fast

The standard tests run in seconds, so that you can run them after every edit. CI for most PRs
should finish in under 10 minutes. A grown project may not manage that, but it is what we aim for.

## Slow

A test that cannot be fast is marked slow, and the mark says why:

```rust
#[test]
#[ignore = "slow: reads the whole corpus"]
fn every_file_in_the_corpus_parses() {}
```

Slow tests are for when the work is wrapping up, or for CI. Where a test lives does not say
whether it is fast or slow. The mark does.

## Related

You should be able to run only the tests for what you touched. Crates are how the code is divided,
so they are how the tests are divided. When one crate's fast tests stop being fast, that is a sign
the crate wants to be two.

`make help` shows how to run each set, and how to run it for one crate.

## Where They Live

A test of one module is beside the code, as the Rust doctrine says. Some tests cross modules and
belong to no one of them, and some helpers are shared by the tests of several modules. Those go in
one place per crate: `src/tests/`, under a single `#[cfg(test)] mod tests` at the top of the crate,
with a file per subject. I don't want a crate to gather a handful of top-level test modules, each
with a `cfg(test)` of its own.

## Worth Their Weight

Writing tests helps you get to the right answer, and I understand that. But left alone, a repo like
this ends up with thousands of low-value tests. So before opening a PR, step back and ask of each
test you added: does it show the product works, and is it worth the time it adds to every run?
Delete the ones that only helped you get there.

## Not Brittle

Tests check how the product behaves. They do not check the layout of the repo, the lockfile, the
workflow files, or exact counts of things that grow.
