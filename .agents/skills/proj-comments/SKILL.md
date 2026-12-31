---
name: proj-comments
description: >
  Read this when writing or editing code comments and doc comments in the codebase.
argument-hint: "<prompt>"
disable-model-invocation: false
user-invocable: true
llm-edit: false
---
# /proj-comments

Most of the comments in this codebase are written by agents, and I am the one who reads them. I
often can't. An agent writes a comment in the vocabulary of the session that produced the code, and
it reads fine to the agent, which has the rest of the code in its context. I have the comment.

So write each comment for a person who knows the project, opens this file first, and has not seen
the session, the PR or the other files in the change. A human cannot bounce around to other files
and gather context the way you can. What the reader needs should be in the comment in front of them,
or right beside it.

What this comes to in practice:

- Write whole sentences, with a subject and a verb. A sentence compressed down to three words stops
  being English. A function's doc says what the function does first, and only then the special
  cases.
- Give the reader each term before you use it, or use the plain word. A name you made up during the
  session means nothing to me.
- Watch for a plain word standing in for something specific: "the buffer", "the check", "the limit".
  Would the reader have to ask "which one?" or "of what?" If so, say which.
- Say what a new file, type or concept is for and how it fits into the rest. Describe an algorithm
  that has several phases. State units, valid states, and who is meant to call this, when the
  reader would otherwise have to work them out.
- Leave out what the code plainly says.

Do not write a wall of text. A paragraph of more than four or five lines is hard to read. Break it
into separate paragraphs, and use blank lines to let it breathe.

## Doc Comment Style

Document a symbol with `///`, and a module or crate with `//!` at the top of its file, in Markdown.

Start with a brief TL;DR that documents the thing well enough that further reading might not be
needed. Then background, then details. Then the sections rustdoc readers expect, where they apply:
`# Errors`, `# Panics`, `# Safety`, `# Examples`. Document inputs, outputs and assumptions when they
are not obvious.

A TODO is not part of the doc comment. It gets two slashes, below the doc: `// TODO(123): Blah`,
with the issue number when there is one.

```rust
/// Reports whether `path` has been left out of every class.
///
/// A path starts out unclassified. The classifier gives it a class the first time a rule matches
/// it, and from then on the class does not change. Nothing is drawn for an unclassified path, so
/// callers use this to skip it early.
///
/// Three things leave a path unclassified:
///
///   - no rule matched it
///   - the rules have not been run yet
///   - the path is empty
///
/// # Errors
///
/// Fails with [`ErrorKind::InvalidInput`] if `path` belongs to a different classifier, which is
/// a mistake in the caller.
// TODO(123): The empty path should be rejected when the path is built, and then this cannot fail.
pub fn is_unclassified(&self, path: &ClassifierPath) -> Result<bool> {
    self.owns(path)?;
    Ok(path.class() == Class::Unclassified)
}
```

Wrap at column 100 whatever the indentation.

When you edit a doc comment that is not written this way, convert it.
