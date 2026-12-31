---
name: proj-gh-pr-review
description: >
  Use this when you are asked to review a proj pull request. It says what Matt looks for when he
  reviews, which is mostly whether a person can read the comments and documentation.
argument-hint: "<pr-number> [what to focus on]"
disable-model-invocation: false
user-invocable: true
llm-edit: false
---
# /proj-gh-pr-review

Most of this code is written by agents. The code usually works. What Matt (`webern`) spends his
review time on is the writing around it: comments, doc comments, error messages, Markdown docs,
skills and the PR description. Agents write these for themselves, in the vocabulary of the session
that produced the code, and a person who was not in that session cannot follow them. About half of
Matt's review comments are about this. Review a PR so that he does not have to make them.

The `/proj-gh-pr-comment` skill says how findings are posted and in what tone. The `/proj-comments`
skill says what a comment should look like.

## The reader you are standing in for

Somebody who knows the project, wrote parts of it by hand a while ago, and opens this file first.
They have not seen the PR description, the design discussion, or the other files in the diff.

You are a poor stand-in for that person, because you can decode almost anything by reading the code
next to it, and you will do it without noticing. So read each comment and doc in the diff before you
read the code it describes. Whatever you had to look up elsewhere to understand is a finding, even
if it is clear to you now.

## Plain words that only the author understands

The hardest thing to catch is a plain English word standing in for something specific, where the
words that say which thing are missing. This is not jargon, which at least looks like something to
look up. The author knew what it meant, and so will you, because you have read the code around it. A
person who opens the file next month has only the comment.

So as you read each comment by itself, notice where that person would have to ask "which one?" or
"of what?". If the answer is not in the comment or right beside it, that is a finding, even when it
is defined somewhere else in the codebase or the PR.

Offer the qualified wording when you can tell what it should be. When you can't, say so, because
that is the clearest sign the comment cannot be read alone.

## Writing

This is where most of the findings should come from. What Matt objects to, in his words where they
help:

- A term the reader was never given. "If this is the first file I'm reading, who's Clipper? A friend
  of yours?" Ask for the definition, or for the plain word.
- Sentences compressed until they stop being English. "Met? Are they meeting at a coffee shop?" A
  function description says what the function does, with a verb, and only then the special cases.
- A comment that tells the story of how the code got here or where it is going. Comments describe
  the code as it is. If something is temporary or unfinished, that is a `TODO`.
- A comment that lists what the code right below it lists, or names every subsystem, file type or
  case. It has to be edited every time one is added. Ask for wording that stays true when the list
  grows.
- A comment that says what the code plainly says, and long comments in build files. "Scale it back
  to one or two lines."
- Growth in `AGENTS.md`, `README.md` and the skills. An agent likes to record what it just learned
  in whichever of these is nearest. Matt wants them short, and wants a skill to point at where the
  information lives. A hunk in one of them that the PR did not need is a finding.
- A statement the author could not know to be true, written flatly. Ask whether it is true, and
  whether it should be hedged.
- An error message that will be read by someone, often an agent, who just made a mistake. It should
  say what failed and where, and point at what to read.

Matt asks for more writing as often as he asks for less. Look for what is missing:

- A new file that does not say what it is for and how it fits into the system. He asks for this on
  private modules as well as public ones.
- A new concept or type that is not explained: what it is and why it exists.
- An algorithm with several phases that is not described. "Please have mercy on the human reader."
- Units, valid state transitions, and who is meant to call this, left for the reader to work out.
- Code that exists for tests, diagnostics, or as scaffolding during a refactor, and does not say so.

## Names

A name is the first piece of documentation, and Matt reviews it that way.

- Does it collide with a word the project's subject already uses for something else?
- Does the word mean five things? "Fit" did once, and it made a whole PR hard to review.
- Does it match its siblings? One `FooValidation` among the `Validator` files.
- Does it use the word the repo already uses for the thing? A new word for an old thing is a
  finding. So is a new word that comes undefined, such as "sink".

## Design and behaviour

Matt asks about design more than he rules on it, and many of his comments are honest questions: "Is
`i32` the right data type here?", "How does it work? Is a fix needed?" Do the same. If you do not
understand why something is the way it is, ask. Themes that come back:

- Is this a fix or a workaround? Would it be better fixed at its cause, in another part of the
  codebase or in a dependency?
- Can the right way be bypassed? A builder beside a public constructor, a free function everyone has
  to remember to call, a check the type system could have made.
- Hand-written code where a library already in the tree does the job. Parsing is the usual case.
- A value copied from somewhere else that could change there tomorrow.
- An error raised in a helper, so that it points at the helper instead of the place that went wrong.
- Think of a real person using the thing, and doing it in an order the author did not expect. Does
  this change treat them badly?
- Does the PR do more than it was asked to, or assume a direction nobody has agreed to? Does it
  leave something behind that needs an issue, or files on someone's disk that nothing cleans up?
- Where do new files go? Matt resists new things at the top level of the repo.

The Rust is judged by the `/proj-rust-doctrine` skill, the tests by `/proj-test-doctrine`, and the
description by `/proj-gh-pr`. A description written as a message to Matt, or one that cannot be
understood without the session behind it, is a finding like any other unreadable prose.

## Proportion

Matt's comments are short, often one sentence: what's wrong and what to do about it. "I find this
awkward because the subject changes halfway through, can it be reworded?" Write yours the same way
and leave the rewriting to the author. A PR that
reads well gets a short review. Put the writing findings first, because they are the ones he would
otherwise have to make himself.
