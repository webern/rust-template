---
name: proj-rust-doctrine
description: >
  Read this skill before writing, designing or reviewing Rust code.
argument-hint: "<prompt>"
disable-model-invocation: false
user-invocable: true
llm-edit: false
---
# /proj-rust-doctrine

## Types

The entire point of using Rust is to make invalid states unrepresentable. The type system is the
best there is. Use it. Period. Your program should not have an invalid state. If it does, the data
structures are wrong.

## Input

Bad data is checked and rejected at the boundary. Push bad data checks outward as far as you can.
Once the data has been checked it is held in a type where bad data cannot exist. The system should
not need to check it again.

## Errors

A library-level pub error should be dictated by the shapes that are useful to the consumer, not what
types it happens to hold. This is the flaw of Snafu. Each time you have a new error type, you end up
adding a new variant to the enum. That is wrong and it is not how public error types should work.

Public errors should not be defined using an external library. They are simple to create and should
written by hand. Helpers and macros are fine for ergonomics in the codebase, but they are not part
of the public interface. Users may need a way to construct a public error themselves when testing
and mocking. Make that possible. Errors should return the internal, held error from `source()` when
implementing `std::error::Error`

For error types that are not part of the public interface, e.g. not `pub` or only used in a binary,
it is fine to wrap them with a convenient error helper/wrapper like `anyhow` or `rootcause` is fine.
When the error leaves a `pub` function though, it needs to be part of the proper, well-considered,
stable public error interface.

## Panics

We typically are not catching panic paths that are underneath us, but we are never using expect,
unwrap or panic. Mechanically denied in all non-test code.

`unreachable!`, `todo!`, `assert!` and indexing that can panic are banned in non-test code UNLESS
it's TODO code.

It must be marked:

```rust
#[expect(clippy::todo, reason = "TODO: written with the finder")]
fn find_staves() { todo!() }
```

And it must not be in a shipped, customer facing build! These are temporary. Fine while we are in
development, but removed when we actually ship something. It is Ok to create a `Bug` error variant
for code that is supposed to be unreachable.

## Modules

Use directories for code. It is a common mistake to start a file at the root of a Rust project
`src/some_file.rs` and later it has thousands of lines in it. Head that off by creating
`some_dir/mod.rs` early. Use the `mod.rs` files for aggregating the types from the module and
hoisting things to the crate.

```
src/
  lib.rs
  main.rs
  error.rs
  flux/
    mod.rs
    something.rs
```

## Clean Code

Try to keep the non-test, non-documentation code in a Rust file to less than 750 lines. Test code
goes at the bottom in a `cfg(test)` named `mod test`. Test function names say what they assert
without using the word test. For example `frobulate_succeeds_for_zero`.

Functions should be no longer than 50 lines in most cases. They should not have nested loops or more
than a single level of branch indentation. When they have these, factor out function in the style of
clean code to make it easier to read. The function should tell a story and call other functions if
it is complicated. Arg structs are fine to create for these subroutines if there are too many args.
